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
