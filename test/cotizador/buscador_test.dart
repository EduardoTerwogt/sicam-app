import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/cotizador/buscador.dart';

void main() {
  testWidgets('COT-3: sin conexión avisa y no deja crear a ciegas', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Buscador(Catalogo.productos)),
    );
    await tester.enterText(find.byType(TextField), 'cemento');
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    expect(find.text('No se pudo buscar. Revisa tu conexión.'), findsOneWidget);
    expect(find.text('Reintentar'), findsOneWidget);
    expect(find.textContaining('Agregar'), findsNothing);
  });
}
