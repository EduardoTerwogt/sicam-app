import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/cotizador/campos.dart';
import 'package:sicam/tabla.dart' show ListaCompacta;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

void main() {
  prueba(
    'ENT-2, ENT-3, ENT-6: entrega una parte y luego el resto, aunque se cierre a la mitad',
    (tester) async {
      await tester.binding.setSurfaceSize(celular);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      fingirCamara();

      final folio = await folioPorEntregar(tester);
      await tocar(tester, find.textContaining(folio));

      // Una parte: 3 de 10 palas. No deja escribir más de lo pendiente.
      await tocar(tester, find.text('PALA CUADRADA'));
      final cantidad = find.byType(CampoNumero);
      await tester.enterText(cantidad, '3');
      await tester.pump();
      await tester.enterText(cantidad, '11');
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: cantidad, matching: find.text('3')),
        findsOneWidget,
      );
      await tester.enterText(campo('Comentarios'), 'se dejó en bodega');
      await terminarEntrega(tester, () async {});
      await volver(tester);
      await esperarQueSeEnvie(tester);

      // El historial dice cuándo y a quién, qué se entregó, qué falta y el comentario.
      await irA(tester, 'Historial de entregas');
      await tocar(tester, find.textContaining(folio));
      expect(find.text('Parcial'), findsOneWidget);
      expect(find.text('ARQ. MODELO'), findsOneWidget);
      expect(find.text('5500000001'), findsOneWidget);
      expect(
        find.textContaining(RegExp('se dejó en bodega', caseSensitive: false)),
        findsOneWidget,
      );
      await tocar(tester, find.text('Productos entregados'));
      await tocar(tester, find.text('Pendientes de entregar'));
      expect(find.text('PALA CUADRADA'), findsNWidgets(2));
      for (final piezas in ['3', '7', '4']) {
        expect(find.text(piezas), findsOneWidget);
      }
      await irA(tester, 'Entregas pendientes');

      // El resto: la app se cierra con la firma y una foto ya capturadas.
      await tocar(tester, find.textContaining(folio));
      expect(
        find.descendant(
          of: find.ancestor(
            of: find.text('Ya entregado'),
            matching: find.byType(ListaCompacta),
          ),
          matching: find.text('3'),
        ),
        findsOneWidget,
      );
      await elegirTodo(tester);
      await tocar(tester, find.text('Siguiente'));
      await tester.enterText(campo('Recibe'), 'sr. almacén');
      await tester.enterText(campo('Teléfono'), '5511111111');
      await firmar(tester);
      await tocar(tester, find.text('Siguiente'));
      await tester.tap(find.textContaining('Foto 1'));
      await esperar(tester, fotoTomada(1));
      await tester.tap(find.textContaining('Foto 2'));
      await esperar(tester, fotoTomada(2));
      await tocar(tester, find.byTooltip('Quitar Foto 2'));
      await reabrirApp(tester);
      await irA(tester, 'Entregas pendientes');
      await esperar(tester, find.textContaining(folio));
      await tocar(tester, find.textContaining(folio));
      await esperar(tester, fotoTomada(1));
      // La que se quitó no vuelve, y sin ella no se avanza.
      expect(fotoTomada(2), findsNothing);
      await tocar(tester, find.text('Siguiente'));
      expect(find.text('Las fotos 1 y 2 son obligatorias'), findsOneWidget);
      await tester.tap(find.textContaining('Foto 2 '));
      await esperar(tester, fotoTomada(2));
      await tocar(tester, find.text('Siguiente'));
      expect(find.text('SR. ALMACÉN'), findsOneWidget);
      expect(find.text('PALA CUADRADA'), findsOneWidget);
      expect(find.text('7'), findsOneWidget);
      await tester.tap(find.text('Guardar entrega'));
      await esperar(tester, find.text('Más entregas'));
      await volver(tester);
      expect(find.textContaining(folio), findsNothing);
      await esperarQueSeEnvie(tester);

      final entregas = await Supabase.instance.client
          .from('entregas')
          .select(
            'recibe, folios!inner(), entrega_partidas(cantidad), archivos(tipo)',
          )
          .eq('folios.folio', folio)
          .order('entregada_en', ascending: true);
      expect(entregas.map((e) => e['recibe']), ['ARQ. MODELO', 'SR. ALMACÉN']);
      expect(entregas.map((e) => (e['archivos'] as List).length), [4, 4]);
      expect(
        entregas.map(
          (e) => {for (final p in e['entrega_partidas'] as List) p['cantidad']},
        ),
        [
          {3},
          {7, 4},
        ],
      );
    },
  );
}
