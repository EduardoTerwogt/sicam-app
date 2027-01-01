import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/widgets.dart' hide Table;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../administracion/acceso.dart';
import '../archivos.dart';
import '../recientes.dart';
import 'envio.dart';
import 'renta.dart';

/// La base del celular. Al operador nunca le llega un precio de venta: el servidor no lo manda. Con
/// acceso total guarda además el catálogo y las cotizaciones por enviar.
// ponytail: los folios se leen todos al abrir; con 6,000 tarda unos 0.3 s. Si llega a pesar, que cada
// pantalla consulte solo los suyos.
class BaseLocal extends GeneratedDatabase {
  BaseLocal([QueryExecutor? donde])
    : super(
        donde ??
            driftDatabase(
              name: 'sicam',
              native: DriftNativeOptions(
                databaseDirectory: getApplicationSupportDirectory,
                // Si está ocupada, espera en vez de fallar.
                // Lo que se borra no queda en el archivo.
                setup: (base) => base
                  ..execute('pragma busy_timeout = 5000')
                  ..execute('pragma secure_delete = on'),
              ),
            ),
      );

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  int get schemaVersion => 6;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) => _crearTablas(),
    onUpgrade: (_, _, _) => _crearTablas(),
  );

  Future<void> _crearTablas() async {
    // Un solo renglón: lo último que mandó el servidor, menos los folios.
    await customStatement(
      'create table if not exists copia (id integer primary key check (id = 1), '
      'datos text not null, recibida_en integer not null)',
    );
    // Uno por renglón, para escribir solo los que cambian.
    await customStatement(
      'create table if not exists folios_copia (id text primary key, datos text not null)',
    );
    // Lo que se está capturando: un renglón con lo escrito y uno por foto.
    await customStatement(
      'create table if not exists borradores (de text not null, parte text not null, '
      'contenido blob not null, primary key (de, parte))',
    );
    // Lo que falta mandar, en orden. Sus archivos van en "borradores", con su clave.
    await customStatement(
      'create table if not exists envios (lugar integer primary key autoincrement, '
      'clave text not null unique, de text not null, funcion text not null, datos text not null)',
    );
    // Se quedan aquí para compartirlos otra vez sin señal.
    // ponytail: no se borran; son pocos y de cerca de 1 MB. Quitar los viejos si llegan a pesar.
    await customStatement(
      'create table if not exists comprobantes (ruta text primary key, pdf blob not null)',
    );
    // Un solo renglón: lo que se necesita para cotizar sin señal, de quien está dentro.
    await customStatement(
      'create table if not exists catalogo (id integer primary key check (id = 1), '
      'de text not null, datos text not null)',
    );
  }

  Future<(Map<String, dynamic>, DateTime)?> leerCopia() async {
    final fila = await customSelect('select datos, recibida_en from copia')
        .getSingleOrNull();
    if (fila == null) return null;
    final datos =
        jsonDecode(fila.read<String>('datos')) as Map<String, dynamic>;
    final cuando = DateTime.fromMillisecondsSinceEpoch(
      fila.read<int>('recibida_en'),
    );
    // La versión anterior de la app los guardaba ahí mismo: se pasan a su tabla.
    if (datos.containsKey('folios')) {
      await guardarCopia(datos, cuando);
    } else {
      final folios = await customSelect('select datos from folios_copia').get();
      datos['folios'] = jsonDecode(
        '[${folios.map((f) => f.read<String>('datos')).join(',')}]',
      );
    }
    return (datos, cuando);
  }

  /// Sin [datos], siguen iguales y solo cambia la hora. Con [folios], de los guardados solo cambian
  /// esos; sin ellos, se reemplazan todos.
  Future<void> guardarCopia(
    Map<String, dynamic>? datos,
    DateTime recibida, {
    List<Map<String, dynamic>>? folios,
  }) async {
    final hora = recibida.millisecondsSinceEpoch;
    if (datos == null) {
      return customStatement('update copia set recibida_en = ?', [hora]);
    }
    await batch((lote) {
      lote.customStatement('insert or replace into copia values (1, ?, ?)', [
        jsonEncode({...datos}..remove('folios')),
        hora,
      ]);
      if (folios == null) lote.customStatement('delete from folios_copia');
      for (final folio in folios ?? (datos['folios'] as List).cast<Map>()) {
        _sigue(folio)
            ? lote.customStatement(
                'insert or replace into folios_copia values (?, ?)',
                [folio['id'], jsonEncode(folio)],
              )
            : lote.customStatement('delete from folios_copia where id = ?', [
                folio['id'],
              ]);
      }
    });
  }

  Future<Map<String, dynamic>?> leerCatalogo(String de) async {
    final fila = await customSelect(
      'select datos from catalogo where de = ?',
      variables: [Variable(de)],
    ).getSingleOrNull();
    return fila == null
        ? null
        : jsonDecode(fila.read<String>('datos')) as Map<String, dynamic>;
  }

  Future<void> guardarCatalogo(String de, Map<String, dynamic> datos) =>
      customStatement('insert or replace into catalogo values (1, ?, ?)', [
        de,
        jsonEncode(datos),
      ]);

  Future<void> borrarCatalogo() => customStatement('delete from catalogo');

  Future<Map<String, Uint8List>> leerBorrador(String de) async => {
    for (final fila in await customSelect(
      'select parte, contenido from borradores where de = ?',
      variables: [Variable(de)],
    ).get())
      fila.read<String>('parte'): fila.read<Uint8List>('contenido'),
  };

  Future<void> guardarBorrador(String de, String parte, Uint8List contenido) =>
      customStatement('insert or replace into borradores values (?, ?, ?)', [
        de,
        parte,
        contenido,
      ]);

  Future<void> quitarBorrador(String de) =>
      customStatement('delete from borradores where de = ?', [de]);

  Future<void> quitarParte(String de, String parte) => customStatement(
    'delete from borradores where de = ? and parte = ?',
    [de, parte],
  );

  /// Guarda todo o nada. Lo capturado en [borrador] ya no se necesita.
  Future<void> encolar(Envio envio, {required String de, String? borrador}) =>
      transaction(() async {
        await customStatement(
          'insert into envios (clave, de, funcion, datos) values (?, ?, ?, ?)',
          [envio.clave, de, envio.funcion, jsonEncode(envio.datos)],
        );
        for (final MapEntry(key: ruta, value: contenido)
            in envio.archivos.entries) {
          await guardarBorrador(envio.clave, ruta, contenido);
          if (esComprobante(ruta)) await guardarComprobante(ruta, contenido);
        }
        if (borrador != null) await quitarBorrador(borrador);
      });

  Future<void> guardarComprobante(String ruta, Uint8List pdf) =>
      customStatement('insert or replace into comprobantes values (?, ?)', [
        ruta,
        pdf,
      ]);

  Future<Uint8List?> leerComprobante(String ruta) async => (await customSelect(
    'select pdf from comprobantes where ruta = ?',
    variables: [Variable(ruta)],
  ).getSingleOrNull())?.read<Uint8List>('pdf');

  /// Cada uno con quien lo hizo.
  Future<List<(String, Envio)>> leerEnvios() async => [
    for (final fila in await customSelect(
      'select * from envios order by lugar',
    ).get())
      (
        fila.read<String>('de'),
        Envio(
          clave: fila.read<String>('clave'),
          funcion: fila.read<String>('funcion'),
          datos: jsonDecode(fila.read<String>('datos')) as Map<String, dynamic>,
        ),
      ),
  ];

  Future<(String, Uint8List)?> siguienteArchivo(String clave) async {
    final fila = await customSelect(
      'select parte, contenido from borradores where de = ? order by parte limit 1',
      variables: [Variable(clave)],
    ).getSingleOrNull();
    return fila == null
        ? null
        : (fila.read<String>('parte'), fila.read<Uint8List>('contenido'));
  }

  Future<void> quitarArchivo(String clave, String ruta) => customStatement(
    'delete from borradores where de = ? and parte = ?',
    [clave, ruta],
  );

  Future<void> quitarEnvio(String clave) =>
      customStatement('delete from envios where clave = ?', [clave]);
}

