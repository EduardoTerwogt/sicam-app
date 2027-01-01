import 'dart:async';
import 'dart:math' show min;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../administracion/acceso.dart';
import '../archivos.dart';
import '../avance.dart';
import '../barra.dart';
import '../campo.dart';
import '../deshacer.dart';
import '../estilo.dart';
import '../entregas/copia.dart' show Copia;
import '../entregas/lista.dart' show datosDeEntrega;
import '../etiqueta.dart';
import '../menu.dart' show nuevaCotizacion;
import '../nombres_pdf.dart';
import '../pdf.dart';
import '../recientes.dart';
import '../tabla.dart';
import '../teclado.dart';
import 'calculos.dart';
import 'campos.dart';
import 'cotizacion.dart';
import 'cotizar.dart';
import 'generada.dart';
import 'guardar.dart';

typedef Fila = Map<String, dynamic>;

/// Muestra algo en otra pantalla, con su título.
typedef _Abrir = void Function(String titulo, Widget contenido);

/// Cuántos se piden a la vez.
const _tope = 100;

enum Filtro {
  todos('Todos', null),
  pendientes('Pendientes', ['Pendiente', 'En parte']),
  entregados('Entregados', ['Entregado']),
  cancelados('Cancelados', ['Cancelado']);

  const Filtro(this.nombre, this.estatus);

  final String nombre;
  final List<String>? estatus;
}

Future<List<Fila>> buscarFolios(String texto, {Filtro filtro = .todos}) async =>
    (await Supabase.instance.client
            .rpc<List<dynamic>>(
              'buscar_folios',
              params: {
                // Así se lee en la app; en la base es "En parte".
                'texto': texto.replaceAll(
                  RegExp(r'\bparcial(es)?\b', caseSensitive: false),
                  'en parte',
                ),
                'solo': filtro.estatus,
                'cuantos': _tope,
              },
            )
            .timeout(const Duration(seconds: 10)))
        .cast();

Object _claveDe(String texto, Filtro filtro) =>
    texto.isEmpty && filtro == .todos ? ultimosFolios : (texto, filtro);

Future<Fila> _traerFolio(String folio) => Supabase.instance.client
    .rpc<Fila>('abrir_folio', params: {'folio_pedido': folio})
    .timeout(const Duration(seconds: 10));

Future<List<Fila>> _preciosPorCompletar(String folio) async =>
    (await Supabase.instance.client
            .rpc<List<dynamic>>(
              'precios_por_completar',
              params: {'folio_pedido': folio},
            )
            .timeout(const Duration(seconds: 10)))
        .cast();

Future<Cotizacion> _porModificar(String folio) async => Cotizacion.porModificar(
  await Supabase.instance.client
      .rpc<Fila>('folio_por_modificar', params: {'folio_pedido': folio})
      .timeout(const Duration(seconds: 10)),
);

/// Deja en uso otra versión. Deshacerlo regresa a la anterior.
Paso _pasoDeVersion(String folio, {required String de, required String a}) =>
    Paso(nombre: 'Versión en uso de $folio', () async {
      await usarVersion(folio, version: de, vigente: a);
      return _pasoDeVersion(folio, de: a, a: de);
    });

/// Un botón que tarda: mientras, no se vuelve a tocar. Si no se pudo, lo dice. [hacer] contesta lo que
/// sigue, ya sin esperar.
class _Boton extends StatefulWidget {
  const _Boton(
    this.texto, {
    super.key,
    this.estilo,
    required this.sinSenal,
    required this.hacer,
  });

  final String texto;
  final ButtonStyle? estilo;
  final String sinSenal;
  final Future<void> Function(NavigatorState, ScaffoldMessengerState) hacer;

  @override
  State<_Boton> createState() => _BotonState();
}

class _BotonState extends State<_Boton> {
  bool _esperando = false;

  Future<void> _tocar() async {
    final avisos = ScaffoldMessenger.of(context)..clearSnackBars();
    setState(() => _esperando = true);
    try {
      await widget.hacer(Navigator.of(context), avisos);
    } catch (error, pila) {
      debugPrint('${widget.texto}: $error\n$pila');
      if (!avisos.mounted) return;
      avisar(avisos, switch (error) {
        NoGuardado(sinRed: true) => widget.sinSenal,
        _ when sinConexion(error) => widget.sinSenal,
        NoGuardado(:final mensaje) => mensaje,
        PostgrestException(code: 'P0001', :final message) => message,
        _ => 'No se pudo. Intenta de nuevo.',
      });
    } finally {
      if (mounted) setState(() => _esperando = false);
    }
  }

  @override
  Widget build(BuildContext context) => TextButton(
    style: widget.estilo,
    onPressed: _esperando ? null : _tocar,
    child: Text(widget.texto),
  );
}

/// Pide algo a la base y lo muestra. Si falla, lo dice y deja reintentar. Con [clave], mientras
/// llega se ve lo que se tenía, y se pide otra vez cuando algo cambia. Sin ella se está capturando:
/// lo que llegue no lo mueve.
class Traer<T extends Object> extends StatefulWidget {
  const Traer({
    super.key,
    this.clave,
    required this.pedir,
    required this.mostrar,
  });

  final Object? clave;
  final Future<T> Function() pedir;
  final Widget Function(T) mostrar;

  @override
  State<Traer<T>> createState() => _TraerState<T>();
}

class _TraerState<T extends Object> extends State<Traer<T>> {
  late Future<T> _pedido = _pedir();

  /// Tapado por otra pantalla no gasta datos: se pide al volver a verse.
  bool _aLaVista = true;
  bool _atrasado = false;
  Timer? _otraVez;

