import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile;

import 'apoyo.dart';

void main() {
  prueba('CIE-3: revisa la maquinaria y cambia un estatus sin señal', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'operador');
    await irA(tester, 'Control de maquinaria');

    // Entregadas hace 9 días: una a 7 y otra a 30.
    final roto = find.widgetWithText(ListTile, 'ROTOMARTILLO');
    Finder en(Finder fila, String texto) =>
        find.descendant(of: fila, matching: find.textContaining(texto));
    expect(en(roto, 'GRUPO DEMO · SIC805 · En obra'), findsOneWidget);
    expect(en(roto, 'Venció hace 2 días'), findsOneWidget);
    expect(find.text('Quedan 21 días'), findsOneWidget);

    sinSenal = true;
    for (final texto in ['sic805', 'grupo demo', 'bodega revolvedora']) {
      await buscar(tester, texto);
      expect(find.textContaining('REVOLVEDORA'), findsOneWidget);
    }
    expect(roto, findsNothing);
    await buscar(tester, '');
    await tocar(tester, roto);
    expect(find.text('BODEGA 1'), findsOneWidget);
    expect(find.text('7 DIAS'), findsOneWidget);
    await tocar(tester, find.text('Ya recolectada'));
    await tocar(tester, find.text('Guardar'));
    expect(find.text('Estatus guardado'), findsOneWidget);
    expect(en(roto, 'Ya recolectada'), findsOneWidget);
    expect(en(roto, 'Sin pendientes'), findsOneWidget);
    await esperarQueSeVaya(tester, find.text('Estatus guardado'));
    await esperar(tester, find.text('1 por enviar'));
    await tocar(tester, find.text('1 por enviar'));
    expect(find.text('SIC805 · Estatus de maquinaria'), findsOneWidget);

    // La app se cierra y vuelve la señal: se envía sola.
    await reabrirApp(tester, () async => sinSenal = false);
    await esperar(tester, find.text('Control de maquinaria'));
    await esperarQueSeEnvie(tester);
    await salir(tester);

    // El vendedor lo ve en escritorio y lo regresa.
    await tester.binding.setSurfaceSize(escritorio);
    await entrar(tester, 'vendedor');
    await esperar(tester, enMenu('Maquinaria'));
    await tocar(tester, enMenu('Maquinaria'));
    await esperar(tester, find.text('Sin pendientes'));
    await buscar(tester, 'rotomartillo');
    await tocar(tester, find.text('ROTOMARTILLO'));
    // Con las flechas, del equipo a su estatus: de "Ya recolectada", tres arriba.
    await teclear(tester, LogicalKeyboardKey.arrowRight);
    for (var i = 0; i < 3; i++) {
      await teclear(tester, LogicalKeyboardKey.arrowUp);
    }
    // Hacer chica la ventana y volverla a abrir no quita lo elegido.
    await tester.binding.setSurfaceSize(celular);
    await tester.pumpAndSettle();
    await tester.binding.setSurfaceSize(escritorio);
    await tester.pumpAndSettle();
    await tocar(tester, find.text('Guardar'));
    await esperarQueSeEnvie(tester);
    await esperarQueSeVaya(tester, find.text('Sin pendientes'));
    // El detalle sigue en el mismo equipo: en la tabla y junto a ella.
    expect(find.text('ROTOMARTILLO'), findsNWidgets(2));
    expect(find.text('Venció hace 2 días'), findsNWidgets(2));

    // Lo ya guardado también se deshace y se rehace.
    await deshacer(tester);
    expect(
      find.text('Cambio deshecho · Estatus de ROTOMARTILLO'),
      findsOneWidget,
    );
    expect(find.text('Sin pendientes'), findsNWidgets(2));
    await rehacer(tester);
    expect(find.text('Sin pendientes'), findsNothing);
    await esperarQueSeEnvie(tester);
    await tocar(tester, enMenu('Inicio'));
  });
}
