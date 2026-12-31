import 'package:flutter_test/flutter_test.dart';
import 'package:patrol/patrol.dart';

import '../integration_test/apoyo.dart';

void main() {
  patrolTest(
    'ENT-2, ENT-3: entrega una parte y luego el resto, con fotos de la cámara',
    ($) async {
      final tester = $.tester;
      await abrirApp(tester);
      final folio = await folioPorEntregar(tester);
      await tocar(tester, find.textContaining(folio));

      await tocar(tester, find.text('Registrar entrega'));
      await tocar(tester, find.text('PALA CUADRADA'));
      await tocar(tester, find.byTooltip('Menos'));
      await terminarEntrega(tester, $.platform.android.takeCameraPhoto);
      expect(find.text('Pendientes: 1'), findsOneWidget);

      await tocar(tester, find.text('Registrar entrega'));
      await tocar(tester, find.text('Entregar todo'));
      await terminarEntrega(tester, $.platform.android.takeCameraPhoto);
      expect(find.text('Todo entregado'), findsOneWidget);
    },
  );
}
