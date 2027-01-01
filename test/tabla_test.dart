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

  testWidgets(
    'VEN-1: al abrir y cerrar un renglón de más abajo, se sigue viendo',
    (tester) async {
      tester.view
        ..physicalSize = const Size(1280, 600)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String? elegida;
      await tester.pumpWidget(
        MaterialApp(
          theme: estiloDeEscritorio,
          builder: conMedidas,
          home: StatefulBuilder(
            builder: (_, cambiar) => Scaffold(
              body: ConDetalle(
                alCerrar: () => cambiar(() => elegida = null),
                detalle: elegida == null
                    ? null
                    : Ficha(key: ValueKey(elegida), titulo: 'DETALLE'),
                tabla: TarjetaConCabecera(
                  child: Tabla(
                    deProductos: true,
                    elegida: elegida,
                    alTocar: (clave) => cambiar(() => elegida = clave),
                    columnas: [
                      columna('Equipo', 4, alReducir: true),
                      columna('Empresa', 4),
                      columna('Obra', 4),
                      columna('Vence', 3, alReducir: true),
                    ],
                    filas: [
                      for (var i = 0; i < 80; i++)
                        (
                          clave: '$i',
                          titulo: 'ROTOMARTILLO INDUSTRIAL $i',
                          fecha: null,
                          empresa: 'CONSTRUCTORA DE NOMBRE LARGO',
                          obra: null,
                          estatus: const [Etiqueta('Vence hoy')],
                          ultimo: null,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final fila = find.text('ROTOMARTILLO INDUSTRIAL 40');
      await tester.scrollUntilVisible(fila, 200);
      await tester.tap(fila);
      await tester.pumpAndSettle();
      expect(find.text('DETALLE'), findsOneWidget);
      expect(fila.hitTestable(), findsOneWidget);
      await tester.binding.handlePopRoute(); // Regresar cierra el detalle.
      await tester.pumpAndSettle();
      expect(find.text('DETALLE'), findsNothing);
      expect(fila.hitTestable(), findsOneWidget);
    },
  );
}
