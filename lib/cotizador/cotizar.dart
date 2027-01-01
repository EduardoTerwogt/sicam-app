import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../administracion/acceso.dart' show sinConexion;
import '../barra.dart';
import '../deshacer.dart';
import '../estilo.dart';
import '../etiqueta.dart';
import '../pdf.dart' show rutaFinal;
import '../tabla.dart';
import '../teclado.dart';
import 'buscador.dart';
import 'calculos.dart';
import 'campos.dart';
import 'cotizacion.dart';
import 'folios.dart' show PantallaFolio;
import 'guardar.dart';

const _pasos = ['Datos', 'Productos', 'Total', 'Resumen'];

Future<Cliente> _traerCliente(String empresaId) async {
  final fila = await Supabase.instance.client
      .from('empresas')
      .select(
        'iva_usual, obras(id, nombre, unida_a, obra_contactos(contacto_id, quitado_en)), '
        'contactos(id, nombre, correo, telefono, unida_a), versiones(obra_id, contacto_id)',
      )
      .eq('id', empresaId)
      .order('nombre', referencedTable: 'obras', ascending: true)
      .order('nombre', referencedTable: 'contactos', ascending: true)
      .order('creado_en', referencedTable: 'versiones')
      .limit(1, referencedTable: 'versiones')
      .single()
      .timeout(const Duration(seconds: 10));
  final ultima = (fila['versiones'] as List).firstOrNull as Map?;
  final obras = [
    for (final Map o in fila['obras'] as List)
      if (o['unida_a'] == null)
        (
          id: o['id'] as String,
          nombre: o['nombre'] as String,
          contactos: {
            for (final Map c in o['obra_contactos'] as List)
              if (c['quitado_en'] == null) c['contacto_id'] as String,
          },
        ),
  ];
  final contactos = [
    for (final Map c in fila['contactos'] as List)
      if (c['unida_a'] == null)
        (
          id: c['id'] as String,
          nombre: c['nombre'] as String,
          correo: c['correo'] as String?,
          telefono: c['telefono'] as String?,
        ),
  ];
  return (
    ivaUsual: fila['iva_usual'] as bool?,
    obras: obras,
    contactos: contactos,
    ultimaObra: obras
        .where((o) => o.id == ultima?['obra_id'])
        .firstOrNull
        ?.nombre,
    ultimoContacto: contactos
        .where((c) => c.id == ultima?['contacto_id'])
        .firstOrNull
        ?.nombre,
  );
}

/// Marca la captura de un folio ya guardado.
const rutaDeModificar = RouteSettings(name: 'modificar');

/// Captura una cotización y la guarda en el equipo mientras tanto: si la app se cierra,
/// sigue donde iba. Con [modificar] cambia un folio, y lo que no se guarda se descarta.
class Cotizar extends StatefulWidget {
  const Cotizar({
    super.key,
    required this.generar,
    this.modificar,
    this.debajo,
  });

  static Route<void> modificando(
    Cotizacion folio,
    Future<Widget> Function(Cotizacion) generar,
    Route<Object?>? debajo,
  ) => MaterialPageRoute(
    settings: rutaDeModificar,
    builder: (_) => Cotizar(generar: generar, modificar: folio, debajo: debajo),
  );

  /// Guarda el folio y regresa la pantalla que sigue. Si falla, el texto del error es el
  /// aviso, y lo capturado se queda.
  final Future<Widget> Function(Cotizacion) generar;
  final Cotizacion? modificar;

  /// Donde está abierto el folio que se modifica: ahí se regresa.
  final Route<Object?>? debajo;

  @override
  State<Cotizar> createState() => _CotizarState();
}

class _CotizarState extends State<Cotizar> {
  final _equipo = SharedPreferencesGotrueAsyncStorage();

  /// Cada quien tiene el suyo, aunque compartan equipo.
  final _borrador =
      'cotizacion-${Supabase.instance.client.auth.currentUser?.id}';
  late final _modifica = widget.modificar != null;
  late ScaffoldMessengerState _avisos;
  late NavigatorState _navegador;
  Future<void>? _guardando;
  bool _porGuardar = false;
  bool _avisado = false;

  /// Había un borrador que no se pudo leer: no se reemplaza hasta capturar algo.
  bool _sinLeer = false;

  /// Vacía mientras se lee el borrador.
  Cotizacion? _abierta;
  Cotizacion get _cotizacion => _abierta!;
  int _paso = 0;
  bool _enTabla = false;

  /// En el celular, el producto que se está cambiando.
  Renglon? _tocado;

  /// Ya se intentó avanzar: se marca lo que falta.
  bool _revisado = false;
  bool _generando = false;

  bool _pidiendoCliente = false;

  /// No llegaron los datos del cliente.
  bool _sinCliente = false;

  /// Por qué aún no hay folio.
  String? _sinFolio;
  Timer? _otroIntento;