/// Lo cancelado llega sin productos: se quita.
bool _sigue(Map folio) => folio['partidas'] != null;

/// Una sola abierta por equipo.
final baseLocal = BaseLocal();

/// Los 6 decimales quitan el error de los decimales binarios: 0.3 - 0.1 da 0.2.
num sinResiduo(num valor) => num.parse(valor.toStringAsFixed(6));

/// Un producto de un folio y lo que falta de él.
class Partida {
  Partida(Map<String, dynamic> datos)
    : id = datos['id'] as String,
      descripcion = datos['descripcion'] as String,
      pedido = datos['pedido'] as num?,
      entregado = datos['entregado'] as num? ?? 0,
      cancelado = datos['cancelado'] as num? ?? 0,
      falta = datos['falta'] as num?,
      conEntrega = datos['con_entrega'] as bool? ?? false,
      pendiente = datos['pendiente'] as bool,
      conCosto = datos['con_costo'] == true;

  final String id;
  final String descripcion;

  /// Nulo si se pidió sin cantidad, igual que [falta].
  final num? pedido;
  final num entregado;
  final num cancelado;
  final num? falta;
  final bool conEntrega;
  final bool pendiente;
  final bool conCosto;

  /// Igual que en `consultar_folio`.
  String get estatus => pendiente
      ? (conEntrega ? 'En parte' : 'Pendiente')
      : (conEntrega ? 'Entregado' : 'Cancelado');
}

