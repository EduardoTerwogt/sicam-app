import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sicam/archivos.dart';
import 'package:sicam/cotizador/buscador.dart';
import 'package:sicam/cotizador/folios.dart';
import 'package:sicam/cotizador/guardar.dart';
import 'package:sicam/recientes.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cotizador/folios_test.dart' show folioInventado;

Map<String, dynamic> _fila(String folio) => {
  'folio': folio,
  'fecha': '30-dic-2026',
  'empresa': 'INVENTADA',
  'obra': null,
  'estatus': 'Pendiente',
  'falta_precio': false,
  'total': 100,
};

/// Lo que se le pidió a la base simulada, y lo que contesta.
final _pedidos = <String>[];
var _folios = [_fila('SIC901')];
var _hayRed = true;
var _vez = 1;
var _ocupada = false;

Future<http.Response> _contestar(http.Request pedido) async {
  final que = pedido.url.pathSegments.last;
  _pedidos.add(que);
  await Future<void>.delayed(const Duration(milliseconds: 50));
  if (!_hayRed) throw const SocketException('sin red');
  if (_ocupada) return http.Response('ocupado', 503, request: pedido);
  final datos = switch (que) {
    'abrir_folio' => <String, dynamic>{},
    'precios_por_completar' => [
      {'id': 'p$_vez', 'nombre': 'PALA $_vez', 'cantidad': 1},
    ],
    'token' => {
      'access_token': 'a.eyJzdWIiOiIxIiwiZXhwIjo5OTk5OTk5OTk5fQ.c',
      'refresh_token': 'x',
      'token_type': 'bearer',
      'expires_in': 3600,
      'user': {
        'id': '1',
        'aud': 'authenticated',
        'app_metadata': <String, dynamic>{},
        'user_metadata': <String, dynamic>{},
        'created_at': '2026-12-30T00:00:00Z',
      },
    },
    'buscar_folios' => _folios,
    'buscar_productos' => [
      {'id': 'p', 'nombre': 'PALA', 'unitario': 1, 'igual': false},
    ],
    _ => null,
  };
  return http.Response(
    jsonEncode(datos),
    200,
    request: pedido,
    headers: {'content-type': 'application/json'},
  );
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    await Supabase.initialize(
      url: 'http://localhost',
      publishableKey: 'x',
      debug: false,
      authOptions: const FlutterAuthClientOptions(
        localStorage: EmptyLocalStorage(),
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
      httpClient: MockClient(_contestar),
    );
    await Supabase.instance.client.auth.signInWithPassword(
      email: 'vendedor@sicam.internal',
      password: 'x',
    );
  });
  setUp(() {
    olvidarRecientes();
    _pedidos.clear();
    _hayRed = true;
    _folios = [_fila('SIC901')];
  });

  Future<void> abrirInicio(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: UltimosFolios(key: UniqueKey(), alAbrir: (_) {}),
      ),
    ),
  );

  testWidgets('VEN-1: lo ya visto sale al momento y se cambia por lo nuevo', (
    tester,
  ) async {
    await abrirInicio(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    await tester.pumpAndSettle();
    _folios = [_fila('SIC902')];
    await abrirInicio(tester);
    expect(find.textContaining('SIC901'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.textContaining('SIC902'), findsOneWidget);
    expect(find.textContaining('SIC901'), findsNothing);

    // Sin red no se quita, y se dice.
    _hayRed = false;
    await abrirInicio(tester);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.textContaining('SIC902'), findsOneWidget);
    expect(find.text('Sin conexión. Es lo último que se vio.'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('VEN-1: lo que cambia aparece solo, y tapado no gasta datos', (
    tester,
  ) async {
    await abrirInicio(tester);
    await tester.pumpAndSettle();
    _folios = [_fila('SIC902')];
    huboCambios.value++;
    await tester.pump(); // Mientras llega, lo anterior sigue a la vista.
    expect(find.textContaining('SIC901'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.textContaining('SIC902'), findsOneWidget);

    final navegador = tester.state<NavigatorState>(find.byType(Navigator));
    navegador
        .push(MaterialPageRoute<void>(builder: (_) => const Scaffold()))
        .ignore();
    await tester.pumpAndSettle();
    _pedidos.clear();
    _folios = [_fila('SIC903')];
    huboCambios.value++;
    huboCambios.value++;
    await tester.pumpAndSettle();
    expect(_pedidos, isNot(contains('buscar_folios')));
    navegador.pop();
    await tester.pumpAndSettle();
    expect(find.textContaining('SIC903'), findsOneWidget);
    expect(_pedidos.where((p) => p == 'buscar_folios'), hasLength(1));
  });

  testWidgets('VEN-1: si falló la red al actualizar, lo intenta solo', (
    tester,
  ) async {
    await abrirInicio(tester);
    await tester.pumpAndSettle();
    _folios = [_fila('SIC902')];
    _hayRed = false;
    huboCambios.value++;
    await tester.pumpAndSettle();
    expect(find.textContaining('SIC901'), findsOneWidget);
    _hayRed = true;
    await tester.pump(const Duration(seconds: 31));
    await tester.pumpAndSettle();
    expect(find.textContaining('SIC902'), findsOneWidget);
  });

  testWidgets('VEN-1: si el servidor falla al actualizar, lo visto se queda', (
    tester,
  ) async {
    await abrirInicio(tester);
    await tester.pumpAndSettle();
    _ocupada = true;
    addTearDown(() => _ocupada = false);
    huboCambios.value++;
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump();
    expect(find.textContaining('SIC901'), findsOneWidget);
    expect(find.textContaining('No se pudo actualizar'), findsOneWidget);
    await tester.pumpAndSettle();
  });

  testWidgets('CIE-1: lo que llega no mueve los precios que se escriben', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: Detalle(folioInventado()))),
    );
    await tester.scrollUntilVisible(find.text('Completar precios'), 200);
    await tester.tap(find.text('Completar precios'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '190');
    _vez = 2;
    huboCambios.value++;
    await tester.pumpAndSettle();
    expect(find.text('PALA 1'), findsOneWidget);
    expect(find.text('190'), findsOneWidget);
  });

  testWidgets('VEN-1: al abrir la app ya está lo último, solo de quien entró', (
    tester,
  ) async {
    await tester.runAsync(() async {
      await recordarUltimos([_fila('SIC903')], '1');
      foliosRecientes.vaciar(); // Se cerró la app.
      await reanudarUltimos();
    });
    await abrirInicio(tester);
    expect(find.textContaining('SIC903'), findsOneWidget);
    await tester.pumpAndSettle();

    await tester.runAsync(() async {
      final equipo = await SharedPreferences.getInstance();
      await equipo.setString(
        ultimosFolios,
        jsonEncode({
          'de': 'otro',
          'folios': [_fila('SIC904')],
        }),
      );
      foliosRecientes.vaciar();
      await reanudarUltimos();
      expect(foliosRecientes.leer<List<Fila>>(ultimosFolios), isNull);
      expect(equipo.getString(ultimosFolios), isNull);
    });
  });

  test('ADM-1: al salir no queda nada de quien estaba', () async {
    await recordarUltimos([_fila('SIC905')], '1');
    final tarde = foliosRecientes.traer(
      'SIC905',
      () => Future.delayed(const Duration(milliseconds: 20), () => 'dato'),
    );
    olvidarRecientes();
    await tarde;
    await reanudarUltimos();
    expect(foliosRecientes.leer<String>('SIC905'), isNull);
    expect(foliosRecientes.leer<List<Fila>>(ultimosFolios), isNull);
  });

  test('ADM-1: lo que pidió quien ya salió no se guarda para otro', () async {
    await recordarUltimos([_fila('SIC906')], 'otro');
    await reanudarUltimos();
    expect(foliosRecientes.leer<List<Fila>>(ultimosFolios), isNull);
  });

  test('COT-3: después de guardar se busca de nuevo', () async {
    await buscarEn(Catalogo.productos, 'PALA');
    await completarPrecios('SIC901', {'p': 120});
    await buscarEn(Catalogo.productos, 'PALA');
    expect(_pedidos.where((p) => p == 'buscar_productos'), hasLength(2));
  });

  test('COT-3: la misma búsqueda no se vuelve a bajar', () async {
    await buscarEn(Catalogo.productos, 'PALA');
    await buscarEn(Catalogo.productos, 'PALA');
    expect(_pedidos, ['buscar_productos']);
  });

  test('VEN-1: un archivo ya visto no se vuelve a bajar', () async {
    await descargarArchivo('SIC901/final.pdf');
    await descargarArchivo('SIC901/final.pdf');
    expect(_pedidos, ['final.pdf']);
  });

  test('se quita primero lo más viejo', () async {
    final recientes = Recientes(2);
    for (final clave in ['a', 'b', 'a', 'c']) {
      await recientes.traer(clave, () async => clave);
    }
    expect(recientes.leer<String>('b'), isNull);
    expect(recientes.leer<String>('a'), 'a');
  });

  testWidgets('VEN-2: si no se canceló lo dice, aunque ya se haya cerrado', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(1280, 800)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final datos = folioInventado()
      ..['pendientes'] = [
        {'partida': 'p', 'nombre': 'VARILLA', 'falta': 50, 'unitario': 1},
      ];
    Future<void> ver({required bool cancelando}) => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Detalle(datos, cancelando: cancelando, alCancelar: (_) {}),
        ),
      ),
    );
    await ver(cancelando: true);
    await tester.tap(find.text('Todo lo pendiente'));
    await tester.pump();
    _hayRed = false;
    await tester.tap(find.text('Cancelar 50 piezas'));
    await tester.pump();
    await ver(cancelando: false);
    expect(find.text('Cancelar piezas'), findsNothing);
    await tester.pumpAndSettle();
    expect(find.textContaining('Sin conexión'), findsOneWidget);
  });
}
