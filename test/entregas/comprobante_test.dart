import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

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
  List<Uint8List>? fotos,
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
    ..fotos.setAll(0, [_foto, _foto]);
  if (fotos != null) entrega.fotos.setAll(0, fotos);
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

  testWidgets(
    'ENT-4: las fotos que no caben, y cuatro o cinco, van en su hoja',
    (tester) async {
      expect(
        await _hojas(tester, productos: 30, fotos: List.filled(3, _foto)),
        1,
      );
      expect(await _hojas(tester, productos: 50), 2);
      // Con pocos productos las filas miden lo mismo que con muchos.
      expect(
        await _hojas(tester, productos: 12, fotos: List.filled(3, _foto)),
        1,
      );
      for (final n in [4, 5]) {
        expect(await _hojas(tester, fotos: List.filled(n, _foto)), 2);
      }
    },
  );

  test('ENT-4: toda combinación de dos a cinco fotos queda alineada', () {
    const ancho = 540.0;
    for (final alto in [270.0, 570.0]) {
      for (var n = alto == 270 ? 2 : 4; n <= (alto == 270 ? 3 : 5); n++) {
        for (var c = 0; c < pow(3, n); c++) {
          final r = [
            for (var i = 0; i < n; i++)
              [3 / 4, 4 / 3, 9 / 16][c ~/ pow(3, i) % 3],
          ];
          final fotos = acomodarFotos(r, ancho, alto);
          final todo = fotos.reduce((a, b) => a.expandToInclude(b));
          final como = '$r en $alto: $fotos';
          expect(todo.top, 0, reason: como);
          expect(todo.bottom, lessThan(alto + .01), reason: como);
          expect(todo.width, lessThan(ancho + .01), reason: como);
          expect(todo.center.dx, closeTo(ancho / 2, .01), reason: como);
          for (final (i, f) in fotos.indexed) {
            expect(f.width / f.height, closeTo(r[i], .001), reason: como);
            for (final otra in fotos.skip(i + 1)) {
              expect(f.deflate(.01).overlaps(otra), isFalse, reason: como);
            }
          }
          // Las cuatro esquinas del conjunto quedan llenas: nada sobresale ni se mete.
          for (final esquina in [
            todo.topLeft,
            todo.topRight,
            todo.bottomLeft,
            todo.bottomRight,
          ]) {
            expect(
              fotos.any((f) => f.inflate(.01).contains(esquina)),
              isTrue,
              reason: como,
            );
          }
        }
      }
    }
  });

  test('ENT-4: una entrega completa el folio solo si ya no falta nada', () {
    final folio = Folio({
      'id': 'f1',
      'folio': 'SIC801',
      'estatus': 'En parte',
      'empresa': 'GRUPO DEMO',
      'partidas': [
        {'id': 'a', 'descripcion': 'PALA', 'falta': 3, 'pendiente': true},
        {'id': 'b', 'descripcion': 'FLETE', 'pendiente': true},
        {'id': 'c', 'descripcion': 'TUBO', 'falta': 0, 'pendiente': false},
      ],
      'entregas': <Object>[],
    });
    for (final (piezas, completa) in [
      (<String, double?>{'a': 3, 'b': null}, true),
      (<String, double?>{'a': 2, 'b': null}, false),
      (<String, double?>{'a': 3}, false),
    ]) {
      expect((Entrega()..piezas.addAll(piezas)).completa(folio), completa);
    }
  });
}
