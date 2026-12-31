import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/entregas/renta.dart';

Map<String, dynamic> _datos(
  String descripcion,
  List<(DateTime?, num?)> entregas, {
  String? estatus,
  bool pendiente = false,
}) => {
  'folios': [
    {
      'folio': 'SIC900',
      'empresa': 'GRUPO DEMO',
      'obra': null,
      'partidas': [
        {
          'id': descripcion,
          'descripcion': descripcion,
          'entregado': 1,
          'pendiente': pendiente,
          'estatus': estatus,
        },
      ],
      'entregas': [
        for (final (fecha, cantidad) in entregas)
          {
            'fecha': fecha?.toUtc().toIso8601String(),
            'partidas': [
              {'id': descripcion, 'cantidad': cantidad},
            ],
          },
      ],
    },
  ],
};

void main() {
  test('CIE-3: calcula igual que la hoja Control de maquinaria', () {
    final hoy = DateTime(2026, 12, 30, 8);
    // Entrega, plazo y estatus, con el vencimiento y los días que da la hoja ese día.
    for (final (entrega, plazo, estatus, vence, dias) in [
      (DateTime(2026, 1, 30), '7 DIAS', null, DateTime(2026, 2, 6), -327),
      (DateTime(2026, 1, 30), '30 DIAS', null, DateTime(2026, 3, 1), -304),
      (
        DateTime(2026, 6, 26),
        '30 DIAS',
        'En obra',
        DateTime(2026, 7, 26),
        -157,
      ),
      (DateTime(2026, 11, 30), '30 DIAS', 'En obra', DateTime(2026, 12, 30), 0),
      (
        DateTime(2026, 12, 2, 23, 50),
        '30 DIAS',
        'Pendiente de recolección',
        DateTime(2027, 1, 1),
        2,
      ),
      (
        DateTime(2026, 2, 3),
        '30 DIAS',
        'Renovación',
        DateTime(2026, 3, 5),
        null,
      ),
      (
        DateTime(2026, 2, 12),
        '1 DIA',
        'Ya recolectada',
        DateTime(2026, 2, 13),
        null,
      ),
      (null, '30 DIAS', 'En obra', null, null),
      (DateTime(2026, 12, 29), 'SIN PLAZO', null, DateTime(2026, 12, 29), -1),
    ]) {
      final [renta] = rentasDe(
        _datos('EQUIPO|$plazo', [(entrega, 1)], estatus: estatus),
      );
      expect(renta.equipo, 'EQUIPO');
      expect(renta.plazo, plazo);
      expect(renta.vence, vence);
      expect(renta.diasRestantes(hoy), dias, reason: '$entrega $plazo');
      expect(renta.estatus, estatus ?? 'En obra');
    }
  });

  test('CIE-3: solo el equipo en renta entregado completo', () {
    final dia = DateTime(2026, 12, 1);
    expect(rentasDe(_datos('PALA', [(dia, 1)])), isEmpty);
    expect(rentasDe(_datos('EQUIPO|7 DIAS', [])), isEmpty);
    expect(
      rentasDe(_datos('EQUIPO|7 DIAS', [(dia, 1)], pendiente: true)),
      isEmpty,
    );
  });

  test('CIE-3: cuenta desde la última entrega, no desde una repetida', () {
    final [renta] = rentasDe(
      _datos('EQUIPO|7 DIAS', [
        (DateTime(2026, 12, 1), 1),
        (DateTime(2026, 12, 3), null),
        (DateTime(2026, 12, 9), 0),
        (null, 1),
      ]),
    );
    expect(renta.vence, DateTime(2026, 12, 10));
  });

  test('CIE-3: primero lo que vence antes; al final, lo ya cerrado', () {
    final folios = [
      for (final (nombre, dia, estatus) in [
        ('A', DateTime(2026, 12, 1), 'Renovación'),
        ('B', null, 'En obra'),
        ('C', DateTime(2026, 12, 9), 'En obra'),
        ('D', DateTime(2026, 12, 2), 'En obra'),
      ])
        ..._datos('$nombre|7 DIAS', [(dia, 1)], estatus: estatus)['folios']
            as List,
    ];
    expect(rentasDe({'folios': folios}).map((r) => r.equipo), [
      'D',
      'C',
      'B',
      'A',
    ]);
  });
}
