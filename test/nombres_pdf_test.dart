import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/nombres_pdf.dart';

void main() {
  test('COT-6: la cotización se llama como hoy', () {
    expect(
      nombreDeCotizacion('SIC801', 'GRUPO DEMO', 'TORRE A'),
      'SIC801, GRUPO DEMO, TORRE A - cotización.pdf',
    );
    expect(
      nombreDeCotizacion('SIC801', 'GRUPO DEMO', ''),
      'SIC801, GRUPO DEMO - cotización.pdf',
    );
    expect(
      nombreDeCotizacion('SIC801', 'GRUPO DEMO', null, anterior: 2),
      'SIC801, GRUPO DEMO - cotización versión 2.pdf',
    );
  });

  test('COT-6: un signo que un archivo no admite se vuelve espacio', () {
    expect(
      nombreDeCotizacion('SIC801', r'A/B\C: "D"', 'LOTE 3 | <2>?*'),
      'SIC801, A B C D , LOTE 3 2 - cotización.pdf',
    );
    final largo = nombreDeCotizacion('SIC801', 'E' * 200, 'O');
    expect(largo, hasLength(184));
    expect(largo, endsWith('E.pdf'));
  });

  test('CIE-2: el final lleva el día y el mes de la cotización', () {
    expect(
      nombreDeFinal('SIC801', 'GRUPO DEMO', '05-dic-2026'),
      'SIC801 - GRUPO DEMO - 5, Diciembre - (FINAL FIRMADO).pdf',
    );
    expect(nombreDeFinal('SIC801', 'X', '30-sep-2026'), contains('Septiembre'));
  });

  test('ENT-4: el comprobante dice qué entrega es', () {
    for (final (numero, completa, nombre) in [
      (0, false, ''),
      (1, false, '_Entrega 1'),
      (2, false, '_Entrega 2'),
      (3, true, '_Entrega final'),
      (1, true, '_Entrega completa'),
    ]) {
      expect(
        nombreDeComprobante('SIC801', numero, completa: completa),
        'Comprobante_SIC801$nombre.pdf',
      );
    }
  });
}
