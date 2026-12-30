import 'package:flutter_test/flutter_test.dart';

import 'apoyo.dart';

void main() {
  prueba('#45 la app abre y se conecta a la base', (tester) async {
    expect(find.text('SICAM'), findsOneWidget);
    await esperar(tester, find.text('Conectado'));
  });
}
