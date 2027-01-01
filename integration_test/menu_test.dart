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
    void seEstaEn(String modulo, [String? titulo]) {
      final marcados = tester
          .widgetList<ListTile>(filas)
          .where((fila) => fila.selected)
          .map((fila) => (fila.title! as Text).data);
      expect(marcados, [modulo]);
      expect(find.widgetWithText(AppBar, titulo ?? modulo), findsOneWidget);
    }

    seEstaEn('Nueva cotización');
    await elegir(tester, 'Empresa', 'taller mod', 'TALLER MODELO');
    await esperar(tester, find.text('SR. MUESTRA'));
    // Se va sin terminar de escribir.
    await tester.enterText(campo('Agregar producto'), 'pala cuad');
    await tester.pump();

    final regresar = tester.getCenter(find.byTooltip('Regresar'));
    for (final (modulo, titulo, contenido) in [
      ('Folios', 'Folios', 'SIC804'),
      ('Pendientes', 'Entregas pendientes', 'SIC801'),
      ('Historial', 'Historial de entregas', 'SIC801'),
      ('Costos', 'Registrar costos', 'SIC801'),
      ('Maquinaria', 'Control de maquinaria', 'ROTOMARTILLO'),
    ]) {
      await tocar(tester, enMenu(modulo));
      seEstaEn(modulo, titulo);
      await filaDe(tester, contenido);
      // Regresar, siempre en el mismo lugar: arriba a la izquierda, junto al título.
      expect(tester.getCenter(find.byTooltip('Regresar')), regresar);
      // Nada abierto al entrar.
      expect(find.byKey(const ValueKey('detalle')), findsNothing);
    }

    await tocar(tester, enMenu('Nueva cotización'));
    seEstaEn('Nueva cotización');
    await esperar(tester, find.text('TALLER MODELO'));
    expect(find.text('SR. MUESTRA'), findsOneWidget);
    expect(find.text('PALA CUAD'), findsOneWidget);

    // Con la ventana chica sigue ahí, sin menú; atrás regresa a Inicio.
    await tester.binding.setSurfaceSize(celular);
    await tester.pumpAndSettle();
    expect(find.byType(Menu), findsNothing);
    expect(find.text('TALLER MODELO'), findsOneWidget);
    await tocar(tester, find.byTooltip('Empezar de nuevo'));
    await volver(tester);
    expect(find.text('Control de maquinaria'), findsOneWidget);

    // Inicio está en el menú, y su tabla abre Folios con ese folio.
    await tester.binding.setSurfaceSize(escritorio);
    await tester.pumpAndSettle();
    await tocar(tester, enMenu('Folios'));
    await tocar(tester, enMenu('Inicio'));
    seEstaEn('Inicio');
    await esperar(tester, find.text('Últimos folios'));
    expect(find.byTooltip('Regresar'), findsNothing);
    final folio = find.textContaining(RegExp(r'^SIC\d+$')).first;
    await esperar(tester, folio);
    final numero = tester.widget<Text>(folio).data!;
    await tocar(tester, folio);
    seEstaEn('Folios');
    await esperar(
      tester,
      find.byTooltip(RegExp('^$numero, .+ - cotización\\.pdf\$')),
    );
    expect(find.text(numero), findsNWidgets(2)); // En la tabla y en el detalle.
  });
}