  /// Con [callado], ya se dijo que no se pudo.
  Future<T> _pedir({bool callado = false}) async {
    _atrasado = false;
    _otraVez?.cancel();
    final clave = widget.clave;
    if (clave == null) return widget.pedir();
    try {
      return await foliosRecientes.traer(clave, widget.pedir);
    } catch (error) {
      final visto = foliosRecientes.leer<T>(clave);
      final sinPermiso = error is PostgrestException && error.code == '42501';
      if (visto == null || sinPermiso || !mounted) rethrow;
      debugPrint('Folios: $error');
      _otraVez?.cancel(); // La de otro pedido que falló a la vez.
      _otraVez = Timer(
        const Duration(seconds: 30),
        () => _recargar(callado: true),
      );
      if (callado) return visto;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(
              '${sinConexion(error) ? 'Sin conexión' : 'No se pudo actualizar'}. '
              'Es lo último que se vio.',
            ),
          ),
        );
      return visto;
    }
  }

  void _recargar({bool callado = false}) {
    if (!_aLaVista) {
      _atrasado = true;
      return;
    }
    setState(() {
      _pedido = _pedir(callado: callado);
    });
  }

  @override
  void initState() {
    super.initState();
    if (widget.clave != null) huboCambios.addListener(_recargar);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _aLaVista = TickerMode.valuesOf(context).enabled;
    if (_aLaVista && _atrasado) _pedido = _pedir();
  }

  @override
  void dispose() {
    huboCambios.removeListener(_recargar);
    _otraVez?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _pedido,
    initialData: foliosRecientes.leer<T>(widget.clave),
    builder: (_, respuesta) {
      // Al volver a pedir, lo anterior se queda a la vista hasta que llegue lo nuevo.
      if (respuesta.connectionState != ConnectionState.done &&
          !respuesta.hasData) {
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Align(
            alignment: Alignment.topCenter,
            child: CircularProgressIndicator(),
          ),
        );
      }
      if (respuesta.error case final error?) {
        debugPrint('Folios: $error\n${respuesta.stackTrace}');
        return Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Text(switch (error) {
                _ when sinConexion(error) => 'Sin conexión.',
                PostgrestException(:final code) =>
                  'No se pudo consultar. Error $code.',
                _ => 'No se pudo consultar.',
              }),
              TextButton(onPressed: _recargar, child: const Text('Reintentar')),
            ],
          ),
        );
      }
      return widget.mostrar(respuesta.requireData);
    },
  );
}

/// Los más nuevos, que se quedan en el equipo: la próxima vez se ven al momento.
Future<List<Fila>> _pedirUltimos() async {
  final quien = quienPide;
  final filas = await buscarFolios('');
  unawaited(recordarUltimos(filas, quien));
  return filas;
}

/// Los cinco más nuevos, para Inicio en escritorio.
class UltimosFolios extends StatelessWidget {
  const UltimosFolios({super.key, required this.alAbrir});

  final ValueChanged<String> alAbrir;

  @override
  Widget build(BuildContext context) => Traer(
    clave: ultimosFolios,
    // Los mismos que muestra Folios: al entrar ahí ya están, igual que el detalle de estos.
    pedir: () async {
      final quien = quienPide;
      final filas = await _pedirUltimos();
      if (quien == quienPide) unawaited(_adelantar(filas.take(3)));
      return filas;
    },
    mostrar: (filas) => _tabla(filas.take(5).toList(), alAbrir: alAbrir),
  );

  static Future<void> _adelantar(Iterable<Fila> filas) async {
    try {
      for (final fila in filas) {
        final folio = fila['folio'] as String;
        await foliosRecientes.leerOTraer(folio, () => _traerFolio(folio));
      }
    } catch (error) {
      debugPrint('Adelantar folios: $error'); // Al abrirlo se pide otra vez.
    }
  }
}

/// Busca un folio por número, empresa, obra, producto, fecha o estatus.
class Folios extends StatefulWidget {
  const Folios(this.copia, {super.key, this.abierto});

  final Copia copia;

  /// En escritorio, el que se ve al entrar.
  final String? abierto;

  @override
  State<Folios> createState() => _FoliosState();
}

class _FoliosState extends State<Folios> {
  final _busca = TextEditingController();
  Timer? _pausa;
  String _texto = '';

  /// La misma en la tabla y en el celular: al cambiar el ancho no se vuelve a pedir. Con otra
  /// búsqueda es otra lista: lo que llegue tarde de la anterior no se usa.
  GlobalKey _lista = GlobalKey();
  Filtro _filtro = .todos;
  late String? _elegido = widget.abierto;

  /// Junto a la tabla se cancela ahí mismo.
  bool _cancelando = false;

  @override
  void dispose() {
    _pausa?.cancel();
    _busca.dispose();
    super.dispose();
  }

  void _alEscribir(String valor) {
    _pausa?.cancel();
    _pausa = Timer(const Duration(milliseconds: 200), () {
      final texto = valor.trim();
      if (texto != _texto) _buscar(() => _texto = texto);
    });
  }

  /// Con otra búsqueda, el que estaba abierto quizá ya no está en la lista.
  void _buscar(VoidCallback cambio) => setState(() {
    cambio();
    _elegir(null);
    _lista = GlobalKey();
  });

  void _elegir(String? folio) {
    _elegido = folio;
    _cancelando = false;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    // En una ventana baja, el teclado no dejaría lugar ni para buscar: tapa la lista.
    resizeToAvoidBottomInset: false,
    appBar: barra(
      context,
      'Folios',
      acciones: [
        if (enEscritorio(context)) nuevaCotizacion(context, widget.copia),
      ],
    ),
    body: ConDetalle(
      tabla: enEscritorio(context) ? _tablaConFiltros() : _enCelular(),
      detalle: switch (_elegido) {
        final folio? => DetalleFolio(
          folio,
          key: ValueKey(folio),
          cancelando: _cancelando,
          alCancelar: (si) => setState(() => _cancelando = si),
        ),
        null => null,
      },
      alCerrar: () =>
          setState(() => _cancelando ? _cancelando = false : _elegir(null)),
    ),
  );

  Widget get _campo => CampoDeBusqueda(
    _busca,
    sugerencia: 'Folio, empresa, producto o fecha',
    alCambiar: _alEscribir,
  );

  Widget _filtros({bool chica = false}) => Segmentos(
    {for (final filtro in Filtro.values) filtro: filtro.nombre},
    elegida: _filtro,
    chica: chica,
    alElegir: (filtro) => _buscar(() => _filtro = filtro),
  );

  Widget _traer(Widget Function(List<Fila>) mostrar) => Traer(
    key: _lista,
    clave: _claveDe(_texto, _filtro),
    pedir: () => _claveDe(_texto, _filtro) == ultimosFolios
        ? _pedirUltimos()
        : buscarFolios(_texto, filtro: _filtro),
    mostrar: mostrar,
  );

  Widget _tablaConFiltros() {
    final reducida = _elegido != null;
    return Align(
      alignment: Alignment.topCenter,
      child: TarjetaConCabecera(
        // Siempre el mismo acomodo, para no perder el cursor al abrir un folio.
        cabecera: Wrap(
          alignment: WrapAlignment.spaceBetween,
          spacing: 12,
          runSpacing: 8,
          children: [
            SizedBox(
              width: reducida ? double.infinity : 400,
              child: _filtros(chica: reducida),
            ),
            SizedBox(width: reducida ? double.infinity : 260, child: _campo),
          ],
        ),
        child: _traer(
          (filas) => _tabla(
            filas,
            elegido: _elegido,
            alAbrir: (folio) =>
                setState(() => _elegir(folio == _elegido ? null : folio)),
          ),
        ),
      ),
    );
  }

