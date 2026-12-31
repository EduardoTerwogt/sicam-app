import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/campo.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/entregas/costos.dart';

void main() {
  testWidgets('CIE-3: lo escrito sigue ahí al salir y si no se pudo guardar', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(390, 844)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final base = BaseLocal(NativeDatabase.memory());
    final copia = Copia(
      usuario: 'yo',
      base: base,
      pedir: (_) async => {
        'huella': 'x',
        'proveedores': [
          {'id': 'p', 'nombre': 'FERRETERÍA', 'ubicacion': null},
        ],
        'folios': [
          {
            'id': 'f',
            'folio': 'SIC001',
            'estatus': 'Entregado',
            'empresa': 'DEMO',
            'obra': null,
            'contacto': null,
            'telefono': null,
            'partidas': [
              {
                'id': 'pala',
                'descripcion': 'PALA',
                'falta': 0,
                'pendiente': false,
                'con_costo': false,
              },
            ],
            'entregas': [
              {
                'id': 'e',
                'partidas': [
                  {'id': 'pala', 'cantidad': 2},
                ],
              },
            ],
          },
        ],
      },
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Costos(copia))));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('SIC001'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PALA'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Escribe el costo'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '10');
    await tester.enterText(find.byType(Campo), 'FERRE');
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('PALA'));
    await tester.pumpAndSettle();
    expect(find.text(r'$23.20'), findsOneWidget); // 10 más IVA, por 2 piezas

    // Si no se puede guardar en el equipo, lo dice y no se pierde.
    await base.customStatement('drop table envios');
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(
      find.text('No se pudo guardar en este equipo. Intenta de nuevo.'),
      findsOneWidget,
    );
    expect(find.text(r'$23.20'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    copia.dispose();
    await base.close();
  });
}
