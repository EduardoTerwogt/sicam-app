import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ValueKey;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

void main() {
  prueba('VEN-2: cancela un producto y lo deshace con el teclado', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(escritorio);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, enMenu('Folios'));
    final folio = await folioNuevo();
    await tocar(tester, enMenu('Folios'));
    await tocarFila(tester, folio);
    await esperar(tester, find.text('Cancelar folio'));
    await tocar(tester, find.text('Cancelar folio'));
    await esperar(tester, find.text('Cancelar todo lo que falta'));
    final cancelar = find.text('Cancelar 1 producto');
    await tocar(tester, find.text('PALA CUADRADA').last);
    expect(cancelar, findsOneWidget);
    await deshacer(tester); // También lo elegido.
    expect(cancelar, findsNothing);
    await rehacer(tester);
    await tocar(tester, cancelar);
    await tester.tap(find.text('Sí, cancelar'));
    await esperarQueSeVaya(tester, find.text('Cancelar todo lo que falta'));
    await esperar(tester, find.textContaining('Productos'));
    await tocar(tester, find.textContaining('Productos'));
    final cancelado = find.descendant(
      of: find.byKey(const ValueKey('detalle')),
      matching: find.textContaining(RegExp('[Cc]ancelad')),
    );
    await esperar(tester, cancelado);

    await deshacer(tester);
    await esperar(tester, find.text('Cambio deshecho · Cancelación de $folio'));
    await esperarQueSeVaya(tester, cancelado);
    // Lo cancelado queda en la historia, como reactivado.
    final historia = await Supabase.instance.client
        .from('cancelaciones')
        .select('cantidad, reactivada_en, folios!inner()')
        .eq('folios.folio', folio);
    expect(historia.single['cantidad'], 10);
    expect(historia.single['reactivada_en'], isNotNull);
    await tocar(tester, enMenu('Inicio'));
  });

  prueba(
    'VEN-2: cancela un producto y luego el folio, y el operador ya no los ve',
    (tester) async {
      await tester.binding.setSurfaceSize(celular);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // El operador ve los dos productos; no puede cancelar.
      final folio = await folioPorEntregar(tester);
      await tocar(tester, find.textContaining(folio));
      await esperar(tester, find.text('PALA CUADRADA'));
      expect(find.text('CEMENTO GRIS 50 KG'), findsOneWidget);
      expect(find.text('Cancelar folio'), findsNothing);
      await volver(tester);
      await salir(tester);

      Future<void> abrirCancelar() async {
        await entrar(tester, 'vendedor');
        await irA(tester, 'Folios');
        await esperar(tester, find.textContaining(folio));
        await tocar(tester, find.textContaining(folio));
        await esperar(tester, find.text('Cancelar folio'));
        await tocar(tester, find.text('Cancelar folio'));
        await esperar(tester, find.text('Cancelar todo lo que falta'));
      }

      await abrirCancelar();
      await tocar(tester, find.text('PALA CUADRADA'));
      await tocar(tester, find.text('Cancelar 1 producto'));
      // Decir que no, no cancela.
      await tocar(tester, find.text('No'));
      // Sin señal lo dice y no sale de la pantalla.
      sinSenal = true;
      await tocar(tester, find.text('Cancelar 1 producto'));
      await tester.tap(find.text('Sí, cancelar'));
      await esperar(tester, find.textContaining('Sin conexión'));
      sinSenal = false;
      await tocar(tester, find.text('Cancelar 1 producto'));
      await tester.tap(find.text('Sí, cancelar'));
      final productos = find.text('2 productos');
      await esperar(tester, productos);
      await tocar(tester, productos);
      await esperar(tester, find.text('Cancelado'));
      await volver(tester);
      await salir(tester);

      await entrar(tester, 'operador');
      await irA(tester, 'Entregas pendientes');
      await esperar(tester, find.textContaining(folio));
      await tocar(tester, find.textContaining(folio));
      await esperar(tester, find.text('CEMENTO GRIS 50 KG'));
      expect(find.text('PALA CUADRADA'), findsNothing);
      await volver(tester);
      await salir(tester);

      await abrirCancelar();
      expect(find.text('PALA CUADRADA'), findsNothing);
      await tocar(tester, find.text('Cancelar todo lo que falta'));
      await tester.tap(find.text('Sí, cancelar'));
      // El folio y sus dos productos.
      await esperarQueSeVaya(tester, find.text('Cancelar todo lo que falta'));
      await esperarQueSeVaya(tester, find.text('Cancelar folio'));
      await tocar(tester, productos);
      expect(find.text('Cancelado'), findsNWidgets(3));
      expect(find.text('Cancelar folio'), findsNothing);
      expect(find.text('Final.pdf'), findsNothing);
      await volver(tester);
      await salir(tester);

      await entrar(tester, 'operador');
      await irA(tester, 'Entregas pendientes');
      await esperar(tester, find.textContaining('SIC801'));
      await esperarQueSeVaya(tester, find.textContaining(folio));
    },
  );
}
