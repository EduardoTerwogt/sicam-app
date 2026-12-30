import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/cotizador/guardar.dart';

import 'apoyo.dart';

void main() {
  prueba('COT-3: si varios generan a la vez, cada quien recibe su folio', (
    tester,
  ) async {
    await entrar(tester, 'vendedor');
    await esperar(tester, find.text('Inicio'));
    // El mismo cliente y producto nuevos en todas: tampoco se repiten.
    final datos = {
      'empresa': {'nombre': 'EMPRESA SIMULTÁNEA'},
      'contacto': {'nombre': 'SR. RÁPIDO', 'telefono': '5500000020'},
      'con_iva': true,
      'partidas': [
        {'nombre': 'PRODUCTO SIMULTÁNEO', 'cantidad': 1, 'unitario': 10},
      ],
    };
    final folios = await Future.wait([
      for (var i = 0; i < 8; i++) guardar('$i'.padLeft(32, 'a'), datos),
    ]);
    expect(folios.toSet(), hasLength(8));
    expect(folios, everyElement(matches(r'^SIC\d{3,}$')));

    // Enviado dos veces a la vez, como al reintentar con mala señal.
    final repetidos = await Future.wait([
      for (var i = 0; i < 4; i++) guardar('b' * 32, datos),
    ]);
    expect(repetidos.toSet(), hasLength(1));
  });
}
