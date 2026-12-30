import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/main.dart';

void main() {
  testWidgets('muestra el nombre de la app', (tester) async {
    await tester.pumpWidget(const SicamApp());
    expect(find.text('SICAM'), findsOneWidget);
  });
}
