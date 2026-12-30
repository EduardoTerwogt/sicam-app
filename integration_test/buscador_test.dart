import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'apoyo.dart';

void main() {
  prueba('COT-1 COT-3 busca con errores, elige un parecido o lo agrega', (
    tester,
  ) async {
    await abrirCotizacion(tester, celular);

    // Empresa: otro orden y con letras mal.
    await tocar(tester, campo('Empresa'));
    await esperar(tester, find.text('Recientes'));
    await tester.enterText(find.byType(TextField), 'ejenplo construtora');
    await esperar(tester, find.text('Parecidos'));
    expect(find.text('EDIFICIO MUESTRA · ING. PRUEBA'), findsOneWidget);
    await tocar(tester, find.text('CONSTRUCTORA EJEMPLO'));
    await esperar(tester, find.text('5500000000'));
    await tocar(tester, find.text('Siguiente'));

    // Producto: igual, y trae su último precio.
    await tocar(tester, find.text('Agregar producto o nota'));
    await esperar(tester, find.text('Lo que más cotizas'));
    await tester.enterText(find.byType(TextField), 'griz cemebto');
    await esperar(tester, find.text('Agregar “GRIZ CEMEBTO”'));
    expect(find.text(r'$200.00'), findsOneWidget);
    await tocar(tester, find.text('CEMENTO GRIS 50 KG'));
    expect(find.text('1. CEMENTO GRIS 50 KG'), findsOneWidget);

    // Lo que ya existe no se puede agregar otra vez; lo nuevo, después de ver parecidos.
    await tocar(tester, find.text('Agregar producto o nota'));
    await tester.enterText(find.byType(TextField), 'pala cuadrada');
    await esperar(tester, find.text('Parecidos'));
    expect(find.textContaining('Agregar'), findsNothing);
    await tester.enterText(find.byType(TextField), 'pala redonda');
    await esperar(tester, find.text('Agregar “PALA REDONDA”'));
    expect(find.text('PALA CUADRADA'), findsOneWidget);
    await tocar(tester, find.text('Agregar “PALA REDONDA”'));
    expect(find.text('2. PALA REDONDA'), findsOneWidget);
    expect(find.text('Falta precio'), findsOneWidget);

    await tocar(tester, find.byTooltip('Empezar de nuevo'));
    await tocar(tester, find.byType(BackButton));
  });
}
