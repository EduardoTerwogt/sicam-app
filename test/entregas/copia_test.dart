import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
// ignore: depend_on_referenced_packages
import 'package:fake_async/fake_async.dart';
import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/administracion/acceso.dart' show cambioElPermiso;
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/entregas/envio.dart';
import 'package:sicam/recientes.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> _datos(String folio) => {
  'huella': folio,
  'folios': [
    {
      'id': folio,
      'folio': folio,
      'estatus': 'Pendiente',
      'empresa': 'GRUPO DEMO',
      'obra': null,
      'contacto': null,
      'telefono': null,
      'partidas': [
        {'id': 'pala', 'descripcion': 'PALA', 'falta': 4, 'pendiente': true},
        {
          'id': 'flete',
          'descripcion': 'FLETE',
          'falta': null,
          'pendiente': false,
        },
      ],
      'entregas': <Object>[],
    },
    {
      'id': 'SIC001',
      'folio': 'SIC001',
      'estatus': 'Entregado',
      'empresa': 'GRUPO DEMO',
      'obra': null,
      'contacto': null,
      'telefono': null,
      'partidas': [
        {'id': 'pala', 'descripcion': 'PALA', 'falta': 0, 'pendiente': false},
      ],
      'entregas': <Object>[],
    },
  ],
};

List<Folio> _pendientes(Copia copia) =>
    copia.folios!.where((f) => f.pendientes.isNotEmpty).toList();

