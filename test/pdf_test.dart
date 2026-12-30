import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:sicam/pdf.dart';

class _MenuFingido extends SharePlatform {
  ShareParams? compartido;

  @override
  Future<ShareResult> share(ShareParams params) async {
    compartido = params;
    return const ShareResult('', ShareResultStatus.success);
  }
}

Future<void> _abrir(WidgetTester tester, Future<Uint8List> Function() pedir) =>
    tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ArchivoPdf(nombre: 'A.pdf', detalle: 'Versión 1', pedir: pedir),
        ),
      ),
    );

void main() {
  final menu = SharePlatform.instance =
      _MenuFingido(); // Uno: share_plus lo recuerda.
  final pdf = Uint8List.fromList([1, 2, 3]);

  testWidgets('COT-6: si no se crea el PDF lo dice y deja reintentar', (
    tester,
  ) async {
    var intentos = 0;
    await _abrir(tester, () async {
      if (intentos++ == 0) throw Exception('sin señal');
      return pdf;
    });
    await tester.pump();
    expect(find.text('No se pudo crear el PDF'), findsOneWidget);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).enabled,
      isFalse,
    );
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(find.text('Versión 1'), findsOneWidget);
  });

  testWidgets('VEN-1: en una lista pide el PDF hasta que se toca, una vez', (
    tester,
  ) async {
    var intentos = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ArchivoPdf(
            nombre: 'A.pdf',
            detalle: 'Versión 1',
            enLista: true,
            pedir: () async {
              if (intentos++ == 0) throw Exception('sin señal');
              return pdf;
            },
          ),
        ),
      ),
    );
    expect(find.text('Versión 1'), findsOneWidget);
    expect(intentos, 0);
    await tester.tap(find.byTooltip('Compartir'));
    await tester.pumpAndSettle();
    expect(find.text('No se pudo abrir el PDF'), findsOneWidget);
    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    for (var veces = 0; veces < 2; veces++) {
      menu.compartido = null;
      await tester.tap(find.byTooltip('Compartir'));
      await tester.pumpAndSettle();
      expect(menu.compartido!.fileNameOverrides, ['A.pdf']);
    }
    expect(intentos, 2);
  });

  testWidgets(
    'COT-6: en Mac y Windows comparte el PDF con su nombre',
    (tester) async {
      await _abrir(tester, () async => pdf);
      await tester.pump();
      await tester.tap(find.text('Compartir'));
      await tester.pump();
      expect(menu.compartido!.fileNameOverrides, ['A.pdf']);
      expect(await menu.compartido!.files!.single.readAsBytes(), pdf);
    },
    variant: const TargetPlatformVariant({
      TargetPlatform.macOS,
      TargetPlatform.windows,
    }),
  );

  testWidgets('COT-6: en Android envía por WhatsApp, y avisa si no está', (
    tester,
  ) async {
    MethodCall? envio;
    var instalado = true;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('sicam/whatsapp'),
      (llamada) async {
        envio = llamada;
        return instalado;
      },
    );
    await _abrir(tester, () async => pdf);
    await tester.pump();
    await tester.tap(find.text('Enviar por WhatsApp'));
    await tester.pump();
    expect(envio!.arguments, {'nombre': 'A.pdf', 'pdf': pdf});
    expect(find.text('WhatsApp no está instalado'), findsNothing);

    instalado = false;
    await tester.tap(find.text('Enviar por WhatsApp'));
    await tester.pump();
    expect(find.text('WhatsApp no está instalado'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.android));
}
