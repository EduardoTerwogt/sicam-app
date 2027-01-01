import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/entregas/entrega.dart';

void main() {
  test('VEN-5: lee la fecha de compra como se escribe', () {
    final dia = DateTime(2026, 12, 28);
    for (final bien in [
      '28-dic-2026',
      ' 28-DIC-26',
      '28/12/2026',
      '28 dic 26',
    ]) {
      expect(leerFecha(bien), dia, reason: bien);
    }
    expect(leerFecha('1-ene-2026'), DateTime(2026));
    for (final mal in ['', '31-feb-2026', '1-xyz-2026', '1/13/2026', 'ayer']) {
      expect(leerFecha(mal), isNull, reason: mal);
    }
  });
}
