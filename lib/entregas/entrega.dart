import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui';

import 'package:crypto/crypto.dart';

import '../cotizador/cotizacion.dart';
import '../estilo.dart' show texto;
import 'copia.dart';
import 'envio.dart';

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

  /// Cada trazo, en un espacio de [anchoFirma] por [altoFirma].
  final List<List<Offset>> firma = [];
  static const anchoFirma = 300.0;
  static const altoFirma = 150.0;

  /// Las primeras [fotosObligatorias] y tres adicionales.
  final List<Uint8List?> fotos = List.filled(5, null);
  static const fotosObligatorias = 2;

  /// El PDF para quien recibe. Nulo si no se pudo crear: la entrega se guarda igual.
  Uint8List? comprobante;

  /// La foto que se fue a tomar. Si Android cierra la app mientras tanto, aquí va al volver.
  int? tomando;

  /// Un toque suelto no es una firma.
  bool get firmada => firma.any((trazo) => trazo.length > 1);
  bool get conQuienRecibe =>
      recibe.trim().isNotEmpty && telefono.trim().isNotEmpty && firmada;
  bool get conFotos => !fotos.take(fotosObligatorias).contains(null);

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
      'firma': _firmaEnJson,
    }),
  );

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

  /// Con ella ya no falta nada de [folio], que está como antes de entregar.
  bool completa(Folio folio) => folio.pendientes.every(
    (p) => piezas.containsKey(p.id) && piezas[p.id] == p.falta,
  );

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

/// Todo lo que se manda de una entrega: la firma, las fotos, el comprobante y lo escrito.
Future<Envio> prepararEnvio(String folio, Entrega entrega) async {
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
  return Envio(
    clave: entrega.clave,
    funcion: 'guardar_entrega',
    datos: {
      'folio': folio,
      'fecha': entrega.fecha!.toUtc().toIso8601String(),
      'recibe': entrega.recibe,
      'telefono': entrega.telefono,
      'comentarios': entrega.comentarios,
      'partidas': entrega.partidas,
      'archivos': [...archivos.keys],
    },
    archivos: {
      for (final MapEntry(key: nombre, value: contenido) in archivos.entries)
        rutaDeArchivo(folio, entrega.clave, nombre): contenido,
    },
  );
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

/// 18-ene-27.
String fecha(DateTime dia) =>
    '${dosCifras(dia.day)}-${_meses[dia.month - 1]}-${dosCifras(dia.year % 100)}';

/// Lo contrario, también con el año completo o "18/1/2027". Nulo si no es un día.
DateTime? leerFecha(String escrito) {
  final partes = RegExp(r'^(\d{1,2})[-/ ]([a-z]{3}|\d{1,2})[-/ ](\d{4}|\d{2})$')
      .firstMatch(escrito.trim().toLowerCase());
  if (partes == null) return null;
  final dia = int.parse(partes[1]!);
  final mes = int.tryParse(partes[2]!) ?? _meses.indexOf(partes[2]!) + 1;
  final ano = int.parse(partes[3]!);
  final leida = DateTime(ano < 100 ? 2000 + ano : ano, mes, dia);
  // 31-feb se recorre a marzo: no es un día.
  return leida.day == dia && leida.month == mes ? leida : null;
}

/// 18-ene-27, 10:30.
String fechaYHora(DateTime cuando) =>
    '${fecha(cuando)}, ${dosCifras(cuando.hour)}:${dosCifras(cuando.minute)}';
