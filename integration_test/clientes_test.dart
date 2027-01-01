import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show ListTile;
import 'package:sicam/cotizador/cotizacion.dart';
import 'package:sicam/cotizador/guardar.dart';

import 'apoyo.dart';

/// Cotiza a una empresa propia de la prueba.
Future<String> _cotizar(String empresa, String obra, String contacto) =>
    guardar(nuevaClave(), {
      'empresa': {'nombre': empresa},
      'obra': {'nombre': obra},
      'contacto': {'nombre': contacto, 'telefono': '5522222222'},
      'con_iva': false,
      'partidas': [
        {'nombre': 'PALA CUADRADA', 'cantidad': 1, 'unitario': 180},
      ],
    });

void main() {
  prueba('VEN-7: busca un cliente, corrige un teléfono y lo ve al cotizar', (
    tester,
  ) async {
    await abrirCotizacion(tester, escritorio);
    const empresa = 'FERRETERA INVENTADA';
    await _cotizar(empresa, 'NAVE UNO', 'ING. UNO');
    final folio = await _cotizar(empresa, 'NAVE DOS', 'ING. DOS');

    await tocar(tester, enMenu('Clientes'));
    await buscar(tester, 'nave dos'); // También por obra.
    await tocarFila(tester, empresa);
    await esperar(tester, find.textContaining('$folio · '));

    await tocar(tester, find.text('ING. DOS'));
    await tester.enterText(campo('Nombre'), 'ing. uno');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.textContaining('Ya existe ese contacto'));
    await tocar(tester, campo('Nombre'));
    await tester.enterText(campo('Nombre'), 'ing. dos');
    await tocar(tester, campo('Teléfono'));
    await tester.enterText(campo('Teléfono'), '5533333333');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.text('Contacto guardado'));
    await esperar(tester, find.text('5533333333'));

    await tocar(tester, find.text('NAVE DOS').first);
    await tester.enterText(campo('Nombre'), 'nave tres');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.text('Obra guardada'));
    // La obra y la de su contacto.
    await esperar(tester, find.text('NAVE TRES').at(1));
    // Lo guardado también se deshace y se rehace.
    await deshacer(tester);
    await esperar(tester, find.text('NAVE DOS').at(1));
    await rehacer(tester);
    await esperar(tester, find.text('NAVE TRES').at(1));

    // Al cotizar.
    await tocar(tester, enMenu('Nueva cotización'));
    await elegir(tester, 'Empresa', 'ferretera invent', empresa);
    await esperar(tester, find.text('5533333333'));
    expect(find.text('NAVE TRES'), findsOneWidget);

    // Y en el folio de antes.
    await tocar(tester, enMenu('Folios'));
    await buscar(tester, folio);
    await tocarFila(tester, folio);
    await esperar(tester, find.textContaining('NAVE TRES'));
    await tocar(tester, enMenu('Inicio'));
  });

  prueba('VEN-7: el vendedor ve los clientes en el celular; el operador, no', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, botonDeNueva);
    const empresa = 'CLIENTE DE CELULAR';
    await _cotizar(empresa, 'OBRA DE CELULAR', 'ARQ. CELULAR');
    await irA(tester, 'Clientes');
    await buscar(tester, 'cliente celular');
    final renglon = find.widgetWithText(ListTile, empresa);
    await esperar(tester, renglon);
    expect(find.text('1 obra · 1 contacto'), findsOneWidget);
    await tocar(tester, renglon);
    await esperar(tester, find.text('Editar'));
    await tocar(tester, find.text('Editar'));
    await tester.enterText(campo('Nombre'), 'cliente del celular');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.text('CLIENTE DEL CELULAR'));
    await volver(tester);
    await salir(tester);

    await entrar(tester, 'operador');
    await esperar(tester, find.text('Registrar costos'));
    expect(find.text('Clientes'), findsNothing);
  });
}
