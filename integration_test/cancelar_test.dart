import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show EditableText;
import 'package:sicam/cotizador/campos.dart' show CampoNumero;
import 'package:sicam/cotizador/cotizacion.dart' show nuevaClave;
import 'package:sicam/cotizador/guardar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

Finder _numero(String nombre) => find.descendant(
  of: find.byWidgetPredicate((w) => w is CampoNumero && w.etiqueta == nombre),
  matching: find.byType(EditableText),
);

void main() {
  prueba('VEN-2: cancela unas piezas junto a la tabla, y lo deshace', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(escritorio);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, enMenu('Folios'));
    final folio = await folioNuevo();
    await tocar(tester, enMenu('Folios'));
    await tocarFila(tester, folio);
    await esperar(tester, find.text('Cancelar'));
    await tocar(tester, find.text('Cancelar'));

    final elige = find.text('Elige qué cancelar');
    expect(elige, findsOneWidget);
    final piezas = _numero('Piezas a cancelar');
    await tester.enterText(piezas.first, '99'); // No deja más de lo que falta.
    await tester.enterText(piezas.first, '3');
    await tester.pumpAndSettle();
    expect(find.text('Cancelar 3 piezas'), findsOneWidget);
    expect(enDetalle(r'$2,600.00'), findsOneWidget);
    expect(enDetalle(r'$2,060.00'), findsOneWidget); // El nuevo.
    await deshacer(tester); // También lo elegido.
    expect(elige, findsOneWidget);
    await tocar(tester, find.text('Todo lo pendiente'));
    expect(find.text('Cancelar 14 piezas'), findsOneWidget);
    expect(enDetalle(r'$0.00'), findsOneWidget);
    // Regresar cierra esto, no el folio.
    await volver(tester);
    await tocar(tester, find.text('Cancelar'));
    expect(elige, findsOneWidget);

    await tester.enterText(piezas.first, '3');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancelar 3 piezas'));
    await esperar(tester, find.text('PALA CUADRADA: 3 piezas canceladas'));
    await esperar(tester, find.text('Reactivar'));
    expect(enDetalle(r'$2,600.00'), findsNothing);
    expect(enDetalle(r'$2,060.00'), findsWidgets);
    expect(
      find.textContaining('3 piezas · '),
      findsOneWidget,
    ); // Quién y cuándo.

    await deshacer(tester);
    await esperar(tester, find.text('Cambio deshecho · Cancelación de $folio'));
    await esperarQueSeVaya(tester, find.text('Reactivar'));
    expect(enDetalle(r'$2,600.00'), findsWidgets);
    // Lo cancelado queda en la historia, como reactivado.
    final historia = await Supabase.instance.client
        .from('cancelaciones')
        .select('cantidad, reactivada_en, folios!inner()')
        .eq('folios.folio', folio);
    expect(historia.single['cantidad'], 3);
    expect(historia.single['reactivada_en'], isNotNull);
    await tocar(tester, enMenu('Inicio'));
  });

  prueba(
    'VEN-2: en el celular cancela y reactiva, y el operador ve solo lo pendiente',
    (tester) async {
      await tester.binding.setSurfaceSize(celular);
      addTearDown(() => tester.binding.setSurfaceSize(null));

      // El operador ve los dos productos; no puede cancelar.
      final folio = await folioPorEntregar(tester);
      await tocar(tester, find.textContaining(folio));
      await esperar(tester, find.text('PALA CUADRADA'));
      expect(find.text('CEMENTO GRIS 50 KG'), findsOneWidget);
      expect(find.text('Cancelar'), findsNothing);
      await volver(tester);
      await salir(tester);

      Future<void> abrirFolio() async {
        await entrar(tester, 'vendedor');
        await irA(tester, 'Folios');
        await esperar(tester, find.textContaining(folio));
        await tocar(tester, find.textContaining(folio));
        await esperar(tester, find.text('2 productos'));
      }

      Future<void> abrirCancelar() async {
        await bajarA(tester, find.text('Cancelar'));
        await tocar(tester, find.text('Cancelar'));
        await esperar(tester, find.text('Cancelar piezas de $folio'));
      }

      // Todas las palas menos una, y luego todas.
      await abrirFolio();
      await abrirCancelar();
      await tocar(tester, find.text('PALA CUADRADA'));
      expect(find.text(r'$800.00'), findsOneWidget);
      await tocar(tester, find.byTooltip('Menos'));
      expect(find.text('Cancelar 9 piezas'), findsOneWidget);
      expect(find.text(r'$980.00'), findsOneWidget);
      await tocar(tester, find.byTooltip('Más'));
      // Sin señal lo dice y no sale de la pantalla.
      sinSenal = true;
      await tester.tap(find.text('Cancelar 10 piezas'));
      await esperar(tester, find.textContaining('Sin conexión'));
      sinSenal = false;
      // Quizá sí llegó: aunque ya falten menos, se repite lo mismo, para no cancelar de más.
      final otro = nuevaClave();
      final base = Supabase.instance.client;
      final [pala] = await base
          .from('partidas_estado')
          .select('partida_id, folios!inner()')
          .eq('folios.folio', folio)
          .eq('descripcion', 'PALA CUADRADA');
      await cancelar(folio, [
        (partida: pala['partida_id'] as String, cantidad: 3),
      ], otro);
      await tester.pumpAndSettle(const Duration(seconds: 1));
      await tocar(tester, find.text('Cancelar 10 piezas'));
      await esperar(tester, find.textContaining('ya cambió'));
      await esperar(tester, find.text('Cancelar 7 piezas'));
      await reactivar(folio, [otro]);
      await esperar(tester, find.text('Cancelar 10 piezas'));
      await tocar(tester, find.text('Cancelar 10 piezas'));
      await esperar(tester, find.text('PALA CUADRADA: 10 piezas canceladas'));
      await esperar(tester, find.text(r'$800.00').first);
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

      // Lo que queda: el folio entero, que vale cero.
      await abrirFolio();
      await abrirCancelar();
      expect(find.text('PALA CUADRADA'), findsNothing);
      await tocar(tester, find.text('Marcar todo'));
      await tocar(tester, find.text('Cancelar 4 piezas'));
      await esperar(tester, find.text(r'$0.00').last);
      final reactivarTodo = find.text('Reactivar folio');
      await bajarA(tester, reactivarTodo);
      expect(find.text('Modificar'), findsNothing);
      expect(find.text('Final.pdf'), findsNothing);

      await tocar(tester, reactivarTodo);
      await esperar(tester, find.text('Folio reactivado'));
      await esperarQueSeVaya(tester, reactivarTodo);
      await volver(tester);
      await salir(tester);

      await entrar(tester, 'operador');
      await irA(tester, 'Entregas pendientes');
      await esperar(tester, find.textContaining(folio));
      await tocar(tester, find.textContaining(folio));
      await esperar(tester, find.text('PALA CUADRADA'));
      expect(find.text('CEMENTO GRIS 50 KG'), findsOneWidget);
      await volver(tester);
      await salir(tester);
    },
  );
}
