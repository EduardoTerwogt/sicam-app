import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../cotizador/campos.dart';
import '../cotizador/cotizar.dart';
import '../cotizador/guardar.dart';
import '../estilo.dart';
import 'copia.dart';
import 'entrega.dart';

const _pasos = ['Productos', 'Recibe', 'Fotos', 'Resumen'];

/// En el escritorio las entregas solo se consultan.
bool get puedeEntregar => ImagePicker().supportsImageSource(ImageSource.camera);

/// Captura una entrega y la guarda en el equipo mientras tanto: si la app se cierra, sigue
/// donde iba. Regresa lo que hay que avisar al terminar.
class Registrar extends StatefulWidget {
  const Registrar(
    this.copia,
    this.folio, {
    super.key,
    this.guardar = guardarEntrega,
  });

  final Copia copia;
  final Folio folio;
  final Future<void> Function(String folio, Entrega) guardar;

  @override
  State<Registrar> createState() => _RegistrarState();
}

class _RegistrarState extends State<Registrar> {
  /// Cada quien tiene el suyo, aunque compartan equipo.
  late final _borrador =
      '${Supabase.instance.client.auth.currentUser?.id}-${widget.folio.folio}';
  late Folio _folio = widget.folio;

  /// Vacía mientras se lee el borrador.
  Entrega? _abierta;
  Entrega get _entrega => _abierta!;

  /// Ya se intentó avanzar: se marca lo que falta.
  bool _revisado = false;
  bool _guardando = false;
  bool _avisado = false;

  BaseLocal get _base => widget.copia.base;

  @override
  void initState() {
    super.initState();
    _abrir();
  }

  @override
  void dispose() {
    widget.copia.removeListener(_alActualizar);
    super.dispose();
  }

  Future<void> _abrir() async {
    var entrega = Entrega();
    try {
      final guardada = Entrega.deBorrador(await _base.leerBorrador(_borrador));
      if (widget.folio.entregas.contains(guardada.clave)) {
        // Sí había llegado, aunque se perdió la respuesta.
        await _base.quitarBorrador(_borrador);
      } else {
        entrega = guardada;
      }
    } catch (error, pila) {
      debugPrint('Borrador: $error\n$pila');
      if (mounted) _avisar('No se pudo recuperar lo que estabas capturando.');
    }
    if (!mounted) return;
    setState(() => _abierta = entrega);
    widget.copia.addListener(_alActualizar);
    _alActualizar();
    if (entrega.tomando != null) await _recuperarFoto();
  }

  /// Lo pendiente pudo cambiar mientras se captura.
  void _alActualizar() {
    if (_guardando) return;
    final folio = widget.copia.folios
        ?.where((f) => f.folio == _folio.folio)
        .firstOrNull;
    if (folio == null) return;
    if (folio.entregas.contains(_entrega.clave)) {
      unawaited(_terminar('Entrega guardada'));
      return;
    }
    setState(() => _folio = folio);
    if (!_entrega.ajustar(folio)) return;
    _cambiar(() => _entrega.paso = 0);
    _avisar('Cambió lo pendiente. Revisa los productos.');
  }

  void _cambiar(VoidCallback cambio) {
    setState(cambio);
    _guardarParte(Entrega.datos, _entrega.borrador());
  }

  /// La base escribe en el orden en que se le pide.
  Future<void> _guardarParte(String parte, Uint8List contenido) async {
    try {
      await _base.guardarBorrador(_borrador, parte, contenido);
    } catch (error, pila) {
      debugPrint('Borrador: $error\n$pila');
      if (!mounted || _avisado) return;
      _avisado = true;
      _avisar('Si cierras la app, se pierde lo capturado.');
    }
  }

