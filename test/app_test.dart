import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/main.dart';

void main() {
  testWidgets('sin base, la app abre y avisa que no hay conexión', (
    tester,
  ) async {
    await tester.pumpWidget(const SicamApp());
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('SICAM'), findsOneWidget);
    expect(find.text('Sin conexión'), findsOneWidget);
  });
}
