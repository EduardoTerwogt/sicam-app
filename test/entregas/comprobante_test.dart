import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/entregas/comprobante.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/entregas/entrega.dart';

final _foto = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
);

/// Cuántas hojas tiene el comprobante de una entrega con [productos] y [comentarios].
Future<int> _hojas(
  WidgetTester tester, {
  int productos = 2,
  String comentarios = '',
  String descripcion = '',
}) async {
  final folio = Folio({
    'id': 'f1',
    'folio': 'SIC801',
    'estatus': 'Pendiente',
    'empresa': 'GRUPO DEMO',
    'partidas': [
      for (var i = 0; i < productos; i++)
        {
          'id': '$i',
          'descripcion': 'TUBO ⌀ 3′ $i $descripcion',
          'falta': i == 0 ? null : 3,
          'pendiente': true,
        },
    ],
    'entregas': <Object>[],
  });
  final entrega = Entrega()
    ..piezas.addAll({
      for (final p in folio.pendientes) p.id: p.falta?.toDouble(),
    })
    ..recibe = 'ING. PRUEBA'
    ..telefono = '5500000000'
    ..comentarios = comentarios
    ..fecha = DateTime(2027, 1, 8, 9, 5)
    ..firma.add([const Offset(10, 10), const Offset(200, 100)])
    ..fotos[0] = _foto
    ..fotos[1] = _foto;
  final pdf = await tester.runAsync(() => crearComprobante(folio, entrega));
  return RegExp(r'/Type/Page\b(?!s)').allMatches(latin1.decode(pdf!)).length;
}

void main() {
  testWidgets('ENT-4: el comprobante se crea y crece con lo entregado', (
    tester,
  ) async {
    expect(await _hojas(tester), 1);
    expect(await _hojas(tester, productos: 120), greaterThan(3));
    expect(
      await _hojas(tester, comentarios: 'Se dejó en la caseta. ' * 400),
      greaterThan(1),
    );
    // Un renglón más alto que la hoja: se corta, no detiene la entrega.
    expect(await _hojas(tester, descripcion: 'LARGA ' * 2000), lessThan(5));
  });
}
