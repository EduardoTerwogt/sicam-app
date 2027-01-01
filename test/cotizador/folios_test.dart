import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/cotizador/folios.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/estilo.dart';

/// Lo que regresa consultar_folio.
Map<String, dynamic> folioInventado({
  num? costo,
  String estatus = 'Entregado',
}) => {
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
      'id': 'entrega-n',
      'fecha': '29-dic-2026',
      'hora': '10:00',
      'recibe': 'SR. X',
      'telefono': null,
      'comentarios': null,
      'productos': <dynamic>[],
    },
  ],
  'pendientes': <dynamic>[],
  'cancelaciones': <dynamic>[],
  'archivos': [
    {'tipo': 'cotizacion', 'ruta': 'a', 'fecha': 'x', 'version': 1},
    {'tipo': 'comprobante', 'ruta': 'b', 'fecha': 'x', 'entrega': 'entrega-n'},
    {'tipo': 'final', 'ruta': 'c', 'fecha': '30-dic-2026', 'entrega': null},
  ],
};

/// Alto, para que se dibuje todo.
Future<void> _ver(
  WidgetTester tester,
  Map<String, dynamic> datos, [
  Size tamano = const Size(800, 2000),
]) {
  tester.view
    ..physicalSize = tamano
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  return tester.pumpWidget(MaterialApp(home: Scaffold(body: Detalle(datos))));
}

