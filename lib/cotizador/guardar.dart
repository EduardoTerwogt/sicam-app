import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../administracion/acceso.dart';
import '../recientes.dart';

/// No se guardó. Al mostrarlo dice qué pasó.
class NoGuardado implements Exception {
  const NoGuardado(this.mensaje, {this.yaExiste = false, this.sinRed = false});

  final String mensaje;

  /// La clave ya generó un folio con otros datos: lo que sigue lleva otra clave.
  final bool yaExiste;

  /// Falló la señal: se puede intentar otra vez.
  final bool sinRed;

  @override
  String toString() => mensaje;
}

/// Guarda todo o nada y regresa el folio. Repetir la misma [clave] no crea otro.
Future<String> guardar(String clave, Map<String, dynamic> datos) =>
    _enviar('guardar_cotizacion', {'clave': clave, 'datos': datos});

/// Guarda otra versión del [folio], ya en uso, y regresa su número. [marca], cómo estaba al empezar.
Future<int> guardarVersion(
  String folio,
  String clave,
  String marca,
  Map<String, dynamic> datos,
) => _enviar('guardar_version', {
  'folio_pedido': folio,
  'clave': clave,
  'marca': marca,
  'datos': datos,
});

/// Pone en uso la [version] en lugar de la [vigente], por su clave.
Future<void> usarVersion(
  String folio, {
  required String version,
  required String vigente,
}) => _enviar<void>('usar_version', {
  'folio_pedido': folio,
  'version': version,
  'vigente': vigente,
});

/// El folio que llevará la cotización con esa [clave]: pedirlo otra vez da el mismo. Nulo si ya
/// se generó.
Future<String?> apartarFolio(String clave) => Supabase.instance.client
    .rpc<String?>('apartar_folio', params: {'clave': clave})
    .timeout(const Duration(seconds: 10));

/// Pone precio a partidas que no lo tenían, por su id: todos o ninguno.
Future<void> completarPrecios(String folio, Map<String, double> precios) =>
    _enviar<void>('completar_precios', {
      'folio_pedido': folio,
      'precios': [
        for (final MapEntry(key: id, value: unitario) in precios.entries)
          {'id': id, 'unitario': unitario},
      ],
    });

/// Piezas de una partida, por su id. Sin cantidad, si se pidió sin ella.
typedef PiezasDe = ({String partida, num? cantidad});

/// Cancela esas piezas, que faltan entregar: todas o ninguna. Con la misma [clave] se reactivan.
Future<void> cancelar(String folio, List<PiezasDe> piezas, String clave) =>
    _enviar<void>('cancelar', {
      'folio_pedido': folio,
      'piezas': [
        for (final p in piezas) {'partida': p.partida, 'cantidad': p.cantidad},
      ],
      'clave': clave,
    });

Future<void> reactivar(String folio, List<String> claves) =>
    _enviar<void>('reactivar', {'folio_pedido': folio, 'claves': claves});

typedef DatosDeProducto = ({String nombre, double? unitario});

/// [antes] es lo que se veía al editar: si otra persona ya lo cambió, no se pisa.
Future<void> editarProducto(
  String id, {
  required DatosDeProducto antes,
  required DatosDeProducto ahora,
}) {
  Map<String, dynamic> datos(DatosDeProducto p) => {
    'nombre': p.nombre,
    'unitario': p.unitario,
  };
  return _enviar<void>('editar_producto', {
    'cual': id,
    'antes': datos(antes),
    'datos': datos(ahora),
  });
}

typedef DatosDeCosto = ({double unitario, String proveedor, DateTime fecha});

/// Agrega otro costo, con esa [clave], en lugar de [anterior], que se conserva.
Future<void> corregirCosto(String clave, String anterior, DatosDeCosto datos) =>
    _enviar<void>('corregir_costo', {
      'clave': clave,
      'anterior': anterior,
      'datos': {
        'unitario': datos.unitario,
        'proveedor': datos.proveedor,
        'fecha': datos.fecha.toIso8601String().substring(0, 10),
      },
    });

/// De qué es lo que se corrige de un cliente. Su nombre es el de su tabla.
enum DeCliente { empresas, obras, contactos }

/// Como [editarProducto]. Cada uno lleva `nombre` y, de un contacto, `telefono` y `correo`.
Future<void> editarCliente(
  DeCliente tipo,
  String id, {
  required Map<String, String?> antes,
  required Map<String, String?> ahora,
}) => _enviar<void>('editar_cliente', {
  'tabla': tipo.name,
  'cual': id,
  'antes': antes,
  'datos': ahora,
});

/// Con ese [id]: repetirlo no da de alta a otro.
Future<void> darDeAlta(
  String id,
  String usuario,
  String permiso,
  String contrasena,
) => _enviar<void>('alta_de_usuario', {
  'clave': id,
  'usuario': usuario,
  'permiso': permiso,
  'contrasena': contrasena,
});

/// Solo lo que no venga nulo. Con [vigente], solo si sigue así.
Future<void> cambiarUsuario(
  String id, {
  String? permiso,
  bool? activo,
  String? contrasena,
  Map<String, Object>? vigente,
}) => _enviar<void>('cambiar_usuario', {
  'quien': id,
  'permiso': ?permiso,
  'activo': ?activo,
  'contrasena': ?contrasena,
  'vigente': ?vigente,
});

/// Se lo pide al equipo que no pudo enviar.
Future<void> reintentarEnvio(String id) =>
    _enviar<void>('reintentar_envio', {'envio': id});

/// Deja [repetidos] enlazados a [queda]. [tabla] es empresas, obras, contactos o productos.
Future<void> unir(String tabla, String queda, List<String> repetidos) =>
    _enviar<void>('unir', {
      'tabla': tabla,
      'queda': queda,
      'repetidos': repetidos,
    });

/// Devuelve a cada uno lo suyo.
Future<void> separar(String tabla, List<String> cuales) =>
    _enviar<void>('separar', {'tabla': tabla, 'cuales': cuales});

Future<T> _enviar<T>(String funcion, Map<String, dynamic> datos) async {
  try {
    return await Supabase.instance.client
        .rpc<T>(funcion, params: datos)
        .timeout(const Duration(seconds: 15));
  } catch (error, pila) {
    debugPrint('$funcion: $error\n$pila');
    throw noGuardado(error);
  } finally {
    // Quizá cambió un precio o hay clientes nuevos, aunque no haya llegado la respuesta.
    busquedasRecientes.vaciar();
    seGuardo.value++;
  }
}

@visibleForTesting
NoGuardado noGuardado(Object error) => switch (error) {
  // Mensajes escritos por la base, ya en español.
  PostgrestException(code: 'P0001', :final message) => NoGuardado(message),
  PostgrestException(code: 'SIC01', :final message) => NoGuardado(
    message,
    yaExiste: true,
  ),
  PostgrestException(code: '42501') => const NoGuardado(
    'No tienes permiso para guardar',
  ),
  PostgrestException(:final code)
      when !RegExp(r'^\d{3}$').hasMatch(code ?? '') =>
    NoGuardado('No se guardó. Error $code.'),
  // Quizá sí llegó y solo se perdió la respuesta: por eso no dice "no se guardó".
  _ when sinConexion(error) => const NoGuardado(
    'Sin conexión. Vuelve a intentar: no se duplica.',
    sinRed: true,
  ),
  // Un código de tres dígitos es de la red, no de la base.
  PostgrestException(:final code) => NoGuardado(
    'Error $code. Vuelve a intentar: no se duplica.',
    sinRed: true,
  ),
  _ => const NoGuardado('No se guardó. Intenta de nuevo.'),
};
