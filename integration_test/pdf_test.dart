import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:sicam/cotizador/generada.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

void main() {
  prueba('COT-6: genera el PDF y abre la vista previa', (tester) async {
    tester.view
      ..physicalSize = const Size(1280, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await entrar(tester, 'vendedor');
    await esperar(tester, find.text('Nueva cotización'));
    await tester.tap(find.text('Nueva cotización'));
    await esperar(tester, campo('Empresa'));
    await elegir(tester, 'Empresa', 'grupo dem', 'GRUPO DEMO');
    await esperar(tester, find.text('ARQ. MODELO'));
    await elegir(tester, 'Agregar producto', 'pala cuad', 'PALA CUADRADA');
    await esperar(tester, find.text('PALA CUADRADA'));
    await tester.tap(find.text('Generar cotización'));

    final archivo = find.textContaining(RegExp(r'^SIC\d{3,} Cotización\.pdf$'));
    await esperar(tester, archivo);
    await esperar(tester, find.text('Versión 1'));
    final folio = tester.widget<Text>(archivo).data!.split(' ').first;
    await tester.tap(archivo);
    // La hoja dibujada, no solo la pantalla.
    await esperar(
      tester,
      find.descendant(
        of: find.byType(PdfPreview),
        matching: find.byType(Image),
      ),
    );
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Descargar'), findsOneWidget);

    // Volver a pedirlo entrega el mismo archivo, ya guardado.
    final base = Supabase.instance.client;
    expect(
      await base
          .from('archivos')
          .select('ruta, folios!inner()')
          .eq('folios.folio', folio),
      [
        {'ruta': '$folio/cotizacion-v1.pdf'},
      ],
    );
    expect(
      await pdfDeCotizacion(folio),
      await base.storage.from('archivos').download('$folio/cotizacion-v1.pdf'),
    );
  });

  prueba('COT-6: el operador no puede pedir el PDF', (tester) async {
    await entrar(tester, 'operador');
    await esperar(tester, find.text('Entregas pendientes'));
    await expectLater(
      pdfDeCotizacion('SIC801'),
      throwsA(isA<FunctionException>().having((e) => e.status, 'estado', 403)),
    );
  });
}