  // Buscar se queda fijo: si se fuera con la lista, perdería lo escrito.
  Widget _enCelular() => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        _campo,
        _filtros(),
        Expanded(
          child: _traer(
            (filas) => _Desplazable(
              _Lista(
                filas,
                alAbrir: (folio) => Navigator.push(
                  context,
                  MaterialPageRoute<void>(builder: (_) => PantallaFolio(folio)),
                ),
              ),
            ),
          ),
        ),
      ],
    ),
  );
}

class _Desplazable extends StatelessWidget {
  const _Desplazable(this.contenido);

  final Widget contenido;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    // Lo que tape el teclado se alcanza subiendo la lista.
    padding: EdgeInsets.only(
      bottom: 28 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: contenido,
  );
}

const _soloCien = 'Solo se muestran $_tope. Busca para encontrar otro.';

List<Widget> _estatus(Fila fila) => [
  Etiqueta(fila['estatus'] as String),
  if (fila['falta_precio'] as bool) const Etiqueta('Falta precio'),
];

Widget _tabla(
  List<Fila> filas, {
  required ValueChanged<String> alAbrir,
  String? elegido,
}) => Tabla(
  columnas: [
    columna('Folio', 2, alReducir: true),
    columna('Fecha', 2),
    columna('Empresa', 4),
    columna('Obra', 4),
    columna('Estatus', 3, alReducir: true),
    columna('Total', 2, dinero: true),
  ],
  vacio: const Vacio('Sin folios'),
  elegida: elegido,
  alTocar: alAbrir,
  pie: filas.length == _tope ? _soloCien : null,
  filas: [
    for (final fila in filas)
      filaDeFolio(
        clave: fila['folio'] as String,
        titulo: fila['folio'] as String,
        fecha: fila['fecha'] as String,
        empresa: fila['empresa'] as String,
        obra: fila['obra'] as String?,
        estatus: _estatus(fila),
        ultimo: Dinero((fila['total'] as num).toDouble(), estilo: negrita),
      ),
  ],
);

/// Los folios en el celular.
class _Lista extends StatelessWidget {
  const _Lista(this.filas, {required this.alAbrir});

  final List<Fila> filas;
  final ValueChanged<String> alAbrir;

  @override
  Widget build(BuildContext context) => filas.isEmpty
      ? const Vacio('Sin folios')
      : Column(
          spacing: 12,
          children: [
            Renglones([for (final fila in filas) _tarjeta(context, fila)]),
            if (filas.length == _tope)
              Text(_soloCien, style: Theme.of(context).textTheme.bodySmall),
          ],
        );

  Widget _tarjeta(BuildContext context, Fila fila) => ListTile(
    title: Text('${fila['folio']} · ${fila['empresa']}', style: negrita),
    subtitle: Text([?fila['obra'], fila['fecha']].join(' · ')),
    trailing: AlFinal(_estatus(fila)),
    onTap: () => alAbrir(fila['folio'] as String),
  );
}

/// Una pantalla angosta que solo se consulta.
class _Consulta extends StatelessWidget {
  const _Consulta(this.titulo, this.contenido);

  final String titulo;
  final Widget contenido;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: barra(context, titulo),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: contenido,
        ),
      ),
    ),
  );
}

class PantallaFolio extends StatelessWidget {
  const PantallaFolio(this.folio, {super.key});

  final String folio;

  @override
  Widget build(BuildContext context) =>
      Scaffold(appBar: barra(context, folio), body: DetalleFolio(folio));
}

/// Estatus, productos, versiones, entregas y archivos de un folio.
class DetalleFolio extends StatelessWidget {
  const DetalleFolio(
    this.folio, {
    super.key,
    this.cancelando = false,
    this.alCancelar,
  });

  final String folio;
  final bool cancelando;

  /// Empieza o deja de cancelar piezas ahí mismo. Sin él, se abre otra pantalla.
  final ValueChanged<bool>? alCancelar;

  @override
  Widget build(BuildContext context) => Traer(
    clave: folio,
    pedir: () => _traerFolio(folio),
    mostrar: (datos) =>
        Detalle(datos, cancelando: cancelando, alCancelar: alCancelar),
  );
}

class Detalle extends StatelessWidget {
  const Detalle(
    this.datos, {
    super.key,
    this.cancelando = false,
    this.alCancelar,
  });

  final Fila datos;
  final bool cancelando;
  final ValueChanged<bool>? alCancelar;

  List<Fila> _lista(String nombre) => (datos[nombre] as List).cast();

