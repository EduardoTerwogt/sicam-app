import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile, TextField;
import 'package:sicam/cotizador/campos.dart' show CampoNumero;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

/// Los costos de SIC805 con ese proveedor, del más viejo al más nuevo.
Future<List<num>> _costos(String proveedor) async => [
  for (final c
      in await Supabase.instance.client
          .from('costos')
          .select(
            'unitario_sin_iva, proveedores!inner(), partidas!inner(folios!inner())',
          )
          .eq('proveedores.nombre', proveedor)
          .eq('partidas.folios.folio', 'SIC805')
          .order('registrado_en', ascending: true))
    c['unitario_sin_iva'] as num,
];

Future<void> _escribir(
  WidgetTester tester,
  String costo,
  String proveedor,
) async {
  await tester.enterText(
    find.descendant(
      of: find.byType(CampoNumero),
      matching: find.byType(TextField),
    ),
    costo,
  );
  await tester.enterText(campo('Proveedor'), proveedor);
  await tester.pumpAndSettle();
}

void main() {
  prueba('CIE-3: el operador registra costos sin señal y sin ver precios', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'operador');
    await esperar(tester, find.textContaining('SIC801'));
    await esperarQueSeVaya(tester, find.textContaining('Actualizando'));

    sinSenal = true;
    await tocar(tester, find.text('Costos'));
    // SIC803 ya tiene su costo, y SIC802 no se ha entregado.
    expect(find.textContaining('SIC803'), findsNothing);
    expect(find.textContaining('SIC802'), findsNothing);
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'SIC805 · GRUPO DEMO'),
        matching: find.text('2 productos sin costo'),
      ),
      findsOneWidget,
    );
    await tocar(tester, find.textContaining('SIC805'));
    expect(find.text('2 piezas'), findsOneWidget);
    await tocar(tester, find.textContaining('REVOLVEDORA'));

    // Si falta algo, lo marca.
    await tocar(tester, find.text('Guardar'));
    expect(find.text('Escribe el costo'), findsOneWidget);
    expect(find.text('Escribe el proveedor'), findsOneWidget);

    // Lo escrito sigue ahí al salir y volver.
    await _escribir(tester, '1000.5', 'ferre');
    await volver(tester);
    await tocar(tester, find.textContaining('REVOLVEDORA'));
    expect(find.text(r'$160.08'), findsOneWidget); // IVA por pieza
    expect(find.text(r'$1,160.58'), findsOneWidget); // Con IVA
    expect(find.text(r'$2,321.16'), findsOneWidget); // Por 2 piezas
    // Se vende en 2500, 5000 las dos: nunca se ve.
    expect(find.textContaining(RegExp('2,?500|5,?000')), findsNothing);
    expect(
      find.textContaining(RegExp('precio|utilidad', caseSensitive: false)),
      findsNothing,
    );
    await tocar(tester, campo('Proveedor'));
    await tocar(tester, find.text('FERRETERÍA FICTICIA'));
    await tocar(tester, find.text('Guardar'));

    // Ya no falta, y está por enviar.
    expect(find.text('Costo guardado'), findsOneWidget);
    expect(find.textContaining('REVOLVEDORA'), findsNothing);
    // Se equivocó: lo corrige.
    await tocar(tester, find.text('Corregir'));
    expect(find.text(r'$1,160.58'), findsOneWidget);
    await _escribir(tester, '900', 'CASA DE PRUEBA');
    await tocar(tester, find.text('Guardar'));
    await volver(tester);
    // El aviso queda encima unos segundos.
    await esperarQueSeVaya(tester, find.text('Costo guardado'));
    await esperar(tester, find.text('2 por enviar'));
    await tocar(tester, find.text('2 por enviar'));
    expect(find.text('SIC805 · Costo'), findsNWidgets(2));
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();

    // Vuelve la señal: se envía solo, y se conservan los dos.
    sinSenal = false;
    await esperarQueSeEnvie(tester);
    expect(await _costos('FERRETERÍA FICTICIA'), [1000.5]);
    expect(await _costos('CASA DE PRUEBA'), [900]);
    await esperarQueSeVaya(tester, find.textContaining('Sin señal'));
    await tocar(tester, find.textContaining('SIC805'));
    expect(find.textContaining('ROTOMARTILLO'), findsOneWidget);
    expect(find.textContaining('REVOLVEDORA'), findsNothing);
    await volver(tester);
  });

  prueba('CIE-3: el vendedor registra un costo en escritorio', (tester) async {
    await tester.binding.setSurfaceSize(escritorio);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, enMenu('Costos'));
    await tocar(tester, enMenu('Costos'));
    await esperar(tester, find.textContaining('SIC801'));
    await esperarQueSeVaya(tester, find.textContaining('Actualizando'));
    expect(find.text('Guardar'), findsNothing); // Nada abierto al entrar.
    await tocar(tester, find.text('SIC801'));
    // Se captura ahí mismo, sin salir de la tabla. El flete no tiene piezas.
    expect(find.text('Guardar'), findsOneWidget);
    expect(find.text('Total costo'), findsNothing);
    await tocar(tester, find.text('SIC805'));
    await tocar(tester, find.textContaining('ROTOMARTILLO').first);
    await _escribir(tester, '300', 'RENTAS DE PRUEBA');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.text('Costo guardado'));
    await esperarQueSeEnvie(tester);
    expect(await _costos('RENTAS DE PRUEBA'), [300]);
    await tocar(tester, enMenu('Inicio'));
  });
}
