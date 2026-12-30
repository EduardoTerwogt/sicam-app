import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:sicam/cotizador/generada.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

Future<void> _abrirFolios(WidgetTester tester, Size pantalla) async {
  await tester.binding.setSurfaceSize(pantalla);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await entrar(tester, 'vendedor');
  await esperar(tester, find.text('Ver todos'));
  await tocar(tester, find.text('Ver todos'));
  await esperar(tester, find.byType(TextField));
}

Future<void> _verHoja(WidgetTester tester, Finder archivo) async {
  await tester.ensureVisible(archivo);
  await tester.pumpAndSettle();
  await tester.tap(archivo);
  await esperar(
    tester,
    find.descendant(of: find.byType(PdfPreview), matching: find.byType(Image)),
  );
  await tester.pageBack();
  await tester.pumpAndSettle();
}

void main() {
  prueba('VEN-1: busca un folio y abre sus versiones, entregas y archivos', (
    tester,
  ) async {
    await _abrirFolios(tester, celular);

    // Una versión anterior con su PDF ya guardado, como queda al modificar un folio.
    final base = Supabase.instance.client;
    const anterior = 'SIC801/cotizacion-v1.pdf';
    final pdf = await pdfDeCotizacion('SIC801');
    await base.storage
        .from('archivos')
        .uploadBinary(
          anterior,
          pdf,
          fileOptions: const FileOptions(contentType: 'application/pdf'),
        );
    await base.rpc<void>(
      'anotar_cotizacion',
      params: {'ruta_guardada': anterior},
    );

    // Con errores y en otro orden.
    await tester.enterText(find.byType(TextField), 'muestra ejenplo');
    final folio = find.text('SIC801 · CONSTRUCTORA EJEMPLO');
    await esperar(tester, folio);
    await tocar(tester, folio);

    await esperar(tester, find.text(r'$5,637.60'));
    expect(find.text('En parte'), findsOneWidget);
    expect(find.text('5 de 12 entregadas'), findsOneWidget);
    expect(find.text('0 de 20 entregadas · 8 canceladas'), findsOneWidget);

    await tocar(tester, find.text('Versión 1'));
    expect(find.text('SIC801 · Versión 1'), findsOneWidget);
    expect(find.text(r'10 pzas · $200.00'), findsOneWidget);
    expect(find.text('Editar'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tocar(tester, find.text('Entrega 1'));
    expect(find.text('SR. RECIBE'), findsOneWidget);
    expect(find.text('5 pzas'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await _verHoja(tester, find.textContaining('Versión 2 ·'));
    await _verHoja(tester, find.textContaining('Versión 1 ·'));
  });

  prueba('VEN-1: en escritorio filtra por estatus y ve el detalle al lado', (
    tester,
  ) async {
    await _abrirFolios(tester, escritorio);
    await tocar(tester, find.text('Cancelados'));
    await esperar(tester, find.text('SIC804 Cotización.pdf'));
    expect(find.text('SIC801'), findsNothing);

    await tocar(tester, find.text('Todos'));
    await tester.enterText(find.byType(TextField), 'sic80');
    await esperar(tester, find.text('SIC803'));
    // Una ventana baja, para que la lista no quepa.
    await tester.binding.setSurfaceSize(const Size(1280, 340));
    await tester.pumpAndSettle();
    // Cualquiera de los de ejemplo se abre al tocar su fila.
    for (final (folio, producto) in [
      ('SIC801', 'CEMENTO GRIS 50 KG'),
      ('SIC802', 'PALA CUADRADA'),
      ('SIC803', 'DISCO DE CORTE 14 IN'),
      ('SIC804', 'PALA CUADRADA'),
      ('SIC805', 'REVOLVEDORA 1 SACO|30 DIAS'),
    ]) {
      await tester.ensureVisible(find.text(folio).first);
      await tester.pump();
      await tester.tap(find.text(folio).first);
      await tester.pump();
      await esperar(tester, find.text(producto));
      // En la lista y en el detalle, sin tener que subir.
      expect(find.text(folio).hitTestable(), findsNWidgets(2));
    }

    await tester.tap(find.byType(TextField));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'no existe');
    await esperar(tester, find.text('Sin folios'));
  });

  prueba('VEN-1: sin señal lo dice y deja reintentar', (tester) async {
    await _abrirFolios(tester, celular);
    sinSenal = true;
    await tocar(tester, find.text('Entregados'));
    await esperar(tester, find.text('Sin conexión.'));
    sinSenal = false;
    await tocar(tester, find.text('Reintentar'));
    await esperar(tester, find.textContaining('SIC803'));
  });
}
