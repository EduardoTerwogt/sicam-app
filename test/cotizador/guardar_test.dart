import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/cotizador/guardar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  test('COT-3: cada falla dice qué pasó', () {
    final casos = {
      const PostgrestException(message: 'Falta el teléfono', code: 'P0001'):
          'Falta el teléfono',
      const PostgrestException(message: 'permission denied', code: '42501'):
          'No tienes permiso para guardar',
      const PostgrestException(message: 'violates check', code: '23514'):
          'No se guardó. Error 23514.',
      const PostgrestException(message: '<html>', code: '504'):
          'Error 504. Vuelve a intentar: no se duplica.',
      TimeoutException(null): 'Sin conexión. Vuelve a intentar: no se duplica.',
      StateError('x'): 'No se guardó. Intenta de nuevo.',
    };
    casos.forEach((error, mensaje) {
      expect('${noGuardado(error)}', mensaje);
      expect(noGuardado(error).yaExiste, isFalse);
    });
  });

  test('COT-3: distingue una clave que ya generó otro folio', () {
    const error = PostgrestException(
      message: 'Ya se había generado como SIC806, sin tus últimos cambios',
      code: 'SIC01',
    );
    expect(noGuardado(error).yaExiste, isTrue);
    expect('${noGuardado(error)}', contains('SIC806'));
  });
}