Future<void> _abrirProductos(WidgetTester tester) async {
  await tester.tap(find.text('4 productos'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'CIE-2: el final lleva la fecha de la primera versión, y una anterior su número',
    (tester) async {
      final datos = folioInventado();
      final [primera as Map<String, dynamic>] = datos['versiones'] as List;
      datos['versiones'] = [
        {...primera, 'numero': 2, 'fecha': '02-ene-2027'},
        {...primera, 'vigente': false},
      ];
      tester.view
        ..physicalSize = const Size(1280, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: estiloDeEscritorio,
          home: Scaffold(body: Detalle(datos)),
        ),
      );
      for (final nombre in const [
        'SIC900, DEMO - cotización.pdf',
        'SIC900, DEMO - cotización versión 1.pdf',
        'SIC900 - DEMO - 28, Diciembre - (FINAL FIRMADO).pdf',
      ]) {
        expect(find.byTooltip(nombre), findsOneWidget);
      }
    },
  );

  testWidgets('VEN-1: cada archivo aparece una vez, con lo que lo distingue', (
    tester,
  ) async {
    await _ver(tester, folioInventado());
    expect(find.text('Cotización.pdf'), findsOneWidget);
    expect(find.text('Comprobante 1.pdf'), findsOneWidget);
    expect(find.text('29-dic-2026 · SR. X'), findsNWidgets(2));
    expect(find.text('Final.pdf'), findsOneWidget);
    // Los productos se abren y se cierran con su título.
    expect(find.text('Falta precio'), findsNothing);
    await _abrirProductos(tester);
    expect(find.text('Falta precio'), findsOneWidget);
    await _abrirProductos(tester);
    expect(find.text('Falta precio'), findsNothing);
  });

  testWidgets(
    'VEN-1: en escritorio el total sigue a la vista con muchos productos',
    (tester) async {
      final datos = folioInventado(costo: 50);
      final [version as Map] = datos['versiones'] as List;
      version['partidas'] = [
        for (var i = 1; i <= 60; i++)
          {'nombre': 'TUBO $i', 'cantidad': 1, 'unitario': 100, 'costo': 50},
      ];
      tester.view
        ..physicalSize = const Size(1280, 700)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: estiloDeEscritorio,
          home: Scaffold(body: Detalle(datos)),
        ),
      );
      // Al entrar, cerrado: total, archivos y quién recibió.
      final total = find.text(r'$6,948.40');
      expect(find.text('TUBO 1'), findsNothing);
      expect(total.hitTestable(), findsOneWidget);
      expect(find.text('Documento final'), findsOneWidget);
      expect(
        find.byTooltip('Comprobante_SIC900_Entrega completa.pdf'),
        findsOneWidget,
      );
      expect(find.text('29-dic-2026 10:00'), findsOneWidget);
      final cerrado = tester.getTopLeft(total);

      await tester.tap(find.textContaining('Productos'));
      await tester.pumpAndSettle();
      expect(find.text('TUBO 1').hitTestable(), findsOneWidget);
      expect(total.hitTestable(), findsOneWidget);
      expect(tester.getBottomLeft(total).dy, greaterThan(640));
      final hoja = find.byType(Scrollable).first;
      await tester.drag(hoja, const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(find.text('TUBO 1').hitTestable(), findsNothing);
      expect(total.hitTestable(), findsOneWidget);
      // Al final, el total queda bajo el último y siguen los archivos.
      await tester.drag(hoja, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(
        tester.getTopLeft(total).dy,
        greaterThan(
          tester.getBottomLeft(find.text('CEMENTO').hitTestable()).dy,
        ),
      );
      expect(find.text('Final firmado').hitTestable(), findsOneWidget);

      // El título sigue arriba, para cerrarlos.
      await tester.tap(find.textContaining('Productos'));
      await tester.pumpAndSettle();
      expect(find.text('TUBO 60'), findsNothing);
      expect(tester.getTopLeft(total), cerrado);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('CIE-2: dice si el final se está creando', (tester) async {
    final datos = folioInventado()..['archivos'] = <dynamic>[];
    // Llegó tarde una entrega de algo sin precio: el nuevo final lo espera.
    await _ver(tester, {...datos, 'final': 'creando'});
    expect(find.text('Falta un precio'), findsOneWidget);
    final [pala, ...] = datos['productos'] as List;
    (pala as Map)['falta_precio'] = false;
    await _ver(tester, {...datos, 'final': 'creando'});
    expect(find.text('Final.pdf'), findsOneWidget);
    expect(find.text('Creando…'), findsOneWidget);
    await _ver(tester, datos);
    expect(find.text('Final.pdf'), findsNothing);
    // Llegó otra entrega: el anterior ya no se ofrece, y después solo el último.
    await _ver(tester, {
      ...folioInventado(),
      'productos': datos['productos'],
      'final': 'creando',
    });
    expect(find.text('Final.pdf'), findsOneWidget);
    expect(find.text('Creando…'), findsOneWidget);
    final dos = folioInventado();
    (dos['archivos'] as List).add({
      'tipo': 'final',
      'ruta': 'd',
      'fecha': '31-dic-2026',
      'entrega': null,
    });
    await _ver(tester, dos);
    expect(find.text('Final.pdf'), findsOneWidget);
    expect(find.text('31-dic-2026'), findsOneWidget);
  });

  testWidgets('VEN-1: la utilidad resta costo con IVA y descuento', (
    tester,
  ) async {
    await _ver(tester, folioInventado(costo: 50));
    // 200 − 116 − 10
    expect(find.text(r'$74.00'), findsOneWidget);
    await _ver(tester, folioInventado());
    expect(find.text('Faltan costos'), findsOneWidget);
    await _ver(tester, folioInventado(estatus: 'Cancelado'));
    expect(find.text('Utilidad'), findsNothing);
  });

  testWidgets('VEN-1: el avance cabe en un celular con letra grande', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await _ver(tester, folioInventado(), const Size(360, 2400));
    await _abrirProductos(tester);
    expect(find.textContaining('350 de 1200'), findsOneWidget);
    // Se entregó y después se quitó de la cotización.
    expect(find.textContaining('Ya no está en la cotización'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
  });

  testWidgets('COT-8: un folio cancelado no se modifica ni cambia de versión', (
    tester,
  ) async {
    for (final (estatus, cuantos) in [('Entregado', 1), ('Cancelado', 0)]) {
      final datos = folioInventado(estatus: estatus);
      final [primera as Map<String, dynamic>] = datos['versiones'] as List;
      datos['versiones'] = [
        {...primera, 'clave': 'otra', 'numero': 2},
        {...primera, 'vigente': false},
      ];
      await _ver(tester, datos);
      expect(find.text('Modificar'), findsNWidgets(cuantos));
      expect(find.text('Usar esta'), findsNWidgets(cuantos));
    }
  });

  testWidgets('VEN-2: solo se cancela si falta entregar algo', (tester) async {
    final datos = folioInventado();
    await _ver(tester, datos);
    expect(find.text('Cancelar'), findsOneWidget);
    (datos['productos'] as List).removeLast();
    await _ver(tester, {...datos});
    expect(find.text('Cancelar'), findsNothing);
  });

  testWidgets('VEN-2: lo cancelado no se cobra y dice quién lo canceló', (
    tester,
  ) async {
    final datos = folioInventado(estatus: 'Cancelado');
    datos['entregas'] = <dynamic>[];
    datos['productos'] = [
      {
        'nombre': 'PALA',
        'pedido': 2,
        'entregado': 0,
        'cancelado': 2,
        'estatus': 'Cancelado',
        'falta_precio': false,
      },
    ];
    datos['cancelaciones'] = [
      for (final (clave, cantidad) in [('a', 1), ('b', 1)])
        {
          'clave': clave,
          'quien': 'VENDEDOR $clave',
          'fecha': '30-dic-2026',
          'productos': [
            {'partida': 'p', 'nombre': 'PALA', 'cantidad': cantidad},
          ],
        },
    ];
    await _ver(tester, datos);
    // El descuento en pesos no deja el total negativo.
    expect(find.text(r'$0.00'), findsNWidgets(3)); // Subtotal, IVA y total.
    expect(find.text('1 pieza · VENDEDOR a · 30-dic-2026'), findsOneWidget);
    expect(find.text('Reactivar'), findsNWidgets(2));
    expect(find.text('Reactivar folio'), findsOneWidget);
    expect(find.text('Modificar'), findsNothing);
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
