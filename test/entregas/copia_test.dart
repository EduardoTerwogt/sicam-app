import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> _datos(String folio) => {
  'folios': [
    {
      'folio': folio,
      'estatus': 'Pendiente',
      'empresa': 'GRUPO DEMO',
      'obra': null,
      'contacto': null,
      'telefono': null,
      'partidas': [
        {'descripcion': 'PALA', 'falta': 4, 'pendiente': true},
        {'descripcion': 'FLETE', 'falta': null, 'pendiente': false},
      ],
    },
    {
      'folio': 'SIC001',
      'estatus': 'Entregado',
      'empresa': 'GRUPO DEMO',
      'obra': null,
      'contacto': null,
      'telefono': null,
      'partidas': [
        {'descripcion': 'PALA', 'falta': 0, 'pendiente': false},
      ],
    },
  ],
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late BaseLocal base;
  setUp(() => base = BaseLocal(NativeDatabase.memory()));
  tearDown(() => base.close());

  Future<Copia> abrir(Future<Object?> Function() pedir) async {
    final copia = Copia(base: base, pedir: pedir);
    addTearDown(copia.dispose);
    await pumpEventQueue();
    await copia.actualizar();
    return copia;
  }

  test('ENT-7: sin señal muestra lo guardado y dice de cuándo es', () async {
    final antes = await abrir(() async => _datos('SIC802'));
    expect(antes.aviso, isNull);

    final sinSenal = await abrir(() async => throw const SocketException(''));
    expect(sinSenal.pendientes!.single.folio, 'SIC802');
    expect(sinSenal.recibida, isNotNull);
    expect(sinSenal.aviso, 'Sin señal');
  });

  test('ENT-1: solo quedan los folios y productos pendientes', () async {
    final copia = await abrir(() async => _datos('SIC802'));
    final folio = copia.pendientes!.single;
    expect(folio.folio, 'SIC802');
    expect(folio.pendientes.single.descripcion, 'PALA');
  });

  test('ENT-7: lo nuevo reemplaza a lo guardado', () async {
    await abrir(() async => _datos('SIC802'));
    final copia = await abrir(() async => _datos('SIC803'));
    expect(copia.pendientes!.single.folio, 'SIC803');
    expect((await base.leerCopia())!.$1, isNot(contains('SIC802')));
  });

  test('ENT-7: una falla no borra lo guardado, y se dice cuál fue', () async {
    await abrir(() async => _datos('SIC802'));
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
      final copia = await abrir(() async => throw error);
      expect(copia.aviso, aviso);
      expect(copia.pendientes, hasLength(1));
    }
    // Una respuesta que no se entiende tampoco la reemplaza.
    final copia = await abrir(() async => {'folios': 'x'});
    expect(copia.aviso, 'No se pudo actualizar');
    expect((await base.leerCopia())!.$1, contains('SIC802'));
  });

  test('ENT-7: sin nada guardado ni señal, avisa en vez de decir que no falta nada', () async {
    final copia = await abrir(() async => throw const SocketException(''));
    expect(copia.pendientes, isNull);
    expect(copia.aviso, 'Sin señal');
  });
}