  @override
  Widget build(BuildContext context) {
    final folio = datos['folio'] as String;
    final versiones = _lista('versiones');
    final entregas = _lista('entregas');
    final vigente = versiones.singleWhere((v) => v['vigente'] as bool);
    final (cotizacion, productos) = _enUso(datos);
    void abrir(String titulo, Widget contenido) => Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => _Consulta(titulo, contenido)),
    );

    /// Abre una pantalla que guarda.
    void cambiar(
      String titulo,
      Future<List<Fila>> Function(String) pedir,
      Widget Function(List<Fila>) mostrar,
    ) => abrir(
      '$folio · $titulo',
      Traer(pedir: () => pedir(folio), mostrar: mostrar),
    );

    final estatus = datos['estatus'] as String;
    final cuantos = productos.where((p) => p.bajo != 'Nota').length;
    final faltaPrecio = _lista('productos').any((p) => p['falta_precio']);
    final sePuedeCancelar = _lista('productos')
        .any((p) => const {'Pendiente', 'En parte'}.contains(p['estatus']));
    final utilidad = estatus == 'Cancelado'
        ? null
        : switch (cotizacion.utilidad) {
            final utilidad? => pesos(utilidad),
            null => 'Faltan costos',
          };
    void completar() => cambiar(
      'Precios',
      _preciosPorCompletar,
      (faltan) => _Precios(folio, faltan),
    );
    // Junto a la tabla, ahí mismo; si no, en otra pantalla.
    void porCancelar() => switch (alCancelar) {
      final aqui? when enEscritorio(context) => aqui(true),
      _ => abrir(
        'Cancelar piezas de $folio',
        Traer(
          clave: folio,
          pedir: () => _traerFolio(folio),
          mostrar: _Cancelar.new,
        ),
      ),
    };
    final cancelar = _Boton(
      'Cancelar',
      estilo: botonDeCancelar,
      sinSenal: 'Cancelar necesita señal',
      hacer: (_, _) async {
        await _traerFolio(folio); // Lo visto antes se abriría sin señal.
        if (context.mounted && (ModalRoute.isCurrentOf(context) ?? true)) {
          porCancelar();
        }
      },
    );
    final modificar = _Boton(
      'Modificar',
      sinSenal: 'Modificar necesita señal',
      hacer: (navegador, _) async {
        final cotizacion = await _porModificar(folio);
        // Si ya se abrió otra cosa, no se le pone encima.
        if (context.mounted && (ModalRoute.isCurrentOf(context) ?? true)) {
          unawaited(
            navegador.push(
              Cotizar.modificando(cotizacion, generar, ModalRoute.of(context)),
            ),
          );
        }
      },
    );
    final boton = estatus == 'Cancelado'
        ? _reactivar('Reactivar folio', _lista('cancelaciones'))
        : modificar;
    final ultima = entregas.lastOrNull;
    final recibio = datosDeEntrega(
      recibe: ultima?['recibe'] as String?,
      fecha: [?ultima?['fecha'], ?ultima?['hora']].join(' '),
      telefono: ultima?['telefono'] as String?,
      comentarios: ultima?['comentarios'] as String?,
    );

    final arriba = [
      [
        for (final (nombre, valor) in [
          ('Empresa', cotizacion.empresa),
          ('Obra', cotizacion.obra),
          ('Contacto', cotizacion.contacto),
          ('Teléfono', cotizacion.telefono),
          ('Correo', cotizacion.correo),
        ])
          if (valor.isNotEmpty) (nombre, valor),
      ],
      recibio,
    ];

    if (enEscritorio(context) && cancelando) {
      return ListaDeDetalle([
        CabezaDeDetalle(folio, estatus: [Etiqueta(estatus)]),
        FranjaDeDatos(arriba),
        _Cancelar(datos, alTerminar: () => alCancelar!(false)),
      ]);
    }
    if (enEscritorio(context)) {
      return DetalleEnHoja(
        titulo: folio,
        estatus: [Etiqueta(estatus)],
        acciones: [
          if (faltaPrecio)
            FilledButton(
              onPressed: completar,
              child: const Text('Completar precios'),
            ),
          boton,
          if (sePuedeCancelar) cancelar,
        ],
        datos: arriba,
        abiertas: false,
        secciones: [
          (
            titulo: 'Productos',
            tono: Tono.neutro,
            cuantos: cuantos,
            columnas: [
              cantidades,
              (nombre: 'Entregado', ancho: 104, dinero: false),
              columnaDeDinero('Precio'),
              columnaDeDinero('Importe'),
            ],
            renglones: [
              for (final p in productos)
                (
                  nombre: p.nombre,
                  bajo: p.bajo,
                  celdas: [
                    if (p.cantidad == null)
                      null
                    else
                      Text(escribirNumero(p.cantidad), style: numeros),
                    p.avance(enHoja: true),
                    if (p.faltaPrecio)
                      const Etiqueta('Falta precio')
                    else if (p.precio case final precio?)
                      Dinero(precio)
                    else
                      null,
                    if (p.importe case final importe?)
                      Dinero(importe, estilo: negrita)
                    else
                      null,
                  ],
                  tachado: p.cancelado,
                  elegido: false,
                  alTocar: null,
                ),
            ],
          ),
        ],
        totales: BarraDeTotales(cotizacion, utilidad: utilidad),
        grupos: _grupos(context, folio, versiones, entregas, abrir),
      );
    }
    final deVersiones = [
      if (versiones.length > 1)
        for (final version in versiones)
          ListTile(
            title: Text('Versión ${version['numero']}', style: negrita),
            subtitle: Text(version['fecha'] as String),
            trailing: version['vigente'] as bool
                ? const Etiqueta('En uso')
                : _usarEsta(version, vigente),
            onTap: () => _verVersion(abrir, folio, version),
          ),
    ];
    final deEntregas = [
      for (final (i, entrega) in entregas.indexed)
        ListTile(
          title: Text('Entrega ${i + 1}', style: negrita),
          subtitle: Text(_resumen(entrega)),
          onTap: () => _verEntrega(abrir, folio, i + 1, entrega),
        ),
    ];
    return ListaDeDetalle([
      FichaCompacta(
        titulo: cotizacion.empresa,
        lineas: [cotizacion.obra],
        bajo: [
          cotizacion.contacto,
          cotizacion.telefono,
          cotizacion.correo,
        ].where((dato) => dato.isNotEmpty).join(' · '),
        estatus: [Etiqueta(estatus)],
        datos: recibio,
      ),
      ListaCompacta(cuantosProductos(cuantos), abierta: false, [
        for (final p in productos)
          RenglonCompacto(
            p.nombre,
            cantidad: p.cantidad == null ? '' : escribirNumero(p.cantidad),
            marca: switch ([
              ?p.avance(conEntregas: entregas.isNotEmpty),
              if (p.faltaPrecio)
                faltaPrecioCompacto(context)
              else if (p.bajo case final bajo?)
                Text(bajo, style: Theme.of(context).textTheme.bodySmall),
            ]) {
              [] => null,
              [final una] => una,
              final varias => Wrap(spacing: 8, children: varias),
            },
            derecha: p.importe == null ? '' : pesos(p.importe!),
            tachado: p.cancelado,
          ),
      ], pie: SumasCompactas(cotizacion, utilidad: utilidad)),
      if (faltaPrecio)
        TextButton(
          onPressed: completar,
          child: const Text('Completar precios'),
        ),
      if (deVersiones.isNotEmpty) SeccionDeDetalle('Versiones', deVersiones),
      if (_cancelado case final cancelado when cancelado.isNotEmpty)
        SeccionDeDetalle('Cancelado', [
          for (final (titulo, detalle, boton) in cancelado)
            ListTile(
              title: Text(titulo, style: negrita),
              subtitle: Text(detalle),
              trailing: boton,
            ),
        ]),
      if (deEntregas.isNotEmpty) SeccionDeDetalle('Entregas', deEntregas),
      SeccionDeDetalle(
        'Archivos',
        _archivos(context, folio, vigente, entregas),
      ),
      boton,
      if (sePuedeCancelar) cancelar,
    ]);
  }

  /// Las regresa a pendientes.
  Widget _reactivar(
    String texto,
    List<Fila> cancelaciones, {
    ButtonStyle? estilo,
  }) {
    final folio = datos['folio'] as String;
    final claves = [for (final c in cancelaciones) c['clave'] as String];
    final piezas = [
      for (final c in cancelaciones)
        for (final Map p in c['productos'] as List)
          (partida: p['partida'] as String, cantidad: p['cantidad'] as num?),
    ];
    return _Boton(
      key: ValueKey(claves.join()),
      texto,
      estilo: estilo,
      sinSenal: 'Reactivar necesita señal',
      hacer: (_, avisos) async {
        await reactivar(folio, claves);
        avisarConDeshacer(
          avisos,
          datos['estatus'] == 'Cancelado' &&
                  claves.length == _lista('cancelaciones').length
              ? 'Folio reactivado'
              : _enPiezas(piezas.map((p) => p.cantidad), 'reactivada'),
          _deshacerReactivar(folio, piezas),
        );
      },
    );
  }

  /// Cada vez que se canceló: qué, cuántas piezas, quién y cuándo.
  List<(String, String, Widget)> get _cancelado => [
    for (final c in _lista('cancelaciones'))
      (
        [for (final Map p in c['productos'] as List) p['nombre']].join(', '),
        [
          _enPiezas([
            for (final Map p in c['productos'] as List) p['cantidad'] as num?,
          ]),
          ?c['quien'],
          c['fecha'],
        ].join(' · '),
        _reactivar('Reactivar', [c], estilo: botonSinFondo),
      ),
  ];

  /// Nulo si el folio está cancelado: primero se reactiva.
  Widget? _usarEsta(Fila version, Fila vigente) {
    if (datos['estatus'] == 'Cancelado') return null;
    final folio = datos['folio'] as String;
    final (de, a) = (vigente['clave'] as String, version['clave'] as String);
    return _Boton(
      key: ValueKey(a),
      'Usar esta',
      estilo: botonSinFondo,
      sinSenal: 'Cambiar de versión necesita señal',
      hacer: (_, avisos) async {
        await usarVersion(folio, version: a, vigente: de);
        avisarConDeshacer(
          avisos,
          'Versión ${version['numero']} en uso',
          _pasoDeVersion(folio, de: de, a: a),
        );
      },
    );
  }

  static String _resumen(Fila entrega) =>
      [?entrega['fecha'], ?entrega['recibe']].join(' · ');

  static void _verVersion(_Abrir abrir, String folio, Fila version) => abrir(
    '$folio · Versión ${version['numero']}',
    Resumen(Cotizacion.deBorrador(version)),
  );

  static void _verEntrega(
    _Abrir abrir,
    String folio,
    int numero,
    Fila entrega,
  ) => abrir('$folio · Entrega $numero', _Entrega(entrega));

  /// Con [enlace], solo ese texto; si no, un renglón.
  static ArchivoPdf _archivo(
    String titulo,
    String nombre,
    Object clave,
    Future<Uint8List> Function() pedir, {
    String detalle = '',
    String? enlace,
  }) => ArchivoPdf(
    key: ValueKey(
      clave,
    ), // El PDF ya abierto es de este archivo, no de su lugar.
    nombre: nombre,
    titulo: '$titulo.pdf',
    enlace: enlace,
    detalle: detalle,
    pedir: pedir,
    enLista: true,
  );

  static ArchivoPdf _guardado(
    String titulo,
    String nombre,
    Fila guardado, {
    String detalle = '',
    String? enlace,
  }) => _archivo(
    titulo,
    nombre,
    guardado['ruta'] as String,
    () async => descargarArchivo(guardado['ruta'] as String),
    detalle: detalle,
    enlace: enlace,
  );

  static String _nombre(String folio, Fila version) => nombreDeCotizacion(
    folio,
    (version['empresa'] as Map)['nombre'] as String,
    (version['obra'] as Map?)?['nombre'] as String?,
    anterior: version['vigente'] as bool ? null : version['numero'] as int,
  );

  /// El de la versión en uso se crea al abrirlo, si aún no existe.
  static ArchivoPdf _cotizacion(String folio, Fila vigente, {String? enlace}) =>
      _archivo(
        'Cotización',
        _nombre(folio, vigente),
        'cotizacion-${vigente['numero']}',
        () => pdfDeCotizacion(folio, vigente['numero'] as int),
        detalle: 'Versión ${vigente['numero']} · ${vigente['fecha']}',
        enlace: enlace,
      );

  /// El de la cotización, el comprobante o el final ya guardado.
  String _nombreDe(String folio, Fila guardado) {
    final versiones = _lista('versiones'); // De la última a la primera.
    final entregas = _lista('entregas');
    return switch (guardado['tipo']) {
      'cotizacion' => _nombre(
        folio,
        versiones.singleWhere((v) => v['numero'] == guardado['version']),
      ),
      'comprobante' => nombreDeComprobante(
        folio,
        entregas.indexWhere((e) => e['id'] == guardado['entrega']) + 1,
        completa:
            datos['estatus'] == 'Entregado' &&
            entregas.last['id'] == guardado['entrega'],
      ),
      _ => nombreDeFinal(
        folio,
        (versiones.singleWhere((v) => v['vigente'] as bool)['empresa']
                as Map)['nombre']
            as String,
        versiones.last['fecha'] as String,
      ),
    };
  }

  List<Fila> _guardados(String tipo) => [
    for (final a in _lista('archivos'))
      if (a['tipo'] == tipo) a,
  ];

  /// Por qué el PDF final todavía no está. Nulo si ya está o no toca.
  String? get _finalPorCrear =>
      datos['estatus'] != 'Entregado' || datos['final'] == null
      ? null
      : _lista('productos').any((p) => p['falta_precio'] as bool)
      ? 'Falta un precio'
      : datos['final'] == 'fallo'
      ? 'No se ha podido crear. Se intenta de nuevo solo.'
      : 'Creando…';

  /// Solo el último: los anteriores no llevan una entrega que llegó tarde.
  /// Si se reactivó algo, ya no es el final.
  Fila? get _final => datos['estatus'] == 'Entregado' && _finalPorCrear == null
      ? _guardados('final').lastOrNull
      : null;

  static Widget _actualizar() => IconButton(
    tooltip: 'Actualizar',
    icon: const Icon(Icons.refresh),
    onPressed: () => huboCambios.value++,
  );

  /// Al pie del folio, en escritorio.
  List<GrupoDeArchivos> _grupos(
    BuildContext context,
    String folio,
    List<Fila> versiones,
    List<Fila> entregas,
    _Abrir abrir,
  ) {
    final vigente = versiones.singleWhere((v) => v['vigente'] as bool);
    Fila? deVersion(Fila version) =>
        _guardados('cotizacion')
            .where((a) => a['version'] == version['numero'])
            .firstOrNull;
    final comprobantes = _guardados('comprobante');
    ArchivoPdf comprobante(Fila guardado, String titulo) => _guardado(
      titulo,
      _nombreDe(folio, guardado),
      guardado,
      enlace: 'Comprobante',
    );
    return [
      (
        titulo: 'Cotización',
        renglones: [
          for (final version in versiones)
            RenglonDeArchivo(
              'Versión ${version['numero']}',
              version['fecha'] as String,
              alTocar: () => _verVersion(abrir, folio, version),
              derecha: [
                if (version['vigente'] as bool) ...[
                  if (versiones.length > 1) const Etiqueta('En uso'),
                  _cotizacion(folio, version, enlace: 'PDF'),
                ] else ...[
                  ?_usarEsta(version, vigente),
                  if (deVersion(version) case final guardado?)
                    _guardado(
                      'Cotización versión ${version['numero']}',
                      _nombreDe(folio, guardado),
                      guardado,
                      enlace: 'PDF',
                    ),
                ],
              ],
            ),
        ],
      ),
      if (entregas.isNotEmpty || comprobantes.isNotEmpty)
        (
          titulo: 'Entregas',
          renglones: [
            for (final (i, entrega) in entregas.indexed)
              RenglonDeArchivo(
                'Entrega ${i + 1}',
                _resumen(entrega),
                alTocar: () => _verEntrega(abrir, folio, i + 1, entrega),
                derecha: [
                  for (final guardado in comprobantes)
                    if (guardado['entrega'] == entrega['id'])
                      comprobante(guardado, 'Comprobante ${i + 1}'),
                ],
              ),
            for (final guardado in comprobantes)
              if (!entregas.any((e) => e['id'] == guardado['entrega']))
                RenglonDeArchivo(
                  'Comprobante',
                  guardado['fecha'] as String,
                  derecha: [comprobante(guardado, 'Comprobante')],
                ),
          ],
        ),
      if (_cancelado case final cancelado when cancelado.isNotEmpty)
        (
          titulo: 'Cancelado',
          renglones: [
            for (final (titulo, detalle, boton) in cancelado)
              RenglonDeArchivo(titulo, detalle, derecha: [boton]),
          ],
        ),
      if (_final case final guardado?)
        (
          titulo: 'Documento final',
          renglones: [
            RenglonDeArchivo(
              'Final firmado',
              guardado['fecha'] as String,
              derecha: [
                _guardado(
                  'Final',
                  _nombreDe(folio, guardado),
                  guardado,
                  enlace: 'PDF',
                ),
              ],
            ),
          ],
        )
      else if (_finalPorCrear case final estado?)
        (
          titulo: 'Documento final',
          renglones: [
            RenglonDeArchivo('Final firmado', estado, derecha: [_actualizar()]),
          ],
        ),
    ];
  }

  /// En el celular.
  List<Widget> _archivos(
    BuildContext context,
    String folio,
    Fila vigente,
    List<Fila> entregas,
  ) => [
    _cotizacion(folio, vigente),
    for (final guardado in _lista('archivos'))
      if (switch (guardado['tipo']) {
        'cotizacion' => guardado['version'] != vigente['numero'],
        'final' => guardado == _final,
        _ => true,
      })
        _enRenglon(folio, guardado, entregas),
    if (_finalPorCrear case final estado?)
      ListTile(
        contentPadding: margenConBoton,
        leading: const Icon(Icons.description_outlined, color: textoSuave),
        title: const Text('Final.pdf', style: negrita),
        subtitle: Text(estado),
        trailing: _actualizar(),
      ),
  ];

  ArchivoPdf _enRenglon(String folio, Fila guardado, List<Fila> entregas) {
    final fecha = guardado['fecha'] as String;
    final entrega = entregas.indexWhere((e) => e['id'] == guardado['entrega']);
    final (titulo, detalle) = switch (guardado['tipo']) {
      'cotizacion' => ('Cotización versión ${guardado['version']}', fecha),
      'comprobante' when entrega >= 0 => (
        'Comprobante ${entrega + 1}',
        _resumen(entregas[entrega]),
      ),
      'comprobante' => ('Comprobante', fecha),
      _ => ('Final', fecha),
    };
    return _guardado(
      titulo,
      _nombreDe(folio, guardado),
      guardado,
      detalle: detalle,
    );
  }
}

