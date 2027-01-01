import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../barra.dart';
import '../campo.dart';
import '../cotizador/campos.dart';
import '../cotizador/cotizar.dart';
import '../estilo.dart';
import '../tabla.dart';
import '../teclado.dart';
import '../pdf.dart' show rutaFinal;
import 'comprobante.dart';
import 'copia.dart';
import 'entrega.dart';
import 'lista.dart' show ProductosDeEntrega;

const _pasos = ['Productos', 'Recibe', 'Fotos', 'Resumen'];

/// En el escritorio las entregas solo se consultan.
bool get puedeEntregar => ImagePicker().supportsImageSource(ImageSource.camera);

/// Siempre la cámara, salvo en la app que se compila para el iPhone simulado: no tiene cámara
/// y ahí se elige una foto de su galería.
const fuenteDeFotos = bool.fromEnvironment('FOTOS_DE_GALERIA')
    ? ImageSource.gallery
    : ImageSource.camera;

/// Captura una entrega y la guarda en el equipo mientras tanto: si la app se cierra, sigue
/// donde iba. Al terminar queda por enviar, haya o no señal. Regresa lo que hay que avisar.
class Registrar extends StatefulWidget {
  const Registrar(this.copia, this.folio, {super.key});

  final Copia copia;
  final Folio folio;

  @override
  State<Registrar> createState() => _RegistrarState();
}

class _RegistrarState extends State<Registrar> {
  /// Cada quien tiene el suyo, aunque compartan equipo.
  late final _borrador = '${widget.copia.usuario}-${widget.folio.id}';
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
      entrega = Entrega.deBorrador(await _base.leerBorrador(_borrador));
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

  Folio? get _enCopia =>
      widget.copia.folios?.where((f) => f.id == _folio.id).firstOrNull;

  /// Lo pendiente pudo cambiar mientras se captura.
  void _alActualizar() {
    if (_guardando || widget.copia.folios == null) return;
    final folio = _enCopia;
    if (folio == null) {
      // Ya no viene: se canceló.
      _cambiar(() {
        _folio.partidas.clear();
        _entrega
          ..piezas.clear()
          ..paso = 0;
      });
      return _avisar('Este folio ya no está pendiente.');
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
      _avisar('Si sales de aquí, se pierde lo capturado.');
    }
  }