  void _avisar(String texto) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(texto),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.fromLTRB(16, 0, 16, 92),
      ),
    );

  // Fotos --------------------------------------------------------------------

  Future<void> _tomarFoto(int lugar) async {
    if (_entrega.tomando != null) return;
    setState(() => _entrega.tomando = lugar);
    // Antes de abrir la cámara: Android puede cerrar la app mientras tanto.
    await _guardarParte(Entrega.datos, _entrega.borrador());
    XFile? foto;
    try {
      // Reducida: cerca de 300 KB.
      foto = await ImagePicker().pickImage(
        source: ImageSource.camera,
        maxWidth: 1600,
        maxHeight: 1600,
        imageQuality: 75,
        requestFullMetadata: false,
      );
    } catch (error, pila) {
      debugPrint('Cámara: $error\n$pila');
      if (mounted) _avisar('No se pudo abrir la cámara');
    }
    await _ponerFoto(foto);
  }

  Future<void> _recuperarFoto() async {
    XFile? foto;
    // Solo Android cierra la app al abrir la cámara.
    if (defaultTargetPlatform == TargetPlatform.android) {
      try {
        foto = (await ImagePicker().retrieveLostData()).file;
      } catch (error, pila) {
        debugPrint('Recuperar foto: $error\n$pila');
      }
    }
    await _ponerFoto(foto);
  }

  Future<void> _ponerFoto(XFile? archivo) async {
    final lugar = _entrega.tomando!;
    try {
      if (await archivo?.readAsBytes() case final foto?) {
        _entrega.fotos[lugar] = foto;
        await _guardarParte(Entrega.parteDeFoto(lugar), foto);
      }
    } catch (error, pila) {
      debugPrint('Leer foto: $error\n$pila');
      if (mounted) _avisar('No se pudo leer la foto. Toma otra.');
    }
    _entrega.tomando = null;
    if (mounted) _cambiar(() {});
  }

  // Avanzar ------------------------------------------------------------------

  /// El primer paso incompleto antes de [paso], ya con su aviso; nada si todo está.
  int? _incompleto(int paso) {
    if (paso > 0) {
      if (_entrega.faltaProductos case final falta?) {
        _avisar(falta);
        return 0;
      }
    }
    final falta = [
      if (_entrega.recibe.trim().isEmpty ||
          _entrega.telefono.trim().isEmpty ||
          !_entrega.firmada)
        1,
      if (!_entrega.conFotos) 2,
    ].where((p) => p < paso).firstOrNull;
    if (falta != null) _revisado = true;
    return falta;
  }

  void _irA(int paso) {
    FocusScope.of(context).unfocus();
    final antes = _entrega.paso;
    final destino = _incompleto(paso) ?? paso;
    // Los avisos de un paso salen al intentar dejarlo, no al llegar.
    if (destino != antes) _revisado = false;
    _cambiar(() => _entrega.paso = destino);
  }

  Future<void> _guardar() async {
    if (_guardando) return;
    if (_incompleto(3) case final paso?) {
      return _cambiar(() => _entrega.paso = paso);
    }
    setState(() => _guardando = true);
    try {
      await widget.guardar(_folio.folio, _entrega);
      await _terminar('Entrega guardada');
    } on NoGuardado catch (error) {
      if (error.yaExiste) return _terminar(error.mensaje);
      if (!mounted) return;
      setState(() => _guardando = false);
      _avisar(error.mensaje);
    }
  }

  Future<void> _terminar(String aviso) async {
    _guardando = true;
    widget.copia.removeListener(_alActualizar);
    try {
      await _base.quitarBorrador(_borrador);
    } catch (error) {
      // Ya está guardada; repetirla con la misma clave no crea otra.
      debugPrint('Borrador: $error');
    }
    await widget.copia.actualizar();
    if (mounted) Navigator.pop(context, aviso);
  }

  // Pantalla -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_guardando && (_abierta?.paso ?? 0) == 0,
    onPopInvokedWithResult: (salio, _) {
      if (salio) return ScaffoldMessenger.of(context).clearSnackBars();
      if (!_guardando) _irA(_entrega.paso - 1);
    },
    child: Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_folio.folio),
            Text(
              _folio.empresa,
              style: Theme.of(context).textTheme.bodySmall,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
      body: _abierta == null
          ? const Center(child: CircularProgressIndicator())
          : AbsorbPointer(
              absorbing: _guardando,
              child: Column(
                children: [
                  Pasos(_pasos, actual: _entrega.paso, alTocar: _irA),
                  Expanded(
                    child: ListView(
                      key: ValueKey(_entrega.paso), // Cada paso empieza arriba.
                      padding: const EdgeInsets.all(16),
                      children: switch (_entrega.paso) {
                        0 => _productos(),
                        1 => _recibe(),
                        2 => _fotos(),
                        _ => _resumen(),
                      },
                    ),
                  ),
                  Container(
                    color: Colors.white,
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
                    child: SafeArea(
                      top: false,
                      child: SizedBox(
                        width: double.infinity,
                        child: _entrega.paso == 3
                            ? FilledButton(
                                onPressed: _guardando ? null : _guardar,
                                child: Text(
                                  _guardando ? 'Guardando…' : 'Guardar entrega',
                                ),
                              )
                            : FilledButton(
                                onPressed: () => _irA(_entrega.paso + 1),
                                child: const Text('Siguiente'),
                              ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
    ),
  );

  Widget _titulo(String titulo, String accion, VoidCallback alTocar) => Row(
    children: [
      Expanded(
        child: Text(
          titulo,
          style: const TextStyle(fontWeight: FontWeight.w500),
        ),
      ),
      TextButton(style: botonSinFondo, onPressed: alTocar, child: Text(accion)),
    ],
  );

  List<Widget> _productos() => [
    _titulo(
      '¿Qué entregas?',
      'Entregar todo',
      () => _cambiar(() => _entrega.entregarTodo(_folio)),
    ),
    for (final p in _folio.pendientes)
      Padding(
        key: ValueKey(p.id),
        padding: const EdgeInsets.only(top: 14),
        child: _producto(p),
      ),
  ];

  Widget _producto(Partida p) {
    final piezas = _entrega.piezas;
    final elegido = piezas.containsKey(p.id);
    final falta = p.falta?.toDouble();
    return Card(
      clipBehavior: Clip.antiAlias,
      color: elegido ? const Color(0xFFEEF5F6) : null,
      child: Column(
        children: [
          CheckboxListTile(
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(
              p.descripcion,
              style: const TextStyle(fontWeight: FontWeight.w500),
            ),
            subtitle: Text(
              pendientesDe(p),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            value: elegido,
            onChanged: (si) => _cambiar(
              () => si! ? piezas[p.id] = falta : piezas.remove(p.id),
            ),
          ),
          if (elegido && falta != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Row(
                spacing: 12,
                children: [
                  Piezas(
                    piezas[p.id] == 0 ? null : piezas[p.id],
                    maximo: falta,
                    alCambiar: (valor) =>
                        _cambiar(() => piezas[p.id] = valor ?? 0),
                  ),
                  Expanded(
                    child: Text(
                      switch (_resta(p)) {
                        0 => 'Completo',
                        final resta =>
                          'Quedan ${escribirNumero(resta)} pendientes',
                      },
                      textAlign: TextAlign.right,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  /// Lo que seguirá pendiente. Los 6 decimales quitan el error de los decimales binarios.
  double _resta(Partida p) => double.parse(
    ((p.falta ?? 0) - (_entrega.piezas[p.id] ?? 0)).toStringAsFixed(6),
  );

  List<Widget> _recibe() {
    final contacto = _folio.contacto;
    String? si(bool falta, String aviso) => _revisado && falta ? aviso : null;
    return [
      Tarjeta([
        CampoVivo(
          'Recibe',
          valor: _entrega.recibe,
          obligatorio: true,
          enMayusculas: true,
          error: si(_entrega.recibe.trim().isEmpty, 'Escribe quién recibe'),
          alCambiar: (valor) => _cambiar(() => _entrega.recibe = valor),
        ),
        CampoVivo(
          'Teléfono',
          valor: _entrega.telefono,
          obligatorio: true,
          teclado: TextInputType.phone,
          error: si(_entrega.telefono.trim().isEmpty, 'Escribe el teléfono'),
          alCambiar: (valor) => _cambiar(() => _entrega.telefono = valor),
        ),
        if (contacto != null)
          TextButton(
            onPressed: () => _cambiar(() {
              _entrega.recibe = contacto;
              _entrega.telefono = _folio.telefono ?? '';
            }),
            child: Text(
              'Es el contacto: $contacto',
              overflow: TextOverflow.ellipsis,
            ),
          ),
        CampoVivo(
          'Comentarios',
          valor: _entrega.comentarios,
          sugerencia: 'Opcional',
          alCambiar: (valor) => _cambiar(() => _entrega.comentarios = valor),
        ),
      ]),
      const SizedBox(height: 14),
      Tarjeta([
        Row(
          children: [
            const Expanded(
              child: Text.rich(
                TextSpan(
                  text: 'Firma',
                  style: TextStyle(fontWeight: FontWeight.w500),
                  children: [
                    TextSpan(
                      text: ' *',
                      style: TextStyle(color: rojo),
                    ),
                  ],
                ),
              ),
            ),
            TextButton(
              style: botonSinFondo,
              onPressed: () => _cambiar(_entrega.firma.clear),
              child: const Text('Borrar'),
            ),
          ],
        ),
        EspacioParaFirmar(
          _entrega,
          falta: _revisado && !_entrega.firmada,
          alFirmar: () => _cambiar(() {}),
        ),
        if (si(!_entrega.firmada, 'Falta la firma') case final aviso?)
          Text(aviso, style: const TextStyle(fontSize: 13, color: rojo)),
      ]),
    ];
  }

  List<Widget> _fotos() => [
    const Text(
      'Fotos de la entrega',
      style: TextStyle(fontWeight: FontWeight.w500),
    ),
    for (final (i, foto) in _entrega.fotos.indexed)
      Padding(padding: const EdgeInsets.only(top: 14), child: _foto(i, foto)),
    if (_revisado && !_entrega.conFotos)
      const Padding(
        padding: EdgeInsets.only(top: 14),
        child: Text(
          'Faltan fotos obligatorias',
          style: TextStyle(fontSize: 13, color: rojo),
        ),
      ),
  ];

  Widget _foto(int i, Uint8List? foto) {
    final nombre = i < 2 ? 'Foto ${i + 1}' : 'Foto opcional';
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _tomarFoto(i),
        child: SizedBox(
          height: foto == null ? 92 : 180,
          child: foto != null
              ? _Miniatura(foto, '$nombre tomada')
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  spacing: 10,
                  children: [
                    const Icon(
                      Icons.photo_camera_outlined,
                      size: 28,
                      color: textoSuave,
                    ),
                    Text.rich(
                      TextSpan(
                        text: nombre,
                        children: [
                          if (i < 2)
                            const TextSpan(
                              text: ' *',
                              style: TextStyle(color: rojo),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
        ),
      ),
    );
  }

  List<Widget> _resumen() {
    final queda = [
      for (final p in _folio.pendientes)
        if (!_entrega.piezas.containsKey(p.id))
          p.falta == null
              ? p.descripcion
              : '${escribirNumero(p.falta!.toDouble())} ${p.descripcion}'
        else if (_resta(p) case final resta when p.falta != null && resta > 0)
          '${escribirNumero(resta)} ${p.descripcion}',
    ];
    return [
      Tarjeta([
        _titulo('Entrego', 'Editar', () => _irA(0)),
        for (final p in _folio.pendientes)
          if (_entrega.piezas.containsKey(p.id))
            Text(
              '${escribirNumero(_entrega.piezas[p.id])} ${p.descripcion}'
                  .trim(),
            ),
        if (queda.isNotEmpty)
          Text(
            'Queda pendiente: ${queda.join(', ')}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ]),
      const SizedBox(height: 14),
      Tarjeta([
        _titulo('Recibe', 'Editar', () => _irA(1)),
        Dato('Nombre', _entrega.recibe),
        Dato('Teléfono', _entrega.telefono),
        Dato('Fecha', fechaYHora(DateTime.now())),
        if (_entrega.comentarios.trim().isNotEmpty)
          Dato('Comentarios', _entrega.comentarios),
        SizedBox(height: 90, child: FittedBox(child: _Firma(_entrega))),
      ]),
      const SizedBox(height: 14),
      Tarjeta([
        _titulo('Fotos', 'Editar', () => _irA(2)),
        SizedBox(
          height: 90,
          child: Row(
            spacing: 10,
            children: [
              for (final (i, foto) in _entrega.fotos.indexed)
                Expanded(
                  child: foto == null
                      ? const SizedBox()
                      : ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: _Miniatura(foto, 'Foto ${i + 1}'),
                        ),
                ),
            ],
          ),
        ),
      ]),
    ];
  }
}

const _meses = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

/// 18-ene-27, 10:30.
String fechaYHora(DateTime cuando) {
  String dos(int n) => '$n'.padLeft(2, '0');
  return '${dos(cuando.day)}-${_meses[cuando.month - 1]}-${dos(cuando.year % 100)}, '
      '${dos(cuando.hour)}:${dos(cuando.minute)}';
}

/// Lo que falta entregar de un producto.
String pendientesDe(Partida p) => p.falta == null
    ? 'Pendiente'
    : 'Pendientes: ${escribirNumero(p.falta!.toDouble())}';

class _Miniatura extends StatelessWidget {
  const _Miniatura(this.foto, this.nombre);

  final Uint8List foto;
  final String nombre;

  @override
  Widget build(BuildContext context) => Image.memory(
    foto,
    semanticLabel: nombre,
    fit: BoxFit.cover,
    width: double.infinity,
    height: double.infinity,
    cacheWidth: 800,
    gaplessPlayback: true,
  );
}

class _Firma extends StatelessWidget {
  const _Firma(this.entrega);

  final Entrega entrega;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Firma',
    child: CustomPaint(
      size: const Size(Entrega.anchoFirma, Entrega.altoFirma),
      painter: _Pluma(entrega),
    ),
  );
}

class _Pluma extends CustomPainter {
  const _Pluma(this.entrega);

  final Entrega entrega;

  @override
  void paint(Canvas canvas, Size size) => entrega.dibujarFirma(canvas);

  @override
  bool shouldRepaint(_Pluma anterior) => true;
}

/// Donde se firma con el dedo.
class EspacioParaFirmar extends StatefulWidget {
  const EspacioParaFirmar(
    this.entrega, {
    super.key,
    required this.falta,
    required this.alFirmar,
  });

  final Entrega entrega;
  final bool falta;
  final VoidCallback alFirmar;

  @override
  State<EspacioParaFirmar> createState() => _EspacioParaFirmarState();
}

class _EspacioParaFirmarState extends State<EspacioParaFirmar> {
  final _lienzo = GlobalKey();

  /// El dedo que firma; los demás no cuentan.
  int? _dedo;

  Offset _punto(PointerEvent toque) {
    // Dentro de FittedBox: la caja da las medidas de la firma, no las de la pantalla.
    final caja = _lienzo.currentContext!.findRenderObject()! as RenderBox;
    final p = caja.globalToLocal(toque.position);
    double decimo(double n, double maximo) =>
        (n.clamp(0, maximo) * 10).round() / 10;
    return Offset(
      decimo(p.dx, Entrega.anchoFirma),
      decimo(p.dy, Entrega.altoFirma),
    );
  }

  void _soltar(PointerEvent toque) {
    if (toque.pointer != _dedo) return;
    _dedo = null;
    widget.alFirmar();
  }

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      border: Border.all(color: widget.falta ? rojo : linea),
      borderRadius: BorderRadius.circular(12),
    ),
    // Se queda con el dedo: si no, firmar movería la lista.
    child: RawGestureDetector(
      gestures: {
        EagerGestureRecognizer:
            GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
              EagerGestureRecognizer.new,
              (_) {},
            ),
      },
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (toque) {
          if (_dedo != null) return;
          _dedo = toque.pointer;
          setState(() => widget.entrega.firma.add([_punto(toque)]));
        },
        onPointerMove: (toque) {
          if (toque.pointer != _dedo) return;
          setState(() => widget.entrega.firma.last.add(_punto(toque)));
        },
        onPointerUp: _soltar,
        onPointerCancel: _soltar,
        child: Stack(
          alignment: Alignment.center,
          children: [
            AspectRatio(
              aspectRatio: Entrega.anchoFirma / Entrega.altoFirma,
              child: FittedBox(
                child: KeyedSubtree(
                  key: _lienzo,
                  child: _Firma(widget.entrega),
                ),
              ),
            ),
            if (widget.entrega.firma.isEmpty)
              const Text(
                'Firma aquí con el dedo',
                style: TextStyle(color: textoSuave),
              ),
          ],
        ),
      ),
    ),
  );
}
