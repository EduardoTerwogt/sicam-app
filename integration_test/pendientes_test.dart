import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sicam/entregas/copia.dart';

import 'apoyo.dart';

String _vencer(String llave) {
  final [inicio, datos, firma] = llave.split('.');
  final contenido = jsonDecode(
    utf8.decode(base64Url.decode(base64Url.normalize(datos))),
  ) as Map<String, dynamic>;
  contenido['exp'] = 1700000000;
  final vencida = base64Url.encode(utf8.encode(jsonEncode(contenido)));
  return '$inicio.${vencida.replaceAll('=', '')}.$firma';
}

/// Cierra la app y la abre al otro día: la sesión se lee del equipo y ya venció.
Future<void> _reabrir(WidgetTester tester) => reabrirApp(tester, () async {
  final equipo = await SharedPreferences.getInstance();
  final clave = equipo.getKeys().singleWhere((c) => c.endsWith('auth-token'));
  final sesion = jsonDecode(equipo.getString(clave)!) as Map<String, dynamic>;
  sesion['access_token'] = _vencer(sesion['access_token'] as String);
  await equipo.setString(clave, jsonEncode(sesion));
});

void main() {
  prueba('ENT-1, ENT-7: en modo avión abre la app y consulta los pendientes', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'operador');
    await esperar(tester, find.textContaining('SIC801'));

    sinSenal = true;
    await _reabrir(tester);
    await esperar(tester, find.text('SIC801 · CONSTRUCTORA EJEMPLO'));
    await esperar(tester, find.textContaining('Sin señal · Datos de'));
    // Otras pruebas dejan folios en parte: se revisa el de este.
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'SIC801 · CONSTRUCTORA EJEMPLO'),
        matching: find.text('En parte'),
      ),
      findsOneWidget,
    );
    // Entregado y cancelado no están pendientes.
    expect(find.textContaining('SIC803'), findsNothing);
    expect(find.textContaining('SIC804'), findsNothing);

    await tocar(tester, find.text('SIC801 · CONSTRUCTORA EJEMPLO'));
    expect(find.text('EDIFICIO MUESTRA'), findsOneWidget);
    expect(find.text('ING. PRUEBA'), findsOneWidget);
    expect(find.text('5500000000'), findsOneWidget);
    // De la versión 2: 12 pedidos y 5 entregados; 20 pedidos y 8 cancelados.
    expect(find.text('CEMENTO GRIS 50 KG'), findsOneWidget);
    expect(find.text('Pendientes: 7'), findsOneWidget);
    expect(find.text('Pendientes: 12'), findsOneWidget);
    expect(find.text('FLETE'), findsNothing);
    expect(find.textContaining(r'$'), findsNothing);
    await volver(tester);

    // Lo que quedó en el archivo: historial, proveedores y maquinaria, sin precios. De los
    // costos, solo si ya se registraron.
    final archivo = BaseLocal();
    addTearDown(archivo.close);
    final (guardado, _) = (await archivo.leerCopia())!;
    expect(guardado, contains('SR. RECIBE'));
    expect(guardado, contains('PROVEEDOR DE PRUEBA'));
    expect(guardado, contains('MAQUINARIA'));
    expect(
      guardado.replaceAll('"con_costo"', ''),
      isNot(matches(RegExp('precio|unitario|descuento|total|utilidad|costo'))),
    );

    // Al volver la señal se actualiza sola.
    sinSenal = false;
    await esperarQueSeVaya(tester, find.textContaining('Sin señal'));
  });

  prueba('ENT-1: el vendedor consulta los pendientes en escritorio', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(escritorio);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, find.text('Entregas pendientes'));
    await tocar(tester, find.text('Entregas pendientes'));
    await esperar(tester, find.text('SIC801 · CONSTRUCTORA EJEMPLO'));
    await tocar(tester, find.text('SIC801 · CONSTRUCTORA EJEMPLO'));
    // El detalle va a la derecha, sin salir de la lista.
    expect(find.text('ING. PRUEBA'), findsOneWidget);
    expect(find.text('Pendientes: 7'), findsOneWidget);
    expect(find.textContaining('SIC802'), findsOneWidget);
    await tester.pageBack();
    await esperar(tester, find.text('Inicio'));
  });
}
