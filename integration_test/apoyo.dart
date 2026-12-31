import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart'
    show FilledButton, IconButton, ListTile;
import 'package:sicam/campo.dart';
import 'package:sicam/main.dart' as app;

/// En `true`, la app no alcanza la base. Cada prueba empieza con señal.
bool sinSenal = false;

class _Red extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = (_) => sinSenal ? 'PROXY 127.0.0.1:1' : 'DIRECT';
}

/// Abre la app, sin nadie dentro, y corre [pasos]. Si algo falla, guarda una captura de la pantalla.
void prueba(String nombre, Future<void> Function(WidgetTester) pasos) {
  final equipo = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(nombre, (tester) async {
    try {
      sinSenal = false;
      HttpOverrides.global = _Red();
      app.main();
      await tester.pump();
      await esperar(tester, _entradaOSalida);
      if (_salir.evaluate().isNotEmpty) await salir(tester);
      await pasos(tester);
      // Un error dibujado en la pantalla no detiene los pasos: se revisa al final.
      final error = tester.takeException();
      if (error != null) throw error;
    } catch (_) {
      // test_driver/integration_test.dart la recibe y la escribe en build/capturas.
      try {
        (equipo.reportData ??= {})[nombre] = await _captura(tester);
      } catch (error) {
        debugPrint('No se pudo guardar la captura: $error');
      }
      rethrow;
    }
  });
}

final _entrar = find.widgetWithText(FilledButton, 'Entrar');
final _salir = find.byTooltip('Salir');
final _entradaOSalida = find.byWidgetPredicate(
  (w) =>
      w is Campo && w.nombre == 'Usuario' ||
      w is IconButton && w.tooltip == 'Salir',
);

/// Los usuarios inventados de seed.sql: vendedor, operador y desactivado.
Future<void> entrar(
  WidgetTester tester,
  String usuario, [
  String contrasena = 'inventada',
]) async {
  await tester.enterText(find.widgetWithText(Campo, 'Usuario'), usuario);
  await tester.enterText(find.widgetWithText(Campo, 'Contraseña'), contrasena);
  await tester.tap(_entrar);
  await tester.pump();
}

Future<void> salir(WidgetTester tester) async {
  await tester.tap(_salir);
  await esperar(tester, _entrar);
}

Finder campo(String nombre) => find.byWidgetPredicate(
  (w) => w is Campo && w.nombre == nombre,
  description: 'el campo $nombre',
);

/// Toca, moviendo la pantalla si hace falta, y espera a que se quede quieta.
Future<void> tocar(WidgetTester tester, Finder donde) async {
  await tester.ensureVisible(donde);
  await tester.pump();
  await tester.tap(donde);
  await tester.pumpAndSettle();
}

const celular = Size(390, 844);
const escritorio = Size(1280, 800);

/// Entra como vendedor y abre una cotización vacía, aunque otra prueba dejara un borrador.
Future<void> abrirCotizacion(WidgetTester tester, Size pantalla) async {
  await tester.binding.setSurfaceSize(pantalla);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await entrar(tester, 'vendedor');
  await esperar(tester, find.text('Nueva cotización'));
  await tocar(tester, find.text('Nueva cotización'));
  await esperar(tester, campo('Empresa'));
  final vaciar = pantalla == celular
      ? find.byTooltip('Empezar de nuevo')
      : find.text('Empezar de nuevo');
  if (vaciar.evaluate().isNotEmpty) await tocar(tester, vaciar);
}

/// En la tabla de escritorio: escribe en un campo que busca y toca una opción.
Future<void> elegir(
  WidgetTester tester,
  String nombre,
  String escrito,
  String opcion,
) async {
  await tester.enterText(campo(nombre), escrito);
  final fila = find.widgetWithText(ListTile, opcion);
  await esperar(tester, fila);
  await tocar(tester, fila);
}

/// Espera a que aparezca, como lo haría una persona mientras la base contesta.
Future<void> esperar(WidgetTester tester, Finder buscado) async {
  final limite = DateTime.now().add(const Duration(seconds: 15));
  while (buscado.evaluate().isEmpty && DateTime.now().isBefore(limite)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(buscado, findsOneWidget);
}

/// Espera a que ya no esté.
Future<void> esperarQueSeVaya(WidgetTester tester, Finder buscado) async {
  final limite = DateTime.now().add(const Duration(seconds: 25));
  while (buscado.evaluate().isNotEmpty && DateTime.now().isBefore(limite)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(buscado, findsNothing);
}

Future<String> _captura(WidgetTester tester) async {
  await tester.pump();
  final pantalla = tester.binding.renderViews.first;
  // La captura propia de integration_test no existe en Windows ni en Linux.
  // ignore: invalid_use_of_protected_member
  final capa = pantalla.layer! as OffsetLayer;
  final imagen = await capa.toImage(
    Offset.zero & pantalla.flutterView.physicalSize,
  );
  final png = await imagen.toByteData(format: ImageByteFormat.png);
  return base64Encode(png!.buffer.asUint8List());
}
