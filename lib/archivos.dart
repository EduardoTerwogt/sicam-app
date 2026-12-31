import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'recientes.dart';

Future<void> subirArchivo(String ruta, Uint8List contenido) async {
  try {
    await Supabase.instance.client.storage
        .from('archivos')
        .uploadBinary(
          ruta,
          contenido,
          fileOptions: FileOptions(
            contentType: switch (ruta.split('.').last) {
              'png' => 'image/png',
              'pdf' => 'application/pdf',
              _ => 'image/jpeg',
            },
          ),
        )
        // Un minuto y lo que tarde a 10 KB por segundo: el comprobante pesa más que una foto.
        .timeout(Duration(seconds: 60 + contenido.length ~/ 10000));
  } on StorageException catch (error) {
    // Ya había llegado en un intento anterior.
    if (error.statusCode != '409') rethrow;
  }
}

/// Un archivo guardado no cambia: el que lo reemplaza lleva otra ruta.
Future<Uint8List> descargarArchivo(String ruta) async =>
    archivosRecientes.leer<Uint8List>(ruta) ??
    await archivosRecientes.traer(
      ruta,
      () => Supabase.instance.client.storage
          .from('archivos')
          .download(ruta)
          .timeout(const Duration(seconds: 20)),
    );