/// Una entrega ya registrada, con la ruta de su comprobante si lo tiene.
class EntregaHecha {
  EntregaHecha(Map<String, dynamic> datos)
    : id = datos['id'] as String,
      fecha = DateTime.tryParse(datos['fecha'] as String? ?? '')?.toLocal(),
      recibe = datos['recibe'] as String?,
      telefono = datos['telefono'] as String?,
      comentarios = datos['comentarios'] as String?,
      comprobante = datos['comprobante'] as String?;

  final String id;
  final DateTime? fecha;
  final String? recibe;
  final String? telefono;
  final String? comentarios;
  final String? comprobante;
}

class Folio {
  Folio(Map<String, dynamic> datos)
    : id = datos['id'] as String,
      folio = datos['folio'] as String,
      estatus = datos['estatus'] as String,
      empresa = datos['empresa'] as String,
      obra = datos['obra'] as String?,
      contacto = datos['contacto'] as String?,
      telefono = datos['telefono'] as String?,
      partidas = [
        for (final p in datos['partidas'] as List)
          Partida(p as Map<String, dynamic>),
      ],
      entregas = [
        for (final e in datos['entregas'] as List)
          EntregaHecha(e as Map<String, dynamic>),
      ];

  final String id;
  final String folio;
  final String estatus;
  final String empresa;
  final String? obra;
  final String? contacto;
  final String? telefono;
  final List<Partida> partidas;

  /// De la primera a la última.
  final List<EntregaHecha> entregas;

  List<Partida> get pendientes => partidas.where((p) => p.pendiente).toList();
  List<Partida> get sinCosto =>
      partidas.where((p) => p.conEntrega && !p.conCosto).toList();
}

/// Dos personas entregaron lo mismo.
typedef Repetida = ({String id, String folio, String detalle});

Future<Map<String, dynamic>?> _pedirAlServidor(String? huella) => Supabase
    .instance
    .client
    .rpc<Map<String, dynamic>?>(
      'cambios_sin_senal',
      params: {'conocida': huella},
    )
    .timeout(const Duration(seconds: 15));

/// Lo guardado en el celular para trabajar sin señal: se muestra al momento y se cambia por
/// lo del servidor al abrir, al guardar algo, cada 30 segundos, al volver a la app y al volver
/// la señal. También manda lo que falte enviar.
class Copia extends ChangeNotifier {
  Copia({
    required this.usuario,
    this.cotiza = true,
    BaseLocal? base,
    this.pedir = _pedirAlServidor,
    this.subir = subirArchivo,
    this.registrar = registrarEnvio,
    this.reportar = reportarEnvio,
    this.descargar = descargarArchivo,
  }) : base = base ?? baseLocal {
    _vida = AppLifecycleListener(onShow: _volver, onHide: _pausar);
    seGuardo.addListener(actualizarDeNuevo);
    _abrir();
  }

