import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import '../barra.dart';
import '../campo.dart';
import '../cotizador/calculos.dart' show pesos, tasaIva;
import '../cotizador/campos.dart';
import '../cotizador/cotizacion.dart' show nuevaClave;
import '../deshacer.dart';
import '../estilo.dart';
import '../tabla.dart';
import '../teclado.dart';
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

  /// Cada vez que se deshace algo, la captura lee otra vez lo que se tenía escrito.
  int _veces = 0;
  final _costo = FocusNode();

  @override
  void dispose() {
    cambios.olvidar(this);
    _costo.dispose();
    super.dispose();
  }

  /// Nulo para ir al primero.
  void _volverA(String? producto) {
    if (!mounted) return;
    setState(() {
      _elegido = producto;
      _veces++;
    });
  }

  /// Lo escrito en cada producto se conserva. Si se estaba escribiendo el costo, sigue el del otro.
  void _mover(int pasos) {
    final sinCosto = widget.folio.sinCosto;
    final i = sinCosto.indexWhere((p) => p.id == _elegido);
    final otro =
        sinCosto[i < 0 ? 0 : (i + pasos).clamp(0, sinCosto.length - 1)];
    if (otro.id == _elegido) return;
    final escribia = _costo.hasFocus;
    setState(() => _elegido = otro.id);
    if (!escribia) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _costo.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final Folio(:sinCosto, :empresa, :obra, :folio) = widget.folio;
    // El primero se queda elegido: si llega otro, no cambia lo que se está capturando.
    _elegido ??= sinCosto.first.id;
    final lugar = sinCosto.indexWhere((p) => p.id == _elegido);
    final elegido = lugar < 0 ? null : sinCosto[lugar];
    final siguiente =
        sinCosto.elementAtOrNull(lugar + 1) ??
        (lugar > 0 ? sinCosto[lugar - 1] : null);
    final captura = elegido == null
        ? const Text('Ese costo ya se registró. Elige otro producto.')
        : _Captura(
            key: ValueKey((elegido.id, _veces)),
            widget.copia,
            widget.folio,
            elegido,
            foco: _costo,
            dueno: this,
            alDeshacer: _volverA,
            alGuardar: () {
              if (mounted) setState(() => _elegido = siguiente?.id);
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
    return ConFlechas(
      enDetalle: true,
      mover: _mover,
      child: DetalleEnHoja(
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
      ),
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
        appBar: barra(context, 'Capturar costo'),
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
    this.foco,
    this.dueno,
    this.alDeshacer,
    required this.alGuardar,
  });

  final Copia copia;
  final Folio folio;
  final Partida producto;

  /// El que se corrige.
  final _Costo? anterior;
  final FocusNode? foco;

  /// Hasta que se cierre se puede deshacer lo escrito. Sin él, hasta que se cierre la captura.
  final Object? dueno;

  /// Muestra otra vez un producto, o el que siga si es nulo.
  final ValueChanged<String?>? alDeshacer;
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

  @override
  void dispose() {
    cambios.olvidar(this);
    super.dispose();
  }

  void _escribir(_Costo costo, String campo) {
    cambios.anotarValor(
      widget.dueno ?? this,
      _costo,
      leer: () => _costo,
      // Quizá ya se está en otro producto: se regresa a este.
      poner: (anterior) async {
        final aqui = mounted;
        await _cambiar(anterior);
        if (!aqui) widget.alDeshacer?.call(widget.producto.id);
      },
      campo: '${widget.producto.id} $campo',
    );
    _cambiar(costo);
  }

  Future<void> _cambiar(_Costo costo) async {
    _costo = costo;
    if (mounted) setState(() {});
    // El producto ya no está en la lista: un borrador suyo no se podría volver a abrir.
    if (widget.anterior != null) return;
    try {
      await _guardarBorrador(widget.copia, _borrador, costo);
    } catch (error, pila) {
      debugPrint('Borrador de costo: $error\n$pila');
      if (mounted) _avisar('Si cierras la app, se pierde lo capturado.');
    }
  }

  static Future<void> _guardarBorrador(Copia copia, String de, _Costo costo) =>
      copia.base.guardarBorrador(
        de,
        'datos',
        utf8.encode(
          jsonEncode({
            'unitario': costo.unitario,
            'proveedor': costo.proveedor,
          }),
        ),
      );

  /// Sin [costo], lo quita. Con [vigente], deshace ese cambio, si nadie hizo otro después.
  Envio _envio(_Costo? costo, {String? vigente}) => Envio(
    clave: nuevaClave(),
    funcion: 'guardar_costo',
    datos: {
      'folio': widget.folio.folio,
      'partida': widget.producto.id,
      'fecha': DateTime.now().toUtc().toIso8601String(),
      'proveedor': costo?.proveedor,
      'unitario': costo?.unitario,
      'vigente': ?vigente,
    },
  );

  /// Regresa de [ahora] a [antes], ya guardado. Nulo es sin costo.
  Paso _volver(_Costo? ahora, _Costo? antes) =>
      Paso(nombre: 'Costo de ${widget.producto.descripcion}', () async {
        final _Captura(:copia, :producto, :alDeshacer) = widget;
        // Sin costo, se vuelve a capturar con lo que se había escrito.
        if (antes == null) await _guardarBorrador(copia, _borrador, ahora!);
        await copia.encolar(
          _envio(
            antes,
            vigente: copia.ultimoCambio('guardar_costo', producto.id),
          ),
          borrador: antes == null ? null : _borrador,
        );
        if (antes == null || ahora == null) {
          alDeshacer?.call(antes == null ? producto.id : null);
        }
        return _volver(antes, ahora);
      });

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
      await widget.copia.encolar(_envio(_costo), borrador: _borrador);
      cambios.anotar(_volver(_costo, widget.anterior));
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
                foco: widget.foco,
                alineado: TextAlign.left,
                decoracion: InputDecoration(
                  prefixText: r'$ ',
                  errorText: faltaCosto ? 'Escribe el costo' : null,
                ),
                alCambiar: (valor) => _escribir((
                  unitario: valor,
                  proveedor: _costo.proveedor,
                ), 'costo'),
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
      _escribir((unitario: _costo.unitario, proveedor: valor), 'proveedor');
}
