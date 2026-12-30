import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/main.dart';

void main() {
  testWidgets(
    'sin la dirección de la base, la app abre y avisa que algo falló',
    (tester) async {
      await tester.pumpWidget(const SicamApp());
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('SICAM'), findsOneWidget);
      expect(find.text('Algo falló. Intenta de nuevo.'), findsOneWidget);
    },
  );
}
