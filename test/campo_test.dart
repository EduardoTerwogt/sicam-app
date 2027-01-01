import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/campo.dart';

void main() {
  testWidgets('CIE-3: al tocar fuera del buscador, el teclado ya no es suyo', (
    tester,
  ) async {
    final texto = TextEditingController();
    addTearDown(texto.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              CampoDeBusqueda(texto, alCambiar: (_) {}),
              const Text('ROTOMARTILLO'),
            ],
          ),
        ),
      ),
    );
    bool enfocado() => tester
        .widget<EditableText>(find.byType(EditableText))
        .focusNode
        .hasFocus;
    await tester.tap(find.byType(CampoDeBusqueda));
    await tester.pump();
    expect(enfocado(), isTrue);
    await tester.tap(find.text('ROTOMARTILLO'), warnIfMissed: false);
    await tester.pump();
    expect(enfocado(), isFalse);
  });
}
