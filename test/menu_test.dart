import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/menu.dart';

void main() {
  testWidgets('sabe en qué módulo se está y cuándo se regresa a Inicio', (
    tester,
  ) async {
    final recorrido = Recorrido();
    addTearDown(recorrido.dispose);
    await tester.pumpWidget(
      MaterialApp(
        navigatorObservers: [recorrido],
        home: const Scaffold(body: Text('Inicio')),
      ),
    );
    final navegador = recorrido.navigator!;
    void abrirHoja() => showModalBottomSheet<void>(
      context: tester.element(find.text('Inicio')),
      builder: (_) => const Text('Por enviar'),
    );
    Route<void> pantalla([Modulo? modulo]) => MaterialPageRoute(
      settings: RouteSettings(arguments: modulo),
      builder: (_) => const Scaffold(),
    );

    abrirHoja();
    await tester.pumpAndSettle();
    navegador.pop();
    await tester.pumpAndSettle();
    expect((recorrido.modulo, recorrido.vueltas), (null, 0));

    // Con la hoja abierta también se puede ir a un módulo.
    abrirHoja();
    await tester.pumpAndSettle();
    navegador.pushAndRemoveUntil(pantalla(folios), (ruta) => ruta.isFirst);
    await tester.pumpAndSettle();
    expect(recorrido.modulo, folios);

    // El detalle sigue siendo su módulo.
    navegador.push(pantalla());
    await tester.pumpAndSettle();
    expect(recorrido.modulo, folios);
    navegador.popUntil((ruta) => ruta.isFirst);
    await tester.pumpAndSettle();
    expect((recorrido.modulo, recorrido.vueltas), (null, 1));
  });
}