  @override
  void initState() {
    super.initState();
    _abrir();
    // Lo primero que se ofrece al buscar. Si falla, se pide otra vez al buscar, y ahí se dice.
    for (final catalogo in Catalogo.values) {
      buscarEn(catalogo, '').ignore();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _avisos = ScaffoldMessenger.of(context);
    _navegador = Navigator.of(context);
  }

  @override
  void dispose() {
    cambios.olvidar(this);
    _otroIntento?.cancel();
    _abierta?.removeListener(_alCambiar);
    if (_modifica && !_generando && _hayCambios) {
      // Ya que termine de quitarse.
      WidgetsBinding.instance.addPostFrameCallback((_) => _descartar());
      WidgetsBinding.instance.ensureVisualUpdate();
    }
    super.dispose();
  }

  bool get _hayCambios =>
      queCambio(_cotizacion.alAbrir, _cotizacion.borrador()).hay;

  /// Salió sin guardar, por donde haya sido.
  void _descartar() {
    if (!_avisos.mounted || !_navegador.mounted) return; // Cerró la sesión.
    avisar(
      _avisos,
      _cotizacion.enviada
          ? 'Quizá sí se guardó. Revisa el folio.'
          : 'Cambios descartados',
      SnackBarAction(
        label: 'Deshacer',
        onPressed: () {
          if (!_navegador.mounted) return;
          var debajo = widget.debajo;
          if (debajo?.isCurrent == false) {
            debajo = MaterialPageRoute<void>(
              builder: (_) => PantallaFolio(_cotizacion.folio!),
            );
            _navegador.push(debajo);
          }
          _navegador.push(
            Cotizar.modificando(_cotizacion, widget.generar, debajo),
          );
        },
      ),
    );
  }

  Future<void> _abrir() async {
    if (widget.modificar case final folio?) {
      _usar(folio);
      return _pedirCliente();
    }
    var cotizacion = Cotizacion();
    try {
      final texto = await _equipo.getItem(key: _borrador);
      if (texto != null) {
        cotizacion = Cotizacion.deBorrador(
          jsonDecode(texto) as Map<String, dynamic>,
        );
      }
    } catch (error, pila) {
      debugPrint('Borrador: $error\n$pila');
      _sinLeer = true;
      if (mounted) _avisar('No se pudo recuperar lo que estabas capturando.');
    }
    if (!mounted) return;
    _usar(cotizacion);
    _pedirCliente();
    _apartar();
  }

  /// Aparta el folio. La clave se guarda antes en el equipo: salir o cerrar la app no gasta otro.
  Future<void> _apartar() async {
    _otroIntento?.cancel();
    if (_generando) return; // Al generar se borra el borrador, y el folio llega con la respuesta.
    final cotizacion = _cotizacion;
    _guardarBorrador();
    await _guardando;
    bool vigente() => mounted && _abierta == cotizacion;
    try {
      final folio = await apartarFolio(cotizacion.clave);
      if (!vigente()) return;
      _sinFolio = null;
      if (folio != null) {
        cotizacion.cambiar(() => cotizacion.folio = folio);
      } else if (!cotizacion.enviada) {
        // La de antes de vaciar sí se generó, sin que llegara la respuesta.
        cotizacion.cambiar(cotizacion.otraClave);
        await _apartar();
      }
    } catch (error, pila) {
      debugPrint('Folio: $error\n$pila');
      if (!vigente()) return;
      setState(
        () => _sinFolio = sinConexion(error)
            ? 'Folio al volver la señal'
            : 'No se pudo apartar el folio',
      );
      _otroIntento = Timer(const Duration(seconds: 30), _apartar);
    }
  }

  void _usar(Cotizacion cotizacion) {
    _abierta?.removeListener(_alCambiar);
    cotizacion.addListener(_alCambiar);
    _foto = cotizacion.borrador();
    setState(() {
      _abierta = cotizacion;
      _paso = _modifica ? 1 : 0;
      _revisado = false;
      _pidiendoCliente = _sinCliente = false;
    });
  }

  void _alCambiar() {
    setState(() {});
    _guardarBorrador();
    final antes = _foto;
    _foto = _cotizacion.borrador();
    if (_cotizacion.completando) return;
    final (:hay, :campo) = queCambio(antes, _foto);
    if (hay) _anotar(antes, campo);
  }

  /// Cómo está lo capturado, para poder regresar.
  Map<String, dynamic> _foto = const {};

  void _anotar(Map<String, dynamic> antes, [String? campo]) =>
      cambios.anotarValor(
        this,
        antes,
        leer: () => _foto,
        poner: _volverA,
        campo: campo,
      );

  void _volverA(Map<String, dynamic> foto) {
    _cotizacion.volverA(foto);
    if (_cotizacion.faltaCliente || _cotizacion.idElegida == null) {
      _pedirCliente();
    }
  }

  /// Una escritura a la vez: lo que cambie mientras tanto se guarda junto, al final.
  void _guardarBorrador() {
    if (_modifica) return;
    _porGuardar = true;
    _guardando ??= _escribirBorrador().whenComplete(() => _guardando = null);
  }

  Future<void> _escribirBorrador() async {
    while (_porGuardar) {
      _porGuardar = false;
      if (_sinLeer && _cotizacion.vacia) continue;
      try {
        // Aun vacía: lleva el folio apartado.
        await _equipo.setItem(
          key: _borrador,
          value: jsonEncode(_cotizacion.borrador()),
        );
      } catch (error) {
        debugPrint('Borrador: $error');
        if (!mounted || _avisado) continue;
        _avisado = true;
        _avisar('Si sales de aquí, se pierde lo capturado.');
      }
    }
  }

  /// El último aviso trae "Deshacer".
  bool _sePuedeDeshacer = false;

  void _avisar(String texto, {VoidCallback? deshacer}) {
    _sePuedeDeshacer = deshacer != null;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(texto),
          width: _enTabla ? 420 : null,
          // En el celular, arriba de "Siguiente".
          margin: _enTabla ? null : const EdgeInsets.fromLTRB(16, 0, 16, 92),
          persist: false,
          action: deshacer == null
              ? null
              : SnackBarAction(label: 'Deshacer', onPressed: deshacer),
        ),
      );
  }

  // Lo que se elige ----------------------------------------------------------

  void _elegirEmpresa(Elegido elegido) {
    _cotizacion.elegirEmpresa(elegido.id, elegido.nombre);
    _pedirCliente();
  }

  Future<void> _pedirCliente() async {
    final cotizacion = _cotizacion;
    final id = cotizacion.idElegida;
    setState(() {
      _sinCliente = false;
      _pidiendoCliente = id != null;
    });
    if (id == null) return;
    // Si mientras tanto se eligió otra empresa, esta respuesta ya no sirve.
    bool vigente() =>
        mounted && _abierta == cotizacion && cotizacion.idElegida == id;
    try {
      final cliente = await _traerCliente(id);
      if (!vigente()) return;
      _pidiendoCliente = false;
      cotizacion.recibirCliente(cliente);
    } catch (error) {
      debugPrint('Cliente: $error');
      if (!vigente()) return;
      setState(() {
        _pidiendoCliente = false;
        _sinCliente = true;
      });
    }
  }

  Future<Elegido?> _buscar(Catalogo catalogo) => Navigator.push<Elegido>(
    context,
    MaterialPageRoute(builder: (_) => Buscador(catalogo)),
  );

  Future<void> _buscarEmpresa() async {
    final elegido = await _buscar(Catalogo.empresas);
    if (elegido != null && mounted) _elegirEmpresa(elegido);
  }

  /// Agrega un producto o una nota.
  Future<void> _buscarProducto() async {
    final elegido = await _buscar(Catalogo.productos);
    if (elegido == null || !mounted) return;
    final faltaba = _cotizacion.faltaProductos != null;
    final nuevo = _renglonDe(elegido);
    _tocado = nuevo; // Sigue su cantidad.
    _cotizacion.agregar(nuevo);
    // Ese aviso ya no aplica, y con el teclado abierto taparía "Agregar producto".
    if (faltaba && _cotizacion.faltaProductos == null && !_sePuedeDeshacer) {
      ScaffoldMessenger.of(context).clearSnackBars();
    }
  }

  void _quitar(Renglon renglon) {
    final cotizacion = _cotizacion;
    final lugar = cotizacion.renglones.indexOf(renglon);
    final piezas = renglon.cantidad;
    cotizacion.quitar(renglon);
    _avisar(
      renglon.esNota ? 'Nota quitada' : 'Producto quitado',
      deshacer: () => renglon.conEntrega
          ? cotizacion.cambiar(
              () => renglon
                ..cantidad = piezas
                ..soloEntregado = false,
            )
          : cotizacion.agregar(
              renglon,
              lugar.clamp(0, cotizacion.renglones.length),
            ),
    );
  }

  void _empezarDeNuevo() {
    final anterior = _cotizacion;
    _cambiarPor(
      Cotizacion()
        ..clave = anterior.clave
        ..folio = anterior.folio,
    );
    _avisar(
      'Cotización vacía',
      deshacer: () {
        if (mounted) _cambiarPor(anterior);
      },
    );
  }

  /// Regresar usa la misma, con su clave: si ya se había enviado, no crea otro folio.
  void _cambiarPor(Cotizacion otra) {
    void poner(Cotizacion una) {
      _usar(una);
      _apartar();
    }

    cambios.anotarValor(
      this,
      _cotizacion,
      leer: () => _cotizacion,
      poner: poner,
    );
    poner(otra);
  }

  // Avanzar ------------------------------------------------------------------

  /// El primer paso incompleto antes de [paso], ya con su aviso; nada si todo está.
  int? _incompleto(int paso) {
    _cotizacion.confirmar(); // Por si se estaba escribiendo en el último campo.
    if (paso > 0 && _cotizacion.faltaDatos != null) {
      setState(() => _revisado = true);
      return 0;
    }
    final suelto = _enTabla ? _cotizacion.porAgregar.trim() : '';
    final falta = suelto.isEmpty
        ? _cotizacion.faltaProductos
        : 'Elige “$suelto” de la lista, o bórralo';
    if (paso > 1 && falta != null) {
      _avisar(falta);
      return 1;
    }
    return null;
  }

  void _irA(int paso) {
    FocusScope.of(context).unfocus();
    final destino = _incompleto(paso) ?? paso;
    setState(() => _paso = destino);
  }

  Future<void> _generar() async {
    if (_generando) return;
    FocusScope.of(context).unfocus();
    if (_modifica && !_hayCambios) return _avisar('No hay cambios por guardar');
    if (_pidiendoCliente) {
      return _avisar('Espera un momento: faltan los datos del cliente.');
    }
    if (_incompleto(3) case final paso?) return setState(() => _paso = paso);
    ScaffoldMessenger.of(context).clearSnackBars(); // Ya no se puede deshacer.
    setState(() => _generando = true);
    _cotizacion.enviada = true;
    _guardarBorrador();
    await _guardando;
    try {
      final siguiente = await widget.generar(_cotizacion);
      _abierta!.removeListener(_alCambiar);
      await _guardando;
      try {
        if (!_modifica) await _equipo.removeItem(key: _borrador);
      } catch (error) {
        // El folio ya existe; repetirlo con la misma clave no crea otro.
        debugPrint('Borrador: $error');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(settings: rutaFinal, builder: (_) => siguiente),
      );
    } catch (error, pila) {
      debugPrint('Generar: $error\n$pila');
      if (!mounted) return;
      setState(() => _generando = false);
      // Sin respuesta, quizá sí se guardó.
      _modifica
          ? _cotizacion.enviada = error is NoGuardado && error.sinRed
          : _apartar();
      _avisar('$error');
    }
  }

  // Pantalla -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    _enTabla = enEscritorio(context);
    return _pantalla();
  }

  Widget _pantalla() {
    final enTabla = _enTabla;
    return PopScope(
      canPop: enTabla || _paso == 0,
      onPopInvokedWithResult: (salio, _) {
        // Al salir, "Deshacer" ya no tendría dónde.
        if (salio) return ScaffoldMessenger.of(context).clearSnackBars();
        if (!_generando) setState(() => _paso--);
      },
      child: NoSalir(
        mientras: _generando,
        child: Scaffold(
          appBar: barra(
            context,
            _modifica
                ? 'Modificar ${widget.modificar!.folio}'
                : 'Nueva cotización',
            detalle: _modifica ? null : _abierta?.folio ?? _sinFolio,
            ocupada: _generando,
            acciones: [
              if (!_modifica && _abierta?.vacia == false)
                if (enTabla)
                  TextButton(
                    style: botonSinFondo,
                    onPressed: _generando ? null : _empezarDeNuevo,
                    child: const Text('Empezar de nuevo'),
                  )
                else
                  IconButton(
                    tooltip: 'Empezar de nuevo',
                    icon: const Icon(Icons.restart_alt, color: textoSuave),
                    onPressed: _generando ? null : _empezarDeNuevo,
                  ),
              if (enTabla) _botonGenerar(),
            ],
          ),
          body: _abierta == null
              ? const Center(child: CircularProgressIndicator())
              : AbsorbPointer(
                  absorbing: _generando,
                  child: enTabla ? _tabla() : _enPasos(),
                ),
        ),
      ),
    );
  }

  Widget _botonGenerar() => FilledButton(
    onPressed: _generando || _abierta == null ? null : _generar,
    child: Text(switch (widget.modificar) {
      null => _generando ? 'Generando…' : 'Generar cotización',
      _ when _generando => 'Guardando…',
      final folio => 'Guardar versión ${folio.version}',
    }),
  );

  Widget _tabla() => LayoutBuilder(
    builder: (_, espacio) => SingleChildScrollView(
      child: Container(
        // En una ventana baja se desplaza todo, para que siempre quepan varios productos.
        height: max(
          espacio.maxHeight,
          _cotizacion.entregados.isEmpty ? 560 : 720,
        ),
        padding: margenDeEscritorio,
        child: Column(
          spacing: 6,
          children: [
            const _Rotulo('Datos del cliente'),
            _Datos(
              _cotizacion,
              revisado: _revisado,
              alElegirEmpresa: _elegirEmpresa,
              reintentar: _sinCliente ? _pedirCliente : null,
            ),
            if (_cotizacion.entregados.isNotEmpty) _YaEntregado(_cotizacion),
            _Rotulo(
              '${_cotizacion.entregados.isEmpty ? 'Partidas' : 'Por entregar'}'
              ' · ${_cotizacion.porEntregar.length}',
              derecha: _cotizacion.sinPrecio > 0
                  ? Etiqueta(
                      productosSinPrecio(_cotizacion.sinPrecio),
                      colores: enAmbar,
                    )
                  : null,
            ),
            Expanded(
              child: _Tabla(
                key: ObjectKey(_cotizacion),
                _cotizacion,
                alQuitar: _quitar,
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _enPasos() => EnPasos(
    _pasos,
    paso: _paso,
    alTocar: _irA,
    antesDelBoton: switch (_paso) {
      1 => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Total', style: Theme.of(context).textTheme.bodySmall),
          Text(
            pesos(_cotizacion.totales.total),
            style: Theme.of(context).textTheme.titleMedium!
                .merge(numeros)
                .copyWith(color: verde),
          ),
        ],
      ),
      _ => null,
    },
    ultimoBoton: _botonGenerar(),
    children: switch (_paso) {
      0 => [
        _Datos(
          _cotizacion,
          revisado: _revisado,
          alElegirEmpresa: _elegirEmpresa,
          alTocarEmpresa: _buscarEmpresa,
          reintentar: _sinCliente ? _pedirCliente : null,
        ),
      ],
      1 => _productos(),
      2 => [_Total(_cotizacion)],
      _ => [Resumen(_cotizacion, alEditar: _irA)],
    },
  );

  List<Widget> _productos() => [
    if (_cotizacion.entregados case final entregados
        when entregados.isNotEmpty) ...[
      ListaCompacta('Ya entregado', tono: Tono.entregado, abierta: false, [
        for (final r in entregados)
          RenglonCompacto(
            r.nombre,
            cantidad: escribirNumero(r.entregado),
            marca: r.precioFijo
                ? null
                : SizedBox(width: 120, child: _Precio(_cotizacion, r)),
            derecha: switch (r.importeEntregado) {
              final importe? => pesos(importe),
              null => '',
            },
          ),
      ]),
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 12),
        child: Titulo('Por entregar'),
      ),
    ],
    if (_cotizacion.renglones.isEmpty)
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Column(
          spacing: 8,
          children: [
            Icon(Icons.search, size: 36, color: verde),
            Text('Sin productos', style: negrita),
          ],
        ),
      ),
    if (_cotizacion.porEntregar.isNotEmpty)
      Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Renglones([
          for (final (i, renglon) in _cotizacion.porEntregar.indexed)
            _RenglonDeCelular(
              key: ObjectKey(renglon),
              _cotizacion,
              renglon,
              numero: i + 1,
              abierto: renglon == _tocado,
              alTocar: () =>
                  setState(() => _tocado = renglon == _tocado ? null : renglon),
              alQuitar: () => _quitar(renglon),
            ),
        ]),
      ),
    TextButton.icon(
      onPressed: _buscarProducto,
      icon: const Icon(Icons.add, size: 20),
      label: const Text('Agregar producto o nota'),
    ),
  ];
}

