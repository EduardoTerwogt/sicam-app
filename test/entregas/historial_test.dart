import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/entregas/historial.dart';
import 'package:sicam/estilo.dart';

Map<String, dynamic> _folio(
  String folio,
  String empresa,
  List<Map<String, dynamic>> entregas,
) => {
  'id': folio,
  'folio': folio,
  'estatus': entregas.isEmpty ? 'Pendiente' : 'En parte',
  'empresa': empresa,
  'obra': null,
  'contacto': null,
  'telefono': null,
  'partidas': [
    {
      'id': 'pala',
      'descripcion': 'PALA',
      'pedido': 12,
      'entregado': 5,
      'cancelado': 2,
      'falta': 5,
      'con_entrega': entregas.isNotEmpty,
      'pendiente': true,
    },
  ],
  'entregas': entregas,
};

void main() {
  testWidgets('ENT-6: por folio, lo entregado, lo pendiente y comprobantes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final base = BaseLocal(NativeDatabase.memory());
    final copia = Copia(
      usuario: 'yo',
      base: base,
      pedir: (_) async => {
        'huella': 'x',
        'folios': [
          _folio('SIC803', 'GRUPO DEMO', []),
          _folio('SIC802', 'TALLER MODELO', [
            {'id': 'a', 'fecha': '2026-12-30T16:00:00Z', 'recibe': 'SR. X'},
            {'id': 'b', 'recibe': 'SR. Y', 'comprobante': 'ruta'},
          ]),
          _folio('SIC801', 'GRUPO DEMO', [
            {'id': 'c'},
          ]),
        ],
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: estilo,
        home: Scaffold(body: Historial(copia)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('SIC803'), findsNothing); // Sin entregas.
    expect(find.textContaining('SIC801'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'taller');
    await tester.pumpAndSettle();
    expect(find.textContaining('SIC801'), findsNothing);
    await tester.tap(find.text('SIC802 · TALLER MODELO'));
    await tester.pumpAndSettle();
    expect(find.text('5 de 12 entregadas · 2 canceladas'), findsOneWidget);
    expect(find.text('Entrega 1'), findsOneWidget);
    expect(find.textContaining('SR. X · Sin comprobante'), findsOneWidget);
    expect(find.text('SIC802 Comprobante 2.pdf'), findsOneWidget);
    expect(find.text('SR. Y'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'nada');
    await tester.pumpAndSettle();
    expect(find.text('Sin entregas'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    copia.dispose();
    await base.close();
  });
}
