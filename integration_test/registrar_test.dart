import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/cotizador/campos.dart';
import 'package:sicam/main.dart' as app;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

void main() {
  prueba(
    'ENT-2, ENT-3: entrega una parte y luego el resto, aunque se cierre a la mitad',
    (tester) async {
      await tester.binding.setSurfaceSize(celular);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      usarCamaraFingida();

      final folio = await folioPorEntregar(tester);
      await tocar(tester, find.textContaining(folio));
      await tocar(tester, find.text('Registrar entrega'));

      // Una parte: 3 de 10 palas. No deja escribir más de lo pendiente.
      await tocar(tester, find.text('PALA CUADRADA'));
      final cantidad = find.byType(CampoNumero);
      await tester.enterText(cantidad, '3');
      await tester.pump();
      await tester.enterText(cantidad, '11');
      await tester.pumpAndSettle();
      expect(find.text('Quedan 7 pendientes'), findsOneWidget);
      await terminarEntrega(tester, () async {});
      await regresar(tester);
      expect(find.text('Pendientes: 7'), findsOneWidget);
      expect(find.text('Pendientes: 4'), findsOneWidget);

      // El resto: la app se cierra con la firma y una foto ya capturadas.
      await tocar(tester, find.text('Registrar entrega'));
      await tocar(tester, find.text('Entregar todo'));
      await tocar(tester, find.text('Siguiente'));
      await tester.enterText(campo('Recibe'), 'sr. almacén');
      await tester.enterText(campo('Teléfono'), '5511111111');
      await firmar(tester);
      await tocar(tester, find.text('Siguiente'));
      await tester.tap(find.textContaining('Foto 1'));
      await esperar(tester, fotoTomada(1));
      await tester.pumpWidget(const SizedBox());
      await Supabase.instance.dispose();
      app.main();
      await tester.pump();
      await esperar(tester, find.textContaining(folio));
      await tocar(tester, find.textContaining(folio));
      await tocar(tester, find.text('Registrar entrega'));
      await esperar(tester, fotoTomada(1));
      await tester.tap(find.textContaining('Foto 2'));
      await esperar(tester, fotoTomada(2));
      await tocar(tester, find.text('Siguiente'));
      expect(find.text('SR. ALMACÉN'), findsOneWidget);
      expect(find.text('7 PALA CUADRADA'), findsOneWidget);
      await tester.tap(find.text('Guardar entrega'));
      await esperar(tester, find.text('Más entregas'));
      await regresar(tester);
      await esperar(tester, find.text('Todo entregado'));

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