  static const _siFalla = Duration(seconds: 10);
  static const _siLlega = Duration(minutes: 5);

  /// Para ver lo que se hizo en otro equipo. Si nada cambió, la respuesta va vacía.
  static const _revisar = Duration(seconds: 30);
  static const _actualizando = 'Actualizando';
  static const _sinSenal = 'Sin señal';

  /// Quien está dentro: solo se manda lo suyo, para que quede a su nombre.
  final String usuario;

  /// Con acceso total. Si se le quitó, sus cotizaciones por enviar llevan precios: no se ven ni se mandan.
  final bool cotiza;
  final BaseLocal base;

  /// Recibe la huella de lo que ya se tiene; regresa nulo si no ha cambiado. Con `parcial`, solo
  /// trae los folios que cambiaron, y con `siguen` falta pedir más.
  final Future<Map<String, dynamic>?> Function(String? huella) pedir;
  final Future<void> Function(String ruta, Uint8List contenido) subir;

  /// Regresa lo que contestó la base; de una cotización, su folio.
  final Future<Object?> Function(Envio) registrar;
  final Future<void> Function(Envio, String? motivo) reportar;
  final Future<Uint8List> Function(String ruta) descargar;
  late final AppLifecycleListener _vida;
  Timer? _siguiente;
  Timer? _siguienteEnvio;
  Future<void>? _enCurso;
  bool _oculta = false;
  bool _cerrada = false;

  String? _huella;

  /// Lo que se está mostrando.
  Map<String, dynamic>? _datos;

  /// Lo guardado en el equipo es [_datos]: basta escribir lo que cambie. Si no, se escribe todo.
  bool _guardado = false;

  /// Lo que ha llegado mientras faltan partes. No se muestra ni se guarda: parecería que es todo.
  Map<String, dynamic>? _porCompletar;

  /// Lo que quizá no venga en lo que manda el servidor, por su clave y en orden.
  final Map<String, Envio> _recientes = {};

  /// De [_recientes], los que ya llegaron: lo que se pida después los trae.
  final Set<String> _llegaron = {};

  /// Lo que falta enviar, en orden.
  List<Envio> porEnviar = [];
  bool enviando = false;
  bool _colaLeida = false;

  /// Cuántos dejó otra persona en este celular.
  int deOtros = 0;

  /// Las que nadie ha atendido.
  List<Repetida> repetidas = [];

  /// El equipo entregado en renta.
  List<Renta> rentas = [];

  /// Lo pendiente y lo entregado. Nulo si todavía no hay nada guardado.
  List<Folio>? folios;
  DateTime? recibida;

  /// Los del servidor y los que se acaban de escribir.
  Set<String> get proveedores => {
    for (final Map p in _datos?['proveedores'] as List? ?? const [])
      p['nombre'] as String,
    for (final envio in _recientes.values)
      if (envio.datos['proveedor'] case final String nuevo) nuevo.trim(),
  };

  /// El último cambio que se hizo aquí de cada producto: el que se puede deshacer.
  final Map<(String, String), String> _ultimos = {};
  String? ultimoCambio(String funcion, String partida) =>
      _ultimos[(funcion, partida)];

  /// Qué hacer si no se pudo deshacer algo porque otra persona lo cambió después.
  void Function(String motivo)? alRechazar;

  /// Llegaron cotizaciones hechas sin señal: ya tienen estos folios.
  void Function(List<String> folios)? alGenerar;

  /// Lo que se ve trae algo que el servidor no aceptó: se pide completo.
  bool _pedirTodo = false;

  bool get sinSenal => aviso == _sinSenal;

  /// Por qué lo que se ve puede no ser lo último. Nulo si el servidor ya lo confirmó.
  String? aviso;

