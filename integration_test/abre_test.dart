import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:sicam/main.dart' as app;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('la app abre en el equipo', (tester) async {
    app.main();
    await tester.pumpAndSettle();
    expect(find.text('SICAM'), findsOneWidget);
  });
}
