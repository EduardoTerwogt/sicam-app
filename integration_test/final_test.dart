import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/cotizador/campos.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

/// El servidor lo crea solo, en unos segundos.
Future<void> _esperarFinal(WidgetTester tester, String folio) async {
  await tester.pumpAndSettle();
  final actualizar = find.byTooltip('Actualizar');
  for (var i = 0; i < 20 && actualizar.evaluate().isNotEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 500));
    await tocar(tester, actualizar);
    await esperar(tester, find.text('$folio Final.pdf'));
  }
  expect(actualizar, findsNothing);
  expect(find.text('$folio Final.pdf'), findsOneWidget);
}

void main() {
  prueba(
    'CIE-1, CIE-2: al entregar lo último y completar precios, aparece el PDF final',
    (tester) async {
      await tester.binding.setSurfaceSize(celular);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      fingirCamara();

      // El operador entrega todo; a la pala le falta precio.
      final folio = await folioPorEntregar(tester, precioDePala: null);
      await tocar(tester, find.textContaining(folio));
      await tocar(tester, find.text('Registrar entrega'));
      await tocar(tester, find.text('Entregar todo'));
      await terminarEntrega(tester, () async {});
      // Sale del comprobante.
      await volver(tester);
      await esperar(tester, find.text('Todo entregado'));
      await volver(tester);
      await esperarQueSeEnvie(tester);
      await salir(tester);

      // El vendedor completa el precio.
      await entrar(tester, 'vendedor');
      final enLista = find.textContaining(folio);
      await esperar(tester, enLista);
      expect(find.text('Falta precio'), findsOneWidget);
      await tocar(tester, enLista);
      await esperar(tester, find.text('Falta precio'));
      expect(find.text('$folio Final.pdf'), findsNothing);
      await tocar(tester, find.text('Completar precios'));
      await esperar(tester, find.byType(CampoNumero));
      await tester.enterText(find.byType(CampoNumero), '190');
      await tester.pump();
      await tocar(tester, find.text('Guardar precios'));
      await esperar(tester, find.text(r'$2,700.00'));
      expect(find.text('Falta precio'), findsNothing);

      await _esperarFinal(tester, folio);
      await verHoja(tester, find.text('$folio Final.pdf'));
      final base = Supabase.instance.client;
      final [{'ruta': String ruta}] = await base
          .from('archivos')
          .select('ruta, folios!inner()')
          .eq('folios.folio', folio)
          .eq('tipo', 'final');
      await volver(tester);
      // En la lista tampoco.
      await esperarQueSeVaya(tester, find.text('Falta precio'));
      await salir(tester);

      // Ni sabiendo dónde está, el operador puede abrirlo.
      await entrar(tester, 'operador');
      await esperar(tester, find.text('Entregas pendientes'));
      await expectLater(
        base.storage.from('archivos').download(ruta),
        throwsA(isA<StorageException>()),
      );
    },
  );

  prueba(
    'CIE-2, ENT-7: si llega tarde una entrega sin señal, el PDF final se rehace',
    (tester) async {
      await tester.binding.setSurfaceSize(celular);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      fingirCamara();

      Future<void> entregar(String producto, [String? piezas]) async {
        await tocar(tester, find.text('Registrar entrega'));
        await tocar(tester, find.text(producto));
        if (piezas != null) {
          await tester.enterText(find.byType(CampoNumero), piezas);
          await tester.pumpAndSettle();
        }
        await terminarEntrega(tester, () async {});
        await volver(tester);
      }

      Future<void> verFolio(String folio) async {
        await entrar(tester, 'vendedor');
        await esperar(tester, find.textContaining(folio));
        await tocar(tester, find.textContaining(folio));
        await esperar(tester, find.text('Archivos'));
      }

      // El operador entrega el cemento y, ya sin señal, 3 de 10 palas.
      final folio = await folioPorEntregar(tester);
      await tocar(tester, find.textContaining(folio));
      await entregar('CEMENTO GRIS 50 KG');
      await volver(tester);
      await esperarQueSeEnvie(tester);
      await tocar(tester, find.textContaining(folio));
      sinSenal = true;
      await entregar('PALA CUADRADA', '3');
      await volver(tester);
      await tocar(tester, find.byTooltip('Salir'));
      await tocar(tester, find.text('Salir'));
      await esperar(tester, campo('Usuario'));
      sinSenal = false;

      // El vendedor cancela lo que falta y se crea el final.
      await verFolio(folio);
      await tocar(tester, find.text('Cancelar'));
      await esperar(tester, find.text('Cancelar todo lo que falta'));
      await tocar(tester, find.text('Cancelar todo lo que falta'));
      await tester.tap(find.text('Sí, cancelar'));
      await esperar(tester, find.text('0 de 10 entregadas · 10 canceladas'));
      await _esperarFinal(tester, folio);
      final base = Supabase.instance.client;
      Future<int> finales() => base
          .from('archivos')
          .select('id, folios!inner()')
          .eq('folios.folio', folio)
          .eq('tipo', 'final')
          .then((f) => f.length);
      expect(await finales(), 1);
      await volver(tester);
      await salir(tester);

      // Al volver el operador se envía lo que faltaba.
      await entrar(tester, 'operador');
      await esperar(tester, find.text('Entregas pendientes'));
      Future<int> entregas() => base
          .from('entregas')
          .select('id, folios!inner()')
          .eq('folios.folio', folio)
          .then((e) => e.length);
      for (var i = 0; i < 100 && await entregas() < 2; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(await entregas(), 2);
      await esperarQueSeEnvie(tester);
      await salir(tester);

      await verFolio(folio);
      expect(find.text('3 de 10 entregadas · 7 canceladas'), findsOneWidget);
      await _esperarFinal(tester, folio);
      expect(await finales(), 2);
      await verHoja(tester, find.text('$folio Final.pdf'));
    },
  );
}
