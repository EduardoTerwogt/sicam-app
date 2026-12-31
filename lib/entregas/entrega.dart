import 'dart:convert';
import 'dart:ui';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../cotizador/cotizacion.dart';
import '../cotizador/guardar.dart';
import '../estilo.dart' show texto;
import 'copia.dart';

/// Lo capturado de una entrega.
class Entrega {
  Entrega();

  /// Lo guardado en el equipo: un renglón con lo escrito y uno por foto.
  Entrega.deBorrador(Map<String, Uint8List> partes) {
    if (partes[datos] case final escrito?) {
      final json = jsonDecode(utf8.decode(escrito)) as Map<String, dynamic>;
      clave = json['clave'] as String;
      paso = json['paso'] as int;
      tomando = json['tomando'] as int?;
      recibe = json['recibe'] as String;
      telefono = json['telefono'] as String;
      comentarios = json['comentarios'] as String;
      enviada = json['enviada'] as String?;
      if (json['fecha'] case final String cuando) {
        fecha = DateTime.parse(cuando);
      }
      for (final MapEntry(:key, :value) in (json['piezas'] as Map).entries) {
        piezas[key as String] = (value as num?)?.toDouble();
      }
      for (final List trazo in json['firma'] as List) {
        firma.add([
          for (final [num x, num y] in trazo.cast<List>())
            Offset(x.toDouble(), y.toDouble()),
        ]);
      }
    }
    for (var i = 0; i < fotos.length; i++) {
      fotos[i] = partes[parteDeFoto(i)];
    }
  }

  static const datos = 'datos';

  /// Con la clave: la foto de otra entrega nunca aparece en esta.
  String parteDeFoto(int lugar) => 'foto${lugar + 1}-$clave';

  /// Identifica el envío: repetirlo con la misma clave no crea otra entrega.
  String clave = nuevaClave();
  int paso = 0;

  /// Lo elegido, por partida. Nulo si se pidió sin cantidad: se entrega completo.
  final Map<String, double?> piezas = {};
  String recibe = '';
  String telefono = '';
  String comentarios = '';

  /// Cuando se tocó "Guardar entrega".
  DateTime? fecha;

  /// La [huella] de lo último que se envió, haya respuesta o no.
  String? enviada;

  /// Resume lo que se entrega, para saber si cambió después de enviarlo.
  String get huella =>
      '${md5.convert(utf8.encode(jsonEncode([recibe, telefono, comentarios, piezas, _firmaEnJson, for (final foto in fotos) foto == null ? null : '${md5.convert(foto)}'])))}';

  List<Object> get _firmaEnJson => [
    for (final trazo in firma)
      [
        for (final p in trazo) [p.dx, p.dy],
      ],
  ];

  /// Las partidas como las recibe y las manda el servidor.
  List<Map<String, Object?>> get partidas => [
    for (final MapEntry(:key, :value) in piezas.entries)
      {'id': key, 'cantidad': value},
  ];

  /// Los archivos que ya llegaron: reintentar no los envía otra vez.
  final Set<String> enviados = {};

  /// Cada trazo, en un espacio de [anchoFirma] por [altoFirma].
  final List<List<Offset>> firma = [];
  static const anchoFirma = 300.0;
  static const altoFirma = 150.0;

  /// Dos obligatorias y una opcional.
  final List<Uint8List?> fotos = [null, null, null];

  /// El PDF para quien recibe. Nulo si no se pudo crear: la entrega se guarda igual.
  Uint8List? comprobante;

  /// La foto que se fue a tomar. Si Android cierra la app mientras tanto, aquí va al volver.
  int? tomando;

  /// Un toque suelto no es una firma.
  bool get firmada => firma.any((trazo) => trazo.length > 1);
  bool get conQuienRecibe =>
      recibe.trim().isNotEmpty && telefono.trim().isNotEmpty && firmada;
  bool get conFotos => fotos[0] != null && fotos[1] != null;

  Uint8List borrador() => utf8.encode(
    jsonEncode({
      'clave': clave,
      'paso': paso,
      'tomando': tomando,
      'recibe': recibe,
      'telefono': telefono,
      'comentarios': comentarios,
      'fecha': fecha?.toUtc().toIso8601String(),
      'piezas': piezas,
      'enviada': enviada,
      'firma': _firmaEnJson,
    }),
  );

