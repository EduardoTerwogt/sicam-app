import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Algo hecho en el celular que falta mandar al servidor. Se guarda ya completo: repetirlo
/// manda siempre lo mismo, y el servidor reconoce la clave y no lo duplica.
class Envio {
  Envio({
    required this.clave,
    required this.funcion,
    required this.datos,
    this.archivos = const {},
  });

  final String clave;

  /// La función de la base que lo recibe, con `clave` y `datos`.
  final String funcion;

  /// Siempre con `folio` y `fecha`, la hora en que se hizo.
  final Map<String, dynamic> datos;

  /// Por su ruta en el servidor. Llegan antes que los datos. Solo vienen al encolar.
  final Map<String, Uint8List> archivos;

  /// Por qué no lo aceptó el servidor. Nulo si solo falta señal.
  String? error;

  /// Como lo ve la persona en "Por enviar".
  String get nombre => switch (funcion) {
    'guardar_entrega' => 'Entrega',
    'guardar_costo' => 'Costo',
    'guardar_estatus' => 'Estatus de maquinaria',
    _ => funcion,
  };
}

Future<void> subirArchivo(String ruta, Uint8List contenido) async {
  try {
    await Supabase.instance.client.storage
        .from('archivos')
        .uploadBinary(
          ruta,
          contenido,
          fileOptions: FileOptions(
            contentType: ruta.endsWith('.png') ? 'image/png' : 'image/jpeg',
          ),
        )
        .timeout(const Duration(minutes: 1));
  } on StorageException catch (error) {
    // Ya había llegado en un intento anterior.
    if (error.statusCode != '409') rethrow;
  }
}

Future<void> registrarEnvio(Envio envio) => Supabase.instance.client
    .rpc<void>(
      envio.funcion,
      params: {'clave': envio.clave, 'datos': envio.datos},
    )
    .timeout(const Duration(seconds: 15));
