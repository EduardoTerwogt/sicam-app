import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/administracion/acceso.dart';
import 'package:sicam/main.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  testWidgets(
    'sin la dirección de la base, la app abre y avisa que algo falló',
    (tester) async {
      await tester.pumpWidget(const SicamApp());
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('SICAM'), findsOneWidget);
      expect(find.text('Algo falló. Intenta de nuevo.'), findsOneWidget);
      expect(find.text('Reintentar'), findsOneWidget);
    },
  );

  test('ADM-1: el aviso dice por qué no se pudo entrar', () {
    expect(motivo(const SocketException('')), 'Sin conexión');
    expect(motivo(TimeoutException('')), 'Sin conexión');
    expect(motivo(AuthRetryableFetchException()), 'Sin conexión');
    expect(
      motivo(const AuthApiException('', code: 'user_banned')),
      'Usuario desactivado',
    );
    expect(motivo(StateError('')), 'Algo falló. Intenta de nuevo.');
  });
}
