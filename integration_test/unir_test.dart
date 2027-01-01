import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart'
    show CheckboxListTile, FilledButton, ListTile;
import 'package:sicam/cotizador/cotizacion.dart';
import 'package:sicam/cotizador/guardar.dart';

import 'apoyo.dart';

Future<String> _cotizar(
  String empresa,
  String obra,
  String producto,
  double precio,
) => guardar(nuevaClave(), {
  'empresa': {'nombre': empresa},
  'obra': {'nombre': obra},
  'contacto': {'nombre': 'ING. ÚNICO', 'telefono': '5522222222'},
  'con_iva': false,
  'partidas': [
    {'nombre': producto, 'cantidad': 1, 'unitario': precio},
  ],
});

Finder _opcion(String nombre) => find.widgetWithText(CheckboxListTile, nombre);

void main() {
  prueba('VEN-6: une dos productos repetidos y los separa', (tester) async {
    await abrirCotizacion(tester, escritorio);
    const queda = 'VARILLA DE UNION';
    const repetido = 'VARILLA P/UNION 3/8';
    await _cotizar('GRUPO DEMO', 'BODEGA 1', queda, 100);
    final folio = await _cotizar('GRUPO DEMO', 'BODEGA 1', repetido, 77);

    await tocar(tester, enMenu('Productos'));
    await buscar(tester, 'varilla union');
    await tocarFila(tester, queda);
    await tocar(tester, find.text('Unir repetido'));
    await tocar(tester, _opcion(repetido));
    await tocar(tester, find.text('Unir 1 a $queda'));
    await esperar(tester, find.text('$repetido unido'));
    // Suma su cotización y su precio, y conserva el suyo.
    await esperar(tester, find.text('Separar'));
    expect(find.textContaining(folio), findsWidgets);
    expect(find.text('77.00'), findsOneWidget);
    expect(find.text(r'$100.00'), findsOneWidget);

    // Al cotizar, el repetido muestra el que quedó.
    await tocar(tester, enMenu('Nueva cotización'));
    await tester.enterText(campo('Agregar producto'), 'varilla p/union 3/8');
    await esperar(tester, find.widgetWithText(ListTile, queda));
    expect(find.widgetWithText(ListTile, repetido), findsNothing);
    expect(find.textContaining('Agregar “'), findsNothing);
    await tester.enterText(campo('Agregar producto'), '');

    await tocar(tester, enMenu('Productos'));
    await buscar(tester, 'varilla union');
    await tocarFila(tester, queda);
    await tocar(tester, find.text('Separar'));
    await esperar(tester, find.text('$repetido separado'));
    await esperar(tester, find.text(repetido));
    expect(find.text('77.00'), findsOneWidget); // El de la lista.
    await tocarFila(tester, repetido);
    await esperar(tester, find.text(r'$77.00'));
    await tocar(tester, enMenu('Inicio'));
  });

  prueba('VEN-6: en el celular, une dos obras y dos empresas', (tester) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, botonDeNueva);
    const queda = 'UNIDAS';
    await _cotizar(queda, 'TORRE A', 'PALA CUADRADA', 180);
    await _cotizar(queda, 'TORRE ALFA', 'PALA CUADRADA', 180);
    await _cotizar('UNIDAS SA DE CV', 'PATIO', 'PALA CUADRADA', 180);
    await irA(tester, 'Clientes');
    await buscar(tester, 'unidas');
    await tocar(tester, find.widgetWithText(ListTile, queda));
    await tocar(tester, find.widgetWithText(ListTile, 'TORRE A'));
    await tocar(tester, find.text('Unir repetida'));
    await tocar(tester, _opcion('TORRE ALFA'));
    await tocar(tester, find.text('Unir 1 a TORRE A'));
    await esperar(tester, find.text('Obra, ahora TORRE A'));

    await tocar(tester, find.text('Unir repetida'));
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    await buscar(tester, 'unidas sa');
    await tocar(tester, _opcion('UNIDAS SA DE CV'));
    await tocar(tester, find.text('Unir 1 a UNIDAS'));
    await esperar(tester, find.widgetWithText(ListTile, 'PATIO'));

    // "Deshacer" los separa.
    await tocar(tester, find.text('Deshacer'));
    await esperarQueSeVaya(tester, find.widgetWithText(ListTile, 'PATIO'));
    expect(find.text('Obra, ahora TORRE A'), findsOneWidget);
    await volver(tester);
  });
}
