import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/administracion/acceso.dart';
import 'package:sicam/campo.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

String _parte(Object datos) =>
    base64Url.encode(utf8.encode(jsonEncode(datos))).replaceAll('=', '');

http.Response _json(http.Request pedido, Object? datos, [int estado = 200]) =>
    http.Response(
      jsonEncode(datos),
      estado,
      request: pedido,
      headers: {'content-type': 'application/json'},
    );

final _vence = DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600;
final _sesion = {
  'access_token':
      '${_parte({'alg': 'HS256'})}.${_parte({'sub': '1', 'exp': _vence})}.x',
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
};

class _SinGuardar extends GotrueAsyncStorage {
  @override
  Future<String?> getItem({required String key}) async => null;
  @override
  Future<void> removeItem({required String key}) async {}
  @override
  Future<void> setItem({required String key, required String value}) async {}
}

/// Cómo contesta la base simulada en cada prueba.
var _demora = Duration.zero;
var _estadoPermiso = 200;
String? _permiso = 'total';

Future<http.Response> _contestar(http.Request pedido) async {
  switch (pedido.url.pathSegments.last) {
    case 'token':
      await Future<void>.delayed(_demora);
      return _json(pedido, _sesion);
    case 'entrar':
      return _json(
        pedido,
        _estadoPermiso == 200 ? _permiso : {'message': 'falla'},
        _estadoPermiso,
      );
    default:
      return http.Response('', 204);
  }
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await Supabase.initialize(
      url: 'http://localhost',
      publishableKey: 'x',
      debug: false,
      authOptions: FlutterAuthClientOptions(
        localStorage: const EmptyLocalStorage(),
        pkceAsyncStorage: _SinGuardar(),
        autoRefreshToken: false,
        detectSessionInUri: false,
      ),
      httpClient: MockClient(_contestar),
    );
  });

  // Lo que quedó guardado en el equipo.
  setUp(() => SharedPreferences.setMockInitialValues({'permiso-1': 'total'}));

  Future<void> entrar(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Acceso(abrir: Text.new, conectar: () async {}),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(Campo, 'Usuario'), 'vendedor');
    await tester.enterText(find.widgetWithText(Campo, 'Contraseña'), 'x');
    await tester.tap(find.text('Entrar'));
  }

  testWidgets('ADM-1: si no se puede leer el permiso, deja salir', (
    tester,
  ) async {
    _demora = Duration.zero;
    _estadoPermiso = 400;
    await entrar(tester);
    await tester.pumpAndSettle();
    expect(find.text('Algo falló. Intenta de nuevo.'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    await tester.tap(find.text('Salir'));
    await tester.pumpAndSettle();
    expect(find.text('Entrar'), findsOneWidget);
  });

  testWidgets('ADM-1: con mala señal, abre cuando la entrada llega tarde', (
    tester,
  ) async {
    _demora = const Duration(seconds: 17);
    _estadoPermiso = 200;
    await entrar(tester);
    await tester.pump(const Duration(seconds: 16));
    expect(find.text('Sin conexión'), findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.text('total'), findsOneWidget);
  });

  testWidgets('ENT-7: abre con el permiso guardado y luego lo confirma', (
    tester,
  ) async {
    // La sesión de la prueba anterior sigue abierta.
    Future<void> reabrir(int estado, String? permiso) async {
      _estadoPermiso = estado;
      _permiso = permiso;
      await tester.pumpWidget(const SizedBox());
      await tester.pumpWidget(
        MaterialApp(
          home: Acceso(abrir: Text.new, conectar: () async {}),
        ),
      );
      await tester.pumpAndSettle();
    }

    _demora = Duration.zero;
    await reabrir(500, null);
    expect(find.text('total'), findsOneWidget);

    await reabrir(200, 'operador');
    expect(find.text('operador'), findsOneWidget);

    await reabrir(200, null);
    expect(find.text('Usuario desactivado'), findsOneWidget);
    expect(find.text('Entrar'), findsOneWidget);
  });

  test('ADM-1: el aviso dice por qué no se pudo entrar', () {
    for (final error in [
      const SocketException(''),
      TimeoutException(''),
      http.ClientException(''),
      AuthRetryableFetchException(),
      // Así envuelve la falla de red al subir un archivo.
      const StorageException('x', statusCode: 'SocketException'),
    ]) {
      expect(motivo(error), 'Sin conexión');
    }
    expect(
      sinConexion(const StorageException('x', statusCode: '413')),
      isFalse,
    );
    expect(
      motivo(const AuthApiException('', code: 'user_banned')),
      'Usuario desactivado',
    );
    expect(motivo(StateError('')), 'Algo falló. Intenta de nuevo.');
  });

  testWidgets(
    'ADM-1: si la sesión terminó con la app cerrada, no deja totales',
    (tester) async {
      SharedPreferences.setMockInitialValues({'ultimos': '{"de":"1"}'});
      await tester.runAsync(salir);
      await tester.pumpWidget(
        MaterialApp(
          home: Acceso(abrir: Text.new, conectar: () async {}),
        ),
      );
      await tester.pumpAndSettle();
      final equipo = await SharedPreferences.getInstance();
      expect(equipo.getString('ultimos'), isNull);
    },
  );
}