  void entregarTodo(Folio folio) {
    for (final p in folio.pendientes) {
      piezas[p.id] = p.falta?.toDouble();
    }
  }

  /// Baja lo elegido a lo que hoy falta. Regresa si algo cambió.
  bool ajustar(Folio folio) {
    final falta = {for (final p in folio.pendientes) p.id: p.falta?.toDouble()};
    var cambio = false;
    for (final MapEntry(key: id, value: elegidas) in [...piezas.entries]) {
      final hoy = falta[id];
      if (!falta.containsKey(id)) {
        piezas.remove(id);
      } else if (hoy == null ? elegidas != null : (elegidas ?? hoy + 1) > hoy) {
        piezas[id] = hoy;
      } else {
        continue;
      }
      cambio = true;
    }
    return cambio;
  }

  /// Por qué no se puede seguir con los productos. Nulo si están bien.
  String? get faltaProductos => piezas.isEmpty
      ? 'Elige al menos un producto'
      : piezas.values.contains(0)
      ? 'Escribe cuántas piezas'
      : null;

  void dibujarFirma(Canvas lienzo) {
    final pluma = Paint()
      ..color = texto
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final trazo in firma) {
      lienzo.drawPath(Path()..addPolygon(trazo, false), pluma);
    }
  }

  /// La firma como imagen, con fondo blanco.
  Future<Uint8List> imagenDeFirma() async {
    const escala = 3.0;
    final grabadora = PictureRecorder();
    final lienzo = Canvas(grabadora)
      ..drawColor(const Color(0xFFFFFFFF), BlendMode.src)
      ..scale(escala);
    dibujarFirma(lienzo);
    final imagen = await grabadora.endRecording().toImage(
      (anchoFirma * escala).round(),
      (altoFirma * escala).round(),
    );
    final png = await imagen.toByteData(format: ImageByteFormat.png);
    imagen.dispose();
    return png!.buffer.asUint8List();
  }
}

/// Envía primero la firma, las fotos y el comprobante, y después la entrega: se guarda todo o nada.
Future<void> guardarEntrega(String folio, Entrega entrega) async {
  final base = Supabase.instance.client;
  try {
    final evidencia = {
      'firma': await entrega.imagenDeFirma(),
      for (final (i, foto) in entrega.fotos.indexed) 'foto${i + 1}': ?foto,
      'comprobante': ?entrega.comprobante,
    };
    final archivos = {
      for (final MapEntry(key: parte, value: contenido) in evidencia.entries)
        '$parte-${md5.convert(contenido)}.${switch (parte) {
              'firma' => 'png',
              'comprobante' => 'pdf',
              _ => 'jpg',
            }}':
            contenido,
    };
    await Future.wait([
      for (final MapEntry(key: nombre, value: contenido) in archivos.entries)
        if (!entrega.enviados.contains(nombre))
          _subir(
            '$folio/entrega-${entrega.clave}/$nombre',
            contenido,
          ).then((_) => entrega.enviados.add(nombre)),
    ]);
    await base
        .rpc<void>(
          'guardar_entrega',
          params: {
            'clave': entrega.clave,
            'datos': {
              'folio': folio,
              'fecha': entrega.fecha!.toUtc().toIso8601String(),
              'recibe': entrega.recibe,
              'telefono': entrega.telefono,
              'comentarios': entrega.comentarios,
              'partidas': entrega.partidas,
              'archivos': [...archivos.keys],
            },
          },
        )
        .timeout(const Duration(seconds: 15));
  } catch (error, pila) {
    debugPrint('Guardar entrega: $error\n$pila');
    throw noGuardado(error, accion: 'entregar');
  }
}

Future<void> _subir(String ruta, Uint8List contenido) async {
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

const _meses = [
  'ene',
  'feb',
  'mar',
  'abr',
  'may',
  'jun',
  'jul',
  'ago',
  'sep',
  'oct',
  'nov',
  'dic',
];

String dosCifras(int n) => '$n'.padLeft(2, '0');

/// 18-ene-27, 10:30.
String fechaYHora(DateTime cuando) {
  return '${dosCifras(cuando.day)}-${_meses[cuando.month - 1]}-${dosCifras(cuando.year % 100)}, '
      '${dosCifras(cuando.hour)}:${dosCifras(cuando.minute)}';
}