/// La versión en uso, ya sin lo cancelado, y lo que va de cada producto: lo cotizado, en su orden, y al
/// final lo que se entregó y después se quitó de la cotización.
(Cotizacion, List<_Producto>) _enUso(Fila datos) {
  final cotizacion = Cotizacion.deBorrador(
    (datos['versiones'] as List).cast<Fila>().singleWhere(
      (v) => v['vigente'] as bool,
    ),
  );
  final porUnir = [...(datos['productos'] as List).cast<Fila>()];
  final productos = <_Producto>[];
  for (final renglon in cotizacion.renglones) {
    final iguales = porUnir.where(
      (p) => !renglon.esNota && p['nombre'] == renglon.nombre,
    );
    // El mismo producto puede estar dos veces: primero el de la misma cantidad.
    final suyo =
        iguales.where((p) => p['pedido'] == renglon.cantidad).firstOrNull ??
        iguales.firstOrNull;
    porUnir.remove(suyo);
    renglon.cancelado = min(
      (suyo?['cancelado'] as num? ?? 0).toDouble(),
      renglon.cantidad ?? 0,
    );
    productos.add(_Producto(renglon, suyo));
  }
  return (
    cotizacion,
    [...productos, for (final p in porUnir) _Producto(null, p)],
  );
}

