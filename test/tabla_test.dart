import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/estilo.dart';
import 'package:sicam/etiqueta.dart';
import 'package:sicam/tabla.dart';

void main() {
  testWidgets('CIE-3: en un celular chico con letra grande cabe el estatus', (
    tester,
  ) async {
    tester.view
      ..physicalSize = const Size(320, 640)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        theme: estiloDeCelular,
        builder: conMedidas,
        home: const Scaffold(
          body: Ficha(
            titulo: 'REVOLVEDORA 1 SACO',
            estatus: [Etiqueta('Sin fecha de entrega')],
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    // El nombre no se queda en una franja angosta.
    expect(
      tester.getSize(find.text('REVOLVEDORA 1 SACO')).width,
      greaterThan(150),
    );
  });
}
