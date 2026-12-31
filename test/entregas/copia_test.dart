import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/entregas/copia.dart';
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BaseLocal base;
  setUp(() => base = BaseLocal(NativeDatabase.memory()));
  tearDown(() => base.close());

  Future<Copia> abrir(
    Future<Map<String, dynamic>?> Function(String? huella) pedir,
  ) async {
    final copia = Copia(base: base, pedir: pedir);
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
    expect((await base.leerCopia())!.$1, isNot(contains('SIC802')));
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
    expect((await base.leerCopia())!.$1, contains('SIC802'));
  });

  test('ENT-7: sin nada guardado ni señal, avisa en vez de decir que no falta nada', () async {
    final copia = await abrir((_) async => throw const SocketException(''));
    expect(copia.folios, isNull);
    expect(copia.aviso, 'Sin señal');
  });

  test('ENT-7: lo guardado no parece reciente mientras no contesta', () async {
    await abrir((_) async => _datos('SIC802'));
    final respuesta = Completer<Map<String, dynamic>?>();
    final copia = Copia(base: base, pedir: (_) => respuesta.future);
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
    final cerrada = Copia(base: base, pedir: (_) => tarde.future);
    await pumpEventQueue();
    cerrada.dispose();
    await abrir((_) async => _datos('SIC803'));
    tarde.complete(_datos('SIC802'));
    await pumpEventQueue();
    expect((await base.leerCopia())!.$1, contains('SIC803'));
  });

  test(
    'ENT-2: lo recién entregado se descuenta aunque no se pueda actualizar',
    () async {
      var hayRed = true;
      final huellas = <String?>[];
      final copia = await abrir((huella) async {
        huellas.add(huella);
        if (!hayRed) throw const SocketException('');
        return _datos('SIC802');
      });
      hayRed = false;
      await copia.anotar('SIC802', {
        'id': 'nueva',
        'partidas': [
          {'id': 'pala', 'cantidad': 3.0},
        ],
      });
      expect(_pendientes(copia).single.pendientes.single.falta, 1);
      expect(_pendientes(copia).single.estatus, 'En parte');
      await copia.actualizar();
      expect(_pendientes(copia).single.pendientes.single.falta, 1);

      // Sigue así al volver a abrir.
      final otra = await abrir((_) async => throw const SocketException(''));
      expect(_pendientes(otra).single.pendientes.single.falta, 1);

      // Una respuesta que salió antes que la entrega no la olvida, y se vuelve a pedir todo.
      hayRed = true;
      await copia.actualizar();
      expect(_pendientes(copia).single.pendientes.single.falta, 1);
      await copia.actualizar();
      expect(huellas.last, '');
    },
  );

  test(
    'ENT-2: la entrega que ya cuenta el servidor no se descuenta dos veces',
    () async {
      var datos = _datos('SIC802');
      final copia = await abrir((_) async => datos);
      datos = _datos('SIC802');
      ((datos['folios'] as List).first as Map)['entregas'] = [
        {'id': 'nueva'},
      ];
      await copia.anotar('SIC802', {
        'id': 'nueva',
        'partidas': [
          {'id': 'pala', 'cantidad': 4.0},
        ],
      });
      expect(_pendientes(copia), isEmpty);
      await copia.actualizar();
      expect(_pendientes(copia).single.pendientes.single.falta, 4);
    },
  );
}
