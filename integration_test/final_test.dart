import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:printing/printing.dart';
import 'package:sicam/cotizador/campos.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

void main() {
  prueba(
    'CIE-1, CIE-2: al entregar lo último y completar precios, aparece el PDF final',
    (tester) async {
      await tester.binding.setSurfaceSize(celular);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      fingirCamara();

      // El operador entrega todo; a la pala le falta precio.
      final folio = await folioPorEntregar(tester, precioDePala: null);
      await abrirFolio(tester, folio);
      await tocar(tester, find.text('Registrar entrega'));
      await tocar(tester, find.text('Entregar todo'));
      await terminarEntrega(tester, () async {});
      await esperar(tester, find.text('Todo entregado'));
      await volver(tester);
      await esperarQueSeEnvie(tester);
      await salir(tester);

      // El vendedor completa el precio.
      await entrar(tester, 'vendedor');
      final enLista = find.textContaining(folio);
      await esperar(tester, enLista);
      await tocar(tester, enLista);
      await esperar(tester, find.text('Falta precio'));
      expect(find.text('$folio Final.pdf'), findsNothing);
      await tocar(tester, find.text('Completar precios'));
      await esperar(tester, find.byType(CampoNumero));
      await tester.enterText(find.byType(CampoNumero), '180');
      await tester.pump();
      await tocar(tester, find.text('Guardar precios'));
      await esperar(tester, find.text(r'$2,600.00'));
      expect(find.text('Falta precio'), findsNothing);

      // El servidor lo crea solo, en unos segundos.
      await tester.pumpAndSettle();
      final actualizar = find.byTooltip('Actualizar');
      for (var i = 0; i < 20 && actualizar.evaluate().isNotEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 500));
        await tocar(tester, actualizar);
        await esperar(tester, find.text('$folio Final.pdf'));
      }
      expect(actualizar, findsNothing);
      await tocar(tester, find.text('$folio Final.pdf'));
      await esperar(
        tester,
        find.descendant(
          of: find.byType(PdfPreview),
          matching: find.byType(Image),
        ),
      );
      await volver(tester);
      final base = Supabase.instance.client;
      expect(
        await base
            .from('archivos')
            .select('ruta, folios!inner()')
            .eq('folios.folio', folio)
            .eq('tipo', 'final'),
        [
          {'ruta': '$folio/final.pdf'},
        ],
      );
      await volver(tester);
      await salir(tester);

      // Ni sabiendo dónde está, el operador puede abrirlo.
      await entrar(tester, 'operador');
      await esperar(tester, find.text('Entregas pendientes'));
      await expectLater(
        base.storage.from('archivos').download('$folio/final.pdf'),
        throwsA(isA<StorageException>()),
      );
    },
  );
}
