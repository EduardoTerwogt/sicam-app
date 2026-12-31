import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import '../integration_test/apoyo.dart';

void main() {
  patrolTest(
    'ENT-2, ENT-3, ENT-4: entrega en dos partes con la cámara, y comparte el comprobante',
    ($) async {
      final tester = $.tester;
      await abrirApp(tester);
      final folio = await folioPorEntregar(tester);
      await tocar(tester, find.textContaining(folio));

      await tocar(tester, find.text('Registrar entrega'));
      await tocar(tester, find.text('PALA CUADRADA'));
      await tocar(tester, find.byTooltip('Menos'));
      await terminarEntrega(tester, $.platform.android.takeCameraPhoto);

      // El menú de Android muestra el nombre del archivo que se comparte.
      await tester.tap(find.byTooltip('Compartir'));
      await $.platform.android.waitUntilVisible(
        AndroidSelector(
          applicationPackage: 'com.android.intentresolver',
          textContains: '$folio Comprobante 1',
        ),
      );
      await $.platform.android.pressBack();
      await regresar(tester);
      expect(find.text('Pendientes: 1'), findsOneWidget);

      await tocar(tester, find.text('Registrar entrega'));
      await tocar(tester, find.text('Entregar todo'));
      await terminarEntrega(tester, $.platform.android.takeCameraPhoto);
      await regresar(tester);
      expect(find.text('Todo entregado'), findsOneWidget);
    },
  );
}
