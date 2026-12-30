import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/cotizador/cotizacion.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/entregas/entrega.dart';

Folio _folio(Map<String, num?> falta, {List<String> entregas = const []}) =>
    Folio({
      'id': 'SIC801',
      'folio': 'SIC801',
      'estatus': 'Pendiente',
      'empresa': 'GRUPO DEMO',
      'partidas': [
        for (final MapEntry(:key, :value) in falta.entries)
          {
            'id': key,
            'descripcion': key.toUpperCase(),
            'falta': value,
            'pendiente': value != 0,
          },
      ],
      'entregas': [
        for (final id in entregas) {'id': id},
      ],
    });

void main() {
  test('ENT-3: la fecha se lee como en las hojas', () {
    expect(fechaYHora(DateTime(2027, 1, 8, 9, 5)), '08-ene-27, 09:05');
  });

  test('ENT-2: entregar todo toma lo pendiente, con o sin cantidad', () {
    final entrega = Entrega()
      ..entregarTodo(_folio({'pala': 4, 'flete': null, 'disco': 0}));
    expect(entrega.piezas, {'pala': 4, 'flete': null});
    expect(entrega.faltaProductos, isNull);
    expect(Entrega().faltaProductos, 'Elige al menos un producto');
    entrega.piezas['pala'] = 0;
    expect(entrega.faltaProductos, 'Escribe cuántas piezas');
  });

  test('ENT-2: si lo pendiente cambia, no queda más de lo que falta', () {
    final entrega = Entrega()
      ..piezas.addAll({'pala': 3, 'disco': 2, 'flete': null, 'cal': null});
    expect(
      entrega.ajustar(
        _folio({'pala': 4, 'disco': 2, 'flete': null, 'cal': null}),
      ),
      isFalse,
    );
    expect(
      entrega.ajustar(_folio({'pala': 1, 'disco': 0, 'flete': null, 'cal': 5})),
      isTrue,
    );
    expect(entrega.piezas, {'pala': 1, 'flete': null, 'cal': 5});
  });

  test('ENT-3: lo capturado vuelve igual del equipo', () async {
    final base = BaseLocal(NativeDatabase.memory());
    addTearDown(base.close);
    final foto = Uint8List.fromList([1, 2, 3]);
    final entrega = Entrega()
      ..paso = 2
      ..tomando = 1
      ..recibe = 'SR. RECIBE'
      ..telefono = '55'
      ..comentarios = 'ñ'
      ..fecha = DateTime.utc(2026, 12, 30)
      ..piezas.addAll({'pala': 2.5, 'flete': null})
      ..firma.add([const Offset(1, 2), const Offset(3.5, 4)]);
    await base.guardarBorrador('yo', Entrega.datos, entrega.borrador());
    await base.guardarBorrador('yo', Entrega.parteDeFoto(0), foto);
    await base.guardarBorrador('otro', Entrega.datos, utf8.encode('x'));

    final vuelta = Entrega.deBorrador(await base.leerBorrador('yo'));
    expect(vuelta.borrador(), entrega.borrador());
    expect(vuelta.fotos, [foto, null, null]);
    expect(vuelta.firmada, isTrue);
    expect(vuelta.conFotos, isFalse);

    await base.quitarBorrador('yo');
    expect(await base.leerBorrador('yo'), isEmpty);
    expect(await base.leerBorrador('otro'), hasLength(1));
  });

  test('ENT-3: reconoce una entrega que sí llegó al servidor', () {
    const id = '0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0';
    expect(_folio({'pala': 1}, entregas: [id]).entregas, {id});
    // Escrita igual que en la base, para poder compararlas.
    expect(
      nuevaClave(),
      matches(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'),
    );
  });

  test('ENT-3: un toque suelto no es una firma', () {
    expect((Entrega()..firma.add([Offset.zero])).firmada, isFalse);
  });

  testWidgets('ENT-3: la firma queda como imagen', (tester) async {
    final entrega = Entrega()
      ..firma.add([const Offset(10, 10), const Offset(200, 100)]);
    final png = await tester.runAsync(entrega.imagenDeFirma);
    expect(png!.sublist(1, 4), utf8.encode('PNG'));
    expect(await tester.runAsync(entrega.imagenDeFirma), png);
  });
}
