import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../estilo.dart';
import 'calculos.dart';

/// Lo que se eligió. Sin `id`, es nuevo: se agrega al generar la cotización.
typedef Elegido = ({String? id, String nombre, double? precio});

enum Catalogo {
  empresas('Empresa', 'Buscar empresa', 'Recientes'),
  productos('Producto', 'Buscar producto', 'Lo que más cotizas');

  const Catalogo(this.titulo, this.buscar, this.sinTexto);

  final String titulo;
  final String buscar;
  final String sinTexto;

  String nuevo(String nombre) => switch (this) {
    empresas => 'Usar “$nombre” como nueva',
    productos => 'Agregar “$nombre”',
  };

  String detalle(Map<String, dynamic> fila) => switch (this) {
    empresas => [?fila['obra'], ?fila['contacto']].join(' · '),
    productos => switch (fila['unitario']) {
      final num precio => pesos(precio),
      _ => 'Sin precio',
    },
  };
}

/// Busca aunque se escriba con errores o en otro orden, y regresa un [Elegido].
class Buscador extends StatefulWidget {
  const Buscador(this.catalogo, {super.key});

  final Catalogo catalogo;

  @override
  State<Buscador> createState() => _BuscadorState();
}

class _BuscadorState extends State<Buscador> {
  final _campo = TextEditingController();
  Timer? _pausa;
  String _texto = '';
  List<Map<String, dynamic>> _filas = [];

  /// Lo que se buscó para obtener [_filas]; vacío (null) si aún no hay respuesta.
  String? _buscado;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _buscar();
  }

  @override
  void dispose() {
    _pausa?.cancel();
    _campo.dispose();
    super.dispose();
  }

  void _alEscribir(String valor) {
    final texto = valor.trim();
    if (texto == _texto) return;
    setState(() => _texto = texto);
    _pausa?.cancel();
    _pausa = Timer(const Duration(milliseconds: 200), _buscar);
  }

  Future<void> _buscar() async {
    final texto = _texto;
    setState(() => _error = false);
    try {
      final filas = await Supabase.instance.client
          .rpc<List<dynamic>>(
            'buscar_${widget.catalogo.name}',
            params: {'texto': texto},
          )
          .timeout(const Duration(seconds: 10));
      // Si ya se escribió otra cosa, esta respuesta llegó tarde.
      if (!mounted || texto != _texto) return;
      setState(() {
        _filas = filas.cast();
        _buscado = texto;
      });
    } catch (_) {
      if (mounted && texto == _texto) setState(() => _error = true);
    }
  }

  void _elegir(Elegido elegido) => Navigator.pop(context, elegido);

  @override
  Widget build(BuildContext context) {
    final catalogo = widget.catalogo;
    final alDia = _buscado == _texto && !_error;
    return Scaffold(
      appBar: AppBar(title: Text(catalogo.titulo)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            controller: _campo,
            autofocus: true,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [
              LengthLimitingTextInputFormatter(200),
              TextInputFormatter.withFunction(
                (_, nuevo) => nuevo.copyWith(text: nuevo.text.toUpperCase()),
              ),
            ],
            decoration: InputDecoration(
              hintText: catalogo.buscar,
              prefixIcon: const Icon(Icons.search, color: textoSuave),
            ),
            onChanged: _alEscribir,
          ),
          SizedBox(
            height: 14,
            child: alDia || _error
                ? null
                : const Center(child: LinearProgressIndicator(minHeight: 2)),
          ),
          if (_error) ...[
            const Text('No se pudo buscar. Revisa tu conexión.'),
            const SizedBox(height: 14),
            TextButton(onPressed: _buscar, child: const Text('Reintentar')),
          ] else if (_buscado case final buscado?) ...[
            if (_filas.isEmpty)
              const Text('Nada parecido.', style: TextStyle(color: textoSuave))
            else ...[
              Text(
                buscado.isEmpty ? catalogo.sinTexto : 'Parecidos',
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              const SizedBox(height: 14),
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: ListTile.divideTiles(
                    color: linea,
                    tiles: _filas.map(_fila),
                  ).toList(),
                ),
              ),
            ],
            // Solo después de mostrar los parecidos a lo escrito, y si no existe ya.
            if (alDia &&
                buscado.isNotEmpty &&
                !_filas.any((fila) => fila['igual'] as bool)) ...[
              const SizedBox(height: 14),
              TextButton.icon(
                onPressed: () =>
                    _elegir((id: null, nombre: buscado, precio: null)),
                icon: const Icon(Icons.add, size: 20),
                label: Text(catalogo.nuevo(buscado)),
              ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _fila(Map<String, dynamic> fila) {
    final nombre = fila['nombre'] as String;
    final detalle = widget.catalogo.detalle(fila);
    return ListTile(
      minTileHeight: 60,
      title: Text(nombre, style: const TextStyle(fontWeight: FontWeight.w500)),
      subtitle: detalle.isEmpty
          ? null
          : Text(detalle, style: Theme.of(context).textTheme.bodySmall),
      onTap: () => _elegir((
        id: fila['id'] as String,
        nombre: nombre,
        precio: (fila['unitario'] as num?)?.toDouble(),
      )),
    );
  }
}
