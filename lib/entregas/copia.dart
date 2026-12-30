import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/widgets.dart' hide Table;
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../administracion/acceso.dart';
import '../cotizador/campos.dart';

/// La base del celular. Aquí nunca llega un precio de venta: el servidor no lo manda.
class BaseLocal extends GeneratedDatabase {
  BaseLocal([QueryExecutor? donde])
    : super(
        donde ??
            driftDatabase(
              name: 'sicam',
              native: const DriftNativeOptions(
                databaseDirectory: getApplicationSupportDirectory,
              ),
            ),
      );

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  int get schemaVersion => 2;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) => _crearTablas(),
    onUpgrade: (_, _, _) => _crearTablas(),
  );

  Future<void> _crearTablas() async {
    // Un solo renglón: lo último que mandó el servidor.
    await customStatement(
      'create table if not exists copia (id integer primary key check (id = 1), '
      'datos text not null, recibida_en integer not null)',
    );
    // Lo que se está capturando: un renglón con lo escrito y uno por foto.
    await customStatement(
      'create table if not exists borradores (de text not null, parte text not null, '
      'contenido blob not null, primary key (de, parte))',
    );
  }

  Future<(String, DateTime)?> leerCopia() async {
    final fila = await customSelect('select datos, recibida_en from copia')
        .getSingleOrNull();
    return fila == null
        ? null
        : (
            fila.read<String>('datos'),
            DateTime.fromMillisecondsSinceEpoch(fila.read<int>('recibida_en')),
          );
  }

  /// Sin [datos], siguen iguales y solo cambia la hora.
  Future<void> guardarCopia(String? datos, DateTime recibida) {
    final hora = recibida.millisecondsSinceEpoch;
    return datos == null
        ? customStatement('update copia set recibida_en = ?', [hora])
        : customStatement('insert or replace into copia values (1, ?, ?)', [
            datos,
            hora,
          ]);
  }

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
}

/// Una sola abierta por equipo.
final baseLocal = BaseLocal();

/// Un producto de un folio y lo que falta de él.
class Partida {
  Partida(Map<String, dynamic> datos)
    : id = datos['id'] as String,
      descripcion = datos['descripcion'] as String,
      falta = datos['falta'] as num?,
      pendiente = datos['pendiente'] as bool;

  final String id;
  final String descripcion;

  /// Nulo si se pidió sin cantidad.
  final num? falta;
  final bool pendiente;

  String get loPendiente => falta == null
      ? 'Pendiente'
      : 'Pendientes: ${escribirNumero(falta!.toDouble())}';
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
      entregas = {
        for (final e in datos['entregas'] as List) (e as Map)['id'] as String,
      };

  final String id;
  final String folio;
  final String estatus;
  final String empresa;
  final String? obra;
  final String? contacto;
  final String? telefono;
  final List<Partida> partidas;

  /// Las claves de las que ya tiene el servidor.
  final Set<String> entregas;

  List<Partida> get pendientes => partidas.where((p) => p.pendiente).toList();
}

Future<Map<String, dynamic>?> _pedirAlServidor(String? huella) => Supabase
    .instance
    .client
    .rpc<Map<String, dynamic>?>('datos_sin_senal', params: {'conocida': huella})
    .timeout(const Duration(seconds: 15));

/// Lo guardado en el celular para trabajar sin señal: se muestra al momento y se cambia por
/// lo del servidor al abrir, al volver a la app y al volver la señal.
class Copia extends ChangeNotifier {
  Copia({BaseLocal? base, this.pedir = _pedirAlServidor})
    : base = base ?? baseLocal {
    _vida = AppLifecycleListener(onShow: _volver, onHide: _pausar);
    _abrir();
  }

  static const _siFalla = Duration(seconds: 10);
  static const _siLlega = Duration(minutes: 5);
  static const _actualizando = 'Actualizando';

  final BaseLocal base;

  /// Recibe la huella de lo que ya se tiene; regresa nulo si no ha cambiado.
  final Future<Map<String, dynamic>?> Function(String? huella) pedir;
  late final AppLifecycleListener _vida;
  Timer? _siguiente;
  Future<void>? _enCurso;
  bool _oculta = false;
  bool _cerrada = false;

  String? _huella;

  /// Lo pendiente y lo entregado. Nulo si todavía no hay nada guardado.
  List<Folio>? folios;
  DateTime? recibida;

  /// Por qué lo que se ve puede no ser lo último. Nulo si el servidor ya lo confirmó.
  String? aviso;

  Future<void> _abrir() async {
    try {
      if (await base.leerCopia() case (final datos, final cuando)?) {
        aviso = _actualizando;
        _mostrar(jsonDecode(datos) as Map<String, dynamic>, cuando);
      }
    } catch (error, pila) {
      // Se sigue con lo del servidor, que la reemplaza.
      debugPrint('Leer la copia: $error\n$pila');
    }
    await actualizar();
  }

  /// Si ya se está actualizando, espera a esa misma vez.
  Future<void> actualizar() =>
      _enCurso ??= _actualizar().whenComplete(() => _enCurso = null);

  Future<void> _actualizar() async {
    _siguiente?.cancel();
    var llego = false;
    String? falla;
    try {
      final datos = await pedir(_huella);
      if (_cerrada) return; // Otra ya guarda lo suyo.
      llego = true;
      final ahora = DateTime.now();
      if (datos != null) _mostrar(datos, ahora);
      recibida = ahora;
      falla = 'No se pudo guardar en este equipo';
      await base.guardarCopia(datos == null ? null : jsonEncode(datos), ahora);
      falla = null;
    } catch (error, pila) {
      debugPrint('Actualizar la copia: $error\n$pila');
      falla ??= switch (error) {
        _ when sinConexion(error) => 'Sin señal',
        PostgrestException(code: '42501', :final message) => message,
        _ => 'No se pudo actualizar',
      };
    }
    // Si no quedó guardado, la próxima vez se pide todo.
    if (llego && falla != null) _huella = null;
    if (_cerrada) return;
    aviso = falla;
    notifyListeners();
    if (!_oculta) _siguiente = Timer(llego ? _siLlega : _siFalla, actualizar);
  }

  void _mostrar(Map<String, dynamic> datos, DateTime cuando) {
    folios = [
      for (final f in datos['folios'] as List) Folio(f as Map<String, dynamic>),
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
    actualizar();
  }

  void _pausar() {
    _oculta = true;
    _siguiente?.cancel();
  }

  @override
  void dispose() {
    _cerrada = true;
    _siguiente?.cancel();
    _vida.dispose();
    super.dispose();
  }
}