  Future<void> _abrir() async {
    try {
      await _leerCola();
      if (await base.leerCopia() case (final datos, final cuando)?) {
        _guardado = true;
        aviso = _actualizando;
        _descontar(datos);
        _mostrar(datos, cuando);
      }
    } catch (error, pila) {
      // Se sigue con lo del servidor, que la reemplaza.
      debugPrint('Leer la copia: $error\n$pila');
    }
    await actualizar();
  }

  /// Sin esto no se muestra nada nuevo: se ofrecería otra vez lo que ya se entregó.
  Future<void> _leerCola() async {
    if (_colaLeida) return;
    final envios = await base.leerEnvios();
    if (_colaLeida) return;
    _colaLeida = true;
    for (final (de, envio) in envios) {
      if (_recientes.containsKey(envio.clave)) continue; // Se acaba de encolar.
      _recientes[envio.clave] = envio;
      // Lo de otra persona no se manda, pero en este celular ya se entregó.
      if (de == usuario && (cotiza || !envio.esCotizacion)) {
        porEnviar.add(envio);
      } else {
        deOtros++;
      }
    }
    unawaited(enviar());
  }

  /// Si ya se está actualizando, espera a esa misma vez.
  Future<void> actualizar() =>
      _enCurso ??= _actualizar().whenComplete(() => _enCurso = null);

  /// Después de cambiar algo: lo que ya venía en camino no lo trae.
  Future<void> actualizarDeNuevo() async {
    await _enCurso;
    if (!_cerrada) await actualizar();
  }

  Future<void> _actualizar() async {
    if (_cerrada) return; // Ya salió: no se pide sin sesión.
    _siguiente?.cancel();
    var llego = false;
    String? falla;
    final todo = _pedirTodo;
    if (todo) _porCompletar = null;
    try {
      falla = 'No se pudo leer lo guardado en este equipo';
      await _leerCola();
      falla = null;
      final antes = {..._llegaron};
      for (var sigue = true; sigue;) {
        final datos = await pedir(
          _porCompletar?['huella'] as String? ??
              (todo && !llego ? null : _huella),
        );
        if (_cerrada) return; // Otra ya guarda lo suyo.
        if (!llego) {
          _llegaron.removeAll(antes);
          _recientes.removeWhere(
            (clave, e) =>
                antes.contains(clave) && e.funcion != 'guardar_entrega',
          );
        }
        llego = true;
        if (todo) _pedirTodo = false;
        if ((_datos?['permiso'], datos?['permiso'])
            case (final String antes, final String ahora) when antes != ahora) {
          cambioElPermiso.value++;
        }
        // Quien administra pidió mandarlos otra vez.
        final reintentos = datos?['reintentos'] as List? ?? const [];
        if (porEnviar.any((e) => reintentos.contains(e.clave))) {
          unawaited(enviar());
        }
        sigue = datos?['siguen'] == true;
        final enPartes = sigue || _porCompletar != null;
        final nuevos = datos == null ? null : _sumar(datos);
        _porCompletar = sigue ? datos : null;
        if (sigue) continue;
        final ahora = recibida = DateTime.now();
        if (datos != null) {
          _descontar(datos); // Lo que se entregó mientras llegaba.
          _mostrar(datos, ahora);
          busquedasRecientes.vaciar(); // Quizá cambió un precio o un cliente.
          huboCambios.value++;
        }
        try {
          await _guardar(datos, ahora, enPartes ? null : nuevos);
        } catch (error, pila) {
          debugPrint('Guardar la copia: $error\n$pila');
          falla = 'No se pudo guardar en este equipo';
        }
      }
    } catch (error, pila) {
      debugPrint('Actualizar la copia: $error\n$pila');
      if (error case PostgrestException(code: '42501')) cambioElPermiso.value++;
      falla ??= switch (error) {
        _ when sinConexion(error) => _sinSenal,
        PostgrestException(code: '42501', :final message) => message,
        _ => 'No se pudo actualizar',
      };
    }
    // Si no quedó guardado, la próxima vez se pide todo.
    if (llego && falla != null) _huella = null;
    if (_cerrada) return;
    // Lo que llegó ya se mostró: si nada cambió, no se redibuja.
    if (aviso != falla) {
      aviso = falla;
      notifyListeners();
    }
    if (!_oculta) _siguiente = Timer(llego ? _revisar : _siFalla, actualizar);
  }

