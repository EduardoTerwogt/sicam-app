import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../campo.dart';
import '../cotizador/calculos.dart' show pesos, tasaIva;
import '../cotizador/campos.dart';
import '../cotizador/cotizacion.dart' show nuevaClave;
import '../cotizador/cotizar.dart';
import '../estilo.dart';
import 'copia.dart';
import 'envio.dart';
import 'lista.dart';

typedef _Costo = ({double? unitario, String proveedor});

const _vacio = (unitario: null, proveedor: '');

/// Lo entregado que todavía no tiene costo. Aquí solo se ve lo que se pagó, nunca lo que se
/// cobra.
class Costos extends StatelessWidget {
  const Costos(this.copia, {super.key});

  final Copia copia;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, espacio) => ListaDeFolios(
      copia,
      cuales: (f) => f.sinCosto.isNotEmpty,
      resumen: (f) => switch (f.sinCosto.length) {
        1 => '1 producto sin costo',
        final n => '$n productos sin costo',
      },
      detalle: (f) =>
          _Detalle(copia, f, ancha: espacio.maxWidth >= anchoDeEscritorio),
      vacio: const _SinPendientes(),
    ),
  );
}

class _SinPendientes extends StatelessWidget {
  const _SinPendientes();

  @override
  Widget build(BuildContext context) => const Padding(
    padding: EdgeInsets.symmetric(vertical: 44),
    child: Center(
      heightFactor: 1,
      child: Text(
        'Sin pendientes',
        style: TextStyle(fontWeight: FontWeight.w500),
      ),
    ),
  );
}

/// Lo que se entregó. Nulo si se pidió sin cantidad.
num? _entregadas(Partida p) => p.pedido == null ? null : p.entregado;

String _piezas(Partida p) => switch (_entregadas(p)) {
  null => 'Entregado',
  1 => '1 pieza',
  final n => '${escribirNumero(n.toDouble())} piezas',
};

/// Los productos del folio. Al tocar uno se captura su costo: aquí mismo en escritorio, y en
/// otra pantalla en el celular.
class _Detalle extends StatefulWidget {
  const _Detalle(this.copia, this.folio, {required this.ancha});

  final Copia copia;
  final Folio folio;
  final bool ancha;

  @override
  State<_Detalle> createState() => _DetalleState();
}

class _DetalleState extends State<_Detalle> {
  String? _elegido;

  @override
  Widget build(BuildContext context) {
    final Folio(:sinCosto, :empresa) = widget.folio;
    final ancha = widget.ancha;
    // El primero se queda elegido: si llega otro, no cambia lo que se está capturando.
    if (ancha) _elegido ??= sinCosto.first.id;
    final elegido = !ancha
        ? null
        : sinCosto.where((p) => p.id == _elegido).firstOrNull;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(empresa, style: const TextStyle(fontWeight: FontWeight.w500)),
        Text(
          'Entregados sin costo',
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 14),
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: ListTile.divideTiles(
              color: linea,
              tiles: [
                for (final p in sinCosto)
                  ListTile(
                    title: Text(p.descripcion),
                    subtitle: Text(
                      _piezas(p),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    trailing: ancha
                        ? null
                        : const Icon(Icons.chevron_right, color: textoSuave),
                    selected: p.id == elegido?.id,
                    selectedTileColor: const Color(0xFFEEF5F6),
                    selectedColor: texto,
                    onTap: () => ancha
                        ? setState(() => _elegido = p.id)
                        : _abrirCaptura(
                            Navigator.of(context),
                            widget.copia,
                            widget.folio,
                            p,
                          ),
                  ),
              ],
            ).toList(),
          ),
        ),
        if (elegido != null) ...[
          const SizedBox(height: 14),
          _Captura(
            key: ValueKey(elegido.id),
            widget.copia,
            widget.folio,
            elegido,
            // Sigue el próximo.
            alGuardar: () {
              if (mounted) setState(() => _elegido = null);
            },
          ),
        ] else if (ancha) ...[
          const SizedBox(height: 14),
          const Text('Ese costo ya se registró. Elige otro producto.'),
        ],
      ],
    );
  }
}

void _abrirCaptura(
  NavigatorState navegador,
  Copia copia,
  Folio folio,
  Partida producto, {
  _Costo? anterior,
}) {
  // El aviso del costo anterior taparía "Guardar".
  ScaffoldMessenger.of(navegador.context).removeCurrentSnackBar();
  navegador.push(
    MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: AppBar(title: const Text('Capturar costo')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            _Captura(
              copia,
              folio,
              producto,
              anterior: anterior,
              // Si justo estaba saliendo, no cierra también el folio.
              alGuardar: () {
                if (context.mounted && ModalRoute.of(context)!.isCurrent) {
                  Navigator.pop(context);
                }
              },
            ),
          ],
        ),
      ),
    ),
  );
}

/// El costo de un producto. Mientras se escribe se guarda en el equipo, y al terminar queda
/// por enviar, haya o no señal.
class _Captura extends StatefulWidget {
  const _Captura(
    this.copia,
    this.folio,
    this.producto, {
    super.key,
    this.anterior,
    required this.alGuardar,
  });

  final Copia copia;
  final Folio folio;
  final Partida producto;

  /// El que se corrige.
  final _Costo? anterior;
  final VoidCallback alGuardar;

  @override
  State<_Captura> createState() => _CapturaState();
}

class _CapturaState extends State<_Captura> {
  late final _borrador = '${widget.copia.usuario}-costo-${widget.producto.id}';
  late _Costo _costo = widget.anterior ?? _vacio;

  /// Ya se intentó guardar: se marca lo que falta.
  bool _revisado = false;
  bool _guardando = false;

  @override
  void initState() {
    super.initState();
    if (widget.anterior == null) _leerBorrador();
  }

