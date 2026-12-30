import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/main.dart' as app;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

/// Cierra la app y la abre otra vez, leyendo la sesión guardada en el equipo.
Future<void> _reabrir(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await Supabase.instance.dispose();
  app.main();
  await tester.pump();
}

void main() {
  prueba('ENT-1, ENT-7: en modo avión abre la app y consulta los pendientes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'operador');
    await esperar(tester, find.textContaining('SIC801'));

    sinSenal = true;
    await _reabrir(tester);
    await esperar(tester, find.text('SIC801 · CONSTRUCTORA EJEMPLO'));
    await esperar(tester, find.textContaining('Sin señal · Actualizado'));
    expect(find.text('En parte'), findsOneWidget);
    // Entregado y cancelado no están pendientes.
    expect(find.textContaining('SIC803'), findsNothing);
    expect(find.textContaining('SIC804'), findsNothing);

    await tocar(tester, find.text('SIC801 · CONSTRUCTORA EJEMPLO'));
    expect(find.text('EDIFICIO MUESTRA'), findsOneWidget);
    expect(find.text('ING. PRUEBA'), findsOneWidget);
    expect(find.text('5500000000'), findsOneWidget);
    // De la versión 2: 12 pedidos y 5 entregados; 20 pedidos y 8 cancelados.
    expect(find.text('CEMENTO GRIS 50 KG'), findsOneWidget);
    expect(find.text('Pendientes: 7'), findsOneWidget);
    expect(find.text('Pendientes: 12'), findsOneWidget);
    expect(find.text('FLETE'), findsNothing);
    expect(find.textContaining(r'$'), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();

    // Lo que quedó en el equipo: historial, proveedores y maquinaria, sin precios.
    final (guardado, _) = (await baseLocal.leerCopia())!;
    expect(guardado, contains('SR. RECIBE'));
    expect(guardado, contains('PROVEEDOR DE PRUEBA'));
    expect(guardado, contains('MAQUINARIA'));
    expect(
      guardado,
      isNot(matches(RegExp('precio|unitario|descuento|total|utilidad|costo'))),
    );

    // Al volver la señal se actualiza sola.
    sinSenal = false;
    await esperarQueSeVaya(tester, find.textContaining('Sin señal'));
  });

  prueba('ENT-1: el vendedor consulta los pendientes en escritorio', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(escritorio);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, find.text('Entregas pendientes'));
    await tocar(tester, find.text('Entregas pendientes'));
    await esperar(tester, find.text('SIC801 · CONSTRUCTORA EJEMPLO'));
    await tocar(tester, find.text('SIC801 · CONSTRUCTORA EJEMPLO'));
    // El detalle va a la derecha, sin salir de la lista.
    expect(find.text('ING. PRUEBA'), findsOneWidget);
    expect(find.text('Pendientes: 7'), findsOneWidget);
    expect(find.textContaining('SIC802'), findsOneWidget);
    await tester.pageBack();
    await esperar(tester, find.text('Inicio'));
  });
}
