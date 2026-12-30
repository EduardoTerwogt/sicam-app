import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/cotizador/folios.dart';

/// Lo que regresa consultar_folio.
Map<String, dynamic> _folio({num? costo, String estatus = 'Entregado'}) => {
  'folio': 'SIC900',
  'estatus': estatus,
  'productos': [
    {
      'nombre': 'PALA',
      'pedido': 2,
      'entregado': 2,
      'cancelado': 0,
      'estatus': 'Entregado',
      'falta_precio': true,
    },
    {
      'nombre': 'FLETE',
      'pedido': null,
      'entregado': 0,
      'cancelado': null,
      'estatus': 'Entregado',
      'falta_precio': false,
    },
  ],
  'versiones': [
    {
      'clave': 'v',
      'numero': 1,
      'fecha': '28-dic-2026',
      'vigente': true,
      'empresa': {'id': 'e', 'nombre': 'DEMO', 'elegida': true},
      'obra': null,
      'contacto': {'id': null, 'nombre': '', 'telefono': '', 'correo': ''},
      'con_iva': true,
      'descuento_tipo': 'monto',
      'descuento': 10,
      'partidas': [
        {'nombre': 'PALA', 'cantidad': 2, 'unitario': 100, 'costo': costo},
        {'nota': 'URGE'},
      ],
    },
  ],
  'entregas': [
    {
      'id': 'n',
      'fecha': '29-dic-2026',
      'hora': '10:00',
      'recibe': 'SR. X',
      'telefono': null,
      'comentarios': null,
      'productos': <dynamic>[],
    },
  ],
  'archivos': [
    {'tipo': 'cotizacion', 'ruta': 'a', 'fecha': 'x', 'version': 1},
    {'tipo': 'comprobante', 'ruta': 'b', 'fecha': 'x', 'entrega': 'n'},
    {'tipo': 'final', 'ruta': 'c', 'fecha': '30-dic-2026', 'entrega': null},
  ],
};

Future<void> _ver(WidgetTester tester, Map<String, dynamic> datos) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: SingleChildScrollView(child: Detalle(datos))),
      ),
    );

void main() {
  testWidgets('VEN-1: cada archivo aparece una vez, con lo que lo distingue', (
    tester,
  ) async {
    await _ver(tester, _folio());
    expect(find.text('SIC900 Cotización.pdf'), findsOneWidget);
    expect(find.text('SIC900 Comprobante 1.pdf'), findsOneWidget);
    expect(find.text('29-dic-2026 · SR. X'), findsNWidgets(2));
    expect(find.text('SIC900 Final.pdf'), findsOneWidget);
    expect(find.text('Falta precio'), findsOneWidget);
  });

  testWidgets('VEN-1: la utilidad resta costo con IVA y descuento', (
    tester,
  ) async {
    await _ver(tester, _folio(costo: 50));
    // 200 − 116 − 10
    expect(find.text(r'$74.00'), findsOneWidget);
    await _ver(tester, _folio());
    expect(find.text('Faltan costos'), findsOneWidget);
    await _ver(tester, _folio(estatus: 'Cancelado'));
    expect(find.text('Utilidad'), findsNothing);
  });
}
