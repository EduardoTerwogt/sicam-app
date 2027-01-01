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
          _folio('SIC802', 'CONSTRUCCIÓN MODELO', [
            {
              'id': 'entrega-a',
              'fecha': '2026-12-30T16:00:00Z',
              'recibe': 'SR. X',
            },
            {
              'id': 'entrega2-b',
              'recibe': 'SR. Y',
              'telefono': '5500000009',
              'comentarios': 'SE DEJÓ EN BODEGA',
              'comprobante': 'ruta',
            },
          ]),
          _folio('SIC801', 'GRUPO DEMO', [
            {'id': 'c', 'recibe': null},
          ]),
        ],
      },
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: estiloDeCelular,
        builder: conMedidas,
        home: Scaffold(body: Historial(copia)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('SIC803'), findsNothing); // Sin entregas.
    expect(find.textContaining('SIC801'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'modelo construccion');
    await tester.pumpAndSettle();
    expect(find.textContaining('SIC801'), findsNothing);
    await tester.tap(find.text('SIC802 · CONSTRUCCIÓN MODELO'));
    await tester.pumpAndSettle();
    expect(find.text('Parcial'), findsOneWidget);
    // La última entrega, con su comentario.
    expect(find.text('SE DEJÓ EN BODEGA'), findsOneWidget);
    expect(find.text('5500000009'), findsOneWidget);
    // Entregó 5 y faltan 5: cerrados al entrar.
    expect(find.text('PALA'), findsNothing);
    await tester.tap(find.text('Productos entregados'));
    await tester.tap(find.text('Pendientes de entregar'));
    await tester.pumpAndSettle();
    expect(find.text('PALA'), findsNWidgets(2));
    expect(find.text('5'), findsNWidgets(2));
    expect(find.text('Entrega 1'), findsOneWidget);
    expect(find.textContaining('SR. X · Sin comprobante'), findsOneWidget);
    expect(find.text('Comprobante 2.pdf'), findsOneWidget);
    expect(find.text('SR. Y'), findsNWidgets(2));

    await tester.tap(find.byTooltip('Regresar'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'nada');
    await tester.pumpAndSettle();
    expect(find.text('Sin resultados'), findsOneWidget);

    // En escritorio nada está abierto hasta que se toca, y buscar otro lo cierra.
    tester.view.physicalSize = const Size(1280, 800);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('Entregas'), findsNothing);
    await tester.tap(find.text('SIC801'));
    await tester.pumpAndSettle();
    expect(find.text('Entrega 1'), findsOneWidget);
    expect(find.text('Sin comprobante'), findsOneWidget);
    expect(find.text('Comentarios'), findsNothing); // No escribieron.
    await tester.enterText(find.byType(TextField), 'sic802');
    await tester.pumpAndSettle();
    expect(find.text('Entregas'), findsNothing);
    // Al quitar la búsqueda no se abre solo.
    await tester.enterText(find.byType(TextField), '');
    await tester.pumpAndSettle();
    expect(find.text('Entregas'), findsNothing);
    await tester.tap(find.text('SIC802'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Comprobante_SIC802_Entrega 2.pdf'), findsOneWidget);
    expect(find.text('PALA'), findsNothing);
    await tester.tap(find.textContaining('Productos entregados'));
    await tester.pumpAndSettle();
    expect(find.text('PALA'), findsOneWidget);
    expect(find.text('SE DEJÓ EN BODEGA'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    copia.dispose();
    await base.close();
  });
}
