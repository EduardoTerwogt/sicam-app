import 'package:drift/native.dart';
import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/campo.dart';
import 'package:sicam/cotizador/campos.dart' show CampoNumero;
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/entregas/costos.dart';
import 'package:sicam/teclado.dart';

Future<void> _costo(WidgetTester tester, String cuanto) =>
    tester.enterText(find.byType(CampoNumero), cuanto);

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
          _folio('SIC001', {'PALA': false}),
        ],
      },
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Costos(copia))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('PALA'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    expect(find.text('Escribe el costo'), findsOneWidget);
    await _costo(tester, '10');
    await tester.enterText(find.byType(Campo), 'FERRE');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Regresar'));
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

  testWidgets(
    'CIE-3: si llega otro folio o producto, no cambia lo que se captura',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 800)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      var folios = [
        _folio('SIC001', {'pala': false, 'pico': false}),
      ];
      var huella = 0;
      final base = BaseLocal(NativeDatabase.memory());
      final copia = Copia(
        usuario: 'yo',
        base: base,
        pedir: (_) async => {
          'huella': '${huella++}',
          'proveedores': <Object>[],
          'folios': folios,
        },
      );
      await tester.pumpWidget(MaterialApp(home: Scaffold(body: Costos(copia))));
      await tester.pumpAndSettle();
      expect(find.byType(CampoNumero), findsNothing); // Nada abierto al entrar.
      // Tampoco si se encontró por el producto que otra persona registra.
      await tester.enterText(find.byType(CampoDeBusqueda), 'pala');
      await tester.pumpAndSettle();
      await tester.tap(find.text('SIC001'));
      await tester.pumpAndSettle();
      await _costo(tester, '10');
      await tester.pumpAndSettle();

      folios = [
        _folio('SIC002', {'cable': false}),
        _folio('SIC001', {'cono': false, 'pala': false, 'pico': false}),
      ];
      await copia.actualizar();
      await tester.pumpAndSettle();
      expect(find.text('SIC001 · 2 piezas'), findsOneWidget);
      expect(find.text(r'$23.20'), findsOneWidget);

      // Otra persona lo registró: no pasa a otro producto sin avisar.
      folios = [
        _folio('SIC001', {'cono': false, 'pala': true, 'pico': false}),
      ];
      await copia.actualizar();
      await tester.pumpAndSettle();
      expect(find.text('Guardar'), findsNothing);
      expect(
        find.text('Ese costo ya se registró. Elige otro producto.'),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
      copia.dispose();
      await base.close();
    },
  );

  testWidgets('CIE-3: cambiar el ancho a media captura no pierde nada', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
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
          _folio('SIC001', {'pala': false, 'pico': false}),
          _folio('SIC002', {'cable': false}),
        ],
      },
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Costos(copia))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('SIC001'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('pico'));
    await tester.pumpAndSettle();
    await _costo(tester, '10');
    await tester.pumpAndSettle();

    // Angosta, solo queda el folio abierto; ancha, vuelve la tabla.
    for (final (ancho, tabla) in [(700.0, findsNothing), (1280.0, findsOne)]) {
      tester.view.physicalSize = Size(ancho, 800);
      await tester.pumpAndSettle();
      expect(find.text('SIC001 · 2 piezas'), findsOneWidget);
      expect(find.text(r'$23.20'), findsOneWidget);
      expect(find.text('SIC002'), tabla);
    }
    await tester.binding.handlePopRoute(); // Regresar cierra el detalle.
    await tester.pumpAndSettle();
    expect(find.text('Total costo'), findsNothing);
    expect(find.text('2 productos'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    copia.dispose();
    await base.close();
  });

  testWidgets('CIE-3: salir sin guardar la corrección lo dice y deja seguir', (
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
        'proveedores': <Object>[],
        'folios': [
          _folio('SIC001', {'pala': false, 'pico': false}),
        ],
      },
    );
    await tester.pumpWidget(MaterialApp(home: Scaffold(body: Costos(copia))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('pala'));
    await tester.pumpAndSettle();
    await _costo(tester, '10');
    await tester.enterText(find.byType(Campo), 'FERRE');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guardar'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Corregir'));
    await tester.pumpAndSettle();
    await _costo(tester, '20');
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Regresar'));
    await tester.pumpAndSettle();
    expect(find.text('El costo no se corrigió'), findsOneWidget);
    await tester.tap(find.text('Corregir'));
    await tester.pumpAndSettle();
    expect(find.text(r'$46.40'), findsOneWidget); // lo escrito sigue ahí
    await tester.pumpWidget(const SizedBox());
    copia.dispose();
    await base.close();
  });

  testWidgets(
    'CIE-3: las flechas conservan lo escrito, y se deshace y rehace',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 800)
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
            _folio('SIC001', {'pala': false, 'pico': false}),
          ],
        },
      );
      final navegador = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Teclado(
              navegador: () => navegador.currentState,
              child: Navigator(
                key: navegador,
                onGenerateRoute: (_) => MaterialPageRoute<void>(
                  builder: (_) => Scaffold(body: Costos(copia)),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> tecla(
        LogicalKeyboardKey una, [
        LogicalKeyboardKey? con,
      ]) async {
        if (con != null) await tester.sendKeyDownEvent(con);
        await tester.sendKeyEvent(una);
        if (con != null) await tester.sendKeyUpEvent(con);
        await tester.pumpAndSettle();
      }

      await tester.tap(find.text('SIC001'));
      await tester.pumpAndSettle();
      await tecla(LogicalKeyboardKey.arrowRight);
      await _costo(tester, '10');
      await tester.enterText(find.byType(Campo), 'UNO');
      await tester.pumpAndSettle();
      await tecla(LogicalKeyboardKey.arrowDown);
      await _costo(tester, '20');
      await tester.enterText(find.byType(Campo), 'DOS');
      await tester.pumpAndSettle();
      await tecla(LogicalKeyboardKey.keyZ, LogicalKeyboardKey.controlLeft);
      expect(find.text('DOS'), findsNothing);
      await tecla(LogicalKeyboardKey.keyY, LogicalKeyboardKey.controlLeft);
      expect(find.text('DOS'), findsOneWidget);
      await tecla(LogicalKeyboardKey.arrowUp);
      expect(find.text('UNO'), findsOneWidget);
      expect(find.text(r'$23.20'), findsOneWidget);

      // Deshacer regresa al producto donde se escribió.
      await tecla(LogicalKeyboardKey.keyZ, LogicalKeyboardKey.controlLeft);
      expect(find.text('UNO'), findsNothing);
      expect(find.text('DOS'), findsNothing);
      expect(find.text(r'$46.40'), findsOneWidget);
      await tecla(LogicalKeyboardKey.keyY, LogicalKeyboardKey.controlLeft);
      expect(find.text('DOS'), findsOneWidget);

      // Escape cierra primero las sugerencias, y después el detalle.
      await tester.enterText(find.byType(Campo), 'FERR');
      await tester.pumpAndSettle();
      expect(find.text('FERRETERÍA'), findsOneWidget);
      await tecla(LogicalKeyboardKey.escape);
      expect(find.text('FERRETERÍA'), findsNothing);
      expect(find.text('Guardar'), findsOneWidget);
      await tecla(LogicalKeyboardKey.escape);
      expect(find.text('Guardar'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      copia.dispose();
      await base.close();
    },
  );
}

/// Un folio entregado; cada producto dice si ya tiene costo.
Map<String, Object?> _folio(String folio, Map<String, bool> productos) => {
  'id': folio,
  'folio': folio,
  'estatus': 'Entregado',
  'empresa': 'DEMO',
  'obra': null,
  'contacto': null,
  'telefono': null,
  'partidas': [
    for (final MapEntry(key: id, value: conCosto) in productos.entries)
      {
        'id': id,
        'descripcion': id,
        'pedido': 2,
        'entregado': 2,
        'falta': 0,
        'con_entrega': true,
        'pendiente': false,
        'con_costo': conCosto,
      },
  ],
  'entregas': <Object>[],
};
