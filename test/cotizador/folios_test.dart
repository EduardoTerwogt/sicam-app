import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/cotizador/folios.dart';
import 'package:sicam/entregas/copia.dart';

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
    {
      'nombre': 'CEMENTO',
      'pedido': 0,
      'entregado': 5,
      'cancelado': 0,
      'estatus': 'Entregado',
      'falta_precio': false,
    },
    {
      'nombre': 'VARILLA',
      'pedido': 1200,
      'entregado': 350,
      'cancelado': 800,
      'estatus': 'En parte',
      'falta_precio': false,
    },
  ],
  'versiones': [
    {
      'clave': 'v',
      'numero': 1,
      'fecha': '28-dic-2026',
      'vigente': true,
      'empresa': {'id': 'e', 'nombre': 'DEMO'},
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

  testWidgets('CIE-2: dice si el final se está creando', (tester) async {
    final datos = _folio()..['archivos'] = <dynamic>[];
    // Llegó tarde una entrega de algo sin precio: el nuevo final lo espera.
    await _ver(tester, {...datos, 'final': 'creando'});
    expect(find.text('Falta un precio'), findsOneWidget);
    final [pala, ...] = datos['productos'] as List;
    (pala as Map)['falta_precio'] = false;
    await _ver(tester, {...datos, 'final': 'creando'});
    expect(find.text('SIC900 Final.pdf'), findsOneWidget);
    expect(find.text('Creando…'), findsOneWidget);
    await _ver(tester, datos);
    expect(find.text('SIC900 Final.pdf'), findsNothing);
    // Llegó otra entrega: el anterior ya no se ofrece, y después solo el último.
    await _ver(tester, {
      ..._folio(),
      'productos': datos['productos'],
      'final': 'creando',
    });
    expect(find.text('SIC900 Final.pdf'), findsOneWidget);
    expect(find.text('Creando…'), findsOneWidget);
    final dos = _folio();
    (dos['archivos'] as List).add({
      'tipo': 'final',
      'ruta': 'd',
      'fecha': '31-dic-2026',
      'entrega': null,
    });
    await _ver(tester, dos);
    expect(find.text('SIC900 Final.pdf'), findsOneWidget);
    expect(find.text('31-dic-2026'), findsOneWidget);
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

  testWidgets('VEN-1: el avance cabe en un celular con letra grande', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 740);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _ver(tester, _folio());
    expect(
      find.text('350 de 1200 entregadas · 800 canceladas'),
      findsOneWidget,
    );
    // Se entregó y después se quitó de la cotización.
    expect(
      find.text('5 entregadas · Ya no está en la cotización'),
      findsOneWidget,
    );
  });

  testWidgets('VEN-2: solo se cancela si falta entregar algo', (tester) async {
    final datos = _folio();
    await _ver(tester, datos);
    expect(find.text('Cancelar'), findsOneWidget);
    (datos['productos'] as List).removeLast();
    await _ver(tester, {...datos});
    expect(find.text('Cancelar'), findsNothing);
  });

  for (final ancho in [1280.0, 800.0]) {
    testWidgets('VEN-1: el teclado no aprieta una ventana baja de $ancho', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(ancho, 340);
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(tester.view.reset);
      final base = BaseLocal(NativeDatabase.memory());
      final copia = Copia(usuario: 'yo', base: base, pedir: (_) async => {});
      await tester.pumpWidget(MaterialApp(home: Folios(copia)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      copia.dispose();
      await base.close();
    });
  }
}
