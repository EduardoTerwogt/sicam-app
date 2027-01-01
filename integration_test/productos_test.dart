import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile, TextField;
import 'package:sicam/cotizador/campos.dart' show CampoNumero;
import 'package:sicam/cotizador/cotizacion.dart';
import 'package:sicam/cotizador/guardar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

/// Cotiza 4 piezas de un producto propio de la prueba.
Future<String> _cotizar(String producto, double precio) =>
    guardar(nuevaClave(), {
      'empresa': {'nombre': 'GRUPO DEMO'},
      'contacto': {'nombre': 'ARQ. MODELO', 'telefono': '5500000001'},
      'con_iva': false,
      'partidas': [
        {'nombre': producto, 'cantidad': 4, 'unitario': precio},
      ],
    });

Future<void> _costear(String folio, double unitario) async {
  final base = Supabase.instance.client;
  final partida = await base
      .from('partidas')
      .select('id, folios!inner()')
      .eq('folios.folio', folio)
      .single();
  await base.rpc<void>(
    'guardar_costo',
    params: {
      'clave': nuevaClave(),
      'datos': {
        'folio': folio,
        'partida': partida['id'],
        'fecha': DateTime.now().toUtc().toIso8601String(),
        'proveedor': 'PROVEEDOR DE PRUEBA',
        'unitario': unitario,
      },
    },
  );
}

Future<void> _escribir(WidgetTester tester, String cuanto) async {
  await tester.enterText(
    find.descendant(
      of: find.byType(CampoNumero),
      matching: find.byType(TextField),
    ),
    cuanto,
  );
  await tester.pumpAndSettle();
}

void main() {
  prueba('VEN-5: cambia el precio de un producto y corrige un costo', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(escritorio);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, enMenu('Productos'));
    const producto = 'TABLON DE PRUEBA 3 M';
    final anterior = await _cotizar(producto, 100);
    final folio = await _cotizar(producto, 120);
    await _costear(folio, 50);

    await tocar(tester, enMenu('Productos'));
    await buscar(tester, 'tablom');
    await tocarFila(tester, producto);
    // Cada precio, con su folio.
    await esperar(tester, find.text(anterior));
    expect(find.text(r'$120.00'), findsOneWidget);
    // 4 piezas de 120, menos 4 de 50 con IVA.
    expect(find.text('248.00'), findsOneWidget);

    // Un nombre que ya existe no se guarda.
    await tocar(tester, find.text('Editar'));
    await tester.enterText(campo('Nombre'), 'pala cuadrada');
    await _escribir(tester, '150.5');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.textContaining('Ya existe ese producto'));
    await tester.enterText(campo('Nombre'), 'tablon de pino 3 m');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.text('Producto guardado'));
    await esperar(tester, find.text('Editado por VENDEDOR DEMO'));
    expect(find.text(r'$150.50'), findsOneWidget);
    // En la lista y en el detalle.
    expect(find.text('TABLON DE PINO 3 M'), findsNWidgets(2));

    // Al deshacer vuelve a estar como antes, y el historial conserva los cambios.
    await tocar(tester, find.text('Deshacer'));
    await esperar(tester, find.text(r'$120.00'));
    expect(find.text(producto), findsNWidgets(2));
    expect(find.text('Editado por VENDEDOR DEMO'), findsNWidgets(2));

    // Corrige el costo, con una compra anterior.
    await tocar(tester, find.text('58.00'));
    // Escape cierra primero lo que se corrige; la flecha lo abre otra vez.
    await teclear(tester, LogicalKeyboardKey.escape);
    expect(campo('Proveedor'), findsNothing);
    await teclear(tester, LogicalKeyboardKey.arrowDown);
    await _escribir(tester, '100');
    expect(find.text(r'$16.00'), findsOneWidget); // La utilidad, al escribir.
    // Al angostar la ventana y volver a ensancharla, lo escrito sigue ahí.
    await tester.binding.setSurfaceSize(const Size(900, 800));
    await tester.pumpAndSettle();
    expect(find.text(r'$16.00'), findsOneWidget);
    await tester.binding.setSurfaceSize(escritorio);
    await tester.pumpAndSettle();
    expect(find.text(r'$16.00'), findsOneWidget);
    await tester.enterText(campo('Fecha de compra'), '31-feb-2026');
    await tocar(tester, find.text('Guardar'));
    expect(find.text('Así: 28-dic-2026'), findsOneWidget);
    // Lo que se escribe también se deshace.
    await deshacer(tester);
    expect(find.text('Así: 28-dic-2026'), findsNothing);
    await esperar(tester, find.textContaining('Cambio deshecho'));
    await tocar(tester, campo('Fecha de compra'));
    await tester.enterText(campo('Fecha de compra'), '01-dic-2026');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.text('Costo corregido'));
    await esperar(tester, find.text('01-dic-2026'));
    expect(find.text('116.00'), findsOneWidget);
    expect(find.text('16.00'), findsOneWidget);

    // También cambia la utilidad del folio.
    await tocar(tester, enMenu('Folios'));
    await tocarFila(tester, folio);
    await esperar(tester, find.textContaining(r'$16.00'));
    await tocar(tester, enMenu('Inicio'));
  });

  prueba('VEN-5: el vendedor ve el catálogo en el celular; el operador, no', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, botonDeNueva);
    const producto = 'TABLON DE CELULAR';
    final folio = await _cotizar(producto, 100);
    await _costear(folio, 50);
    await irA(tester, 'Productos');
    await buscar(tester, 'tablon celular');
    final renglon = find.widgetWithText(ListTile, producto);
    await esperar(tester, renglon);
    expect(find.text('Sin ventas'), findsOneWidget);
    await tocar(tester, renglon);
    await esperar(tester, find.text('$folio · PROVEEDOR DE PRUEBA'));
    expect(find.textContaining(r'Utilidad $168.00'), findsOneWidget);
    await tocar(tester, find.text('Editar'));
    await _escribir(tester, '');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.textContaining('Editado por'));
    expect(
      find.text('Sin precio'),
      findsNWidgets(2),
    ); // El dato y su historial.
    await volver(tester);
    await salir(tester);

    await entrar(tester, 'operador');
    await esperar(tester, find.text('Registrar costos'));
    expect(find.text('Productos'), findsNothing);
  });
}
