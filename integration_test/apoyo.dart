import 'dart:convert';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sicam/main.dart' as app;

/// Abre la app y corre [pasos]. Si algo falla, guarda una captura de la pantalla.
void prueba(String nombre, Future<void> Function(WidgetTester) pasos) {
  final equipo = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(nombre, (tester) async {
    try {
      app.main();
      await tester.pump();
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

/// Espera a que aparezca, como lo haría una persona mientras la base contesta.
Future<void> esperar(WidgetTester tester, Finder buscado) async {
  final limite = DateTime.now().add(const Duration(seconds: 15));
  while (buscado.evaluate().isEmpty && DateTime.now().isBefore(limite)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(buscado, findsOneWidget);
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
