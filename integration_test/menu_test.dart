import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/menu.dart';

import 'apoyo.dart';

void main() {
  prueba('COT-1: en escritorio cambia de módulo sin perder la cotización', (
    tester,
  ) async {
    await abrirCotizacion(tester, escritorio);
    final filas = find.descendant(
      of: find.byType(Menu),
      matching: find.byType(ListTile),
    );
    Finder enMenu(String modulo) =>
        find.descendant(of: filas, matching: find.text(modulo));
    void seEstaEn(String modulo) {
      final marcados = tester
          .widgetList<ListTile>(filas)
          .where((fila) => fila.selected)
          .map((fila) => (fila.title! as Text).data);
      expect(marcados, [modulo]);
      expect(find.widgetWithText(AppBar, modulo), findsOneWidget);
    }

    seEstaEn('Nueva cotización');
    await elegir(tester, 'Empresa', 'taller mod', 'TALLER MODELO');
    await esperar(tester, find.text('SR. MUESTRA'));
    // Se va sin terminar de escribir.
    await tester.enterText(campo('Agregar producto'), 'pala cuad');
    await tester.pump();

    for (final (modulo, contenido) in [
      ('Folios', 'SIC804'),
      ('Entregas pendientes', 'SIC801 · CONSTRUCTORA EJEMPLO'),
      ('Historial de entregas', 'SIC801 · CONSTRUCTORA EJEMPLO'),
      ('Registro de costos', 'SIC801 · CONSTRUCTORA EJEMPLO'),
      ('Control de maquinaria', 'ROTOMARTILLO'),
    ]) {
      await tocar(tester, enMenu(modulo));
      seEstaEn(modulo);
      await esperar(tester, find.text(contenido).first);
    }

    await tocar(tester, enMenu('Nueva cotización'));
    seEstaEn('Nueva cotización');
    await esperar(tester, find.text('TALLER MODELO'));
    expect(find.text('SR. MUESTRA'), findsOneWidget);
    expect(find.text('PALA CUAD'), findsOneWidget);

    // Con la ventana chica sigue ahí, sin menú; atrás regresa a Inicio.
    await tester.binding.setSurfaceSize(celular);
    await tester.pumpAndSettle();
    expect(find.byTooltip('Inicio'), findsNothing);
    expect(find.text('TALLER MODELO'), findsOneWidget);
    await tocar(tester, find.byTooltip('Empezar de nuevo'));
    await volver(tester);
    expect(find.text('Control de maquinaria'), findsOneWidget);

    // El logo regresa a Inicio desde cualquier módulo.
    await tester.binding.setSurfaceSize(escritorio);
    await tester.pumpAndSettle();
    await tocar(tester, enMenu('Folios'));
    await tocar(tester, find.byTooltip('Inicio'));
    await esperar(tester, find.text('Últimos folios'));
    expect(find.byType(BackButton), findsNothing);
  });
}
