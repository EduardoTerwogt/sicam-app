import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

void main() {
  prueba('ADM-1: el vendedor entra, sale y vuelve a entrar', (tester) async {
    await entrar(tester, 'vendedor');
    await esperar(tester, find.text('Últimos folios'));
    await salir(tester);
    await entrar(tester, ' Vendedor ');
    await esperar(tester, find.text('Últimos folios'));
    await salir(tester);
    await entrar(tester, ' Vendedor@SICAM.internal ');
    await esperar(tester, find.text('Últimos folios'));
  });

  prueba('ADM-1: el operador entra y no recibe precios de venta', (
    tester,
  ) async {
    await entrar(tester, 'operador');
    await esperar(tester, find.text('Entregas pendientes'));
    expect(find.text('Últimos folios'), findsNothing);

    // Con su propia sesión, como si alguien preguntara a la base por fuera de la app.
    final base = Supabase.instance.client;
    expect(await base.from('version_partidas').select(), isNotEmpty);
    for (final tabla in [
      'precios_producto',
      'version_precios',
      'partida_precios',
      'cobros',
      'cambios',
      'bitacora',
    ]) {
      expect(await base.from(tabla).select(), isEmpty, reason: tabla);
    }
  });

  prueba('ADM-1: un usuario desactivado no puede entrar', (tester) async {
    await entrar(tester, 'desactivado');
    await esperar(tester, find.text('Usuario desactivado'));
    expect(find.text('Últimos folios'), findsNothing);
  });

  prueba('ADM-1: avisa si falta o está mal la contraseña', (tester) async {
    await entrar(tester, 'vendedor', '');
    await esperar(tester, find.text('Escribe tu contraseña'));
    await entrar(tester, 'vendedor', 'equivocada');
    await esperar(tester, find.text('Usuario o contraseña incorrectos'));
  });
}
