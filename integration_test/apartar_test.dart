import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/cotizador/cotizacion.dart';
import 'package:sicam/cotizador/guardar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

void main() {
  prueba('COT-10: ve el folio al empezar y el mismo en el PDF', (tester) async {
    await abrirCotizacion(tester, celular);
    final visto = find.textContaining(RegExp(r'^SIC\d{3,}$'));
    await esperar(tester, visto);
    final folio = tester.widget<Text>(visto).data!;

    // Dejarla y volver diez veces no gasta otro.
    for (var i = 0; i < 10; i++) {
      await tocar(tester, find.byTooltip('Regresar'));
      await esperar(tester, botonDeNueva);
      await tocar(tester, botonDeNueva);
      await esperar(tester, find.text(folio));
    }

    // Aún no existe para nadie más, y otra persona recibe el que sigue.
    final base = Supabase.instance.client;
    expect(await base.from('folios').select().eq('folio', folio), isEmpty);
    final numero = int.parse(folio.substring(3));
    expect(await apartarFolio(nuevaClave()), 'SIC${numero + 1}');
    expect(await folioNuevo(), 'SIC${numero + 2}');

    await tester.binding.setSurfaceSize(escritorio);
    await tester.pumpAndSettle();
    expect(find.text(folio), findsOneWidget);
    await elegir(tester, 'Empresa', 'grupo dem', 'GRUPO DEMO');
    await esperar(tester, find.text('ARQ. MODELO'));
    await elegir(tester, 'Agregar producto', 'pala cuad', 'PALA CUADRADA');
    await esperar(tester, find.text('PALA CUADRADA'));
    await tester.tap(find.text('Generar cotización'));
    final archivo = find.text('$folio Cotización.pdf');
    await esperar(tester, archivo);
    await esperar(tester, find.text('Versión 1'));
    await verHoja(tester, archivo);
    await tocar(tester, enMenu('Inicio'));
  });

  prueba('COT-10: si varios empiezan a la vez, cada quien ve otro folio', (
    tester,
  ) async {
    await entrar(tester, 'vendedor');
    await esperar(tester, botonDeNueva);
    final folios = await Future.wait([
      for (var i = 0; i < 8; i++) apartarFolio(nuevaClave()),
    ]);
    expect(folios.toSet(), hasLength(8));
  });
}
