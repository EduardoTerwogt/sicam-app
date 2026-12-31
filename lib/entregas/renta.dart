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
      estatus = partida['estatus'] as String? ?? estatusDeRenta.first;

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

  Envio cambiarA(String nuevo) => Envio(
    clave: nuevaClave(),
    funcion: 'guardar_estatus',
    datos: {
      'folio': folio,
      'partida': partida,
      'fecha': DateTime.now().toUtc().toIso8601String(),
      'estatus': nuevo,
    },
  );
}

/// Las de [datos], como los manda `datos_sin_senal`: primero lo que vence antes, y al final lo
/// que no tiene fecha y lo que ya no tiene pendientes.
List<Renta> rentasDe(Map<String, dynamic> datos) {
  final rentas = <Renta>[];
  for (final Map folio in datos['folios'] as List) {
    for (final Map partida in folio['partidas'] as List) {
      if (partida['pendiente'] as bool ||
          !(partida['descripcion'] as String).contains('|')) {
        continue;
      }
      final fechas = [
        for (final Map entrega in folio['entregas'] as List)
          for (final Map dada in entrega['partidas'] as List)
            // Cero es una entrega repetida: no cambia cuándo se entregó.
            if (dada['id'] == partida['id'] && dada['cantidad'] != 0)
              if (entrega['fecha'] case final String cuando)
                DateTime.parse(cuando).toLocal()
              else
                null,
      ];
      if (fechas.isEmpty) continue; // Se canceló sin entregarse.
      rentas.add(
        Renta._(
          folio,
          partida,
          fechas.nonNulls.fold(
            null,
            (ultima, f) => ultima == null || f.isAfter(ultima) ? f : ultima,
          ),
        ),
      );
    }
  }
  int lugar(Renta r) => r.cerrada
      ? 2
      : r.entrega == null
      ? 1
      : 0;
  return rentas..sort((a, b) {
    final grupo = lugar(a).compareTo(lugar(b));
    if (grupo != 0) return grupo;
    final (deA, deB) = (a.vence, b.vence);
    final fecha = deA == null || deB == null ? 0 : deA.compareTo(deB);
    // Sin esto, dos iguales podrían cambiar de lugar al actualizar.
    return fecha != 0 ? fecha : a.partida.compareTo(b.partida);
  });
}
