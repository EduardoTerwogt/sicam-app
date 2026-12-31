import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../campo.dart';
import '../estilo.dart';
import '../recientes.dart';
import 'calculos.dart';

/// Lo que se eligió. Sin `id`, es nuevo: se agrega al generar la cotización.
typedef Elegido = ({String? id, String nombre, double? precio, bool esNota});

Elegido elegidoDe(Map<String, dynamic> fila) => (
  id: fila['id'] as String,
  nombre: fila['nombre'] as String,
  precio: (fila['unitario'] as num?)?.toDouble(),
  esNota: false,
);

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

/// Lo que se puede agregar con lo escrito, después de ver los parecidos: un producto o
/// una empresa, si el nombre no existe ya, y una nota.
List<({Elegido elegido, String etiqueta})> nuevosDe(
  Catalogo catalogo,
  String texto,
  List<Map<String, dynamic>> filas,
) {
  Elegido nuevo({required bool esNota}) =>
      (id: null, nombre: texto, precio: null, esNota: esNota);
  return [
    if (texto.isNotEmpty && !filas.any((fila) => fila['igual'] as bool))
      (elegido: nuevo(esNota: false), etiqueta: catalogo.nuevo(texto)),
    if (texto.isNotEmpty && catalogo == Catalogo.productos)
      (elegido: nuevo(esNota: true), etiqueta: 'Usar como nota'),
  ];
}

/// Lo mismo no se vuelve a pedir durante un minuto, por ejemplo al borrar una letra.
Future<List<Map<String, dynamic>>> buscarEn(
  Catalogo catalogo,
  String texto,
) async {
  final clave = (catalogo, texto);
  return busquedasRecientes.leer<List<Map<String, dynamic>>>(
        clave,
        hasta: const Duration(minutes: 1),
      ) ??
      await busquedasRecientes.traer(clave, () => _pedir(catalogo, texto));
}

Future<List<Map<String, dynamic>>> _pedir(
  Catalogo catalogo,
  String texto,
) async =>
    (await Supabase.instance.client
            .rpc<List<dynamic>>(
              'buscar_${catalogo.name}',
              params: {'texto': texto},
            )
            .timeout(const Duration(seconds: 10)))
        .cast();

String avisoDeBusqueda(Object error) => switch (error) {
  PostgrestException(:final code) => 'No se pudo buscar. Error $code.',
  _ => 'No se pudo buscar. Revisa tu conexión.',
};

/// Busca aunque se escriba con errores o en otro orden, y regresa un [Elegido].
class Buscador extends StatefulWidget {
  const Buscador(this.catalogo, {super.key});

  final Catalogo catalogo;

  @override
  State<Buscador> createState() => _BuscadorState();
}

class _BuscadorState extends State<Buscador> {
  Timer? _pausa;
  String _texto = '';
  List<Map<String, dynamic>> _filas = [];

  /// Lo que se buscó para obtener [_filas]; vacío (null) si aún no hay respuesta.
  String? _buscado;
  String? _error;

  /// Cada búsqueda tiene su turno: una respuesta de otro turno llegó tarde.
  int _turno = 0;

  @override
  void initState() {
    super.initState();
    _buscar();
  }

  @override
  void dispose() {
    _pausa?.cancel();
    super.dispose();
  }

  void _alEscribir(String valor) {
    final texto = valor.trim();
    if (texto == _texto) return;
    _turno++;
    setState(() => _texto = texto);
    _pausa?.cancel();
    _pausa = Timer(const Duration(milliseconds: 120), _buscar);
  }

  Future<void> _buscar() async {
    final texto = _texto;
    final turno = ++_turno;
    setState(() => _error = null);
    try {
      final filas = await buscarEn(widget.catalogo, texto);
      if (!mounted || turno != _turno) return;
      setState(() {
        _filas = filas;
        _buscado = texto;
      });
    } catch (error) {
      debugPrint('Buscador: $error');
      if (!mounted || turno != _turno) return;
      setState(() => _error = avisoDeBusqueda(error));
    }
  }

  void _elegir(Elegido elegido) => Navigator.pop(context, elegido);

  @override
  Widget build(BuildContext context) {
    final catalogo = widget.catalogo;
    final alDia = _buscado == _texto;
    return Scaffold(
      appBar: AppBar(title: Text(catalogo.titulo)),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextField(
            autofocus: true,
            autocorrect: false,
            textCapitalization: TextCapitalization.characters,
            inputFormatters: [
              LengthLimitingTextInputFormatter(200),
              mayusculas,
            ],
            decoration: InputDecoration(
              hintText: catalogo.buscar,
              prefixIcon: const Icon(Icons.search, color: textoSuave),
            ),
            onChanged: _alEscribir,
          ),
          SizedBox(
            height: 14,
            child: alDia || _error != null
                ? null
                : const Center(child: LinearProgressIndicator(minHeight: 2)),
          ),
          if (_error case final error?) ...[
            Text(error),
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
            if (alDia)
              for (final (:elegido, :etiqueta) in nuevosDe(
                catalogo,
                buscado,
                _filas,
              )) ...[
                const SizedBox(height: 14),
                if (elegido.esNota)
                  TextButton(
                    style: botonSinFondo,
                    onPressed: () => _elegir(elegido),
                    child: Text(etiqueta),
                  )
                else
                  TextButton.icon(
                    onPressed: () => _elegir(elegido),
                    icon: const Icon(Icons.add, size: 20),
                    label: Text(etiqueta),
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
      onTap: () => _elegir(elegidoDe(fila)),
    );
  }
}
