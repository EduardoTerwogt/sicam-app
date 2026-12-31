import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/cotizador/generada.dart';
import 'package:sicam/tabla.dart';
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

void main() {
  prueba('VEN-1: busca un folio y abre sus versiones, entregas y archivos', (
    tester,
  ) async {
    await _abrirFolios(tester, celular);

    // Una versión anterior con su PDF ya guardado, como queda al modificar un folio.
    final base = Supabase.instance.client;
    const anterior = 'SIC801/cotizacion-v1.pdf';
    final pdf = await pdfDeCotizacion('SIC801', 1);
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

    await verHoja(tester, find.textContaining('Versión 2 ·'));
    await verHoja(tester, find.textContaining('Versión 1 ·'));
  });

  prueba(
    'VEN-1: en escritorio filtra por estatus y despliega el detalle junto a la tabla',
    (tester) async {
      await _abrirFolios(tester, escritorio);
      await tocar(tester, find.text('Cancelados'));
      // Otras pruebas dejan folios cancelados: se abre el de ejemplo.
      await esperar(tester, find.text('SIC804'));
      await tocar(tester, find.text('SIC804'));
      await esperar(tester, find.text('SIC804 Cotización.pdf'));
      expect(find.text('SIC801'), findsNothing);
      await tocar(tester, find.byTooltip('Cerrar'));
      expect(find.text('SIC804 Cotización.pdf'), findsNothing);

      await tocar(tester, find.text('Todos'));
      await esperar(tester, find.text('SIC803'));
      // Nada abierto: la tabla, a todo lo ancho. Al tocar un folio se reduce, el detalle ocupa
      // más que ella, y tocarlo otra vez lo cierra.
      double ancho() => tester
          .getSize(
            find
                .ancestor(
                  of: find.byType(TextField),
                  matching: find.byType(Card),
                )
                .first,
          )
          .width;
      expect(find.byTooltip('Cerrar'), findsNothing);
      final completa = ancho();
      await tocar(tester, find.text('SIC801'));
      await esperar(tester, find.text('FLETE'));
      expect(find.text('Total'), findsOneWidget); // Solo el del detalle.
      expect(ancho(), lessThan(completa / 2));
      await tocar(tester, find.text('SIC801').first);
      expect(find.text('FLETE'), findsNothing);
      expect(ancho(), completa);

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
        // Desde arriba, baja hasta encontrarlo.
        final tabla = find.descendant(
          of: find.byType(Tabla),
          matching: find.byType(Scrollable),
        );
        await tester.drag(tabla, const Offset(0, 5000));
        await tester.pumpAndSettle();
        final fila = find.descendant(of: tabla, matching: find.text(folio));
        await tester.scrollUntilVisible(fila, 40, scrollable: tabla);
        await tester.pumpAndSettle();
        await tester.tap(fila);
        await tester.pump();
        await esperar(tester, find.text(producto));
        // En la lista y en el detalle, sin tener que subir.
        expect(find.text(folio).hitTestable(), findsNWidgets(2));
      }

      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'no existe');
      await esperar(tester, find.text('Sin folios'));
    },
  );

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
