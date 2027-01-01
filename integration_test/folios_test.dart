import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/cotizador/generada.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

Future<void> _abrirFolios(WidgetTester tester, Size pantalla) async {
  await tester.binding.setSurfaceSize(pantalla);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await entrar(tester, 'vendedor');
  await esperar(tester, botonDeNueva);
  if (pantalla == celular) {
    await irA(tester, 'Folios');
  } else {
    await tocar(tester, find.text('Ver todos'));
  }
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

    // Por producto, y con errores y en otro orden.
    await tester.enterText(find.byType(TextField), 'varilla');
    await esperar(tester, find.textContaining('SIC801'));
    await esperarQueSeVaya(tester, find.textContaining('SIC805'));
    await tester.enterText(find.byType(TextField), 'muestra ejenplo');
    final folio = find.text('SIC801 · CONSTRUCTORA EJEMPLO');
    await esperar(tester, folio);
    await tocar(tester, folio);

    await esperar(tester, find.text(r'$5,637.60'));
    expect(find.text('Parcial'), findsOneWidget);
    // Quién recibió, y los productos al abrirlos.
    expect(find.text('SR. RECIBE'), findsOneWidget);
    expect(find.text('5 de 12'), findsNothing);
    await tocar(tester, find.text('3 productos'));
    expect(find.text('5 de 12'), findsOneWidget);
    expect(find.text('Pendiente · 8 canceladas'), findsOneWidget);

    await tocar(tester, find.text('Versión 1'));
    expect(find.text('SIC801 · Versión 1'), findsOneWidget);
    expect(find.text(r'$2,000.00'), findsOneWidget);
    expect(find.text('Editar'), findsNothing);
    await tester.tap(find.byTooltip('Regresar'));
    await tester.pumpAndSettle();

    await tocar(tester, find.text('Entrega 1'));
    expect(find.text('SR. RECIBE'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    await tester.tap(find.byTooltip('Regresar'));
    await tester.pumpAndSettle();

    await verHoja(tester, find.text('Cotización.pdf'));
    await verHoja(tester, find.text('Cotización versión 1.pdf'));
  });

  prueba(
    'VEN-1: en escritorio filtra por estatus y despliega el detalle junto a la tabla',
    (tester) async {
      await _abrirFolios(tester, escritorio);
      await tocar(tester, find.text('Cancelados'));
      // Otras pruebas dejan folios cancelados: se abre el de ejemplo.
      await esperar(tester, find.text('SIC804'));
      await tocar(tester, find.text('SIC804'));
      await esperar(
        tester,
        find.byTooltip(RegExp(r'^SIC804, .+ - cotización\.pdf$')),
      );
      expect(find.text('SIC801'), findsNothing);
      await tocar(tester, find.byTooltip('Regresar'));
      expect(
        find.byTooltip(RegExp(r'^SIC804, .+ - cotización\.pdf$')),
        findsNothing,
      );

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
      expect(find.byKey(const ValueKey('detalle')), findsNothing);
      final completa = ancho();
      await tocarFila(tester, 'SIC801');
      final productos = find.textContaining('Productos');
      await esperar(tester, productos);
      expect(find.text('FLETE'), findsNothing);
      await tocar(tester, productos);
      expect(find.text('FLETE'), findsOneWidget);
      expect(find.text('Entregado a'), findsOneWidget);
      expect(find.text('Total'), findsOneWidget); // Solo el del detalle.
      expect(ancho(), lessThan(completa / 2));
      await tocarFila(tester, 'SIC801');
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
        await tocarFila(tester, folio);
        await esperar(tester, productos);
        // En la lista y en el detalle, sin tener que subir.
        expect(find.text(folio).hitTestable(), findsNWidgets(2));
        await tocar(tester, productos);
        await bajarA(tester, find.text(producto));
      }

      await tester.tap(find.byType(TextField));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'no existe');
      await esperar(tester, find.text('Sin folios'));
    },
  );

  prueba('VEN-1: lo que se hace en otro equipo aparece sin refrescar', (
    tester,
  ) async {
    await _abrirFolios(tester, escritorio);
    final folio = await folioNuevo(precioDePala: null);
    await filaDe(tester, folio);
    await tocarFila(tester, folio);
    await esperar(tester, find.text('Cancelar folio'));
    await esperarQueSeVaya(tester, find.textContaining('Actualizando'));

    // Directo en la base: esta app no sabe que pasó.
    final base = Supabase.instance.client;
    final [pala] = await base
        .from('partidas_estado')
        .select('partida_id, folios!inner()')
        .eq('folios.folio', folio)
        .eq('descripcion', 'PALA CUADRADA');
    await esperar(tester, find.text('Completar precios'));
    await base.rpc<void>(
      'completar_precios',
      params: {
        'folio_pedido': folio,
        'precios': [
          {'id': pala['partida_id'], 'unitario': 190},
        ],
      },
    );
    await esperarQueSeVaya(
      tester,
      find.text('Completar precios'),
      segundos: 40,
    );
    expect(find.text(r'$2,700.00'), findsWidgets);
  });

  prueba('VEN-1: sin señal lo dice y deja reintentar', (tester) async {
    await _abrirFolios(tester, celular);
    sinSenal = true;
    await tocar(tester, find.text('Entregados'));
    await esperar(tester, find.text('Sin conexión.'));
    sinSenal = false;
    await tocar(tester, find.text('Reintentar'));
    await esperar(tester, find.textContaining('SIC803'));

    // En escritorio, un folio que no pudo abrir también se cierra.
    await tester.binding.setSurfaceSize(escritorio);
    await tocar(tester, find.text('Todos'));
    await filaDe(tester, 'SIC801');
    sinSenal = true;
    await tocarFila(tester, 'SIC801');
    await esperar(tester, find.text('Sin conexión.'));
    await tocar(tester, find.byTooltip('Regresar'));
    expect(find.text('Sin conexión.'), findsNothing);
    sinSenal = false;
  });
}
