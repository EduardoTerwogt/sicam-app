import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// ignore: depend_on_referenced_packages
import 'package:http/http.dart' as http;
// ignore: depend_on_referenced_packages
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sicam/barra.dart';
import 'package:sicam/campo.dart';
import 'package:sicam/cotizador/calculos.dart';
import 'package:sicam/cotizador/campos.dart';
import 'package:sicam/cotizador/cotizacion.dart';
import 'package:sicam/cotizador/cotizar.dart';
import 'package:sicam/estilo.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

const _celular = Size(360, 640);
const _escritorio = Size(1280, 800);

/// Lo que tarda en llegar el cliente, y si no hay red.
Completer<void>? _espera;
bool _sinRed = false;

/// Las claves con que se pidió folio, y cuáles ya se generaron.
final _pedidas = <String>[];
final _generadas = <String>{};

Finder _campo(String nombre) =>
    find.byWidgetPredicate((w) => w is Campo && w.nombre == nombre);
String _texto(WidgetTester tester, String nombre) =>
    tester.widget<Campo>(_campo(nombre)).controller.text;

Cotizacion _llena({double precio = 1234.5}) => Cotizacion()
  ..elegirEmpresa('e1', 'CONSTRUCTORA EJEMPLO')
  ..escribirContacto('ALGUIEN')
  ..confirmar()
  ..telefono = '55'
  ..agregar(
    Renglon(productoId: 'p1', nombre: 'CEMENTO', cantidad: 100, precio: precio),
  )
  ..agregar(Renglon(nombre: 'SIN PRECIO', cantidad: 1));

Future<void> _abrir(
  WidgetTester tester,
  Size tamano, {
  Cotizacion? borrador,
  String? texto,
  double letra = 1,
  Future<Widget> Function(Cotizacion)? generar,
  Widget? usuario,
}) async {
  SharedPreferences.setMockInitialValues({
    'cotizacion-null':
        ?(texto ?? (borrador == null ? null : jsonEncode(borrador.borrador()))),
  });
  SharedPreferences.resetStatic();
  tester.view
    ..physicalSize = tamano
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.textScaleFactorTestValue = letra;
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      theme: estiloDeCelular,
      builder: conMedidas,
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(
                builder: (_) => ConUsuario(
                  usuario,
                  child: Cotizar(
                    generar: generar ?? (_) async => const Text('LISTO'),
                  ),
                ),
              ),
            ),
            child: const Text('ABRIR'),
          ),
        ),
      ),
    ),
  );
  await _tocar(tester, find.text('ABRIR'));
}

Future<void> _tocar(WidgetTester tester, Finder que) async {
  await tester.tap(que);
  await tester.pumpAndSettle();
}

Future<void> _agregarCemento(WidgetTester tester) async {
  await _tocar(tester, find.text('Agregar producto o nota'));
  await tester.enterText(find.byType(TextField), 'cemento');
  await _pausa(tester);
  await _tocar(tester, find.textContaining('Agregar “').first);
  expect(find.text('Agregar producto o nota'), findsOneWidget);
}

/// Escribe y da tiempo a que conteste el buscador.
Future<void> _escribir(WidgetTester tester, String donde, String texto) async {
  await tester.enterText(_campo(donde), texto);
  await _pausa(tester);
}

Future<void> _enter(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await _pausa(tester);
}

