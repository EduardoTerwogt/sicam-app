import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/entregas/costos.dart';
import 'package:sicam/entregas/historial.dart';
import 'package:sicam/entregas/maquinaria.dart';
import 'package:sicam/entregas/pendientes.dart';
import 'package:sicam/estilo.dart';

/// Un equipo ya entregado y otro producto a la mitad.
Map<String, dynamic> _folio(
  String folio,
  String empresa,
  String equipo,
  String producto,
) => {
  'id': folio,
  'folio': folio,
  'estatus': 'En parte',
  'empresa': empresa,
  'obra': 'BODEGA',
  'partidas': [
    for (final (nombre, pendiente) in [
      ('$equipo | 7 DIAS', false),
      (producto, true),
    ])
      {
        'id': '$folio$nombre',
        'descripcion': nombre,
        'categoria': pendiente ? null : 'MAQUINARIA',
        'pedido': 2,
        'entregado': pendiente ? 1 : 2,
        'falta': pendiente ? 1 : 0,
        'con_entrega': true,
        'pendiente': pendiente,
      },
    // Ya no se entregará: no se ve ni se encuentra.
    {
      'id': '${folio}x',
      'descripcion': 'ESCALERA',
      'pedido': 1,
      'cancelado': 1,
      'pendiente': false,
    },
  ],
  'entregas': [
    {
      'id': 'entrega-$folio',
      'fecha': '2026-12-30T16:00:00Z',
      'partidas': [
        {'id': '$folio$equipo | 7 DIAS', 'cantidad': 2},
      ],
    },
  ],
};

void main() {
  for (final (nombre, modulo) in <(String, Widget Function(Copia))>[
    ('ENT-1: Pendientes', Pendientes.new),
    ('ENT-6: Historial', Historial.new),
    ('CIE-3: Costos', Costos.new),
    ('CIE-3: Maquinaria', Maquinaria.new),
  ]) {
    for (final ancho in [390.0, 1280.0]) {
      testWidgets('$nombre busca por folio, empresa y producto, a $ancho', (
        tester,
      ) async {
        tester.view
          ..physicalSize = Size(ancho, 900)
          ..devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final base = BaseLocal(NativeDatabase.memory());
        final copia = Copia(
          usuario: 'yo',
          base: base,
          pedir: (_) async => {
            'huella': 'x',
            'proveedores': <Object>[],
            'folios': [
              _folio('SIC802', 'GRUPO DEMO', 'ROTOMARTILLO', 'PALA'),
              _folio('SIC801', 'PEÑA', 'REVOLVEDORA', 'CEMENTO'),
            ],
          },
        );
        await tester.pumpWidget(
          MaterialApp(
            theme: ancho < 1000 ? estiloDeCelular : estiloDeEscritorio,
            builder: conMedidas,
            home: Scaffold(body: modulo(copia)),
          ),
        );
        await tester.pumpAndSettle();
        final uno = find.textContaining('GRUPO DEMO');
        final otro = find.textContaining('PEÑA');
        for (final (texto, deUno, deOtro) in [
          ('', true, true),
          ('802', true, false),
          ('demo grupo', true, false),
          ('pena', false, true),
          ('rotomartillo bodega', true, false),
          ('revolvedóra', false, true),
          ('escalera', false, false),
        ]) {
          await tester.enterText(find.byType(TextField), texto);
          await tester.pumpAndSettle();
          expect(uno, deUno ? findsOneWidget : findsNothing, reason: texto);
          expect(otro, deOtro ? findsOneWidget : findsNothing, reason: texto);
        }
        expect(find.text('Sin resultados'), findsOneWidget);

        if (ancho < 1000 && nombre.contains('Costos')) {
          // Solo el producto buscado; todos si se busca el folio.
          await tester.enterText(find.byType(TextField), 'pala');
          await tester.pumpAndSettle();
          expect(find.textContaining('ROTOMARTILLO'), findsNothing);
          await tester.enterText(find.byType(TextField), 'sic802');
          await tester.pumpAndSettle();
          expect(find.textContaining('ROTOMARTILLO'), findsOneWidget);
          expect(find.text('PALA'), findsOneWidget);
        }
        await tester.pumpWidget(const SizedBox());
        copia.dispose();
        await base.close();
      });
    }
  }
}
