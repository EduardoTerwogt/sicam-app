import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/cotizador/cotizar.dart' show queCambio;
import 'package:sicam/cotizador/guardar.dart' show NoGuardado;
import 'package:sicam/deshacer.dart';
import 'package:sicam/deshacer.dart' as app show cambios;
import 'package:sicam/teclado.dart';

void main() {
  late Cambios cambios;
  late String valor;
  setUp(() {
    cambios = Cambios();
    valor = '';
  });

  void escribir(String nuevo, {Object dueno = 'pantalla', String? campo}) {
    cambios.anotarValor(
      dueno,
      valor,
      leer: () => valor,
      poner: (anterior) => valor = anterior,
      campo: campo,
    );
    valor = nuevo;
  }

  test('COT-8: un aviso deshace lo suyo, aunque ya no sea lo último', () async {
    final suyo = Paso(nombre: 'Versión', () => Paso(() => throw ''));
    cambios.anotar(suyo);
    escribir('a');
    expect(await cambios.deshacer(este: suyo), 'Cambio deshecho · Versión');
    expect(valor, 'a');
    expect(await cambios.deshacer(este: suyo), 'Ya no se puede deshacer');
    await cambios.deshacer();
    expect(valor, '');
  });

  test(
    'COT-2: deshace y rehace en orden, y un cambio nuevo quita lo rehecho',
    () async {
      escribir('a');
      escribir('b');
      expect(await cambios.deshacer(), 'Cambio deshecho');
      expect(valor, 'a');
      await cambios.deshacer();
      expect(valor, '');
      expect(await cambios.deshacer(), 'Nada por deshacer');
      await cambios.deshacer(rehacer: true);
      expect(await cambios.deshacer(rehacer: true), 'Cambio rehecho');
      expect(valor, 'b');
      await cambios.deshacer();
      escribir('c');
      expect(await cambios.deshacer(rehacer: true), 'Nada por rehacer');
      await cambios.deshacer();
      expect(valor, 'a');
    },
  );

  test(
    'COT-2: lo que se escribe seguido en un campo se deshace junto',
    () async {
      escribir('1', campo: 'precio');
      escribir('12', campo: 'precio');
      escribir('otro', campo: 'nombre');
      await cambios.deshacer();
      expect(valor, '12');
      await cambios.deshacer();
      expect(valor, '');
    },
  );

  test(
    'CIE-3: al cerrar una pantalla se olvida lo suyo, no lo guardado',
    () async {
      cambios.anotar(
        Paso(nombre: 'Costo', () => throw const NoGuardado('Cambió después')),
      );
      escribir('a');
      cambios.olvidar('pantalla');
      // Si ya no se puede, lo dice y deja de estorbar.
      expect(await cambios.deshacer(), 'Cambió después');
      expect(await cambios.deshacer(), 'Nada por deshacer');
      expect(valor, 'a');
    },
  );

  test('CIE-3: con la tecla sostenida no pasa a lo ya guardado', () async {
    cambios.anotar(Paso(() => fail('No debía deshacerse')));
    escribir('a');
    await cambios.deshacer(sostenida: true);
    expect(valor, '');
    expect(await cambios.deshacer(sostenida: true), isNull);
  });

  test(
    'VEN-2: lo que se cambia mientras se deshace ya no deja rehacer',
    () async {
      final servidor = Completer<void>();
      late final Paso paso;
      paso = Paso(() async {
        await servidor.future;
        return paso;
      });
      cambios.anotar(paso);
      final deshecho = cambios.deshacer();
      escribir('a');
      servidor.complete();
      await deshecho;
      expect(await cambios.deshacer(rehacer: true), 'Nada por rehacer');
      await cambios.deshacer();
      expect(valor, '');
    },
  );

  testWidgets('ENT-3: donde no se anota, Ctrl+Z no toca lo ya guardado', (
    tester,
  ) async {
    app.cambios.anotar(Paso(() => fail('No debía deshacerse')));
    addTearDown(app.cambios.vaciar);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Teclado(
            navegador: () => null,
            child: const DeshaceCadaCampo(child: TextField(autofocus: true)),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'A');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SnackBar), findsNothing);
  });

  test('COT-2: reconoce qué cambió en la cotización', () {
    Map<String, Object?> con(List<Object> partidas, {String clave = 'x'}) => {
      'clave': clave,
      'partidas': partidas,
    };
    const pala = {'nombre': 'PALA', 'unitario': 1};
    expect(queCambio(con([pala]), con([pala], clave: 'y')).hay, isFalse);
    final precio = queCambio(
      con([pala]),
      con([
        {...pala, 'unitario': 2},
      ]),
    );
    expect((precio.hay, precio.campo), (true, '/partidas/0/unitario'));
    final otra = queCambio(con([pala]), con([pala, pala]));
    expect((otra.hay, otra.campo), (true, null));
  });
}
