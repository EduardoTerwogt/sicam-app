import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

/// Guarda lo que se comparte. El menú de verdad se prueba con Patrol, en Android.
class _MenuFingido extends SharePlatform {
  ShareParams? compartido;

  @override
  Future<ShareResult> share(ShareParams params) async {
    compartido = params;
    return const ShareResult('', ShareResultStatus.success);
  }
}

void main() {
  final menu = _MenuFingido();
  SharePlatform.instance = menu; // Al empezar: share_plus lo recuerda.

  prueba('ENT-4: termina una entrega y comparte el comprobante', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    fingirCamara();
    final folio = await folioPorEntregar(tester);
    // Todo sin señal: el comprobante se crea en el celular.
    sinSenal = true;
    await tocar(tester, find.textContaining(folio));
    await elegirTodo(tester);
    await terminarEntrega(tester, () async {});

    final archivo = '$folio Comprobante 1.pdf';
    await tocar(tester, find.byIcon(Icons.ios_share).first);
    final [nombre] = menu.compartido!.fileNameOverrides!;
    expect(nombre, matches('^Comprobante_${folio}_[0-9a-f]{8}\\.pdf\$'));
    final pdf = await menu.compartido!.files!.single.readAsBytes();
    await tester.tap(find.text(archivo));
    await esperar(
      tester,
      find.descendant(
        of: find.byType(PdfPreview),
        matching: find.byType(Image),
      ),
    );
    await volver(tester);
    await tocar(tester, find.text('Más entregas'));
    await esperar(tester, find.text('1 por enviar'));
    sinSenal = false;
    await esperarQueSeEnvie(tester);

    // El mismo archivo llegó al servidor, y el vendedor lo puede abrir.
    await salir(tester);
    await entrar(tester, 'vendedor');
    await esperar(tester, botonDeNueva);
    final base = Supabase.instance.client;
    final guardado = await base
        .from('archivos')
        .select('ruta, folios!inner()')
        .eq('folios.folio', folio)
        .eq('tipo', 'comprobante')
        .single();
    expect(
      await base.storage.from('archivos').download(guardado['ruta'] as String),
      pdf,
    );
  });

  prueba('ENT-6: abre el historial y vuelve a compartir un comprobante', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    fingirCamara();
    final folio = await folioPorEntregar(tester);
    await tocar(tester, find.textContaining(folio));
    await tocar(tester, find.text('PALA CUADRADA'));
    await terminarEntrega(tester, () async {});
    await tocar(tester, find.text('Más entregas'));
    await esperarQueSeEnvie(tester);

    Future<List<int>> compartirDesdeHistorial() async {
      menu.compartido = null;
      await tocar(tester, find.text('$folio · GRUPO DEMO'));
      expect(find.text('PALA CUADRADA'), findsNothing); // Cerrados.
      await tocar(tester, find.text('Productos entregados'));
      expect(find.text('PALA CUADRADA'), findsOneWidget);
      expect(find.text('10'), findsOneWidget);
      await tocar(tester, find.text('Pendientes de entregar'));
      expect(find.text('4'), findsOneWidget);
      expect(find.text('Comentarios'), findsNothing); // No escribió.
      expect(find.textContaining(r'$'), findsNothing);
      await tocar(tester, find.byTooltip('Compartir'));
      for (var i = 0; i < 100 && menu.compartido == null; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(menu.compartido!.fileNameOverrides, [
        matches('^Comprobante_${folio}_[0-9a-f]{8}\\.pdf\$'),
      ]);
      await volver(tester);
      return menu.compartido!.files!.single.readAsBytes();
    }

    // Sin señal: el de este celular.
    sinSenal = true;
    await irA(tester, 'Historial de entregas');
    await tester.enterText(find.byType(TextField), folio.toLowerCase());
    await tester.pumpAndSettle();
    final pdf = await compartirDesdeHistorial();

    // Como en otro celular: lo descarga con el permiso del operador.
    sinSenal = false;
    await baseLocal.customStatement('delete from comprobantes');
    expect(await compartirDesdeHistorial(), pdf);
  });

  prueba('ENT-6: el vendedor consulta el historial en escritorio', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(escritorio);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, enMenu('Historial'));
    await tocar(tester, enMenu('Historial'));
    await filaDe(tester, 'SIC801');
    await buscar(tester, 'varilla constructora');
    expect(find.textContaining('SIC805'), findsNothing);
    await tocarFila(tester, 'SIC801');
    await tocar(tester, find.textContaining('Productos entregados'));
    await tocar(tester, find.textContaining('Pendientes de entregar'));
    expect(find.text('CEMENTO GRIS 50 KG'), findsNWidgets(2));
    expect(find.textContaining('SR. RECIBE · Sin comprobante'), findsOneWidget);
  });
}