/// Un producto o una nota de la cotización ([renglon]) y lo que va de su entrega ([entrega]).
class _Producto {
  const _Producto(this.renglon, this.entrega);

  final Renglon? renglon;
  final Fila? entrega;

  String get nombre => renglon?.nombre ?? entrega!['nombre'] as String;
  double? get cantidad =>
      renglon?.cantidad ??
      switch (entrega?['pedido']) {
        final num pedido when pedido > 0 => pedido.toDouble(),
        _ => null,
      };
  double? get precio => renglon?.precio;
  double? get importe => renglon?.partida.importe;
  bool get faltaPrecio => entrega?['falta_precio'] == true;
  bool get cancelado => entrega?['estatus'] == 'Cancelado';

  String? get bajo => renglon?.esNota == true
      ? 'Nota'
      : renglon == null && entrega!['pedido'] == 0
      ? 'Ya no está en la cotización'
      : null;

  Widget? avance({bool enHoja = false, bool conEntregas = false}) =>
      switch (entrega) {
        final p? => Avance(
          pedido: p['pedido'] as num?,
          entregado: p['entregado'] as num,
          cancelado: p['cancelado'] as num? ?? 0,
          estatus: p['estatus'] as String,
          enHoja: enHoja,
          conEntregas: conEntregas,
        ),
        null => null,
      };
}

