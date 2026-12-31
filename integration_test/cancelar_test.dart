import 'package:flutter_test/flutter_test.dart';

import 'apoyo.dart';

void main() {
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
      expect(find.text('Cancelar'), findsNothing);
      await volver(tester);
      await salir(tester);

      Future<void> abrirCancelar() async {
        await entrar(tester, 'vendedor');
        await esperar(tester, find.textContaining(folio));
        await tocar(tester, find.textContaining(folio));
        await esperar(tester, find.text('Cancelar'));
        await tocar(tester, find.text('Cancelar'));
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
      await esperar(tester, find.text('0 de 10 entregadas · 10 canceladas'));
      expect(find.text('0 de 4 entregadas'), findsOneWidget);
      await volver(tester);
      await salir(tester);

      await entrar(tester, 'operador');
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
      await esperar(tester, find.text('0 de 4 entregadas · 4 canceladas'));
      expect(find.text('Cancelado'), findsOneWidget);
      expect(find.text('Cancelar'), findsNothing);
      expect(find.text('$folio Final.pdf'), findsNothing);
      await volver(tester);
      await salir(tester);

      await entrar(tester, 'operador');
      await esperar(tester, find.textContaining('SIC801'));
      await esperarQueSeVaya(tester, find.textContaining(folio));
    },
  );
}