/// Si lo que se ve cambió entre dos borradores. [campo] dice cuál dato, para juntar lo que se escribe
/// seguido; nulo si se agregó o se quitó un renglón.
@visibleForTesting
({bool hay, String? campo}) queCambio(
  Map<String, dynamic> antes,
  Map<String, dynamic> ahora,
) {
  final campos = <String>[];
  var renglones = false;
  void comparar(String donde, Object? a, Object? b) {
    if (a is Map && b is Map) {
      for (final clave in {...a.keys, ...b.keys}) {
        // De lo que falta confirmar solo se ve lo que se está por agregar.
        if (donde == '/local' && clave != 'por_agregar') continue;
        // Ni el envío: su clave y su folio apartado.
        if (const {'clave', 'id', 'folio', 'enviada'}.contains(clave)) continue;
        comparar('$donde/$clave', a[clave], b[clave]);
      }
    } else if (a is List && b is List) {
      if (a.length != b.length) renglones = true;
      for (var i = 0; i < a.length && i < b.length; i++) {
        comparar('$donde/$i', a[i], b[i]);
      }
    } else if (a != b) {
      campos.add(donde);
    }
  }

  comparar('', antes, ahora);
  return (
    hay: renglones || campos.isNotEmpty,
    campo: renglones ? null : campos.join(' '),
  );
}

