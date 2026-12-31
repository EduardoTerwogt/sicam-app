import 'dart:async';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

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
        .timeout(const Duration(minutes: 1));
  } on StorageException catch (error) {
    // Ya había llegado en un intento anterior.
    if (error.statusCode != '409') rethrow;
  }
}

Future<Uint8List> descargarArchivo(String ruta) => Supabase
    .instance
    .client
    .storage
    .from('archivos')
    .download(ruta)
    .timeout(const Duration(seconds: 20));
