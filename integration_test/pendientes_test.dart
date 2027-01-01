import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/tabla.dart';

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
    fingirCamara();
    await entrar(tester, 'operador');
    await irA(tester, 'Entregas pendientes');
    await esperar(tester, find.textContaining('SIC801'));

    sinSenal = true;
    await _reabrir(tester);
    await irA(tester, 'Entregas pendientes');
    await esperar(tester, find.text('SIC801 · CONSTRUCTORA EJEMPLO'));
    await esperar(tester, find.textContaining('Sin señal · Datos de'));
    // Otras pruebas dejan folios en parte: se revisa el de este.
    expect(
      find.descendant(
        of: find.widgetWithText(ListTile, 'SIC801 · CONSTRUCTORA EJEMPLO'),
        matching: find.text('Parcial'),
      ),
      findsOneWidget,
    );
    // Entregado y cancelado no están pendientes.
    expect(find.textContaining('SIC803'), findsNothing);
    expect(find.textContaining('SIC804'), findsNothing);

    for (final texto in ['sic801', 'constructora', 'varilla']) {
      await buscar(tester, texto);
      expect(find.text('SIC801 · CONSTRUCTORA EJEMPLO'), findsOneWidget);
      expect(find.textContaining('SIC802'), findsNothing);
    }
    await tocar(tester, find.text('SIC801 · CONSTRUCTORA EJEMPLO'));
    // Se registra ahí mismo.
    expect(find.text('Selecciona los productos a entregar'), findsOneWidget);
    // De la versión 2: 12 pedidos y 5 entregados; 20 pedidos y 8 cancelados.
    expect(find.text('CEMENTO GRIS 50 KG'), findsNWidgets(2));
    expect(find.text('7'), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(find.text('5'), findsOneWidget); // En "Ya entregado".
    expect(find.textContaining(r'$'), findsNothing);
    await volver(tester);

    // Lo que quedó en el archivo: historial, proveedores y maquinaria, sin precios. De los
    // costos, solo si ya se registraron.
    final guardado = jsonEncode((await baseLocal.leerCopia())!.$1);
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
    fingirCamara(hay: false);
    await entrar(tester, 'vendedor');
    await esperar(tester, enMenu('Pendientes'));
    await tocar(tester, enMenu('Pendientes'));
    await esperar(tester, find.byType(Tabla));
    // Uno recién cotizado aparece solo y hasta arriba, sin tocar Actualizar.
    await esperarQueSeVaya(tester, find.textContaining('Actualizando'));
    await esperar(tester, find.text(await folioNuevo()));
    expect(find.text('ING. PRUEBA'), findsNothing);
    await tocarFila(tester, 'SIC801');
    // El detalle va junto a la tabla.
    expect(find.text('ING. PRUEBA'), findsOneWidget);
    expect(find.textContaining('Pendientes de entregar'), findsOneWidget);
    expect(find.text('7'), findsOneWidget);
    expect(find.textContaining('Ya entregado'), findsOneWidget);
    // La tabla se reduce: solo queda el del detalle.
    expect(find.text('Obra'), findsOneWidget);
    await tocar(tester, enMenu('Inicio'));
  });
}