Renglon _renglonDe(Elegido elegido) => Renglon(
  productoId: elegido.id,
  nombre: elegido.nombre,
  esNota: elegido.esNota,
  cantidad: elegido.esNota ? null : 1,
  precio: elegido.precio,
);

/// Una captura en pasos, para el celular: los pasos arriba y el botón que avanza abajo.
class EnPasos extends StatelessWidget {
  const EnPasos(
    this.nombres, {
    super.key,
    required this.paso,
    required this.alTocar,
    required this.ultimoBoton,
    this.antesDelBoton,
    required this.children,
  });

  final List<String> nombres;
  final int paso;
  final ValueChanged<int> alTocar;

  /// En el último paso, en lugar de "Siguiente".
  final Widget ultimoBoton;
  final Widget? antesDelBoton;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Pasos(nombres, actual: paso, alTocar: alTocar),
      Expanded(
        child: ListView(
          key: ValueKey(paso), // Cada paso empieza arriba.
          padding: const EdgeInsets.all(16),
          children: children,
        ),
      ),
      Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: SafeArea(
          top: false,
          child: Row(
            spacing: 12,
            children: [
              if (antesDelBoton case final total?)
                ConstrainedBox(
                  // Con letra grande se encoge, para dejar lugar al botón.
                  constraints: BoxConstraints(
                    maxWidth: MediaQuery.sizeOf(context).width * 0.38,
                  ),
                  child: FittedBox(fit: BoxFit.scaleDown, child: total),
                ),
              Expanded(
                child: paso == nombres.length - 1
                    ? ultimoBoton
                    : FilledButton(
                        onPressed: () => alTocar(paso + 1),
                        child: const Text('Siguiente'),
                      ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// En qué paso va una captura. Tocar uno lleva a él.
class Pasos extends StatelessWidget {
  const Pasos(
    this.nombres, {
    super.key,
    required this.actual,
    required this.alTocar,
  });

  final List<String> nombres;
  final int actual;
  final ValueChanged<int> alTocar;

  @override
  Widget build(BuildContext context) {
    final letra = Theme.of(context).textTheme.bodySmall!;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: linea)),
      ),
      child: Row(
        children: [
          for (final (i, nombre) in nombres.indexed)
            Expanded(
              child: Semantics(
                selected: i == actual,
                button: true,
                child: InkWell(
                  onTap: () => alTocar(i),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 60),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 4,
                      children: [
                        CircleAvatar(
                          radius: 12,
                          backgroundColor: i < actual
                              ? listo
                              : i == actual
                              ? verde
                              : riel,
                          foregroundColor: i <= actual
                              ? Colors.white
                              : textoSuave,
                          child: i < actual
                              ? const Icon(Icons.check, size: 14)
                              : Text(
                                  '${i + 1}',
                                  style: TextStyle(
                                    fontSize: Theme.of(context)
                                        .textTheme
                                        .bodySmall!
                                        .fontSize,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                        ),
                        FittedBox(
                          child: Text(
                            nombre,
                            style: i == actual
                                ? letra.merge(negrita).copyWith(color: verde)
                                : letra,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Datos extends StatelessWidget {
  const _Datos(
    this.cotizacion, {
    required this.revisado,
    required this.alElegirEmpresa,
    this.alTocarEmpresa,
    this.reintentar,
  });

  final Cotizacion cotizacion;
  final bool revisado;
  final ValueChanged<Elegido> alElegirEmpresa;

  /// En el celular se busca en otra pantalla; en la tabla, ahí mismo.
  final VoidCallback? alTocarEmpresa;
  final VoidCallback? reintentar;

  bool get _enTabla => alTocarEmpresa == null;

  @override
  Widget build(BuildContext context) {
    final c = cotizacion;
    final obras = [for (final o in c.obras) o.nombre];
    final contactos = [for (final k in c.contactos) k.nombre];
    final empresa = CampoVivo(
      'Empresa',
      valor: c.empresa,
      alCambiar: c.escribirEmpresa,
      obligatorio: true,
      error: revisado ? c.faltaEmpresa : null,
      sugerencia: 'Buscar o escribir empresa',
      enMayusculas: true,
      icono: _enTabla ? null : Icons.search,
      alTocar: alTocarEmpresa,
      enLaBase: true,
      opciones: _enTabla
          ? (texto) =>
                opcionesDeCatalogo(Catalogo.empresas, texto, alElegirEmpresa)
          : null,
    );
    // Con entregas, la empresa ya no cambia.
    final Widget laEmpresa = c.entregados.isEmpty
        ? empresa
        : IgnorePointer(
            child: ExcludeFocus(child: Opacity(opacity: 0.6, child: empresa)),
          );
    final obra = CampoVivo(
      'Obra',
      valor: c.obra,
      alCambiar: c.escribirObra,
      sugerencia: 'Opcional',
      enMayusculas: true,
      opciones: (texto) => opcionesDeLista(obras, texto, c.escribirObra),
      dependeDe: obras,
      alTerminar: c.confirmar,
    );
    final contacto = CampoVivo(
      'Contacto',
      valor: c.contacto,
      alCambiar: c.escribirContacto,
      obligatorio: true,
      error: revisado ? c.faltaContacto : null,
      enMayusculas: true,
      opciones: (texto) =>
          opcionesDeLista(contactos, texto, c.escribirContacto),
      dependeDe: contactos,
      alTerminar: c.confirmar,
    );
    final telefono = CampoVivo(
      'Teléfono',
      valor: c.telefono,
      alCambiar: (escrito) => c.cambiar(() => c.telefono = escrito),
      obligatorio: true,
      error: revisado ? c.faltaTelefono : null,
      teclado: TextInputType.phone,
    );
    final correo = CampoVivo(
      'Correo',
      valor: c.correo,
      alCambiar: (escrito) => c.cambiar(() => c.correo = escrito),
      sugerencia: 'Opcional',
      teclado: TextInputType.emailAddress,
    );
    final falla = [
      if (reintentar != null)
        Row(
          spacing: 12,
          children: [
            const Expanded(
              child: Text(
                'No se pudieron traer sus obras y contactos. Revisa tu conexión.',
                style: TextStyle(color: rojo),
              ),
            ),
            TextButton(onPressed: reintentar, child: const Text('Reintentar')),
          ],
        ),
    ];
    if (!_enTabla) {
      return Tarjeta([laEmpresa, ...falla, obra, contacto, telefono, correo]);
    }
    // Tres arriba y dos abajo.
    Widget celda(Widget campo, {int ancho = 1, bool falta = false}) => Expanded(
      flex: ancho,
      child: _Celda(
        falta: falta,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 3),
        child: campo,
      ),
    );
    Widget fila(List<Widget> celdas) => IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, celda) in celdas.indexed) ...[
            if (i > 0) const VerticalDivider(width: 1),
            celda,
          ],
        ],
      ),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          fila([
            celda(laEmpresa, falta: revisado && c.faltaEmpresa != null),
            celda(obra),
            celda(contacto, falta: revisado && c.faltaContacto != null),
          ]),
          const Divider(),
          fila([
            celda(telefono, falta: revisado && c.faltaTelefono != null),
            celda(correo, ancho: 2),
          ]),
          if (falla.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 6),
              child: Column(children: falla),
            ),
        ],
      ),
    );
  }
}

/// El nombre discreto de una sección de escritorio, fuera de su tarjeta.
class _Rotulo extends StatelessWidget {
  const _Rotulo(this.texto, {this.derecha});

  final String texto;
  final Widget? derecha;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 22),
    padding: const EdgeInsets.symmetric(horizontal: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(texto, style: Theme.of(context).textTheme.bodySmall),
        ),
        ?derecha,
      ],
    ),
  );
}

/// Un campo de escritorio sin caja propia: se marca toda la celda, y tocarla es tocar el campo.
class _Celda extends StatefulWidget {
  const _Celda({
    required this.padding,
    this.falta = false,
    required this.child,
  });

