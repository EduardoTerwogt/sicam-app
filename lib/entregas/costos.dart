import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../campo.dart';
import '../cotizador/calculos.dart' show pesos, tasaIva;
import '../cotizador/campos.dart';
import '../cotizador/cotizacion.dart' show nuevaClave;
import '../estilo.dart';
import '../tabla.dart';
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
  Widget build(BuildContext context) => ListaDeFolios(
    copia,
    cuales: (f) => f.sinCosto.isNotEmpty,
    productos: (f) => f.sinCosto,
    resumen: (
      columna: 'Sin costo',
      de: (f) => switch (f.sinCosto.length) {
        1 => '1 producto',
        final n => '$n productos',
      },
    ),
    detalle: (f) => _Detalle(copia, f),
    tarjeta: (context, f, busqueda) =>
        ListaCompacta('${f.folio} · ${f.empresa}', [
          for (final p in _buscados(f, busqueda))
            RenglonCompacto(
              p.descripcion,
              cantidad: escribirNumero(_entregadas(p)?.toDouble()),
              alTocar: () => _abrirCaptura(Navigator.of(context), copia, f, p),
            ),
        ]),
    vacio: const Vacio('Sin pendientes'),
  );
}

/// Si se busca un producto, solo ese. Todos si lo buscado es del folio o está en varios.
List<Partida> _buscados(Folio f, String busqueda) {
  final suyos = f.sinCosto
      .where((p) => coincide(busqueda, [...f.datos, p.descripcion]))
      .toList();
  return suyos.isEmpty ? f.sinCosto : suyos;
}

/// Lo que se entregó. Nulo si se pidió sin cantidad.
num? _entregadas(Partida p) => p.pedido == null ? null : p.entregado;

String _piezas(Partida p) => switch (_entregadas(p)) {
  null => 'Entregado',
  1 => '1 pieza',
  final n => '${escribirNumero(n.toDouble())} piezas',
};

/// Los productos del folio, junto a la tabla de escritorio. Al tocar uno se captura su costo ahí
/// mismo.
class _Detalle extends StatefulWidget {
  const _Detalle(this.copia, this.folio);

  final Copia copia;
  final Folio folio;

  @override
  State<_Detalle> createState() => _DetalleState();
}

class _DetalleState extends State<_Detalle> {
  String? _elegido;

  @override
  Widget build(BuildContext context) {
    final Folio(:sinCosto, :empresa, :obra, :folio) = widget.folio;
    // El primero se queda elegido: si llega otro, no cambia lo que se está capturando.
    _elegido ??= sinCosto.first.id;
    final elegido = sinCosto.where((p) => p.id == _elegido).firstOrNull;
    final captura = elegido == null
        ? const Text('Ese costo ya se registró. Elige otro producto.')
        : _Captura(
            key: ValueKey(elegido.id),
            widget.copia,
            widget.folio,
            elegido,
            // Sigue el próximo.
            alGuardar: () {
              if (mounted) setState(() => _elegido = null);
            },
          );
    if (!enEscritorio(context)) {
      return ListaDeDetalle([
        FichaCompacta(titulo: empresa, lineas: [obra ?? ''], bajo: folio),
        ListaCompacta('Sin costo', [
          for (final p in sinCosto)
            RenglonCompacto(
              p.descripcion,
              cantidad: escribirNumero(_entregadas(p)?.toDouble()),
              alTocar: () => setState(() => _elegido = p.id),
            ),
        ]),
        captura,
      ]);
    }
    return DetalleEnHoja(
      titulo: folio,
      datos: [
        [('Empresa', empresa), if (obra != null) ('Obra', obra)],
      ],
      secciones: [
        (
          titulo: 'Productos',
          tono: Tono.neutro,
          cuantos: sinCosto.length,
          columnas: const [(nombre: 'Piezas', ancho: 96, dinero: false)],
          renglones: [
            for (final p in sinCosto)
              (
                nombre: p.descripcion,
                bajo: null,
                celdas: [
                  Text(
                    escribirNumero(_entregadas(p)?.toDouble()),
                    style: numeros,
                  ),
                ],
                tachado: false,
                elegido: p.id == elegido?.id,
                alTocar: () => setState(() => _elegido = p.id),
              ),
          ],
        ),
      ],
      aLado: captura,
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
    ..showSnackBar(SnackBar(content: Text(texto)));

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
              Text(widget.producto.descripcion),
              Text(
                '${widget.folio.folio} · ${_piezas(widget.producto)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 4,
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
            const Divider(),
            Total(pesos(conIva * piezas), nombre: 'Total costo'),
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
