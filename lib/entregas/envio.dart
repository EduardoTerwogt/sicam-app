import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../administracion/acceso.dart' show nombreDelEquipo;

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

  /// Siempre con `folio`, nulo si la cotización aún no tiene, y `fecha`, la hora en que se hizo.
  final Map<String, dynamic> datos;

  /// Por su ruta en el servidor. Llegan antes que los datos. Solo vienen al encolar.
  final Map<String, Uint8List> archivos;

  /// Por qué no lo aceptó el servidor. Nulo si solo falta señal.
  String? error;

  bool get esCotizacion => funcion == 'guardar_cotizacion';

  /// Como lo ve la persona en "Por enviar".
  String get nombre => nombreDeEnvio(funcion);
}

String nombreDeEnvio(String funcion) => switch (funcion) {
  'guardar_entrega' => 'Entrega',
  'guardar_costo' => 'Costo',
  'guardar_estatus' => 'Estatus de maquinaria',
  'guardar_cotizacion' => 'Cotización',
  _ => funcion,
};

/// Por su nombre, con o sin carpeta.
bool esComprobante(String ruta) =>
    ruta.split('/').last.startsWith('comprobante-');

/// Dónde queda en el servidor un archivo de una entrega.
String rutaDeArchivo(String folio, String clave, String nombre) =>
    '$folio/entrega-$clave/$nombre';

Future<Object?> registrarEnvio(Envio envio) => Supabase.instance.client
    .rpc<Object?>(
      envio.funcion,
      params: {'clave': envio.clave, 'datos': envio.datos},
    )
    .timeout(const Duration(seconds: 15));

/// Le dice a quien administra por qué no se pudo enviar. Sin [motivo], que ya no se enviará.
Future<void> reportarEnvio(Envio envio, String? motivo) => Supabase
    .instance
    .client
    .rpc<void>(
      'reportar_envio',
      params: {
        'clave': envio.clave,
        'datos': {
          'funcion': envio.funcion,
          'folio': envio.datos['folio'],
          'motivo': motivo,
          'equipo': nombreDelEquipo,
        },
      },
    )
    .timeout(const Duration(seconds: 15));
