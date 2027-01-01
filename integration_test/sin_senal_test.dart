import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/administracion/acceso.dart';
import 'package:sicam/cotizador/buscador.dart';
import 'package:sicam/cotizador/sin_senal.dart';
import 'package:sicam/entregas/copia.dart' show baseLocal;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

Future<int> _catalogosGuardados() async =>
    (await baseLocal
            .customSelect('select count(*) as n from catalogo')
            .getSingle())
        .read<int>('n');

/// Del celular, en sus pasos.
Future<void> _cotizar(
  WidgetTester tester,
  String empresa,
  String producto,
) async {
  await tocar(tester, campo('Empresa'));
  await tester.enterText(find.byType(TextField), empresa);
  final hallada = find.widgetWithText(ListTile, empresa);
  await esperar(tester, hallada, hay: findsWidgets);
  await tocar(tester, hallada.first);
  await tocar(tester, find.text('Siguiente'));
  await tocar(tester, find.text('Agregar producto o nota'));
  await tester.enterText(find.byType(TextField), producto);
  final hallado = find.widgetWithText(ListTile, producto);
  await esperar(tester, hallado, hay: findsWidgets);
  await tocar(tester, hallado.first);
  await tocar(tester, find.text('Siguiente'));
  await tocar(tester, find.text('Siguiente'));
  await tester.tap(find.text('Generar cotización'));
}

void main() {
  prueba(
    'COT-9: cotiza dos veces sin señal, llegan una sola vez y abre los PDF',
    (tester) async {
      esCelular = true;
      await abrirCotizacion(tester, celular);
      final visto = find.textContaining(RegExp(r'^SIC\d{3,}$'));
      await esperar(tester, visto);
      final folio = tester.widget<Text>(visto).data!;
      for (var i = 0; i < 150 && catalogoLocal == null; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Encuentra lo mismo que la base.
      final base = Supabase.instance.client;
      for (final catalogo in Catalogo.values) {
        for (final texto in [
          '', 'pala', 'pala cuad', 'plaa', 'grupo dem', 'demo grupo', //
          'taller', '50', 'varilla 3/8', 'sa de cv', 'rvolvedora', '-',
        ]) {
          final suyos = await base.rpc<List<dynamic>>(
            'buscar_${catalogo.name}',
            params: {'texto': texto},
          );
          final aqui = catalogoLocal!.buscar(catalogo, texto);
          List<Object?> ver(List filas) => [
            for (final Map f in filas)
              [f['id'], f['unitario'], f['obra'], f['contacto'], f['igual']],
          ];
          expect(ver(aqui), ver(suyos), reason: '${catalogo.name}: "$texto"');
        }
      }

      // La app se cierra y abre sin señal: la primera usa el folio apartado.
      await volver(tester);
      await reabrirApp(tester, () async => sinSenal = true);
      await esperar(tester, botonDeNueva);
      await tocar(tester, botonDeNueva);
      await esperar(tester, find.text('$folio · Sin señal'));
      await _cotizar(tester, 'GRUPO DEMO', 'PALA CUADRADA');
      await esperar(tester, find.text('$folio guardado'));
      await tester.pumpAndSettle();

      await tocar(tester, find.text('Otra cotización'));
      await esperar(tester, find.textContaining('Folio al volver la señal'));
      await _cotizar(tester, 'TALLER MODELO', 'PALA CUADRADA');
      await esperar(tester, find.text('Cotización guardada'));
      await tester.pumpAndSettle();
      await tocar(tester, find.byIcon(Icons.home_outlined));
      await esperar(tester, find.text('2 por enviar'));
      expect(find.text('$folio · GRUPO DEMO'), findsOneWidget);
      expect(find.text('TALLER MODELO'), findsOneWidget);

      // No se puede salir mientras falten.
      await tocar(tester, find.byTooltip('Salir'));
      await tocar(tester, find.text('Entendido'));
      final claves = [
        for (final (_, envio) in await baseLocal.leerEnvios()) envio.clave,
      ];

      // Vuelve la señal: llegan solas, una vez, y se abren sus PDF.
      sinSenal = false;
      await esperar(tester, find.textContaining('enviados. Ya tienen su PDF'));
      await esperarQueSeEnvie(tester);
      final guardados = await base
          .from('folios')
          .select('folio')
          .inFilter('id', claves)
          .order('numero', ascending: true);
      expect(guardados, hasLength(2));
      expect(guardados.first['folio'], folio);
      for (final {'folio': suyo as String} in guardados) {
        await irA(tester, 'Folios');
        final enLista = find.textContaining('$suyo ·');
        await esperar(tester, enLista);
        await tocar(tester, enLista);
        final pdf = find.textContaining('Cotización.pdf');
        await esperar(tester, pdf);
        await bajarA(tester, pdf);
        await verHoja(tester, pdf);
        // Modificar y cancelar necesitan señal, aunque el folio ya se haya visto.
        sinSenal = true;
        for (final boton in ['Modificar', 'Cancelar']) {
          await bajarA(tester, find.text(boton));
          await tocar(tester, find.text(boton));
          await esperar(tester, find.text('$boton necesita señal'));
        }
        sinSenal = false;
        await volver(tester);
      }

      // Al salir no queda nada, tampoco de lo que estaba a medias.
      await tocar(tester, find.byIcon(Icons.home_outlined));
      await tocar(tester, botonDeNueva);
      await esperar(tester, campo('Empresa'));
      await tocar(tester, campo('Empresa'));
      await tester.enterText(find.byType(TextField), 'GRUPO DEMO');
      final grupo = find.widgetWithText(ListTile, 'GRUPO DEMO');
      await esperar(tester, grupo, hay: findsWidgets);
      await tocar(tester, grupo.first);
      await volver(tester);
      expect(await _catalogosGuardados(), 1);
      final borrador = claveDeBorrador();
      await tocar(tester, find.byTooltip('Salir'));
      await tocar(tester, find.text('Salir'));
      await esperar(tester, campo('Usuario'));
      expect(await _catalogosGuardados(), 0);
      expect(
        await SharedPreferencesGotrueAsyncStorage().getItem(key: borrador),
        isNot(contains('GRUPO DEMO')),
      );

      // Y el operador no lo baja.
      await entrar(tester, 'operador');
      await esperar(tester, find.text('Entregas pendientes'));
      await tester.pump(const Duration(seconds: 2));
      expect(await _catalogosGuardados(), 0);
      expect(catalogoLocal, isNull);
    },
  );
}
