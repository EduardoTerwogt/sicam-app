import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
  timeout: const Duration(minutes: 10), // Antes que el límite de GitHub.
  writeResponseOnFailure: true,
  responseDataCallback: (capturas) async {
    for (final MapEntry(key: nombre, value: png) in (capturas ?? {}).entries) {
      final archivo = nombre
          .replaceAll(RegExp(r'[^\wáéíóúñÁÉÍÓÚÑ]+'), ' ')
          .trim();
      final captura = File('build/capturas/$archivo.png');
      await captura.create(recursive: true);
      await captura.writeAsBytes(base64Decode(png as String));
      stdout.writeln('Captura: ${captura.path}');
    }
  },
);