Future<void> _pausa(WidgetTester tester) async {
  for (var i = 0; i < 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

http.Response _json(http.Request pedido, Object? cuerpo) => http.Response(
  jsonEncode(cuerpo),
  200,
  headers: {'content-type': 'application/json; charset=utf-8'},
  request: pedido,
);

Future<http.Response> _base(http.Request pedido) async {
  if (_sinRed) throw http.ClientException('sin red');
  final ruta = pedido.url.path;
  if (ruta.contains('buscar_empresas')) {
    return _json(pedido, [
      {
        'id': 'e1',
        'nombre': 'CONSTRUCTORA EJEMPLO',
        'obra': 'TORRE NORTE DE OFICINAS',
        'contacto': 'ING. PRUEBA',
        'igual': false,
      },
    ]);
  }
  if (ruta.contains('apartar_folio')) {
    final clave = (jsonDecode(pedido.body) as Map)['clave'] as String;
    if (_generadas.contains(clave)) return _json(pedido, null);
    if (!_pedidas.contains(clave)) _pedidas.add(clave);
    return _json(pedido, 'SIC90${_pedidas.indexOf(clave) + 1}');
  }
  if (ruta.contains('buscar_productos')) {
    return _json(pedido, [
      {'id': 'p1', 'nombre': 'PALA', 'unitario': 90, 'igual': false},
    ]);
  }
  await _espera?.future;
  return _json(pedido, {
    'iva_usual': false,
    'obras': <Object>[],
    'contactos': [
      {
        'id': 'c1',
        'nombre': 'ING. PRUEBA',
        'correo': null,
        'telefono': '1',
        'unida_a': null,
      },
    ],
    'versiones': <Object>[],
  });
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final peso in ['Regular', 'SemiBold']) {
      await (FontLoader(
        'Inter',
      )..addFont(rootBundle.load('assets/Inter-$peso.otf'))).load();
    }
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://localhost:1',
      publishableKey: 'x',
      httpClient: MockClient(_base),
    );
  });
  setUp(() {
    _espera = null;
    _sinRed = false;
    _pedidas.clear();
    _generadas.clear();
  });

  for (final ancho in [320.0, 360.0]) {
    for (final letra in [1.0, 1.5, 2.0]) {
      testWidgets('COT-2: cabe en $ancho con letra x$letra', (tester) async {
        await _abrir(
          tester,
          Size(ancho, 640),
          borrador: _llena(precio: 12345.5),
          letra: letra,
        );
        for (final paso in ['Productos', 'Total', 'Resumen']) {
          await _tocar(tester, find.text(paso).first);
        }
        expect(find.text('Generar cotización'), findsOneWidget);
      });
    }
  }

  testWidgets('COT-2: seguir escribiendo aunque lleguen los datos', (
    tester,
  ) async {
    _espera = Completer();
    await _abrir(tester, _celular, borrador: _llena());
    await tester.showKeyboard(_campo('Contacto'));
    await tester.enterText(_campo('Contacto'), 'ING');
    await tester.pump();
    _espera!.complete();
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isTrue);
    expect(_texto(tester, 'Contacto'), 'ING');
    expect(find.text('ING. PRUEBA'), findsOneWidget);
  });

  testWidgets('COT-3: Enter sin red no avanza y avisa; con red, elige', (
    tester,
  ) async {
    _sinRed = true;
    await _abrir(tester, _escritorio);
    await _escribir(tester, 'Empresa', 'CONSTRU');
    await _enter(tester);
    expect(tester.widget<Campo>(_campo('Empresa')).error, isNotNull);
    expect(tester.widget<Campo>(_campo('Empresa')).foco!.hasFocus, isTrue);
    _sinRed = false;
    await _enter(tester);
    expect(tester.widget<Campo>(_campo('Empresa')).error, isNull);
    await _enter(tester);
    expect(_texto(tester, 'Empresa'), 'CONSTRUCTORA EJEMPLO');
  });

  testWidgets('COT-2: en la lista, la obra y el contacto van bajo la empresa', (
    tester,
  ) async {
    await _abrir(tester, _escritorio);
    await _escribir(tester, 'Empresa', 'CONSTRU');
    final empresa = tester.getRect(find.text('CONSTRUCTORA EJEMPLO'));
    final detalle = tester.getRect(
      find.text('TORRE NORTE DE OFICINAS · ING. PRUEBA'),
    );
    expect(empresa.height, lessThan(30)); // Un solo renglón.
    expect(detalle.top, greaterThanOrEqualTo(empresa.bottom));
  });

  testWidgets('COT-5: un precio con muchos decimales se puede corregir', (
    tester,
  ) async {
    await _abrir(tester, _celular, borrador: _llena(precio: 129.3103448275862));
    await _tocar(tester, find.text('Productos'));
    await _tocar(tester, find.text('CEMENTO'));
    final precio = find
        .descendant(
          of: find.byWidgetPredicate(
            (w) => w is CampoNumero && w.etiqueta == 'Precio unitario',
          ),
          matching: find.byType(EditableText),
        )
        .first;
    await tester.enterText(precio, '129.310344827586');
    expect(
      tester.widget<EditableText>(precio).controller.text,
      '129.310344827586',
    );
  });

  testWidgets('COT-2: en escritorio se ven 20 partidas o más sin bajar', (
    tester,
  ) async {
    final larga = _llena()..renglones.clear();
    for (var i = 1; i <= 30; i++) {
      larga.agregar(Renglon(nombre: 'PRODUCTO $i', cantidad: 1, precio: 1));
    }
    await _abrir(tester, const Size(1470, 850), borrador: larga);
    expect(find.text('PRODUCTO 1').hitTestable(), findsOneWidget);
    expect(find.text('PRODUCTO 20').hitTestable(), findsOneWidget);
    // Los totales siguen a la vista, y las demás están al bajar.
    expect(find.text('Total').hitTestable(), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('PRODUCTO 30'),
      100,
      scrollable: find
          .ancestor(
            of: find.text('PRODUCTO 1'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    expect(find.text('PRODUCTO 30').hitTestable(), findsOneWidget);
  });

  testWidgets('COT-10: salir, vaciar y deshacer conservan el folio', (
    tester,
  ) async {
    await _abrir(tester, _celular);
    expect(find.text('SIC901'), findsOneWidget);
    await _tocar(tester, find.byTooltip('Regresar'));
    await _tocar(tester, find.text('ABRIR'));
    await tester.enterText(_campo('Contacto'), 'ALGUIEN');
    await tester.pumpAndSettle();
    await _tocar(tester, find.byTooltip('Empezar de nuevo'));
    expect(find.text('SIC901'), findsOneWidget);
    await _tocar(tester, find.text('Deshacer'));
    expect(_texto(tester, 'Contacto'), 'ALGUIEN');
    expect(find.text('SIC901'), findsOneWidget);
    expect(_pedidas, hasLength(1));
  });

  testWidgets('COT-10: sin red lo dice, y el folio llega solo', (tester) async {
    _sinRed = true;
    await _abrir(tester, _celular);
    expect(find.text('Folio al volver la señal'), findsOneWidget);
    _sinRed = false;
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('SIC901'), findsOneWidget);
  });

  testWidgets('COT-10: si ya se generó, al vaciar toma otro folio', (
    tester,
  ) async {
    final enviada = _llena()
      ..folio = 'SIC806'
      ..enviada = true;
    _generadas.add(enviada.clave);
    await _abrir(tester, _escritorio, borrador: enviada);
    expect(find.text('SIC806'), findsOneWidget);
    // Aunque no haya red al vaciar y ya se esté capturando la que sigue.
    _sinRed = true;
    await _tocar(tester, find.text('Empezar de nuevo'));
    await _escribir(tester, 'Contacto', 'ALGUIEN');
    _sinRed = false;
    await tester.pump(const Duration(seconds: 30));
    await tester.pumpAndSettle();
    expect(find.text('SIC901'), findsOneWidget);
    expect(_texto(tester, 'Contacto'), 'ALGUIEN');
  });

  testWidgets('COT-10: un borrador que no se pudo leer no se borra solo', (
    tester,
  ) async {
    await _abrir(tester, _celular, texto: 'ilegible');
    expect(find.textContaining('No se pudo recuperar'), findsOneWidget);
    expect(find.text('SIC901'), findsOneWidget);
    expect(
      (await SharedPreferences.getInstance()).getString('cotizacion-null'),
      'ilegible',
    );
  });

  testWidgets('COT-2: al salir se quita el aviso de deshacer', (tester) async {
    await _abrir(tester, _celular, borrador: _llena());
    await _tocar(tester, find.byTooltip('Empezar de nuevo'));
    expect(find.text('Deshacer'), findsOneWidget);
    await _tocar(tester, find.byTooltip('Regresar'));
    expect(find.text('ABRIR'), findsOneWidget);
    expect(find.text('Deshacer'), findsNothing);
  });

  testWidgets('COT-2: al agregar se quita el aviso de que faltan productos', (
    tester,
  ) async {
    final sinProductos = _llena()..renglones.clear();
    await _abrir(tester, _celular, borrador: sinProductos);
    await _tocar(tester, find.text('Siguiente'));
    await _tocar(tester, find.text('Siguiente'));
    expect(find.text('Agrega al menos un producto'), findsOneWidget);
    await _agregarCemento(tester);
    expect(find.text('Agrega al menos un producto'), findsNothing);
  });

  testWidgets('COT-2: al agregar no se pierde el deshacer de otro producto', (
    tester,
  ) async {
    final conUno = _llena()..renglones.removeLast();
    await _abrir(tester, _celular, borrador: conUno);
    await _tocar(tester, find.text('Siguiente'));
    await _tocar(tester, find.text('CEMENTO'));
    await _tocar(tester, find.text('Quitar'));
    await _agregarCemento(tester);
    expect(find.text('Deshacer'), findsOneWidget);
  });

  testWidgets('COT-2: avisa si quedó un producto escrito sin agregar', (
    tester,
  ) async {
    Cotizacion? generada;
    await _abrir(
      tester,
      _escritorio,
      borrador: _llena(),
      generar: (c) async {
        generada = c;
        return const Text('LISTO');
      },
    );
    await _escribir(tester, 'Agregar producto', 'PALA');
    await _tocar(tester, find.text('Generar cotización'));
    expect(find.textContaining('“PALA”'), findsOneWidget);
    expect(generada, isNull);

    // Se guarda con el borrador, y empezar de nuevo lo quita.
    await _tocar(tester, find.byTooltip('Regresar'));
    await _tocar(tester, find.text('ABRIR'));
    expect(_texto(tester, 'Agregar producto'), 'PALA');
    await _tocar(tester, find.text('Empezar de nuevo'));
    expect(_texto(tester, 'Agregar producto'), '');
  });

  testWidgets('COT-3: mientras se genera no se puede salir de la app', (
    tester,
  ) async {
    final espera = Completer<Widget>();
    var toques = 0;
    await _abrir(
      tester,
      _escritorio,
      borrador: _llena(),
      usuario: TextButton(onPressed: () => toques++, child: const Text('YO')),
      generar: (_) => espera.future,
    );
    await tester.tap(find.text('YO'));
    expect(toques, 1);
    await tester.tap(find.text('Generar cotización'));
    await tester.pump();
    expect(find.text('Generando…'), findsOneWidget);
    await tester.tap(find.text('YO'), warnIfMissed: false);
    expect(toques, 1);
    espera.complete(const Text('LISTO'));
    await tester.pumpAndSettle();
    expect(find.text('LISTO'), findsOneWidget);
  });

  testWidgets('COT-2: no genera mientras llegan los datos del cliente', (
    tester,
  ) async {
    _espera = Completer();
    await _abrir(
      tester,
      _escritorio,
      borrador: _llena(),
      generar: (_) async => const Text('LISTO'),
    );
    await _tocar(tester, find.text('Generar cotización'));
    expect(find.textContaining('Espera un momento'), findsOneWidget);
    expect(find.text('LISTO'), findsNothing);
    _espera!.complete();
    await tester.pumpAndSettle();
    await _tocar(tester, find.text('Generar cotización'));
    expect(find.text('LISTO'), findsOneWidget);
    expect(
      (await SharedPreferences.getInstance()).getString('cotizacion-null'),
      isNull,
    );
  });

  testWidgets(
    'COT-2: en escritorio, aun con importes grandes, las sumas se leen',
    (tester) async {
      final c = _llena(precio: 12500)
        ..tipoDescuento = TipoDescuento.porcentaje
        ..valorDescuento = 10
        ..cambiarIva(true);
      for (final ancho in [756.0, 1036.0]) {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                width: ancho,
                child: Material(
                  child: BarraDeTotales(
                    c,
                    ajustes: const Wrap(
                      children: [SizedBox(width: 330, height: 36)],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final suma = find.text('Subtotal');
        expect(
          // La letra de las pruebas es casi del doble de ancho que la de la app.
          tester.getRect(suma).height,
          greaterThan(tester.getSize(suma).height * 0.7),
          reason: 'a $ancho de ancho',
        );
      }
    },
  );
}
