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
    await abrirFolio(tester, folio);
    await tocar(tester, find.text('Registrar entrega'));
    await tocar(tester, find.text('Entregar todo'));
    await terminarEntrega(tester, () async {});

    final archivo = '$folio Comprobante 1.pdf';
    await tocar(tester, find.byIcon(Icons.ios_share).first);
    expect(menu.compartido!.fileNameOverrides, [archivo]);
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
    expect(find.text('1 por enviar'), findsOneWidget);
    sinSenal = false;
    await esperarQueSeEnvie(tester);

    // El mismo archivo llegó al servidor, y el vendedor lo puede abrir.
    await salir(tester);
    await entrar(tester, 'vendedor');
    await esperar(tester, find.text('Nueva cotización'));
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
    await abrirFolio(tester, folio);
    await tocar(tester, find.text('Registrar entrega'));
    await tocar(tester, find.text('PALA CUADRADA'));
    await terminarEntrega(tester, () async {});
    await tocar(tester, find.text('Más entregas'));
    await esperarQueSeEnvie(tester);

    Future<List<int>> compartirDesdeHistorial() async {
      menu.compartido = null;
      await tocar(tester, find.text('$folio · GRUPO DEMO'));
      expect(find.text('10 de 10 entregadas'), findsOneWidget);
      expect(find.text('0 de 4 entregadas'), findsOneWidget);
      expect(find.textContaining(r'$'), findsNothing);
      await tocar(tester, find.byTooltip('Compartir'));
      for (var i = 0; i < 100 && menu.compartido == null; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(menu.compartido!.fileNameOverrides, ['$folio Comprobante 1.pdf']);
      await volver(tester);
      return menu.compartido!.files!.single.readAsBytes();
    }

    // Sin señal: el de este celular.
    sinSenal = true;
    await tocar(tester, find.text('Historial'));
    await tester.enterText(find.byType(TextField), folio.toLowerCase());
    await tester.pumpAndSettle();
    final pdf = await compartirDesdeHistorial();

    // Como en otro celular: lo descarga con el permiso del operador.
    sinSenal = false;
    final guardado = BaseLocal();
    addTearDown(guardado.close);
    await guardado.customStatement(
      "delete from borradores where de = 'comprobantes'",
    );
    expect(await compartirDesdeHistorial(), pdf);
  });

  prueba('ENT-6: el vendedor consulta el historial en escritorio', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(escritorio);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, find.text('Historial de entregas'));
    await tocar(tester, find.text('Historial de entregas'));
    await esperar(tester, find.text('SIC801 · CONSTRUCTORA EJEMPLO'));
    await tocar(tester, find.text('SIC801 · CONSTRUCTORA EJEMPLO'));
    expect(find.text('5 de 12 entregadas'), findsOneWidget);
    expect(find.textContaining('SR. RECIBE · Sin comprobante'), findsOneWidget);
  });
}
