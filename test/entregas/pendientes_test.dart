import 'dart:async';
import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/entregas/pendientes.dart';

const _guardado =
    '{"huella": "x", "folios": [{"id": "f1", "entregas": [], "folio": "SIC802", "estatus": "Pendiente", '
    '"empresa": "GRUPO DEMO", "obra": null, "contacto": null, "telefono": null, '
    '"partidas": [{"id": "p1", "descripcion": "PALA", "falta": 4, "pendiente": true}]}]}';

void main() {
  testWidgets('ENT-1: al quitarse el aviso, la lista no se mueve', (
    tester,
  ) async {
    final base = BaseLocal(NativeDatabase.memory());
    await base.guardarCopia(
      jsonDecode(_guardado) as Map<String, dynamic>,
      DateTime(2026, 12, 30, 14, 5),
    );
    final respuesta = Completer<Map<String, dynamic>?>();
    final copia = Copia(
      usuario: 'yo',
      base: base,
      pedir: (_) => respuesta.future,
    );
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: Pendientes(copia))),
    );
    await tester.pumpAndSettle();
    final folio = find.text('SIC802 · GRUPO DEMO');
    expect(find.textContaining('Actualizando'), findsOneWidget);
    final antes = tester.getTopLeft(folio);

    respuesta.complete(null);
    await tester.pumpAndSettle();
    expect(find.textContaining('Actualizando'), findsNothing);
    expect(tester.getTopLeft(folio), antes);

    copia.dispose();
    await base.close();
  });
}