  Future<void> _leerBorrador() async {
    try {
      final partes = await widget.copia.base.leerBorrador(_borrador);
      final escrito = partes['datos'];
      // Si ya empezó a escribir, vale lo nuevo.
      if (escrito == null || !mounted || _costo != _vacio) return;
      final datos = jsonDecode(utf8.decode(escrito)) as Map<String, dynamic>;
      setState(
        () => _costo = (
          unitario: (datos['unitario'] as num?)?.toDouble(),
          proveedor: datos['proveedor'] as String,
        ),
      );
    } catch (error, pila) {
      debugPrint('Borrador de costo: $error\n$pila');
      if (mounted) _avisar('No se pudo recuperar lo que estabas capturando.');
    }
  }

  Future<void> _cambiar(_Costo costo) async {
    setState(() => _costo = costo);
    // El producto ya no está en la lista: un borrador suyo no se podría volver a abrir.
    if (widget.anterior != null) return;
    try {
      await widget.copia.base.guardarBorrador(
        _borrador,
        'datos',
        utf8.encode(
          jsonEncode({
            'unitario': costo.unitario,
            'proveedor': costo.proveedor,
          }),
        ),
      );
    } catch (error, pila) {
      debugPrint('Borrador de costo: $error\n$pila');
      if (mounted) _avisar('Si cierras la app, se pierde lo capturado.');
    }
  }

  void _avisar(String texto) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(content: Text(texto), behavior: SnackBarBehavior.floating),
    );

  Future<void> _guardar() async {
    if (_guardando) return;
    final (:unitario, :proveedor) = _costo;
    if ((unitario ?? 0) <= 0 || proveedor.trim().isEmpty) {
      return setState(() => _revisado = true);
    }
    setState(() => _guardando = true);
    // Al guardarse, este producto deja la lista y esta captura se cierra.
    final avisos = ScaffoldMessenger.of(context);
    final navegador = Navigator.of(context);
    try {
      await widget.copia.encolar(
        Envio(
          clave: nuevaClave(),
          funcion: 'guardar_costo',
          datos: {
            'folio': widget.folio.folio,
            'partida': widget.producto.id,
            'fecha': DateTime.now().toUtc().toIso8601String(),
            'proveedor': proveedor,
            'unitario': unitario,
          },
        ),
        borrador: _borrador,
      );
    } catch (error, pila) {
      debugPrint('Guardar costo: $error\n$pila');
      if (!mounted) return;
      setState(() => _guardando = false);
      return _avisar('No se pudo guardar en este equipo. Intenta de nuevo.');
    }
    widget.alGuardar();
    _ofrecerCorregir(avisos, navegador, 'Costo guardado');
  }

  void _ofrecerCorregir(
    ScaffoldMessengerState avisos,
    NavigatorState navegador,
    String aviso,
  ) {
    final _Captura(:copia, :folio, :producto) = widget;
    final escrito = _costo;
    avisos
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(aviso),
          behavior: SnackBarBehavior.floating,
          persist: false,
          action: SnackBarAction(
            label: 'Corregir',
            onPressed: () => _abrirCaptura(
              navegador,
              copia,
              folio,
              producto,
              anterior: escrito,
            ),
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final (:unitario, :proveedor) = _costo;
    final faltaCosto = _revisado && (unitario ?? 0) <= 0;
    final faltaProveedor = _revisado && proveedor.trim().isEmpty;
    final conIva = (unitario ?? 0) * (1 + tasaIva);
    return PopScope(
      onPopInvokedWithResult: (salio, _) {
        if (!salio || _guardando || widget.anterior == null) return;
        _ofrecerCorregir(
          ScaffoldMessenger.of(context),
          Navigator.of(context),
          'El costo no se corrigió',
        );
      },
      child: AbsorbPointer(
        absorbing: _guardando,
        child: Tarjeta([
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.producto.descripcion,
                style: const TextStyle(fontWeight: FontWeight.w500),
              ),
              Text(
                '${widget.folio.folio} · ${_piezas(widget.producto)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 5,
            children: [
              Text.rich(
                const TextSpan(text: 'Unitario sin IVA', children: [asterisco]),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              CampoNumero(
                'Unitario sin IVA',
                valor: unitario,
                alineado: TextAlign.left,
                decoracion: InputDecoration(
                  prefixText: r'$ ',
                  errorText: faltaCosto ? 'Escribe el costo' : null,
                ),
                alCambiar: (valor) =>
                    _cambiar((unitario: valor, proveedor: _costo.proveedor)),
              ),
            ],
          ),
          CampoVivo(
            'Proveedor',
            valor: proveedor,
            obligatorio: true,
            enMayusculas: true,
            error: faltaProveedor ? 'Escribe el proveedor' : null,
            opciones: (texto) => opcionesDeLista(
              widget.copia.proveedores,
              texto,
              _ponerProveedor,
            ),
            alCambiar: _ponerProveedor,
          ),
          Dato('IVA por pieza', pesos((unitario ?? 0) * tasaIva)),
          Dato('Unitario con IVA', pesos(conIva)),
          if (_entregadas(widget.producto) case final piezas?) ...[
            const Divider(height: 1, color: linea),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Total costo',
                  style: TextStyle(fontWeight: FontWeight.w500),
                ),
                Flexible(
                  child: FittedBox(
                    child: Text(pesos(conIva * piezas), style: estiloTotal),
                  ),
                ),
              ],
            ),
          ],
          FilledButton(
            onPressed: _guardando ? null : _guardar,
            child: const Text('Guardar'),
          ),
        ]),
      ),
    );
  }

  void _ponerProveedor(String valor) =>
      _cambiar((unitario: _costo.unitario, proveedor: valor));
}
