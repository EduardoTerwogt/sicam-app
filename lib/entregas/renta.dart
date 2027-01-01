import '../cotizador/cotizacion.dart' show nuevaClave;
import 'envio.dart';

/// Los de la hoja "Control de maquinaria".
const estatusDeRenta = [
  'En obra',
  'Renovación',
  'Pendiente de recolección',
  'Ya recolectada',
];

/// Un equipo en renta ya entregado completo. Todo se calcula como en la hoja: es renta si su
/// descripción lleva "|", y lo que sigue es el plazo.
class Renta {
  Renta._(Map folio, Map partida, this.entrega)
    : folio = folio['folio'] as String,
      empresa = folio['empresa'] as String,
      obra = folio['obra'] as String?,
      partida = partida['id'] as String,
      equipo = _partes(partida).$1,
      plazo = _partes(partida).$2,
      cantidad = partida['entregado'] as num,
      estatus = partida['estatus'] as String? ?? estatusDeRenta.first,
      _estatusEn = DateTime.tryParse(partida['estatus_en'] as String? ?? '');

  final String folio;
  final String empresa;
  final String? obra;

  /// La identifica: un folio puede llevar varias.
  final String partida;
  final String equipo;
  final String plazo;

  /// Cero si se pidió sin cantidad.
  final num cantidad;
  final String estatus;
  final DateTime? _estatusEn;

  /// La última. Nula en datos anteriores que no la tienen.
  final DateTime? entrega;

  static (String, String) _partes(Map partida) {
    final descripcion = partida['descripcion'] as String;
    final corte = descripcion.indexOf('|');
    return (
      descripcion.substring(0, corte).trim(),
      descripcion.substring(corte + 1).trim(),
    );
  }

  /// Sin días en el plazo, vence el mismo día.
  DateTime? get vence => switch (entrega) {
    final dia? => DateTime(
      dia.year,
      dia.month,
      dia.day + int.parse(RegExp(r'\d+').stringMatch(plazo) ?? '0'),
    ),
    null => null,
  };

  bool get cerrada => estatus == 'Renovación' || estatus == 'Ya recolectada';

  /// Días de calendario, negativos si ya venció. Nulo sin fecha o si ya no hay pendientes.
  int? diasRestantes(DateTime hoy) => switch (vence) {
    final dia? when !cerrada => DateTime.utc(
      dia.year,
      dia.month,
      dia.day,
    ).difference(DateTime.utc(hoy.year, hoy.month, hoy.day)).inDays,
    _ => null,
  };

  /// Con [vigente], deshace ese cambio, si nadie hizo otro después.
  Envio cambiarA(String nuevo, {String? vigente}) {
    var fecha = DateTime.now().toUtc();
    // Con el celular atrasado, el cambio parecería anterior al que ya se está viendo.
    if (_estatusEn case final anterior? when !fecha.isAfter(anterior)) {
      fecha = anterior.toUtc().add(const Duration(milliseconds: 1));
    }
    return Envio(
      clave: nuevaClave(),
      funcion: 'guardar_estatus',
      datos: {
        'folio': folio,
        'partida': partida,
        'fecha': fecha.toIso8601String(),
        'estatus': nuevo,
        'vigente': ?vigente,
      },
    );
  }
}

/// Las de [datos], como los manda `cambios_sin_senal`: primero lo que vence antes, y al final lo
/// que no tiene fecha y lo que ya no tiene pendientes.
List<Renta> rentasDe(Map<String, dynamic> datos) {
  final rentas = <Renta>[];
  for (final Map folio in datos['folios'] as List) {
    for (final Map partida in folio['partidas'] as List? ?? const []) {
      if (partida['pendiente'] as bool ||
          !(partida['descripcion'] as String).contains('|')) {
        continue;
      }
      var entregada = false; // Falso si se canceló sin entregarse.
      DateTime? ultima;
      for (final Map entrega in folio['entregas'] as List) {
        // Cero es una entrega repetida: no cambia cuándo se entregó.
        if (!(entrega['partidas'] as List).any(
          (dada) => dada['id'] == partida['id'] && dada['cantidad'] != 0,
        )) {
          continue;
        }
        entregada = true;
        if (entrega['fecha'] case final String cuando) {
          final fecha = DateTime.parse(cuando).toLocal();
          if (ultima == null || fecha.isAfter(ultima)) ultima = fecha;
        }
      }
      if (entregada) rentas.add(Renta._(folio, partida, ultima));
    }
  }
  final sinFecha = DateTime(9999);
  return rentas..sort((a, b) {
    if (a.cerrada != b.cerrada) return a.cerrada ? 1 : -1;
    final fecha = (a.vence ?? sinFecha).compareTo(b.vence ?? sinFecha);
    // Sin esto, dos iguales podrían cambiar de lugar al actualizar.
    return fecha != 0 ? fecha : a.partida.compareTo(b.partida);
  });
}
