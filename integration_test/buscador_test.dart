import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/cotizador/buscador.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

void main() {
  prueba('COT-1 COT-3 busca con errores, elige un parecido o lo agrega', (
    tester,
  ) async {
    // Empresa: otro orden y una letra mal.
    var elegido = await _abrir(tester, Catalogo.empresas);
    await esperar(tester, find.text('Recientes'));
    await tester.enterText(find.byType(TextField), 'ejenplo constructora');
    await esperar(tester, find.text('Parecidos'));
    expect(find.text('EDIFICIO MUESTRA · ING. PRUEBA'), findsOneWidget);
    await tester.tap(find.text('CONSTRUCTORA EJEMPLO'));
    expect((await elegido)?.nombre, 'CONSTRUCTORA EJEMPLO');
    await _cerrar(tester);

    // Producto: igual, y trae su último precio.
    elegido = await _abrir(tester, Catalogo.productos);
    await esperar(tester, find.text('Lo que más cotizas'));
    await tester.enterText(find.byType(TextField), 'gris 50kg cemebto');
    await esperar(tester, find.text('Agregar “GRIS 50KG CEMEBTO”'));
    expect(find.text(r'$200.00'), findsOneWidget);
    await tester.tap(find.text('CEMENTO GRIS 50 KG'));
    final cemento = await elegido;
    expect(cemento?.id, isNotNull);
    expect(cemento?.precio, 200);
    await _cerrar(tester);

    // Lo que ya existe no se puede agregar otra vez; lo nuevo, después de ver parecidos.
    elegido = await _abrir(tester, Catalogo.productos);
    await tester.enterText(find.byType(TextField), 'pala cuadrada');
    await esperar(tester, find.text('Parecidos'));
    expect(find.textContaining('Agregar'), findsNothing);
    await tester.enterText(find.byType(TextField), 'pala redonda');
    await esperar(tester, find.text('Agregar “PALA REDONDA”'));
    expect(find.text('PALA CUADRADA'), findsOneWidget);
    await tester.tap(find.text('Agregar “PALA REDONDA”'));
    expect(await elegido, (id: null, nombre: 'PALA REDONDA', precio: null));
  });
}

/// ponytail: se abre directo porque la pantalla que lleva aquí es la del #10.
Future<Future<Elegido?>> _abrir(WidgetTester tester, Catalogo catalogo) async {
  await esperar(tester, find.text('Conectado'));
  // ponytail: hasta que exista el inicio de sesión (#6), entra con la clave de la base temporal.
  Supabase.instance.client.headers = {
    'apikey': const String.fromEnvironment('SECRET_KEY'),
    'Authorization':
        'Bearer ${const String.fromEnvironment('SERVICE_ROLE_KEY')}',
  };
  final elegido = tester
      .state<NavigatorState>(find.byType(Navigator))
      .push<Elegido>(MaterialPageRoute(builder: (_) => Buscador(catalogo)));
  await esperar(tester, find.byType(TextField));
  return elegido;
}

Future<void> _cerrar(WidgetTester tester) => tester.pumpAndSettle();