/// La de verdad contesta fuera del reloj fingido.
class _BaseVacia extends Fake implements BaseLocal {
  @override
  Future<(Map<String, dynamic>, DateTime)?> leerCopia() async => null;
  @override
  Future<List<(String, Envio)>> leerEnvios() async => [];
  @override
  Future<void> guardarCopia(
    Map<String, dynamic>? datos,
    DateTime cuando, {
    List<Map<String, dynamic>>? folios,
  }) async {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BaseLocal base;
  setUp(() => base = BaseLocal(NativeDatabase.memory()));
  tearDown(() => base.close());

  Future<Copia> abrir(
    Future<Map<String, dynamic>?> Function(String? huella) pedir,
  ) async {
    final copia = Copia(usuario: 'yo', base: base, pedir: pedir);
    addTearDown(copia.dispose);
    await pumpEventQueue();
    await copia.actualizar();
    return copia;
  }

  test('ENT-7: sin señal muestra lo guardado y dice de cuándo es', () async {
    final antes = await abrir((_) async => _datos('SIC802'));
    expect(antes.aviso, isNull);

    final sinSenal = await abrir((_) async => throw const SocketException(''));
    expect(_pendientes(sinSenal).single.folio, 'SIC802');
    expect(sinSenal.recibida, isNotNull);
    expect(sinSenal.aviso, 'Sin señal');
  });

  test('ENT-1: solo quedan los folios y productos pendientes', () async {
    final copia = await abrir((_) async => _datos('SIC802'));
    final folio = _pendientes(copia).single;
    expect(folio.folio, 'SIC802');
    expect(folio.pendientes.single.descripcion, 'PALA');
  });

  test('ENT-7: lo nuevo reemplaza a lo guardado', () async {
    await abrir((_) async => _datos('SIC802'));
    final copia = await abrir((_) async => _datos('SIC803'));
    expect(_pendientes(copia).single.folio, 'SIC803');
    expect('${(await base.leerCopia())!.$1}', isNot(contains('SIC802')));
  });

  test('ENT-7: si nada cambió, conserva lo guardado y anota la hora', () async {
    await abrir((_) async => _datos('SIC802'));
    final antes = (await base.leerCopia())!;
    final huellas = <String?>[];
    final copia = await abrir((huella) async {
      huellas.add(huella);
      return null;
    });
    expect(huellas, everyElement('SIC802'));
    expect(copia.aviso, isNull);
    expect(_pendientes(copia).single.folio, 'SIC802');
    final (datos, hora) = (await base.leerCopia())!;
    expect(datos, antes.$1);
    expect(hora.isBefore(antes.$2), isFalse);
  });

  test('VEN-1: avisa a las demás pantallas solo si algo cambió', () async {
    var avisos = 0;
    void contar() => avisos++;
    huboCambios.addListener(contar);
    addTearDown(() => huboCambios.removeListener(contar));
    Map<String, dynamic>? datos = _datos('SIC802');
    final copia = await abrir((_) async => datos);
    datos = null;
    avisos = 0;
    await copia.actualizar();
    expect(avisos, 0);
    datos = _datos('SIC806');
    await copia.actualizar();
    expect(avisos, 1);
  });

  test('ENT-1: al guardar algo, lo nuevo aparece sin esperar', () async {
    var folio = 'SIC802';
    final copia = await abrir((_) async => _datos(folio));
    folio = 'SIC806';
    seGuardo.value++;
    await pumpEventQueue();
    expect(_pendientes(copia).single.folio, 'SIC806');
  });

  test(
    'ENT-1: lo que se hizo en otro equipo aparece solo; oculta, no pide',
    () {
      fakeAsync((reloj) {
        var veces = 0;
        final copia = Copia(
          usuario: 'yo',
          base: _BaseVacia(),
          pedir: (_) async => _datos('SIC80${++veces}'),
        );
        reloj.flushMicrotasks();
        expect(_pendientes(copia).single.folio, 'SIC801');
        reloj.elapse(const Duration(seconds: 31));
        expect(_pendientes(copia).single.folio, 'SIC802');

        final equipo = TestWidgetsFlutterBinding.instance;
        for (final estado in <AppLifecycleState>[.inactive, .hidden]) {
          equipo.handleAppLifecycleStateChanged(estado);
        }
        reloj.elapse(const Duration(minutes: 10));
        expect(veces, 2);
        for (final estado in <AppLifecycleState>[.inactive, .resumed]) {
          equipo.handleAppLifecycleStateChanged(estado);
        }
        reloj.flushMicrotasks();
        expect(veces, 3);
        copia.dispose();
      });
    },
  );

  test('ENT-7: una falla no borra lo guardado, y se dice cuál fue', () async {
    await abrir((_) async => _datos('SIC802'));
    for (final (error, aviso) in [
      (TimeoutException(''), 'Sin señal'),
      (
        const PostgrestException(message: 'Sin permiso', code: '42501'),
        'Sin permiso',
      ),
      (
        const PostgrestException(message: '', code: '500'),
        'No se pudo actualizar',
      ),
    ]) {
      final copia = await abrir((_) async => throw error);
      expect(copia.aviso, aviso);
      expect(_pendientes(copia), hasLength(1));
    }
    // Una respuesta que no se entiende tampoco la reemplaza.
    final copia = await abrir((_) async => <String, dynamic>{'folios': 'x'});
    expect(copia.aviso, 'No se pudo actualizar');
    expect('${(await base.leerCopia())!.$1}', contains('SIC802'));
  });

  test('ENT-7: sin nada guardado ni señal, avisa en vez de decir que no falta nada', () async {
    final copia = await abrir((_) async => throw const SocketException(''));
    expect(copia.folios, isNull);
    expect(copia.aviso, 'Sin señal');
  });

  test('ENT-7: lo guardado no parece reciente mientras no contesta', () async {
    await abrir((_) async => _datos('SIC802'));
    final respuesta = Completer<Map<String, dynamic>?>();
    final copia = Copia(
      usuario: 'yo',
      base: base,
      pedir: (_) => respuesta.future,
    );
    addTearDown(copia.dispose);
    await pumpEventQueue();
    expect(_pendientes(copia).single.folio, 'SIC802');
    expect(copia.aviso, 'Actualizando');
    respuesta.complete(null);
    await copia.actualizar();
    expect(copia.aviso, isNull);
  });

  test('ENT-7: si no se pudo guardar lo dice, y vuelve a pedir todo', () async {
    final huellas = <String?>[];
    final copia = await abrir((huella) async {
      huellas.add(huella);
      await base.customStatement('drop table if exists copia');
      return _datos('SIC802');
    });
    expect(copia.aviso, 'No se pudo guardar en este equipo');
    expect(_pendientes(copia).single.folio, 'SIC802');
    await copia.actualizar();
    expect(huellas, everyElement(isNull));
  });

  test('ENT-7: una copia ya cerrada no escribe sobre la nueva', () async {
    final tarde = Completer<Map<String, dynamic>?>();
    final cerrada = Copia(
      usuario: 'yo',
      base: base,
      pedir: (_) => tarde.future,
    );
    await pumpEventQueue();
    cerrada.dispose();
    await abrir((_) async => _datos('SIC803'));
    tarde.complete(_datos('SIC802'));
    await pumpEventQueue();
    expect('${(await base.leerCopia())!.$1}', contains('SIC803'));
  });

  group('ENT-7: solo se baja lo que cambió', () {
    Map<String, dynamic> parte(
      String huella,
      Iterable<int> folios, {
      bool parcial = true,
      bool siguen = false,
      String empresa = 'GRUPO DEMO',
    }) => {
      'huella': huella,
      'parcial': parcial,
      'siguen': siguen,
      'folios': [
        for (final n in folios)
          {
            'id': 'f$n',
            'folio': 'SIC$n',
            'estatus': 'Pendiente',
            'empresa': empresa,
            'partidas': [
              <String, dynamic>{
                'id': 'p$n',
                'descripcion': 'PALA',
                'pendiente': true,
              },
            ],
            'entregas': <Object>[],
          },
      ],
    };
    List<String> vistos(Copia copia) => [
      for (final f in copia.folios!) '${f.folio} ${f.empresa}',
    ];
    Future<Copia> sinRed() =>
        abrir((_) async => throw const SocketException(''));

    test('suma lo nuevo, cambia lo que cambió y quita lo cancelado', () async {
      await abrir(
        (h) async =>
            h == null ? parte('1', [1001, 999, 998], parcial: false) : null,
      );
      final huellas = <String?>[];
      final copia = await abrir((huella) async {
        huellas.add(huella);
        if (huella != '1') return null;
        final datos = parte('2', [1002, 998], empresa: 'OTRO');
        (datos['folios'] as List).add({'id': 'f999', 'folio': 'SIC999'});
        return datos;
      });
      const esperado = ['SIC1002 OTRO', 'SIC1001 GRUPO DEMO', 'SIC998 OTRO'];
      expect(vistos(copia), esperado);
      expect(huellas, ['1', '2']);
      expect(vistos(await sinRed()), esperado);
    });

    test('los proveedores que no vienen siguen iguales', () async {
      final proveedores = [
        {'id': 'x', 'nombre': 'FERRETERÍA', 'ubicacion': null},
      ];
      final copia = await abrir(
        (h) async => switch (h) {
          null => {
            ...parte('1', [1], parcial: false),
            'proveedores': proveedores,
          },
          '1' => parte('2', [2]),
          _ => null,
        },
      );
      await copia.actualizar();
      expect(vistos(copia), hasLength(2));
      expect((await base.leerCopia())!.$1['proveedores'], proveedores);
    });

    test(
      'por partes, nada se muestra hasta tener todo, y sigue donde se quedó',
      () async {
        final cortada = await abrir((huella) async {
          if (huella != null) throw const SocketException('');
          return parte('1', [1, 2], parcial: false, siguen: true);
        });
        expect(cortada.folios, isNull);
        expect(cortada.aviso, 'Sin señal');
        // Tampoco al volver a abrir: parecería que solo hay dos.
        expect((await sinRed()).folios, isNull);

        final huellas = <String?>[];
        var hayRed = false;
        final copia = await abrir((huella) async {
          huellas.add(huella);
          if (huella == '1' && !hayRed) throw const SocketException('');
          return switch (huella) {
            null => parte('1', [1, 2], parcial: false, siguen: true),
            '1' => parte('2', [3], siguen: true),
            '2' => parte('3', [4]),
            _ => null,
          };
        });
        hayRed = true;
        huellas.clear();
        await copia.actualizar();
        expect(copia.folios, hasLength(4));
        expect(huellas, ['1', '2']);
        expect((await sinRed()).folios, hasLength(4));
      },
    );

    test('si faltó una parte de lo nuevo, lo que ya se tenía se ve', () async {
      await abrir(
        (h) async => h == null ? parte('1', [1], parcial: false) : null,
      );
      await abrir((huella) async {
        if (huella != '1') throw const SocketException('');
        return parte('2', [2], siguen: true);
      });
      expect((await sinRed()).folios, hasLength(1));
    });

    test('lo que se entrega mientras llega no se pierde', () async {
      final segunda = Completer<Map<String, dynamic>?>();
      var veces = 0;
      final copia = Copia(
        usuario: 'yo',
        base: base,
        pedir: (_) async => switch (veces++) {
          0 => parte('1', [1], parcial: false),
          1 => parte('2', [2], siguen: true),
          2 => await segunda.future,
          _ => null,
        },
        registrar: (_) async => throw const SocketException(''),
      );
      addTearDown(copia.dispose);
      await pumpEventQueue();
      final otraVez = copia.actualizar();
      await pumpEventQueue();
      await copia.encolar(
        Envio(
          clave: 'a',
          funcion: 'guardar_entrega',
          datos: {
            'folio': 'SIC1',
            'partidas': [
              {'id': 'p1'},
            ],
          },
        ),
      );
      segunda.complete(parte('3', [3]));
      await otraVez;
      expect(copia.folios, hasLength(3));
      expect(copia.folios!.last.estatus, 'Entregado');
    });

    test('lo guardado por la versión anterior de la app se ve', () async {
      await base.customStatement('insert into copia values (1, ?, 0)', [
        jsonEncode(_datos('SIC802')),
      ]);
      expect(_pendientes(await sinRed()).single.folio, 'SIC802');
    });

    Envio costo(int n) => Envio(
      clave: 'costo$n',
      funcion: 'guardar_costo',
      datos: {'folio': 'SIC$n', 'partida': 'p$n'},
    );

    test('capturar algo no quita del equipo los demás folios', () async {
      // Con lo que dejó la versión anterior de la app.
      final vieja = parte('1', [1, 2, 3], parcial: false);
      await base.customStatement('insert into copia values (1, ?, 0)', [
        jsonEncode(vieja),
      ]);
      await (await sinRed()).encolar(costo(1));
      expect((await sinRed()).folios, hasLength(3));

      // Y a la mitad de bajar todo otra vez.
      final copia = await abrir((huella) async {
        if (huella == 'a') throw const SocketException('');
        return parte('a', [1], parcial: false, siguen: true);
      });
      await copia.encolar(costo(2));
      expect((await sinRed()).folios, hasLength(3));
    });

    test('si una vez no se pudo guardar, después se guarda todo', () async {
      await abrir(
        (h) async => h == null ? parte('1', [1], parcial: false) : null,
      );
      var veces = 0;
      final copia = Copia(
        usuario: 'yo',
        base: base,
        pedir: (_) async =>
            veces++ == 0 ? parte('2', [2]) : throw const SocketException(''),
      );
      addTearDown(copia.dispose);
      await base.customStatement(
        "create trigger lleno before insert on folios_copia begin select raise(abort, 'lleno'); end",
      );
      await pumpEventQueue();
      expect(copia.aviso, 'No se pudo guardar en este equipo');
      await base.customStatement('drop trigger lleno');
      await copia.encolar(costo(1));
      expect((await sinRed()).folios, hasLength(2));
    });
  });

  group('Por enviar', () {
    late List<String> llegaron;
    late List<(String, String?)> reportados;
    late bool hayRed;
    final abiertas = <Copia>{};
    void cerrar(Copia copia) {
      if (abiertas.remove(copia)) copia.dispose();
    }

    late Map<String, dynamic> Function() servidor;
    setUp(() {
      llegaron = [];
      reportados = [];
      hayRed = true;
      servidor = () => _datos('SIC802');
    });

    Envio entrega(String clave, {num piezas = 3, String folio = 'SIC802'}) =>
        Envio(
          clave: clave,
          funcion: 'guardar_entrega',
          datos: {
            'folio': folio,
            'partidas': [
              {'id': 'pala', 'cantidad': piezas},
            ],
          },
          archivos: {
            '$clave/firma': Uint8List(1),
            '$clave/foto1': Uint8List(2),
          },
        );

    Future<Copia> abrirCon({
      String usuario = 'yo',
      Future<void> Function(String)? alSubir,
      Future<void> Function(Envio)? alRegistrar,
    }) async {
      void red() => hayRed ? null : throw const SocketException('');
      final copia = Copia(
        usuario: usuario,
        base: base,
        pedir: (_) async {
          red();
          return servidor();
        },
        subir: (ruta, _) async {
          red();
          await alSubir?.call(ruta);
          llegaron.add(ruta);
        },
        registrar: (envio) async {
          red();
          await alRegistrar?.call(envio);
          llegaron.add(envio.clave);
          return null;
        },
        reportar: (envio, motivo) async {
          red();
          reportados.add((envio.clave, motivo));
        },
      );
      abiertas.add(copia);
      addTearDown(() => cerrar(copia));
      await pumpEventQueue();
      return copia;
    }

    num? falta(Copia copia) =>
        _pendientes(copia).firstOrNull?.pendientes.single.falta;

    test('ENT-7: sin señal se guarda, se descuenta y sale al volver', () async {
      final copia = await abrirCon();
      hayRed = false;
      await copia.encolar(entrega('a'));
      await copia.encolar(entrega('b', piezas: 1));
      await pumpEventQueue();
      expect(copia.porEnviar.map((e) => e.error), [null, null]);
      expect(_pendientes(copia), isEmpty);
      expect(llegaron, isEmpty);

      // Sigue ahí al volver a abrir, y el servidor, que aún no la tiene, no la borra.
      cerrar(copia);
      final otra = await abrirCon();
      expect(otra.porEnviar, hasLength(2));
      expect(_pendientes(otra), isEmpty);
      hayRed = true;
      await otra.actualizar();
      expect(_pendientes(otra), isEmpty);
      await otra.enviar();
      expect(llegaron, ['a/firma', 'a/foto1', 'a', 'b/firma', 'b/foto1', 'b']);
      expect(otra.porEnviar, isEmpty);
      expect(await base.leerEnvios(), isEmpty);
      expect(await base.leerBorrador('a'), isEmpty);
    });

    test('ENT-7: si se corta, sigue desde el archivo que faltaba', () async {
      var cortes = 1;
      final copia = await abrirCon(
        alSubir: (ruta) async {
          if (ruta == 'a/foto1' && cortes-- > 0) throw TimeoutException('');
        },
      );
      await copia.encolar(entrega('a'));
      await pumpEventQueue();
      expect(llegaron, ['a/firma']);
      expect(copia.porEnviar, hasLength(1));
      await copia.enviar();
      expect(llegaron, ['a/firma', 'a/foto1', 'a']);
    });

    test('ENT-7: si se pierde la respuesta, repite lo mismo', () async {
      final recibidos = <String>[];
      final copia = await abrirCon(
        alRegistrar: (envio) async {
          recibidos.add('${envio.clave} ${jsonEncode(envio.datos)}');
          if (recibidos.length == 1) throw TimeoutException('');
        },
      );
      await copia.encolar(entrega('a'));
      await pumpEventQueue();
      expect(copia.porEnviar, hasLength(1));
      // Ahora lo lee del celular.
      final otra = await abrirCon(
        alRegistrar: (envio) async =>
            recibidos.add('${envio.clave} ${jsonEncode(envio.datos)}'),
      );
      expect(otra.porEnviar, isEmpty);
      expect(recibidos, hasLength(2));
      expect(recibidos.toSet(), hasLength(1));
    });

    test(
      'ENT-7: lo que no acepta el servidor dice por qué, y no detiene lo demás',
      () async {
        final copia = await abrirCon(
          alRegistrar: (envio) async {
            if (envio.clave == 'a') {
              throw const PostgrestException(
                message: 'No existe el folio',
                code: 'P0001',
              );
            }
            if (envio.clave == 'b') {
              throw const PostgrestException(message: 'x', code: '500');
            }
          },
        );
        for (final clave in ['a', 'b', 'c']) {
          await copia.encolar(entrega(clave, piezas: 1));
        }
        await pumpEventQueue();
        reportados.clear();
        await copia.enviar();
        // Administración ve lo mismo que el celular.
        expect(reportados, [
          ('a', 'No existe el folio'),
          ('b', 'No se pudo enviar. Error 500.'),
        ]);
        expect(copia.porEnviar.map((e) => (e.clave, e.error)), [
          ('a', 'No existe el folio'),
          ('b', 'No se pudo enviar. Error 500.'),
        ]);
        expect(llegaron, contains('c'));
      },
    );

    test('ADM-1: si cambia el permiso, la app lo revisa', () async {
      var veces = 0;
      void contar() => veces++;
      cambioElPermiso.addListener(contar);
      addTearDown(() => cambioElPermiso.removeListener(contar));
      servidor = () => _datos('SIC802')..['permiso'] = 'total';
      final copia = await abrirCon();
      await copia.actualizarDeNuevo();
      expect(veces, 0);
      servidor = () => _datos('SIC802')..['permiso'] = 'operador';
      await copia.actualizarDeNuevo();
      await copia.actualizarDeNuevo();
      expect(veces, 1);
    });

    test('ADM-1: si piden reintentar un envío, lo manda sin esperar', () async {
      var falla = true;
      final copia = await abrirCon(
        alRegistrar: (_) async {
          if (falla) throw const PostgrestException(message: 'x', code: '500');
        },
      );
      await copia.encolar(entrega('a'));
      await pumpEventQueue();
      expect(copia.porEnviar, hasLength(1));
      falla = false;
      final antes = servidor;
      servidor = () => antes()..['reintentos'] = ['otro'];
      await copia.actualizarDeNuevo();
      await pumpEventQueue();
      expect(copia.porEnviar, hasLength(1)); // Le piden uno que no es suyo.
      servidor = () => antes()..['reintentos'] = ['a'];
      await copia.actualizarDeNuevo();
      await pumpEventQueue();
      expect(copia.porEnviar, isEmpty);
      expect(llegaron, contains('a'));
    });

    test('ENT-7: lo de otra persona se descuenta, pero no se manda', () async {
      hayRed = false;
      final suya = await abrirCon(usuario: 'otro');
      await suya.encolar(entrega('a'));
      cerrar(suya);
      hayRed = true;
      final copia = await abrirCon();
      await copia.actualizar();
      expect(copia.porEnviar, isEmpty);
      expect(copia.deOtros, 1);
      expect(falta(copia), 1);
      expect(llegaron, isEmpty);
      expect(await base.leerEnvios(), hasLength(1));
    });

    test(
      'ENT-7: si sale a la mitad, no manda el resto a nombre de otro',
      () async {
        final subiendo = Completer<void>();
        final copia = await abrirCon(alSubir: (_) => subiendo.future);
        await copia.encolar(entrega('a'));
        await pumpEventQueue();
        cerrar(copia);
        subiendo.complete();
        await pumpEventQueue();
        expect(llegaron, ['a/firma']);
        expect(await base.leerEnvios(), hasLength(1));
      },
    );

    test(
      'ENT-7: si no se puede guardar en el celular, falla y no lo cuenta',
      () async {
        final copia = await abrirCon();
        await base.customStatement('drop table borradores');
        await expectLater(copia.encolar(entrega('a')), throwsA(anything));
        expect(copia.porEnviar, isEmpty);
        expect(await base.leerEnvios(), isEmpty);
        expect(falta(copia), 4);
      },
    );

    test('ENT-2: una respuesta anterior a la entrega no la olvida', () async {
      final copia = Copia(
        usuario: 'yo',
        base: base,
        pedir: (_) async {
          return servidor();
        },
        subir: (_, _) async {},
        registrar: (_) async => null,
      );
      addTearDown(copia.dispose);
      await pumpEventQueue();
      await copia.encolar(entrega('a'));
      await pumpEventQueue();
      expect(copia.porEnviar, isEmpty);
      expect(falta(copia), 1);
      expect(_pendientes(copia).single.estatus, 'En parte');
      await copia.actualizar();
      expect(falta(copia), 1);

      // Cuando ya viene en lo del servidor, manda su cuenta.
      servidor = () {
        final datos = _datos('SIC802');
        ((datos['folios'] as List).first as Map)['entregas'] = [
          {'id': 'a'},
        ];
        return datos;
      };
      await copia.actualizar();
      expect(falta(copia), 4);
    });

    test(
      'ENT-7: si no puede leer lo que falta enviar, lo dice y no ofrece de más',
      () async {
        hayRed = false;
        final antes = await abrirCon();
        await antes.encolar(entrega('a'));
        cerrar(antes);
        await base.customStatement('alter table envios rename to otra');
        hayRed = true;
        final copia = await abrirCon();
        await copia.actualizar();
        expect(copia.aviso, 'No se pudo leer lo guardado en este equipo');
        expect(copia.folios, isNull);
        await base.customStatement('alter table otra rename to envios');
        await copia.actualizar();
        await pumpEventQueue();
        expect(llegaron, contains('a'));
        expect(falta(copia), 1);
      },
    );

    test(
      'ENT-7: después de un cambio no se queda con lo que venía en camino',
      () async {
        var veces = 0;
        final primera = Completer<Map<String, dynamic>?>();
        final copia = Copia(
          usuario: 'yo',
          base: base,
          pedir: (_) =>
              veces++ == 0 ? primera.future : Future.value(_datos('SIC803')),
        );
        addTearDown(copia.dispose);
        await pumpEventQueue();
        final nueva = copia.actualizarDeNuevo();
        primera.complete(_datos('SIC802'));
        await nueva;
        expect(_pendientes(copia).single.folio, 'SIC803');
      },
    );

    test(
      'ENT-7: un celular con la versión anterior conserva lo suyo',
      () async {
        final anterior = BaseLocal(
          NativeDatabase.memory(
            setup: (db) => db.execute(
              'create table borradores (de text not null, parte text not null, '
              "contenido blob not null, primary key (de, parte)); "
              "insert into borradores values ('yo', 'datos', x'01'); "
              'pragma user_version = 2;',
            ),
          ),
        );
        addTearDown(anterior.close);
        expect(await anterior.leerEnvios(), isEmpty);
        expect(await anterior.leerBorrador('yo'), hasLength(1));
      },
    );

    group('CIE-3: el estatus de maquinaria', () {
      Map<String, dynamic> conRenta([String? estatus, String? desde]) => {
        'huella': 'x',
        'folios': [
          {
            'id': 'f',
            'folio': 'SIC805',
            'estatus': 'Entregado',
            'empresa': 'GRUPO DEMO',
            'obra': null,
            'contacto': null,
            'telefono': null,
            'partidas': [
              {
                'id': 'roto',
                'descripcion': 'ROTOMARTILLO|7 DIAS',
                'entregado': 1,
                'falta': 0,
                'pendiente': false,
                'estatus': estatus,
                'estatus_en': desde,
              },
            ],
            'entregas': [
              {
                'id': 'e',
                'fecha': '2026-02-10T18:00:00Z',
                'partidas': [
                  {'id': 'roto', 'cantidad': 1},
                ],
              },
            ],
          },
        ],
      };
      setUp(() => servidor = conRenta);

      test('sin señal se ve al momento, y sigue al volver a abrir', () async {
        final copia = await abrirCon();
        hayRed = false;
        await copia.encolar(copia.rentas.single.cambiarA('Renovación'));
        await copia.encolar(copia.rentas.single.cambiarA('Ya recolectada'));
        expect(copia.rentas.single.estatus, 'Ya recolectada');
        expect(copia.porEnviar, hasLength(2));
        cerrar(copia);
        hayRed = true;
        // Lo que manda el servidor antes de recibirlo no lo deshace.
        final otra = await abrirCon(
          alRegistrar: (_) async => throw const SocketException(''),
        );
        await otra.actualizar();
        expect(otra.rentas.single.estatus, 'Ya recolectada');
      });

      test('uno anterior por enviar no tapa al más reciente', () async {
        final copia = await abrirCon(
          alRegistrar: (envio) async {
            final Envio(:datos) = envio;
            if (datos['estatus'] == 'Renovación') {
              throw const PostgrestException(message: 'x', code: '500');
            }
            servidor = () => conRenta(datos['estatus'], datos['fecha']);
          },
        );
        await copia.encolar(copia.rentas.single.cambiarA('Renovación'));
        await copia.encolar(copia.rentas.single.cambiarA('Ya recolectada'));
        await pumpEventQueue();
        await copia.enviar();
        await copia.actualizarDeNuevo();
        expect(copia.porEnviar, hasLength(1));
        expect(copia.rentas.single.estatus, 'Ya recolectada');
      });

      test(
        'con el celular atrasado, el cambio sigue siendo el último',
        () async {
          final luego = DateTime.now().add(const Duration(hours: 1)).toUtc();
          servidor = () => conRenta('En obra', luego.toIso8601String());
          final copia = await abrirCon();
          hayRed = false;
          await copia.encolar(copia.rentas.single.cambiarA('Renovación'));
          expect(copia.rentas.single.estatus, 'Renovación');
          final fecha = copia.porEnviar.single.datos['fecha'] as String;
          expect(DateTime.parse(fecha).isAfter(luego), isTrue);
        },
      );

      test('ya enviado, vale lo que diga el servidor', () async {
        final huellas = <String?>[];
        final copia = Copia(
          usuario: 'yo',
          base: base,
          pedir: (huella) async {
            huellas.add(huella);
            // Otra persona lo regresó: es lo mismo que ya se tenía, pero el folio cambió.
            return huella == null
                ? conRenta('En obra')
                : llegaron.isEmpty
                ? null
                : {...conRenta('En obra'), 'huella': 'y', 'parcial': true};
          },
          subir: (_, _) async {},
          registrar: (envio) async => llegaron.add(envio.clave),
        );
        addTearDown(copia.dispose);
        await pumpEventQueue();
        await copia.encolar(copia.rentas.single.cambiarA('Renovación'));
        expect(copia.rentas.single.estatus, 'Renovación');
        await pumpEventQueue();
        expect(copia.porEnviar, isEmpty);
        expect(copia.rentas.single.estatus, 'En obra');
        expect(huellas, [null, 'x']);
      });
    });

    test('CIE-3: pide costo de lo entregado, y sin señal deja de pedirlo al '
        'capturarlo', () async {
      Map<String, dynamic> con({required bool costo}) {
        final datos = _datos('SIC802')
          ..['proveedores'] = [
            {'id': 'p', 'nombre': 'CASA', 'ubicacion': null},
          ];
        final folio = (datos['folios'] as List).first as Map;
        ((folio['partidas'] as List).last as Map)
          ..['con_entrega'] = true
          ..['con_costo'] = costo;
        return datos;
      }

      List<String> sinCosto(Copia copia) => [
        for (final f in copia.folios!)
          for (final p in f.sinCosto) p.id,
      ];

      servidor = () => con(costo: false);
      final copia = await abrirCon();
      expect(sinCosto(copia), ['flete']);

      hayRed = false;
      await copia.encolar(
        Envio(
          clave: 'c',
          funcion: 'guardar_costo',
          datos: {
            'folio': 'SIC802',
            'partida': 'flete',
            'proveedor': 'NUEVA ',
            'unitario': 10,
          },
        ),
      );
      expect(sinCosto(copia), isEmpty);
      expect(copia.proveedores, {'CASA', 'NUEVA'});
      // Lo que se acaba de entregar también lo pide.
      await copia.encolar(entrega('a'));
      expect(sinCosto(copia), ['pala']);
      // Al volver a abrir sigue contado, aunque el servidor aún no lo tenga.
      cerrar(copia);
      final otra = await abrirCon();
      expect(sinCosto(otra), ['pala']);
      hayRed = true;
      await otra.actualizar();
      expect(sinCosto(otra), ['pala']);
      servidor = () => con(costo: true);
      await otra.enviar();
      await otra.actualizarDeNuevo();
      expect(llegaron, contains('c'));
      expect(sinCosto(otra), ['pala']);
    });

    test('CIE-3: no manda que se deshaga un costo que aún no llega', () async {
      var falla = true;
      final copia = await abrirCon(
        alRegistrar: (envio) async {
          // Solo el primero falla: el que lo deshace llegaría antes.
          if (falla && envio.clave == 'c') {
            throw const PostgrestException(message: '', code: '500');
          }
        },
      );
      for (final (clave, vigente) in [('c', null), ('d', 'c')]) {
        await copia.encolar(
          Envio(
            clave: clave,
            funcion: 'guardar_costo',
            datos: {
              'folio': 'SIC802',
              'partida': 'flete',
              'proveedor': 'X',
              'unitario': 10,
              'vigente': ?vigente,
            },
          ),
        );
      }
      await pumpEventQueue();
      expect(llegaron, isEmpty);
      falla = false;
      await copia.enviar();
      expect(llegaron, ['c', 'd']);
    });

    test(
      'CIE-3: si otra persona cambió el costo, deshacerlo no lo pisa: avisa y '
      'vuelve lo del servidor',
      () async {
        servidor = () {
          final datos = _datos('SIC802')..['proveedores'] = <Object>[];
          final folio = (datos['folios'] as List).first as Map;
          ((folio['partidas'] as List).last as Map)
            ..['con_entrega'] = true
            ..['con_costo'] = true;
          return datos;
        };
        final motivos = <String>[];
        final copia =
            await abrirCon(
                alRegistrar: (envio) async => throw const PostgrestException(
                  message: 'cambió',
                  code: 'SIC02',
                ),
              )
              ..alRechazar = motivos.add;
        hayRed = false;
        await copia.encolar(
          Envio(
            clave: 'd',
            funcion: 'guardar_costo',
            datos: {
              'folio': 'SIC802',
              'partida': 'flete',
              'proveedor': null,
              'unitario': null,
              'vigente': 'c',
            },
          ),
        );
        bool sinCosto() => copia.folios!.any((f) => f.sinCosto.isNotEmpty);
        expect(copia.ultimoCambio('guardar_costo', 'flete'), 'd');
        expect(sinCosto(), isTrue); // Sin costo otra vez, aun sin señal.
        hayRed = true;
        await copia.enviar();
        await copia.actualizarDeNuevo();
        expect(motivos, ['cambió']);
        expect(reportados, [('d', null)]);
        expect(copia.porEnviar, isEmpty);
        expect(await base.leerEnvios(), isEmpty);
        expect(sinCosto(), isFalse);
      },
    );

    test(
      'ENT-6: el comprobante sigue en el celular después de enviarlo',
      () async {
        final copia = await abrirCon();
        hayRed = false;
        final pdf = Uint8List.fromList([1, 2, 3]);
        const ruta = 'SIC802/entrega-a/comprobante-x.pdf';
        await copia.encolar(
          Envio(
            clave: 'a',
            funcion: 'guardar_entrega',
            datos: {
              'folio': 'SIC802',
              'fecha': '2026-12-30T16:00:00Z',
              'recibe': 'SR. X',
              'partidas': [
                {'id': 'pala', 'cantidad': 3},
              ],
              'archivos': ['firma-x.png', 'comprobante-x.pdf'],
            },
            archivos: {'SIC802/entrega-a/firma-x.png': Uint8List(1), ruta: pdf},
          ),
        );
        final folio = copia.folios!.first;
        expect(folio.entregas.single.recibe, 'SR. X');
        expect(folio.entregas.single.comprobante, ruta);
        expect(folio.partidas.first.entregado, 3);
        expect(folio.partidas.first.estatus, 'En parte');

        await pumpEventQueue(); // Lo intenta sin señal.

        hayRed = true;
        await copia.enviar();
        expect(llegaron, contains('a'));
        hayRed = false;
        expect(await copia.comprobante(ruta), pdf);
      },
    );

    test('ENT-6: el de otro celular se descarga una vez', () async {
      var descargas = 0;
      final copia = Copia(
        usuario: 'yo',
        base: base,
        pedir: (_) async => _datos('SIC802'),
        descargar: (_) async {
          if (descargas++ > 0) throw const SocketException('');
          return Uint8List.fromList([7]);
        },
      );
      addTearDown(copia.dispose);
      expect(await copia.comprobante('b'), [7]);
      expect(await copia.comprobante('b'), [7]);
      expect(descargas, 1);
      await expectLater(copia.comprobante('c'), throwsA(anything));
    });

    test('ENT-7: dice qué se entregó de más', () async {
      servidor = () => _datos('SIC802')
        ..['avisos'] = [
          {'id': 'x', 'folio': 'SIC802', 'detalle': '3 PALA'},
        ];
      final copia = await abrirCon();
      expect(copia.repetidas.single.detalle, '3 PALA');
    });
  });
}