  final EdgeInsets padding;
  final bool falta;
  final Widget child;

  @override
  State<_Celda> createState() => _CeldaState();
}

class _CeldaState extends State<_Celda> {
  final _dentro = FocusNode(canRequestFocus: false, skipTraversal: true);
  bool _enfocada = false;

  @override
  void dispose() {
    _dentro.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    return Focus(
      focusNode: _dentro,
      onFocusChange: (enfocada) => setState(() => _enfocada = enfocada),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: () => _dentro.traversalDescendants.firstOrNull?.requestFocus(),
        // Siempre las mismas capas: si cambiaran, el campo perdería el cursor.
        child: Container(
          padding: widget.padding,
          color: widget.falta
              ? const Color(0xFFFFF3F2)
              : _enfocada
              ? const Color(0xFFF1F8FA)
              : Colors.transparent,
          foregroundDecoration: BoxDecoration(
            border: _enfocada
                ? const Border(bottom: BorderSide(color: acento, width: 2))
                : null,
          ),
          child: Theme(
            data: tema.copyWith(
              textTheme: tema.textTheme.copyWith(
                bodySmall: letraDeCelda(context),
              ),
              inputDecorationTheme: InputDecorationTheme(
                hintStyle: tema.inputDecorationTheme.hintStyle,
                isDense: true,
                constraints: const BoxConstraints(minHeight: 20),
                contentPadding: const EdgeInsets.symmetric(vertical: 1),
                border: InputBorder.none,
              ),
            ),
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

/// En el celular ocupa poco; al tocarlo se cambia su cantidad y su precio, o se quita.
class _RenglonDeCelular extends StatelessWidget {
  const _RenglonDeCelular(
    this.cotizacion,
    this.renglon, {
    super.key,
    required this.numero,
    required this.abierto,
    required this.alTocar,
    required this.alQuitar,
  });

  final Cotizacion cotizacion;
  final Renglon renglon;
  final int numero;
  final bool abierto;
  final VoidCallback alTocar;
  final VoidCallback alQuitar;

  @override
  Widget build(BuildContext context) {
    final chica = Theme.of(context).textTheme.bodySmall!;
    return Material(
      color: abierto ? const Color(0xFFF1F9FB) : Colors.white,
      child: DefaultTextStyle.merge(
        style: letraCompacta,
        child: Column(
          children: [
            Semantics(
              button: true,
              expanded: abierto,
              child: InkWell(
                onTap: alTocar,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 44),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 4,
                  ),
                  child: Row(
                    spacing: 8,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(minWidth: 20),
                        child: Text(
                          '$numero',
                          style: numeros.copyWith(color: textoSuave),
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              renglon.nombre,
                              maxLines: abierto ? null : 1,
                              overflow: abierto ? null : TextOverflow.ellipsis,
                            ),
                            Text(
                              renglon.esNota
                                  ? 'Nota'
                                  : [
                                      escribirNumero(renglon.cantidad),
                                      if (renglon.precio case final precio?)
                                        pesos(precio),
                                    ].join(' × '),
                              style: chica,
                            ),
                          ],
                        ),
                      ),
                      if (renglon.faltaPrecio) const Etiqueta('Falta precio'),
                      if (renglon.importePorEntregar case final importe?)
                        Text(pesos(importe), style: numeros),
                    ],
                  ),
                ),
              ),
            ),
            if (abierto)
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 4, 4, 12),
                child: Row(
                  children: [
                    if (!renglon.esNota) ...[
                      Piezas(
                        renglon.cantidad,
                        alCambiar: (valor) =>
                            cotizacion.cambiar(() => renglon.cantidad = valor),
                      ),
                      const SizedBox(width: 8),
                    ],
                    Expanded(
                      child: renglon.esNota || renglon.precioFijo
                          ? const SizedBox.shrink()
                          : _Precio(cotizacion, renglon),
                    ),
                    TextButton(
                      style: botonSinFondo.copyWith(
                        foregroundColor: const WidgetStatePropertyAll(rojo),
                        padding: const WidgetStatePropertyAll(
                          EdgeInsets.symmetric(horizontal: 10),
                        ),
                      ),
                      onPressed: alQuitar,
                      child: const Text('Quitar'),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// El precio de un producto, en el celular.
class _Precio extends StatelessWidget {
  const _Precio(this.cotizacion, this.renglon);

  final Cotizacion cotizacion;
  final Renglon renglon;

  @override
  Widget build(BuildContext context) => CampoNumero(
    'Precio unitario',
    dinero: true,
    valor: renglon.precio,
    decoracion: const InputDecoration(hintText: 'Precio'),
    alCambiar: (valor) => cotizacion.cambiar(() => renglon.precio = valor),
  );
}

/// Cuántas piezas: se escriben o se cambian de una en una.
class Piezas extends StatelessWidget {
  const Piezas(
    this.valor, {
    super.key,
    required this.alCambiar,
    this.maximo = 999999999,
    this.enLista = false,
    this.estilo,
  });

  static const anchoEnLista = 132.0;

  final double? valor;
  final ValueChanged<double?> alCambiar;
  final double maximo;

  /// En un renglón: más baja y con los botones redondos.
  final bool enLista;
  final TextStyle? estilo;

  void _sumar(double piezas) {
    final nueva = (valor ?? 0) + piezas;
    if (nueva > 0) alCambiar(min(nueva, maximo));
  }

  @override
  Widget build(BuildContext context) => Container(
    width: enLista ? anchoEnLista : null,
    decoration: enLista
        ? null
        : BoxDecoration(
            color: grisClaro,
            borderRadius: BorderRadius.circular(12),
          ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        _boton('Menos', Icons.remove, -1),
        SizedBox(
          width: enLista ? 44 : 48,
          child: CampoNumero(
            'Cantidad',
            valor: valor,
            maximo: maximo,
            alineado: TextAlign.center,
            decoracion: _sinBorde(),
            estilo: estilo,
            alCambiar: alCambiar,
          ),
        ),
        _boton('Más', Icons.add, 1),
      ],
    ),
  );

  Widget _boton(String nombre, IconData icono, double piezas) {
    final boton = IconButton(
      tooltip: nombre,
      icon: Icon(icono, size: 18),
      style: enLista
          ? IconButton.styleFrom(
              backgroundColor: const Color(0xFFDCF1F5),
              foregroundColor: verde,
            )
          : null,
      padding: EdgeInsets.zero,
      onPressed: () => _sumar(piezas),
    );
    return enLista
        ? SizedBox(
            width: 44,
            height: 44,
            child: Padding(padding: const EdgeInsets.all(4), child: boton),
          )
        : boton;
  }
}

/// Un producto que se marca y, si se pidió con cantidad, cuántas piezas de las que faltan.
class ElegirPiezas extends StatelessWidget {
  const ElegirPiezas(
    this.nombre, {
    super.key,
    required this.falta,
    required this.marcado,
    required this.piezas,
    required this.alMarcar,
    required this.alCambiar,
    this.color,
  });

  final String nombre;
  final double? falta;
  final bool marcado;
  final double? piezas;
  final ValueChanged<bool> alMarcar;
  final ValueChanged<double?> alCambiar;

  /// El de la cantidad.
  final Color? color;

  @override
  Widget build(BuildContext context) => Material(
    color: marcado ? elegido : Colors.white,
    textStyle: letraDeRenglon(context),
    shape: const Border(top: BorderSide(color: linea)),
    child: Row(
      children: [
        Expanded(
          child: MergeSemantics(
            child: InkWell(
              onTap: () => alMarcar(!marcado),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Row(
                  children: [
                    Checkbox(value: marcado, onChanged: (si) => alMarcar(si!)),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Text(nombre),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        if (falta case final falta?)
          if (marcado)
            Piezas(
              piezas,
              maximo: falta,
              enLista: true,
              estilo: negrita.copyWith(color: color),
              alCambiar: alCambiar,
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

InputDecoration _sinBorde() => const InputDecoration(
  filled: false,
  enabledBorder: InputBorder.none,
  contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 13),
);

/// La captura de escritorio. Con Enter: producto, cantidad, precio y otro producto.
class _Tabla extends StatefulWidget {
  const _Tabla(this.cotizacion, {super.key, required this.alQuitar});

  final Cotizacion cotizacion;
  final ValueChanged<Renglon> alQuitar;

  @override
  State<_Tabla> createState() => _TablaState();
}

class _TablaState extends State<_Tabla> {
  final _nuevo = FocusNode();
  final _lista = ScrollController();

  /// El que se acaba de agregar: el cursor pasa a su cantidad.
  Renglon? _reciente;

  @override
  void dispose() {
    _nuevo.dispose();
    _lista.dispose();
    super.dispose();
  }

  void _agregar(Elegido elegido) {
    final renglon = _renglonDe(elegido);
    _reciente = renglon;
    widget.cotizacion
      ..porAgregar = ''
      ..agregar(renglon);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_lista.hasClients) _lista.jumpTo(_lista.position.maxScrollExtent);
      // Una nota no lleva cantidad: sigue otro producto.
      if (renglon.esNota) _nuevo.requestFocus();
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.cotizacion;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _Celda(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
            child: Row(
              spacing: 10,
              children: [
                const CircleAvatar(
                  radius: 11,
                  backgroundColor: Color(0xFFDCF1F5),
                  child: Icon(Icons.add, size: 16, color: verde),
                ),
                Expanded(
                  child: CampoVivo(
                    key: ObjectKey(_reciente), // Vacío y sin opciones viejas.
                    'Agregar producto',
                    sinNombre: true,
                    valor: c.porAgregar,
                    alCambiar: (texto) => c.cambiar(() => c.porAgregar = texto),
                    foco: _nuevo,
                    sugerencia: 'Agregar producto o nota',
                    enMayusculas: true,
                    enLaBase: true,
                    opciones: (texto) =>
                        opcionesDeCatalogo(Catalogo.productos, texto, _agregar),
                  ),
                ),
              ],
            ),
          ),
          const Divider(),
          FilaDeHoja.encabezado(_columnas, const Text('Producto')),
          Expanded(
            child: ConColumnas(
              child: CamposBajos(
                enHoja: true,
                child: SingleChildScrollView(
                  controller: _lista,
                  child: Column(
                    children: [
                      for (final (i, renglon) in c.porEntregar.indexed)
                        _RenglonDeTabla(
                          c,
                          renglon,
                          key: ObjectKey(renglon),
                          numero: i + 1,
                          enfocar: renglon == _reciente,
                          alTerminar: _nuevo.requestFocus,
                          alQuitar: () => widget.alQuitar(renglon),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          BarraDeTotales(c, ajustes: _Ajustes(c)),
        ],
      ),
    );
  }
}

final _columnas = [
  cantidades,
  columnaDeDinero('Precio'),
  columnaDeDinero('Importe'),
  (nombre: '', ancho: 28.0, dinero: false),
];

class _RenglonDeTabla extends StatefulWidget {
  const _RenglonDeTabla(
    this.cotizacion,
    this.renglon, {
    super.key,
    required this.numero,
    required this.enfocar,
    required this.alTerminar,
    required this.alQuitar,
  });

  final Cotizacion cotizacion;
  final Renglon renglon;
  final int numero;
  final bool enfocar;
  final VoidCallback alTerminar;
  final VoidCallback alQuitar;

  @override
  State<_RenglonDeTabla> createState() => _RenglonDeTablaState();
}

class _RenglonDeTablaState extends State<_RenglonDeTabla> {
  final _cantidad = FocusNode();
  final _precio = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.enfocar && !widget.renglon.esNota) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _cantidad.requestFocus(),
      );
    }
  }

  @override
  void dispose() {
    _cantidad.dispose();
    _precio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final renglon = widget.renglon;
    return FilaDeHoja(
      numero: widget.numero,
      columnas: _columnas,
      producto: renglon.esNota
          ? Text.rich(
              TextSpan(
                text: renglon.nombre,
                children: [
                  TextSpan(
                    text: '  Nota',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
            )
          : Text(renglon.nombre),
      celdas: [
        renglon.esNota
            ? null
            : CampoNumero(
                'Cantidad',
                valor: renglon.cantidad,
                foco: _cantidad,
                alineado: TextAlign.center,
                alCambiar: (valor) =>
                    widget.cotizacion.cambiar(() => renglon.cantidad = valor),
                alTerminar: renglon.precioFijo
                    ? widget.alTerminar
                    : _precio.requestFocus,
              ),
        renglon.esNota
            ? null
            : _PrecioEnTabla(
                widget.cotizacion,
                renglon,
                foco: _precio,
                alTerminar: widget.alTerminar,
              ),
        if (renglon.importePorEntregar case final importe?)
          Dinero(importe, estilo: negrita)
        else
          null,
        IconButton(
          tooltip: 'Quitar',
          constraints: const BoxConstraints.tightFor(width: 22, height: 22),
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          padding: EdgeInsets.zero,
          icon: const Icon(Icons.close, size: 14, color: textoSuave),
          onPressed: widget.alQuitar,
        ),
      ],
    );
  }
}

/// El precio de un producto, en escritorio. El de algo entregado no cambia.
class _PrecioEnTabla extends StatelessWidget {
  const _PrecioEnTabla(
    this.cotizacion,
    this.renglon, {
    this.foco,
    this.alTerminar,
  });

  final Cotizacion cotizacion;
  final Renglon renglon;
  final FocusNode? foco;
  final VoidCallback? alTerminar;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 24),
    child: renglon.precioFijo
        ? Dinero(renglon.precio!)
        : Row(
            children: [
              const Text(r'$', style: TextStyle(color: textoSuave)),
              Expanded(
                child: CampoNumero(
                  'Precio unitario',
                  dinero: true,
                  valor: renglon.precio,
                  foco: foco,
                  decoracion: InputDecoration(
                    hintText: 'Falta',
                    hintStyle: negrita.copyWith(color: ambar),
                  ),
                  alCambiar: (valor) =>
                      cotizacion.cambiar(() => renglon.precio = valor),
                  alTerminar: alTerminar,
                ),
              ),
            ],
          ),
  );
}

/// Al modificar un folio en escritorio, lo que ya no cambia. Empieza cerrado.
class _YaEntregado extends StatefulWidget {
  const _YaEntregado(this.cotizacion);

  final Cotizacion cotizacion;

  @override
  State<_YaEntregado> createState() => _YaEntregadoState();
}

class _YaEntregadoState extends State<_YaEntregado> {
  bool _abierto = false;

  @override
  Widget build(BuildContext context) {
    final entregados = widget.cotizacion.entregados;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          CabezaDeSeccion(
            (
              titulo: 'Ya entregado',
              tono: Tono.entregado,
              cuantos: entregados.length,
              columnas: _columnas,
              renglones: const [],
            ),
            abierta: _abierto,
            alTocar: () => setState(() => _abierto = !_abierto),
          ),
          if (_abierto) ...[
            FilaDeHoja.encabezado(_columnas, const Text('Producto')),
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 180),
              child: ConColumnas(
                child: CamposBajos(
                  enHoja: true,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Column(
                      children: [
                        for (final (i, r) in entregados.indexed)
                          FilaDeHoja(
                            key: ObjectKey(r),
                            numero: i + 1,
                            columnas: _columnas,
                            tono: Tono.entregado,
                            producto: Text(r.nombre),
                            celdas: [
                              Text(escribirNumero(r.entregado), style: numeros),
                              _PrecioEnTabla(widget.cotizacion, r),
                              if (r.importeEntregado case final importe?)
                                Dinero(importe, estilo: negrita)
                              else
                                null,
                              null,
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Subtotal, descuento, IVA y total.
List<(String, double)> _sumas(Cotizacion cotizacion) {
  final totales = cotizacion.totales;
  return [
    ('Subtotal', totales.subtotal),
    if (totales.descuento > 0)
      (
        cotizacion.tipoDescuento == TipoDescuento.porcentaje
            ? 'Descuento ${escribirNumero(cotizacion.valorDescuento)}%'
            : 'Descuento',
        -totales.descuento,
      ),
    if (totales.iva case final iva?) ('IVA 16%', iva),
  ];
}

String _conSigno(double importe) =>
    '${importe < 0 ? '−' : ''}${pesos(importe.abs())}';

class _Sumas extends StatelessWidget {
  const _Sumas(this.cotizacion);

  final Cotizacion cotizacion;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 12,
    children: [
      for (final (nombre, importe) in _sumas(cotizacion))
        Dato(nombre, _conSigno(importe)),
      const Divider(),
      Total(pesos(cotizacion.totales.total)),
    ],
  );
}

/// Al pie de los productos, en el celular. [utilidad] solo al consultar un folio.
class SumasCompactas extends StatelessWidget {
  const SumasCompactas(this.cotizacion, {super.key, this.utilidad});

  final Cotizacion cotizacion;
  final String? utilidad;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (final (nombre, importe) in _sumas(cotizacion))
        Dato(nombre, _conSigno(importe)),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          const Text('Total', style: negrita),
          Flexible(
            child: FittedBox(
              child: Text(
                pesos(cotizacion.totales.total),
                style: estiloTotal(context)
                    .copyWith(fontSize: 20, height: 26 / 20),
              ),
            ),
          ),
        ],
      ),
      if (utilidad case final utilidad?)
        DefaultTextStyle.merge(
          style: Theme.of(context).textTheme.bodySmall,
          child: Dato('Utilidad', utilidad),
        ),
    ],
  );
}

/// Al pie de los productos, en escritorio: [ajustes], las sumas y, resaltado, el total.
class BarraDeTotales extends StatelessWidget {
  const BarraDeTotales(
    this.cotizacion, {
    super.key,
    this.ajustes,
    this.utilidad,
  });

  final Cotizacion cotizacion;
  final Widget? ajustes;
  final String? utilidad;

  @override
  Widget build(BuildContext context) {
    final chica = letraDeCelda(context);
    const abajo = Radius.circular(curvaDeEscritorio);
    const blanco = TextStyle(color: Colors.white);
    return ColoredBox(
      color: fondo, // Se asoma en las esquinas redondas.
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(bottom: abajo),
        child: ColoredBox(
          color: const Color(0xFFEFF6F8),
          child: LayoutBuilder(
            builder: (context, espacio) {
              // Donde no caben con las sumas, los ajustes van arriba.
              final junto = espacio.maxWidth >= 900;
              final alLado = Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 0, 6),
                child: ajustes,
              );
              final sumas = IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (ajustes != null && junto)
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: espacio.maxWidth * 0.5,
                        ),
                        child: Align(widthFactor: 1, child: alLado),
                      ),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerRight,
                          child: Row(
                            spacing: 26,
                            children: [
                              for (final (nombre, importe) in _sumas(
                                cotizacion,
                              ))
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    Text(nombre, style: chica),
                                    Text(_conSigno(importe), style: numeros),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    Container(
                      constraints: BoxConstraints(
                        minHeight: 52,
                        maxWidth: espacio.maxWidth * 0.4,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      color: verde,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Row(
                              spacing: 14,
                              children: [
                                const Text('Total', style: blanco),
                                Text(
                                  pesos(cotizacion.totales.total),
                                  style: estiloTotal(context)
                                      .copyWith(fontSize: 22, height: 26 / 22)
                                      .merge(blanco),
                                ),
                              ],
                            ),
                            if (utilidad case final utilidad?)
                              Text(
                                'Utilidad: $utilidad',
                                style: chica.copyWith(
                                  color: const Color(0xFFB9DCE4),
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              );
              return ajustes == null || junto
                  ? sumas
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [alLado, sumas],
                    );
            },
          ),
        ),
      ),
    );
  }
}

String cuantosProductos(int cuantos) =>
    cuantos == 1 ? '1 producto' : '$cuantos productos';

/// En lugar del importe, en las listas del celular.
Widget faltaPrecioCompacto(BuildContext context) => Text(
  'Falta precio',
  style: Theme.of(context).textTheme.bodySmall!
      .merge(negrita)
      .copyWith(color: ambar),
);

String productosSinPrecio(int cuantos) =>
    cuantos == 1 ? '1 producto sin precio' : '$cuantos productos sin precio';

/// Sin descuento, en porcentaje o en pesos, y cuánto.
class _Descuento extends StatelessWidget {
  const _Descuento(this.cotizacion);

  final Cotizacion cotizacion;

  @override
  Widget build(BuildContext context) {
    final c = cotizacion;
    final porcentaje = c.tipoDescuento == TipoDescuento.porcentaje;
    final escritorio = enEscritorio(context);
    final tipos = Segmentos<TipoDescuento?>(
      const {
        null: 'Sin descuento',
        TipoDescuento.porcentaje: '%',
        TipoDescuento.monto: r'$',
      },
      elegida: c.tipoDescuento,
      // El número no se conserva: 10% no es lo mismo que $10.
      alElegir: (elegido) => c.cambiar(() {
        c.tipoDescuento = elegido;
        c.valorDescuento = null;
      }),
    );
    final cuanto = switch (c.tipoDescuento) {
      final tipo? => CampoNumero(
        key: ValueKey(tipo),
        porcentaje ? 'Porcentaje de descuento' : 'Monto de descuento',
        valor: c.valorDescuento,
        maximo: porcentaje ? 100 : 999999999,
        alineado: escritorio ? TextAlign.right : TextAlign.left,
        decoracion: InputDecoration(
          fillColor: escritorio ? Colors.white : null,
          hintText: escritorio
              ? '0'
              : porcentaje
              ? 'Porcentaje'
              : 'Monto',
        ),
        alCambiar: (valor) => c.cambiar(() => c.valorDescuento = valor),
      ),
      null => null,
    };
    return escritorio
        ? Row(
            mainAxisSize: MainAxisSize.min,
            spacing: 8,
            children: [
              SizedBox(width: 184, child: tipos),
              if (cuanto != null) SizedBox(width: 80, child: cuanto),
            ],
          )
        : Column(spacing: 12, children: [tipos, ?cuanto]);
  }
}

class _Iva extends StatelessWidget {
  const _Iva(this.cotizacion);

  final Cotizacion cotizacion;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text('IVA', style: Theme.of(context).textTheme.titleMedium),
    subtitle: Text(cotizacion.conIva ? 'Se suma 16%' : _sinIva),
    value: cotizacion.conIva,
    onChanged: cotizacion.cambiarIva,
  );
}

/// El descuento y el IVA, al pie de las partidas de escritorio.
class _Ajustes extends StatelessWidget {
  const _Ajustes(this.cotizacion);

  final Cotizacion cotizacion;

  @override
  Widget build(BuildContext context) {
    final chica = Theme.of(context).textTheme.bodySmall;
    Widget ajuste(String nombre, Widget control) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        Text(nombre, style: chica),
        control,
      ],
    );
    return Wrap(
      spacing: 20,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ajuste('Descuento', CamposBajos(child: _Descuento(cotizacion))),
        ajuste(
          cotizacion.conIva ? 'IVA' : _sinIva,
          SizedBox(
            height: 26,
            child: FittedBox(
              child: Semantics(
                label: 'IVA',
                child: Switch(
                  value: cotizacion.conIva,
                  onChanged: cotizacion.cambiarIva,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

const _sinIva = 'El PDF dirá “No incluye IVA”';

/// El paso Total del celular.
class _Total extends StatelessWidget {
  const _Total(this.cotizacion);

  final Cotizacion cotizacion;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 16,
    children: [
      Tarjeta([const Titulo('Descuento'), _Descuento(cotizacion)]),
      Tarjeta([_Iva(cotizacion)]),
      Tarjeta([_Sumas(cotizacion)]),
      if (cotizacion.sinPrecio > 0)
        Row(
          spacing: 10,
          children: [
            const Icon(Icons.warning_amber, size: 18, color: ambar),
            Expanded(
              child: Text(
                productosSinPrecio(cotizacion.sinPrecio),
                style: const TextStyle(color: ambar),
              ),
            ),
          ],
        ),
    ],
  );
}

/// Todo lo capturado, para revisarlo.
class Resumen extends StatelessWidget {
  const Resumen(this.cotizacion, {super.key, this.alEditar});

  final Cotizacion cotizacion;

  /// Sin él, solo se consulta.
  final ValueChanged<int>? alEditar;

  @override
  Widget build(BuildContext context) {
    final c = cotizacion;
    return Column(
      spacing: 16,
      children: [
        FichaCompacta(
          titulo: c.empresa,
          lineas: [c.obra],
          bajo: [
            c.contacto,
            c.telefono,
            c.correo,
          ].where((dato) => dato.isNotEmpty).join(' · '),
          alEditar: alEditar == null ? null : () => alEditar!(0),
        ),
        ListaCompacta(
          cuantosProductos(c.renglones.where((r) => !r.esNota).length),
          alEditar: alEditar == null ? null : () => alEditar!(1),
          [
            for (final renglon in c.renglones)
              RenglonCompacto(
                renglon.nombre,
                cantidad: escribirNumero(renglon.total),
                marca: renglon.esNota
                    ? Text('Nota', style: Theme.of(context).textTheme.bodySmall)
                    : renglon.faltaPrecio
                    ? faltaPrecioCompacto(context)
                    : null,
                derecha: switch (renglon.partida.importe) {
                  final importe? => pesos(importe),
                  null => '',
                },
              ),
          ],
          pie: SumasCompactas(c),
        ),
      ],
    );
  }
}