class _Entrega extends StatelessWidget {
  const _Entrega(this.entrega);

  final Fila entrega;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 16,
    children: [
      Tarjeta([
        for (final (nombre, valor) in [
          ('Fecha', [?entrega['fecha'], ?entrega['hora']].join(' ')),
          ('Recibió', entrega['recibe']),
          ('Teléfono', entrega['telefono']),
          ('Comentarios', entrega['comentarios']),
        ])
          if (valor case final String valor when valor.isNotEmpty)
            Dato(nombre, valor),
      ]),
      ListaCompacta('Productos entregados', [
        for (final producto in (entrega['productos'] as List).cast<Fila>())
          RenglonCompacto(
            producto['nombre'] as String,
            derecha: switch (producto['cantidad']) {
              final num cantidad => escribirNumero(cantidad.toDouble()),
              _ => '',
            },
          ),
      ]),
    ],
  );
}

/// Una pantalla que guarda y regresa. Si no se pudo, se queda y lo dice.
mixin _Guarda<T extends StatefulWidget> on State<T> {
  bool _guardando = false;
  String? _error;

  Future<void> _guardar(
    Future<void> Function() enviar, {
    VoidCallback? seguir,
  }) async {
    final avisos = ScaffoldMessenger.of(context);
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await enviar();
      if (mounted) seguir == null ? Navigator.pop(context) : seguir();
    } on NoGuardado catch (error) {
      // Junto a la tabla se puede cerrar antes de saber: se dice donde esté.
      if (!mounted) return avisar(avisos, error.mensaje);
      setState(() {
        _guardando = false;
        _error = error.mensaje;
      });
    }
  }

  List<Widget> get _aviso => [
    if (_error case final error?)
      Text(error, style: const TextStyle(color: rojo)),
  ];

  Widget _contenido(BuildContext context);

  @override
  // Al guardar no se puede salir: hay que saber si quedó.
  Widget build(BuildContext context) =>
      NoSalir(mientras: _guardando, child: _contenido(context));

  @override
  void dispose() {
    cambios.olvidar(this);
    super.dispose();
  }
}

/// Los precios que faltan. Se guardan juntos los que se escriban.
class _Precios extends StatefulWidget {
  const _Precios(this.folio, this.faltan);

  final String folio;
  final List<Fila> faltan;

  @override
  State<_Precios> createState() => _PreciosState();
}

class _PreciosState extends State<_Precios> with _Guarda {
  Map<String, double> _precios = {};

  void _cambiar(String id, double? precio) {
    cambios.anotarValor(
      this,
      _precios,
      leer: () => _precios,
      poner: (precios) => setState(() => _precios = precios),
      campo: id,
    );
    setState(
      () => _precios = {
        for (final MapEntry(:key, :value) in _precios.entries)
          if (key != id) key: value,
        id: ?precio,
      },
    );
  }

  @override
  Widget _contenido(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      ConColumnas(
        child: Tarjeta([
          if (widget.faltan.isEmpty) const Text('Ya no falta ningún precio'),
          for (final {
                'id': String id,
                'nombre': String nombre,
                'cantidad': num? cantidad,
              }
              in widget.faltan)
            Row(
              spacing: 12,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(nombre),
                      if (cantidad != null)
                        Text(
                          '${escribirNumero(cantidad.toDouble())} pzas',
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                SizedBox(
                  width: 130,
                  child: CampoNumero(
                    'Precio de $nombre',
                    valor: _precios[id],
                    columna: 'Precio',
                    alCambiar: (precio) => _cambiar(id, precio),
                    decoracion: const InputDecoration(
                      hintText: 'Precio',
                      prefixText: r'$ ',
                    ),
                  ),
                ),
              ],
            ),
        ]),
      ),
      ..._aviso,
      FilledButton(
        onPressed: _guardando || _precios.isEmpty
            ? null
            : () => _guardar(() => completarPrecios(widget.folio, _precios)),
        child: Text(_guardando ? 'Guardando…' : 'Guardar precios'),
      ),
    ],
  );
}

/// Cuántas piezas; lo que se pidió sin cantidad cuenta como una.
String _enPiezas(Iterable<num?> cantidades, [String? que]) {
  final cuantas = cantidades.fold(0.0, (suma, n) => suma + (n ?? 1));
  final una = cuantas == 1;
  return [
    escribirNumero(cuantas),
    una ? 'pieza' : 'piezas',
    if (que != null) una ? que : '${que}s',
  ].join(' ');
}

Paso _deshacerCancelar(String folio, List<PiezasDe> piezas, String clave) =>
    Paso(nombre: 'Cancelación de $folio', () async {
      await reactivar(folio, [clave]);
      return _deshacerReactivar(folio, piezas);
    });

Paso _deshacerReactivar(String folio, List<PiezasDe> piezas) {
  final clave = nuevaClave(); // Una sola: repetirlo no cancela de más.
  return Paso(nombre: 'Cancelación de $folio', () async {
    await cancelar(folio, piezas, clave);
    return _deshacerCancelar(folio, piezas, clave);
  });
}

/// Lo que falta entregar de un folio, para cancelar unas piezas o todas.
class _Cancelar extends StatefulWidget {
  const _Cancelar(this.datos, {this.alTerminar});

  final Fila datos;

  /// Sin él, es una pantalla aparte y se cierra.
  final VoidCallback? alTerminar;

  @override
  State<_Cancelar> createState() => _CancelarState();
}

class _CancelarState extends State<_Cancelar> with _Guarda {
  /// Lo elegido, por partida. Nulo si está vacío o si se pidió sin cantidad.
  Map<String, double?> _elegidas = {};

  /// Lo que se mandó y quizá sí llegó, con lo que se veía: hasta que se cambie lo elegido se repite
  /// igual, para no cancelar de más.
  ({Fila datos, String clave})? _intento;