  Future<void> _guardar(
    Map<String, dynamic>? datos,
    DateTime cuando,
    List<Map<String, dynamic>>? folios,
  ) async {
    final completa = !_guardado;
    _guardado = false; // Hasta que termine bien.
    await base.guardarCopia(
      datos ?? (completa ? _datos : null),
      cuando,
      folios: completa ? null : folios,
    );
    _guardado = true;
  }

  /// Completa [datos] con los folios que ya se tenían. Regresa solo los que llegaron, o nulo si
  /// los reemplazan todos.
  List<Map<String, dynamic>>? _sumar(Map<String, dynamic> datos) {
    _descontar(datos, delServidor: true);
    final anteriores = _porCompletar ?? _datos;
    if (datos['parcial'] != true || anteriores == null) return null;
    // Lo que no viene, como los proveedores, sigue igual.
    for (final MapEntry(:key, :value) in anteriores.entries) {
      datos.putIfAbsent(key, () => value);
    }
    final nuevos = (datos['folios'] as List).cast<Map<String, dynamic>>();
    final cambiaron = {for (final folio in nuevos) folio['id']};
    datos['folios'] = [
      ...nuevos.where(_sigue),
      for (final Map<String, dynamic> folio in anteriores['folios'] as List)
        if (!cambiaron.contains(folio['id'])) folio,
    ];
    return nuevos;
  }

  /// El de este celular o, si se hizo en otro, el del servidor, que se guarda para después.
  Future<Uint8List> comprobante(String ruta) async {
    if (await base.leerComprobante(ruta) case final guardado?) return guardado;
    final pdf = await descargar(ruta);
    try {
      await base.guardarComprobante(ruta, pdf);
    } catch (error, pila) {
      // Se puede ver aunque no quede guardado.
      debugPrint('Guardar comprobante: $error\n$pila');
    }
    return pdf;
  }

  /// Guarda [envio] en el celular y lo manda en cuanto se pueda. Si falla, no quedó guardado.
  Future<void> encolar(Envio envio, {String? borrador}) async {
    await base.encolar(envio, de: usuario, borrador: borrador);
    // Sin los archivos: ya están en el celular.
    final guardado = Envio(
      clave: envio.clave,
      funcion: envio.funcion,
      datos: envio.datos,
    );
    porEnviar.add(guardado);
    _recientes[envio.clave] = guardado;
    if (envio.datos['partida'] case final String partida) {
      _ultimos[(envio.funcion, partida)] = envio.clave;
    }
    // Se cuenta sin esperar al servidor, para no ofrecer otra vez lo mismo.
    try {
      if ((_datos, recibida) case (final datos?, final cuando?)) {
        _descontar(datos);
        _mostrar(datos, cuando);
        await _guardar(datos, cuando, [
          for (final Map<String, dynamic> folio in datos['folios'] as List)
            if (folio['folio'] == envio.datos['folio']) folio,
        ]);
      }
    } catch (error, pila) {
      // Lo que mande el servidor la reemplaza.
      debugPrint('Contar envío: $error\n$pila');
    }
    unawaited(enviar());
  }

  /// La quita de la cola para corregirla. Falso si se está enviando.
  Future<bool> retirar(Envio envio) async {
    if (enviando) return false;
    porEnviar.remove(envio);
    _recientes.remove(envio.clave);
    notifyListeners();
    await base.quitarEnvio(envio.clave);
    reportar(envio, null).ignore(); // Ya no es un envío con error.
    return true;
  }

