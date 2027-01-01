import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/administracion/acceso.dart' show quienEntro;
import 'package:sicam/archivos.dart';
import 'package:sicam/cotizador/cotizacion.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/entregas/envio.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

Future<List<Map<String, dynamic>>> _entregas(String folio) => Supabase
    .instance
    .client
    .from('entregas')
    .select('id, folios!inner(), entrega_partidas(cantidad), archivos(tipo)')
    .eq('folios.folio', folio);

void main() {
  prueba(
    'ENT-3, ENT-4, ENT-7: con cinco fotos y sin señal, vuelve a Inicio y llega completa y una sola vez',
    (tester) async {
      await tester.binding.setSurfaceSize(celular);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      fingirCamara();
      final folio = await folioPorEntregar(tester);

      sinSenal = true;
      await tocar(tester, find.textContaining(folio));
      await elegirTodo(tester);
      await terminarEntrega(tester, () async {}, fotos: 5);
      await verHoja(tester, find.text('$folio Comprobante 1.pdf'));
      await tocar(tester, find.byIcon(Icons.home_outlined));
      final pendientes = find.widgetWithText(ListTile, 'Entregas pendientes');
      expect(Navigator.canPop(tester.element(pendientes)), isFalse);
      await tocar(tester, pendientes);
      // Primero lo intenta: en Windows tarda en saber que no hay señal.
      await esperar(tester, find.text('1 por enviar'));
      expect(find.textContaining(folio), findsNothing);

      // La app se cierra: sigue por enviar, y dice qué es.
      await reabrirApp(tester);
      await esperar(tester, find.text('1 por enviar'));
      await tocar(tester, find.text('1 por enviar'));
      expect(find.text('$folio · Entrega'), findsOneWidget);
      await tester.tapAt(const Offset(200, 20));
      await tester.pumpAndSettle();
      // Al salir avisa que falta enviar.
      await tocar(tester, find.byTooltip('Salir'));
      await tocar(tester, find.text('Quedarme'));
      final (_, envio) = (await baseLocal.leerEnvios()).single;

      // Vuelve la señal: se envía sola.
      sinSenal = false;
      await esperarQueSeEnvie(tester);
      final [entrega] = await _entregas(folio);
      expect(entrega['id'], envio.clave);
      expect(entrega['archivos'], hasLength(7));
      expect(
        {for (final p in entrega['entrega_partidas'] as List) p['cantidad']},
        {10, 4},
      );

      // Como si se hubiera perdido la respuesta: lo manda otra vez y no se duplica.
      await baseLocal.encolar(envio, de: quienEntro());
      await reabrirApp(tester);
      for (
        var i = 0;
        i < 100 && (await baseLocal.leerEnvios()).isNotEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(await baseLocal.leerEnvios(), isEmpty);
      expect(await _entregas(folio), hasLength(1));
    },
  );

  prueba('ENT-7: si dos personas entregan lo mismo, avisa', (tester) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    fingirCamara();
    final folio = await folioPorEntregar(tester);
    await tocar(tester, find.textContaining(folio));
    await elegirTodo(tester);
    await terminarEntrega(tester, () async {});
    await tocar(tester, find.text('Más entregas'));
    await esperarQueSeEnvie(tester);

    // Otro celular, que no tenía señal, entregó las mismas palas.
    final base = Supabase.instance.client;
    final [Map pala] = await base
        .from('partidas_estado')
        .select('partida_id, folios!inner()')
        .eq('folios.folio', folio)
        .eq('descripcion', 'PALA CUADRADA');
    final clave = nuevaClave();
    final archivos = [
      for (final (parte, tipo) in [
        ('firma', 'png'),
        ('foto1', 'jpg'),
        ('foto2', 'jpg'),
      ])
        '$parte-${'0' * 32}.$tipo',
    ];
    for (final archivo in archivos) {
      await subirArchivo('$folio/entrega-$clave/$archivo', Uint8List(1));
    }
    await registrarEnvio(
      Envio(
        clave: clave,
        funcion: 'guardar_entrega',
        datos: {
          'folio': folio,
          'fecha': DateTime.now().toUtc().toIso8601String(),
          'recibe': 'OTRA PERSONA',
          'telefono': '55',
          'comentarios': '',
          'partidas': [
            {'id': pala['partida_id'], 'cantidad': 3},
          ],
          'archivos': archivos,
        },
      ),
    );
    expect(await _entregas(folio), hasLength(2));

    await reabrirApp(tester);
    await esperar(tester, find.text('$folio · Se entregó de más'));
    expect(find.text('3 PALA CUADRADA'), findsOneWidget);
    await tocar(tester, find.text('Entendido'));
    await esperarQueSeVaya(tester, find.textContaining(folio));

    // El vendedor tiene su propio aviso.
    await salir(tester);
    await entrar(tester, 'vendedor');
    await esperar(tester, find.text('$folio · Se entregó de más'));
    await tocar(tester, find.text('Entendido'));
    await esperarQueSeVaya(tester, find.text('$folio · Se entregó de más'));
  });
}