  Fila get _datos => _intento?.datos ?? widget.datos;
  List<Fila> get _pendientes => (_datos['pendientes'] as List).cast();
  static double? _falta(Fila p) => (p['falta'] as num?)?.toDouble();

  /// Si mientras tanto se entregó algo, no más de lo que queda.
  List<(Fila, double?)> get _porCancelar => [
    for (final p in _pendientes)
      if (_elegidas.containsKey(p['partida']))
        if (_falta(p) case final falta?)
          if (_elegidas[p['partida']] case final piezas? when piezas > 0)
            (p, min(piezas, falta))
          else
            ...const <(Fila, double?)>[]
        else
          (p, null),
  ];

  void _poner(Map<String, double?> elegidas, [String? campo]) {
    cambios.anotarValor(
      this,
      _elegidas,
      leer: () => _elegidas,
      poner: _elegir,
      campo: campo,
    );
    _elegir(elegidas);
  }

  void _elegir(Map<String, double?> elegidas) => setState(() {
    _elegidas = elegidas;
    _intento = null;
  });

  void _marcar(Fila p, bool si) => _poner({
    for (final MapEntry(:key, :value) in _elegidas.entries)
      if (key != p['partida']) key: value,
    if (si) p['partida'] as String: _falta(p),
  });

  void _cambiar(Fila p, double? piezas) {
    final id = p['partida'] as String;
    _poner({..._elegidas, id: piezas}, id);
  }

  void _todo() =>
      _poner({for (final p in _pendientes) p['partida'] as String: _falta(p)});

  Future<void> _enviar() async {
    final elegidas = _porCancelar;
    final folio = _datos['folio'] as String;
    final piezas = [
      for (final (p, cantidad) in elegidas)
        (partida: p['partida'] as String, cantidad: cantidad),
    ];
    final (datos: _, :clave) = _intento ??= (
      datos: widget.datos,
      clave: nuevaClave(),
    );
    final avisos = ScaffoldMessenger.of(context);
    await _guardar(seguir: widget.alTerminar, () async {
      try {
        await cancelar(folio, piezas, clave);
      } on NoGuardado catch (error) {
        // No se guardó: que se vea lo de ahora.
        if (!error.sinRed) _intento = null;
        rethrow;
      }
      avisarConDeshacer(
        avisos,
        [
          if (elegidas case [(final una, _)]) una['nombre'],
          _enPiezas(piezas.map((p) => p.cantidad), 'cancelada'),
        ].join(': '),
        _deshacerCancelar(folio, piezas, clave),
      );
    });
  }

  @override
  Widget _contenido(BuildContext context) {
    if (_pendientes.isEmpty) return const Text('Ya no falta entregar nada');
    final elegidas = _porCancelar;
    final (cotizacion, _) = _enUso(_datos);
    final antes = pesos(cotizacion.totales.total);
    final nuevo = pesos(
      cotizacion.totalesSin([
        for (final (p, cantidad) in elegidas)
          if ((cantidad, p['unitario']) case (
            final cantidad?,
            final num unitario,
          ))
            (cantidad: cantidad, precio: unitario.toDouble()),
      ]).total,
    );
    final boton = TextButton(
      style: botonDeCancelar,
      onPressed: _guardando || elegidas.isEmpty ? null : _enviar,
      child: Text(
        _guardando
            ? 'Cancelando…'
            : elegidas.isEmpty
            ? 'Elige qué cancelar'
            : 'Cancelar ${_enPiezas(elegidas.map((e) => e.$2))}',
      ),
    );
    return AbsorbPointer(
      absorbing: _guardando,
      child: enEscritorio(context)
          ? _enHoja(context, antes, nuevo, boton)
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                Titulo('Pendientes', accion: 'Marcar todo', alTocar: _todo),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (final p in _pendientes)
                        ElegirPiezas(
                          key: ValueKey(p['partida']),
                          p['nombre'] as String,
                          falta: _falta(p),
                          marcado: _elegidas.containsKey(p['partida']),
                          piezas: _elegidas[p['partida']],
                          alMarcar: (si) => _marcar(p, si),
                          alCambiar: (piezas) => _cambiar(p, piezas),
                        ),
                    ],
                  ),
                ),
                Tarjeta([
                  Dato('Total actual', antes),
                  const Divider(),
                  Total(nuevo, nombre: 'Total nuevo'),
                ]),
                ..._aviso,
                boton,
              ],
            ),
    );
  }

  Widget _enHoja(
    BuildContext context,
    String antes,
    String nuevo,
    Widget boton,
  ) {
    const columnas = <ColumnaDeHoja>[
      (nombre: 'Pendiente', ancho: 104, dinero: false),
      (nombre: 'Cancelar', ancho: 110, dinero: false),
    ];
    final chica = letraDeCelda(context);
    Widget total(String nombre, String cuanto, TextStyle estilo) => Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(nombre, style: chica),
        Text(cuanto, style: estilo),
      ],
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Cancelar piezas',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                TextButton(
                  onPressed: _todo,
                  child: const Text('Todo lo pendiente'),
                ),
              ],
            ),
          ),
          FilaDeHoja.encabezado(columnas, const Text('Producto')),
          ConColumnas(
            child: CamposBajos(
              enHoja: true,
              child: Column(
                children: [
                  for (final (i, p) in _pendientes.indexed)
                    FilaDeHoja(
                      key: ValueKey(p['partida']),
                      numero: i + 1,
                      columnas: columnas,
                      producto: Text(p['nombre'] as String),
                      celdas: [
                        Text(escribirNumero(_falta(p)), style: numeros),
                        if (_falta(p) case final falta?)
                          CampoNumero(
                            'Piezas a cancelar',
                            valor: _elegidas[p['partida']],
                            maximo: falta,
                            alineado: TextAlign.center,
                            decoracion: const InputDecoration(
                              hintText: '0',
                              filled: true,
                              fillColor: grisClaro,
                            ),
                            alCambiar: (piezas) => _cambiar(p, piezas),
                          )
                        else
                          Checkbox(
                            value: _elegidas.containsKey(p['partida']),
                            onChanged: (si) => _marcar(p, si!),
                          ),
                      ],
                    ),
                ],
              ),
            ),
          ),
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
            color: const Color(0xFFEFF6F8),
            child: Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 26,
              runSpacing: 8,
              children: [
                ..._aviso,
                total('Total actual', antes, numeros),
                total(
                  'Total nuevo',
                  nuevo,
                  estiloTotal(context).copyWith(fontSize: 18, height: 22 / 18),
                ),
                boton,
              ],
            ),
          ),
        ],
      ),
    );
  }
}