  void _avisar(String texto) => ScaffoldMessenger.of(context)
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(texto),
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
      // Reducida: cerca de 200 KB, para gastar pocos datos. En el comprobante sobra detalle.
      foto = await ImagePicker().pickImage(
        source: fuenteDeFotos,
        maxWidth: 1280,
        maxHeight: 1280,
        imageQuality: 70,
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
        final perdida = await ImagePicker().retrieveLostData();
        if (perdida.exception case final error?) throw error;
        foto = perdida.file;
      } catch (error, pila) {
        debugPrint('Recuperar foto: $error\n$pila');
      }
    }
    if (foto == null && _entrega.fotos[_entrega.tomando!] == null && mounted) {
      _avisar('No se recuperó la foto. Toma otra.');
    }
    await _ponerFoto(foto);
  }

  Future<void> _ponerFoto(XFile? archivo) async {
    final lugar = _entrega.tomando!;
    try {
      if (await archivo?.readAsBytes() case final foto?) {
        await _guardarParte(_entrega.parteDeFoto(lugar), foto);
        // Al verse ya se puede tomar la que sigue.
        _entrega.fotos[lugar] = foto;
      }
    } catch (error, pila) {
      debugPrint('Leer foto: $error\n$pila');
      if (mounted) _avisar('No se pudo leer la foto. Toma otra.');
    }
    _entrega.tomando = null;
    if (mounted) _cambiar(() {});
  }

  Future<void> _quitarFoto(int lugar) async {
    if (_entrega.tomando != null) return;
    setState(() => _entrega.fotos[lugar] = null);
    try {
      await _base.quitarParte(_borrador, _entrega.parteDeFoto(lugar));
    } catch (error, pila) {
      debugPrint('Quitar foto: $error\n$pila');
      if (mounted) _avisar('Si sales de aquí, la foto vuelve a aparecer.');
    }
  }

  // Avanzar ------------------------------------------------------------------

  /// El primer paso incompleto antes de [paso], ya con su aviso; nada si todo está.
  int? _incompleto(int paso) {
    final productos = paso > 0 ? _entrega.faltaProductos : null;
    if (productos != null) {
      _avisar(productos);
      return 0;
    }
    final falta = paso > 1 && !_entrega.conQuienRecibe
        ? 1
        : paso > 2 && !_entrega.conFotos
        ? 2
        : null;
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
    _cambiar(() {
      _entrega.fecha = DateTime.now();
      _guardando = true;
    });
    try {
      _entrega.comprobante = await crearComprobante(_folio, _entrega);
    } catch (error, pila) {
      // La entrega ya ocurrió: se guarda sin él, y al terminar se avisa.
      debugPrint('Comprobante: $error\n$pila');
      _entrega.comprobante = null;
    }
    try {
      await widget.copia.encolar(
        await prepararEnvio(_folio.folio, _entrega),
        borrador: _borrador,
      );
    } catch (error, pila) {
      debugPrint('Guardar entrega: $error\n$pila');
      if (!mounted) return;
      setState(() => _guardando = false);
      _avisar('No se pudo guardar en este equipo. Intenta de nuevo.');
      return _alActualizar(); // Lo que llegó mientras tanto.
    }
    // Si justo estaba saliendo, no cierra también el folio.
    if (!mounted || !ModalRoute.of(context)!.isCurrent) return;
    unawaited(
      Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(
          settings: rutaFinal,
          builder: (_) => EntregaGuardada(widget.copia, _folio, _entrega),
        ),
      ),
    );
  }

  // Pantalla -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: (_abierta?.paso ?? 0) == 0,
    onPopInvokedWithResult: (salio, _) {
      if (salio) return ScaffoldMessenger.of(context).clearSnackBars();
      if (!_guardando) _irA(_entrega.paso - 1);
    },
    child: NoSalir(
      mientras: _guardando,
      child: DeshaceCadaCampo(child: _pantalla(context)),
    ),
  );

  Widget _pantalla(BuildContext context) => Scaffold(
    appBar: barra(context, _folio.folio),
    body: _abierta == null
        ? const Center(child: CircularProgressIndicator())
        : AbsorbPointer(
            absorbing: _guardando,
            child: EnPasos(
              _pasos,
              paso: _entrega.paso,
              alTocar: _irA,
              ultimoBoton: FilledButton(
                onPressed: _guardando ? null : _guardar,
                child: Text(_guardando ? 'Guardando…' : 'Guardar entrega'),
              ),
              children: switch (_entrega.paso) {
                0 => _productos(),
                1 => _recibe(),
                2 => _fotos(),
                _ => _resumen(),
              },
            ),
          ),
  );

  List<Widget> _productos() => [
    const Titulo('Selecciona los productos a entregar'),
    const SizedBox(height: 12),
    Card(
      clipBehavior: Clip.antiAlias,
      child: DefaultTextStyle.merge(
        style: letraCompacta,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final p in _folio.pendientes)
              KeyedSubtree(key: ValueKey(p.id), child: _producto(p)),
          ],
        ),
      ),
    ),
    const SizedBox(height: 16),
    Tarjeta([
      CampoVivo(
        'Comentarios',
        valor: _entrega.comentarios,
        sugerencia: 'Opcional',
        alCambiar: (valor) => _cambiar(() => _entrega.comentarios = valor),
      ),
    ]),
    if (_folio.entregados.isNotEmpty) ...[
      const SizedBox(height: 16),
      ListaCompacta('Ya entregado', tono: Tono.entregado, [
        for (final (nombre, cuantas) in _folio.entregados)
          RenglonCompacto(
            nombre,
            derecha: escribirNumero(cuantas?.toDouble()),
            tachado: true,
          ),
      ]),
    ],
  ];

  Widget _producto(Partida p) {
    final piezas = _entrega.piezas;
    final marcado = piezas.containsKey(p.id);
    final falta = p.falta?.toDouble();
    void marcar(bool si) =>
        _cambiar(() => si ? piezas[p.id] = falta : piezas.remove(p.id));
    return Material(
      color: marcado ? elegido : Colors.white,
      textStyle: letraDeRenglon(context),
      shape: const Border(top: BorderSide(color: linea)),
      child: Row(
        children: [
          Expanded(
            child: MergeSemantics(
              child: InkWell(
                onTap: () => marcar(!marcado),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 48),
                  child: Row(
                    children: [
                      Checkbox(value: marcado, onChanged: (si) => marcar(si!)),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(p.descripcion),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (falta != null)
            if (marcado)
              Piezas(
                piezas[p.id] == 0 ? null : piezas[p.id],
                maximo: falta,
                enLista: true,
                estilo: negrita.copyWith(
                  // Es una parte: se nota sin escribirlo.
                  color: (piezas[p.id] ?? 0) < falta ? morado : null,
                ),
                alCambiar: (valor) => _cambiar(() => piezas[p.id] = valor ?? 0),
              )
            else
              SizedBox(
                width: Piezas.anchoEnLista,
                child: Text(
                  escribirNumero(falta),
                  textAlign: TextAlign.center,
                  style: numeros.copyWith(color: textoSuave),
                ),
              ),
        ],
      ),
    );
  }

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
      ]),
      const SizedBox(height: 16),
      Tarjeta([
        Titulo(
          'Firma',
          obligatorio: true,
          accion: 'Borrar',
          alTocar: () => _cambiar(_entrega.firma.clear),
        ),
        EspacioParaFirmar(
          _entrega,
          falta: _revisado && !_entrega.firmada,
          alFirmar: () => _cambiar(() {}),
        ),
        if (si(!_entrega.firmada, 'Falta la firma') case final aviso?)
          Text(aviso, style: const TextStyle(color: rojo)),
      ]),
    ];
  }

  List<Widget> _fotos() => [
    _grupoDeFotos(
      'Fotos obligatorias',
      desde: 0,
      hasta: Entrega.fotosObligatorias,
      alto: 150,
    ),
    const SizedBox(height: 16),
    _grupoDeFotos(
      'Fotos adicionales (opcional)',
      desde: Entrega.fotosObligatorias,
      hasta: _entrega.fotos.length,
      alto: 92,
    ),
  ];

  Widget _grupoDeFotos(
    String titulo, {
    required int desde,
    required int hasta,
    required double alto,
  }) {
    final tomadas = _entrega.fotos.sublist(desde, hasta).nonNulls.length;
    final obligatorias = desde == 0;
    return Tarjeta([
      Row(
        children: [
          Expanded(child: Titulo(titulo)),
          Text(
            '$tomadas de ${hasta - desde}',
            style: const TextStyle(color: textoSuave),
          ),
        ],
      ),
      Row(
        spacing: 10,
        children: [
          for (var i = desde; i < hasta; i++)
            Expanded(
              child: SizedBox(height: alto, child: _foto(i)),
            ),
        ],
      ),
      if (obligatorias && _revisado && !_entrega.conFotos)
        const Text(
          'Las fotos 1 y 2 son obligatorias',
          style: TextStyle(color: rojo),
        ),
    ]);
  }

  Widget _foto(int i) {
    final obligatoria = i < Entrega.fotosObligatorias;
    final nombre = 'Foto ${i + 1}';
    final foto = _entrega.fotos[i];
    return Material(
      color: obligatoria ? elegido : grisClaro,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: foto != null
          ? Stack(
              fit: StackFit.expand,
              children: [
                _Miniatura(foto, '$nombre tomada'),
                Align(
                  alignment: Alignment.topRight,
                  child: IconButton(
                    tooltip: 'Quitar $nombre',
                    onPressed: () => _quitarFoto(i),
                    icon: CircleAvatar(
                      radius: 13,
                      backgroundColor: texto.withValues(alpha: .7),
                      foregroundColor: Colors.white,
                      child: const Icon(Icons.close, size: 16),
                    ),
                  ),
                ),
              ],
            )
          : InkWell(
              onTap: () => _tomarFoto(i),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 4,
                children: [
                  const Icon(
                    Icons.photo_camera_outlined,
                    size: 28,
                    color: verde,
                  ),
                  Text.rich(
                    TextSpan(
                      text: nombre,
                      children: [if (obligatoria) asterisco],
                    ),
                    style: negrita.copyWith(color: verde),
                  ),
                ],
              ),
            ),
    );
  }

  List<Widget> _resumen() => [
    FichaCompacta(
      titulo: _entrega.recibe,
      bajo: 'Nombre de quien recibe',
      alEditar: () => _irA(1),
    ),
    const SizedBox(height: 16),
    ListaCompacta('Productos entregados', alEditar: () => _irA(0), [
      for (final p in _folio.pendientes)
        if (_entrega.piezas.containsKey(p.id))
          RenglonCompacto(
            p.descripcion,
            derecha: escribirNumero(_entrega.piezas[p.id]),
          ),
    ]),
    const SizedBox(height: 16),
    FichaCompacta(
      titulo: 'Firma',
      alEditar: () => _irA(1),
      contenido: SizedBox(
        height: 90,
        child: FittedBox(child: _Firma(_entrega)),
      ),
    ),
    const SizedBox(height: 16),
    FichaCompacta(
      titulo: 'Fotos',
      alEditar: () => _irA(2),
      contenido: SizedBox(
        height: 90,
        child: Row(
          spacing: 10,
          children: [
            for (final (i, foto) in _entrega.fotos.indexed)
              if (foto != null)
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: _Miniatura(foto, 'Foto ${i + 1}'),
                  ),
                ),
          ],
        ),
      ),
    ),
  ];
}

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