  /// Manda lo que falte, en orden. Sin señal se detiene; lo que el servidor no acepta se
  /// queda, con su motivo, y se sigue con lo demás.
  Future<void> enviar() async {
    if (enviando || porEnviar.isEmpty || _cerrada) return;
    _siguienteEnvio?.cancel();
    enviando = true;
    notifyListeners();
    var llegaron = false;
    final generados = <String>[];
    var sinRed = false;
    var i = 0; // Lo que se agregue mientras tanto queda al final.
    while (!_cerrada && !sinRed && i < porEnviar.length) {
      final envio = porEnviar[i];
      // No se deshace algo que todavía no llega.
      if (porEnviar.any((e) => e.clave == envio.datos['vigente'])) {
        i++;
        continue;
      }
      try {
        try {
          final (llego, respuesta) = await _enviar(envio);
          if (!llego) break;
          if (envio.esCotizacion) generados.add(respuesta! as String);
        } on PostgrestException catch (error) {
          // No se enviará: que tampoco quede como error. Sin señal, se intenta después.
          if (error.code == 'SIC02') {
            try {
              await reportar(envio, null);
            } catch (otro, pila) {
              debugPrint('Reportar envío: $otro\n$pila');
              if (sinConexion(otro)) rethrow;
            }
          }
          rethrow;
        }
        porEnviar.removeAt(i);
        _llegaron.add(envio.clave);
        llegaron = true;
      } catch (error, pila) {
        if (error case PostgrestException(code: 'SIC02', :final message)) {
          // Vale lo que guardó la otra persona: no se insiste. Si no se pudo quitar del equipo, se quita
          // la próxima vez.
          base.quitarEnvio(envio.clave).ignore();
          porEnviar.removeAt(i);
          _recientes.remove(envio.clave);
          _pedirTodo = llegaron = true;
          alRechazar?.call(message);
          continue;
        }
        debugPrint('Enviar ${envio.funcion}: $error\n$pila');
        sinRed = sinConexion(error);
        envio.error = switch (error) {
          _ when sinRed => null,
          // Mensajes escritos por la base, ya en español.
          PostgrestException(
            code: 'P0001' || 'SIC01' || '42501',
            :final message,
          ) =>
            message,
          PostgrestException(:final code) => 'No se pudo enviar. Error $code.',
          StorageException() => 'No se pudo subir una foto o la firma',
          _ => 'No se pudo enviar',
        };
        if (envio.error case final motivo? when !_cerrada) {
          try {
            await reportar(envio, motivo);
          } catch (error, pila) {
            // Aquí sí se ve; se vuelve a decir en el siguiente intento.
            debugPrint('Reportar envío: $error\n$pila');
          }
        }
        i++;
      }
      if (!_cerrada) notifyListeners();
    }
    enviando = false;
    if (_cerrada) return;
    notifyListeners();
    if (porEnviar.isNotEmpty && !_oculta) {
      _siguienteEnvio = Timer(sinRed ? _siFalla : _siLlega, enviar);
    }
    if (generados.isNotEmpty) alGenerar?.call(generados);
    if (llegaron) unawaited(actualizarDeNuevo());
  }

  /// Regresa si llegó y qué contestó la base. Si alguien salió a la mitad, se detiene: lo que siga iría a nombre de
  /// quien entre después.
  Future<(bool, Object?)> _enviar(Envio envio) async {
    for (;;) {
      final archivo = await base.siguienteArchivo(envio.clave);
      if (archivo == null) break;
      if (_cerrada) return (false, null);
      final (ruta, contenido) = archivo;
      await subir(ruta, contenido);
      await base.quitarArchivo(envio.clave, ruta); // Si se corta, sigue aquí.
    }
    if (_cerrada) return (false, null);
    final respuesta = await registrar(envio);
    await base.quitarEnvio(envio.clave);
    return (true, respuesta);
  }

