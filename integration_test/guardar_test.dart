import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/campo.dart';
import 'package:sicam/cotizador/guardar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

void main() {
  prueba(
    'COT-3: sin señal conserva lo capturado, y al volver genera el folio',
    (tester) async {
      // La captura en tabla, en cualquier equipo.
      tester.view
        ..physicalSize = const Size(1280, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await entrar(tester, 'vendedor');
      await esperar(tester, find.text('Nueva cotización'));
      await tester.tap(find.text('Nueva cotización'));
      await esperar(tester, _campo('Empresa'));

      await _elegir(tester, 'Empresa', 'taller mod', 'TALLER MODELO');
      await esperar(tester, find.text('SR. MUESTRA'));
      await _elegir(tester, 'Agregar producto', 'pala cuad', 'PALA CUADRADA');
      await esperar(tester, find.text('PALA CUADRADA'));

      sinSenal = true;
      await tester.tap(find.text('Generar cotización'));
      await esperar(
        tester,
        find.text('Sin conexión. Vuelve a intentar: no se duplica.'),
      );
      expect(find.text('TALLER MODELO'), findsOneWidget);
      expect(find.text('SR. MUESTRA'), findsOneWidget);
      expect(find.text('5500000002'), findsOneWidget);
      expect(find.text('PALA CUADRADA'), findsOneWidget);

      sinSenal = false;
      await tester.tap(find.text('Generar cotización'));
      final lista = find.textContaining(RegExp(r'^SIC\d{3,} lista$'));
      await esperar(tester, lista);
      await tester.pumpAndSettle();
      final folio = tester.widget<Text>(lista).data!.split(' ').first;
      final guardado = await Supabase.instance.client
          .from('folios_estado')
          .select('estatus')
          .eq('folio', folio);
      expect(guardado, [
        {'estatus': 'Pendiente'},
      ]);

      await tester.tap(find.text('Otra cotización'));
      await esperar(tester, _campo('Empresa'));
      await tester.pumpAndSettle();
      expect(find.text('TALLER MODELO'), findsNothing);
      await tester.pageBack();
      await esperar(tester, find.text('Inicio'));
    },
  );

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

Finder _campo(String nombre) =>
    find.byWidgetPredicate((w) => w is Campo && w.nombre == nombre);

Future<void> _elegir(
  WidgetTester tester,
  String campo,
  String escrito,
  String opcion,
) async {
  await tester.enterText(
    find.descendant(of: _campo(campo), matching: find.byType(EditableText)),
    escrito,
  );
  final fila = find.widgetWithText(ListTile, opcion);
  await esperar(tester, fila);
  await tester.tap(fila);
  await tester.pumpAndSettle();
}
