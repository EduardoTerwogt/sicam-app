import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/cotizador/campos.dart';

import 'apoyo.dart';

/// Un folio de principio a fin, solo tocando la pantalla, entre el vendedor y el operador.
void main() {
  prueba('COT-3, COT-6, ENT-3, ENT-6, ENT-7, VEN-2, CIE-1, CIE-2, CIE-3: un folio completo entre '
      'vendedor y operador', (tester) async {
    fingirCamara();

    // El vendedor cotiza; al disco le falta precio.
    await abrirCotizacion(tester, celular);
    await tocar(tester, campo('Empresa'));
    await tester.enterText(find.byType(TextField), 'grupo dem');
    await esperar(tester, find.text('GRUPO DEMO'));
    await tocar(tester, find.text('GRUPO DEMO'));
    await esperar(tester, find.text('ARQ. MODELO'));
    await tocar(tester, find.text('Siguiente'));
    Future<void> agregar(String producto, String piezas, String precio) async {
      await tocar(tester, find.text('Agregar producto o nota'));
      await tester.enterText(find.byType(TextField), producto);
      final fila = find.widgetWithText(ListTile, producto);
      await esperar(tester, fila);
      await tocar(tester, fila);
      for (final (etiqueta, dato) in [
        ('Cantidad', piezas),
        ('Precio unitario', precio),
      ]) {
        final numero = find.byWidgetPredicate(
          (w) => w is CampoNumero && w.etiqueta == etiqueta,
        );
        await tester.enterText(numero.last, dato);
        await tester.pumpAndSettle();
      }
    }

    // Con precio propio: el último de cada producto depende de las otras pruebas.
    await agregar('PALA CUADRADA', '10', '180');
    await agregar('DISCO DE CORTE 14 IN', '2', '');
    await agregar('ROTOMARTILLO|7 DIAS', '1', '900');
    await tocar(tester, find.text('Siguiente'));
    expect(find.text('1 producto sin precio'), findsOneWidget);
    await tocar(tester, find.text('Siguiente'));
    await tester.tap(find.text('Generar cotización'));
    final cotizacion = find.textContaining(
      RegExp(r'^SIC\d{3,} Cotización\.pdf$'),
    );
    await esperar(tester, cotizacion);
    await esperar(tester, find.text('Versión 1'));
    final folio = tester.widget<Text>(cotizacion).data!.split(' ').first;
    await verHoja(tester, cotizacion);
    await volver(tester);
    await salir(tester);

    final enLista = find.textContaining(folio);
    void sinPrecios() => expect(find.textContaining(r'$'), findsNothing);
    Future<void> entregar(Map<String, String?> productos) async {
      for (final MapEntry(key: producto, value: piezas) in productos.entries) {
        // También puede estar en "Ya entregado", abajo.
        await tocar(tester, find.textContaining(producto).first);
        if (piezas != null) {
          await tester.enterText(find.byType(CampoNumero), piezas);
          await tester.pumpAndSettle();
        }
      }
      sinPrecios();
      await terminarEntrega(tester, () async {});
      sinPrecios();
      await volver(tester);
    }

    // El operador entrega una parte sin señal y cierra la app.
    await entrar(tester, 'operador');
    await irA(tester, 'Entregas pendientes');
    await esperar(tester, enLista);
    sinSenal = true;
    await tocar(tester, enLista);
    sinPrecios();
    await entregar({'PALA CUADRADA': '4', 'ROTOMARTILLO': null});
    await esperar(tester, find.text('1 por enviar'));
    await reabrirApp(tester);
    await esperar(tester, find.text('1 por enviar'));

    // Vuelve la señal: se envía sola, y entrega otra parte.
    sinSenal = false;
    await esperarQueSeEnvie(tester);
    await irA(tester, 'Entregas pendientes');
    await tocar(tester, enLista);
    await entregar({'PALA CUADRADA': '3', 'DISCO DE CORTE': null});
    await esperarQueSeEnvie(tester);

    // El equipo quedó en renta.
    // Con la barra de abajo se pasa de un módulo a otro.
    await tocar(tester, find.text('Maquinaria'));
    final renta = find.ancestor(of: enLista, matching: find.byType(ListTile));
    expect(
      find.descendant(of: renta, matching: find.text('Quedan 7 días')),
      findsOneWidget,
    );
    sinPrecios();

    // Lo que costó.
    await tocar(tester, find.text('Costos'));
    await esperar(tester, enLista);
    sinPrecios();
    await tocar(tester, find.textContaining('DISCO DE CORTE'));
    await tester.enterText(find.byType(CampoNumero), '100');
    await tester.enterText(campo('Proveedor'), 'ferre');
    await esperar(tester, find.text('FERRETERÍA FICTICIA'));
    await tocar(tester, find.text('FERRETERÍA FICTICIA'));
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.text('Costo guardado'));
    await esperarQueSeVaya(tester, find.text('Costo guardado'));
    await esperarQueSeEnvie(tester);
    await salir(tester);

    // El vendedor cancela las palas que ya no van y completa el precio.
    await entrar(tester, 'vendedor');
    await irA(tester, 'Folios');
    await esperar(tester, enLista);
    await tocar(tester, enLista);
    // Los productos están cerrados; solo se marca lo que falta entregar.
    await esperar(tester, find.text('Entregado a'));
    expect(find.text('7 de 10'), findsNothing);
    await tocar(tester, find.text('3 productos'));
    expect(find.text('7 de 10'), findsOneWidget);
    expect(find.byIcon(Icons.check), findsNothing);
    await bajarA(tester, find.text('Cancelar'));
    await tocar(tester, find.text('Cancelar'));
    await esperar(tester, find.text('Marcar todo'));
    await tocar(tester, find.text('Marcar todo'));
    await tester.tap(find.textContaining(RegExp(r'^Cancelar \d+ pieza')));
    await esperar(tester, find.text('7 · 3 canceladas'));
    await esperar(tester, find.text('Falta precio'));
    await tocar(tester, find.text('Completar precios'));
    await esperar(tester, find.byType(CampoNumero));
    await tester.enterText(find.byType(CampoNumero), '150');
    await tester.pump();
    await tocar(tester, find.text('Guardar precios'));
    await esperarQueSeVaya(tester, find.text('Guardar precios'));
    await bajarA(tester, find.text('3 productos'));
    await esperarQueSeVaya(tester, find.text('Falta precio'));
    await bajarA(tester, find.text(r'$2,460.00').first);
    expect(find.text(r'$2,460.00'), findsNWidgets(2)); // Subtotal y total.
    await esperarFinal(tester);
    await verHoja(tester, find.text('Final.pdf'));
    await volver(tester);
    await salir(tester);

    // Al operador ya no le queda pendiente, y conserva sus dos comprobantes.
    await entrar(tester, 'operador');
    await irA(tester, 'Entregas pendientes');
    await esperar(tester, find.textContaining('SIC801'));
    await esperarQueSeVaya(tester, enLista);
    await tocar(tester, find.text('Historial'));
    await tocar(tester, find.text('$folio · GRUPO DEMO'));
    await tocar(tester, find.text('Productos entregados'));
    expect(find.text('7'), findsOneWidget);
    expect(find.text('Pendientes de entregar'), findsNothing);
    expect(find.text('Comprobante 1.pdf'), findsOneWidget);
    expect(find.textContaining('Final'), findsNothing);
    sinPrecios();
    await verHoja(tester, find.text('Comprobante 2.pdf'));
    await volver(tester);
  });
}