  /// Agrega las [_recientes] a [datos] como las mandaría `cambios_sin_senal`.
  void _descontar(Map<String, dynamic> datos, {bool delServidor = false}) {
    if (_recientes.isEmpty) return;
    for (final Map folio in (datos['folios'] as List).cast<Map>()) {
      if (!_sigue(folio)) continue;
      final entregas = folio['entregas'] as List;
      for (final envio in _recientes.values.toList()) {
        final Envio(:clave, datos: entrega) = envio;
        if (entrega['folio'] != folio['folio']) continue;
        if (envio.funcion != 'guardar_entrega') {
          _anotar(envio, folio);
          continue;
        }
        if (entregas.any((e) => (e as Map)['id'] == clave)) {
          // Ya viene contada.
          if (delServidor) _recientes.remove(clave);
          continue;
        }
        entregas.add({
          'id': clave,
          for (final dato in const [
            'fecha',
            'recibe',
            'telefono',
            'comentarios',
            'partidas',
          ])
            dato: entrega[dato],
          for (final String archivo in entrega['archivos'] as List? ?? const [])
            if (esComprobante(archivo))
              'comprobante': rutaDeArchivo(
                folio['folio'] as String,
                clave,
                archivo,
              ),
        });
        final partidas = (folio['partidas'] as List).cast<Map>();
        for (final Map dada in entrega['partidas'] as List) {
          final p = partidas.where((p) => p['id'] == dada['id']).firstOrNull;
          if (p == null) continue;
          final falta = p['falta'] as num?;
          p['con_entrega'] = true;
          p['entregado'] = sinResiduo(
            (p['entregado'] as num? ?? 0) +
                (dada['cantidad'] as num? ?? falta ?? 0),
          );
          final queda = falta == null
              ? null
              : max(0, sinResiduo(falta - (dada['cantidad'] as num? ?? falta)));
          p['falta'] = queda;
          p['pendiente'] = queda != null && queda > 0;
        }
        folio['estatus'] = partidas.any((p) => p['pendiente'] as bool)
            ? 'En parte'
            : 'Entregado';
      }
    }
  }

  /// Lo que no es una entrega, un caso por función.
  void _anotar(Envio envio, Map folio) {
    final datos = envio.datos;
    final partida = (folio['partidas'] as List)
        .cast<Map>()
        .where((p) => p['id'] == datos['partida'])
        .firstOrNull;
    if (partida == null) return;
    switch (envio.funcion) {
      case 'guardar_costo':
        partida['con_costo'] = datos['unitario'] != null;
      case 'guardar_estatus':
        // Ya hay uno más reciente, de otra persona o que se envió antes.
        final vigente = DateTime.tryParse(partida['estatus_en'] ?? '');
        if (vigente != null &&
            DateTime.parse(datos['fecha'] as String).isBefore(vigente)) {
          return;
        }
        partida['estatus'] = datos['estatus'];
        partida['estatus_en'] = datos['fecha'];
    }
  }

  void _mostrar(Map<String, dynamic> datos, DateTime cuando) {
    _datos = datos;
    // Del más nuevo al más viejo.
    int numero(Folio f) => int.parse(f.folio.substring(3));
    folios = [
      for (final Map<String, dynamic> f in datos['folios'] as List)
        if (_sigue(f)) Folio(f),
    ]..sort((a, b) => numero(b).compareTo(numero(a)));
    rentas = rentasDe(datos);
    repetidas = [
      for (final Map a in datos['avisos'] as List? ?? const [])
        (
          id: a['id'] as String,
          folio: a['folio'] as String,
          detalle: a['detalle'] as String,
        ),
    ];
    _huella = datos['huella'] as String;
    recibida = cuando;
    if (!_cerrada) notifyListeners();
  }

  void _volver() {
    _oculta = false;
    // Pudo pasar horas cerrada: no es lo último hasta que el servidor conteste.
    if (recibida case final cuando?
        when DateTime.now().difference(cuando) > _siLlega) {
      aviso ??= _actualizando;
      notifyListeners();
    }
    enviar();
    actualizar();
  }

  void _pausar() {
    _oculta = true;
    _siguiente?.cancel();
    _siguienteEnvio?.cancel();
  }

  @override
  void dispose() {
    _cerrada = true;
    seGuardo.removeListener(actualizarDeNuevo);
    _siguiente?.cancel();
    _siguienteEnvio?.cancel();
    _vida.dispose();
    super.dispose();
  }
}
