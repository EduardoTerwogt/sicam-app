import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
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
}
