import 'dart:convert';
import 'dart:io';

import 'package:integration_test/integration_test_driver.dart';

Future<void> main() => integrationDriver(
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
