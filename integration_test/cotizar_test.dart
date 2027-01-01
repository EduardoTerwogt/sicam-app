import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/campo.dart';
import 'package:sicam/cotizador/campos.dart';
import 'package:sicam/menu.dart';
import 'package:sicam/tabla.dart' show Segmentos;

import 'apoyo.dart';

void main() {
  prueba('COT-2 COT-4 COT-5 captura en el celular con descuento, IVA, precio '
      'vacío y nota', (tester) async {
    await abrirCotizacion(tester, celular);

    // Exige lo obligatorio.
    await tocar(tester, find.text('Siguiente'));
    expect(find.text('Elige una empresa'), findsOneWidget);
    expect(find.text('Escribe el contacto'), findsOneWidget);
    expect(find.text('Escribe el teléfono'), findsOneWidget);

    // Al elegir la empresa se llena lo demás.
    await _elegirEmpresa(tester, 'ejenplo', 'CONSTRUCTORA EJEMPLO');
    await esperar(tester, _con('EDIFICIO MUESTRA'));
    expect(_escrito(tester, 'Contacto'), 'ING. PRUEBA');
    expect(_escrito(tester, 'Teléfono'), '5500000000');
    expect(_escrito(tester, 'Correo'), 'prueba@example.com');

    // Cada obra, solo sus contactos.
    await _escribir(tester, 'Contacto', '');
    await esperar(tester, find.text('LIC. FICTICIA'));
    expect(find.text('ING. PRUEBA'), findsOneWidget);
    await _escribir(tester, 'Obra', '');
    await esperar(tester, find.text('OFICINAS'));
    expect(find.text('EDIFICIO MUESTRA'), findsOneWidget);
    expect(find.text('BODEGA 1'), findsNothing);
    await tocar(tester, find.text('OFICINAS'));
    expect(_escrito(tester, 'Contacto'), 'ING. PRUEBA');
    await _escribir(tester, 'Contacto', '');
    await esperar(tester, find.text('ING. PRUEBA'));
    expect(find.text('LIC. FICTICIA'), findsNothing);
    await tocar(tester, find.text('ING. PRUEBA'));
    expect(_escrito(tester, 'Teléfono'), '5500000000');
    await tocar(tester, find.text('Siguiente'));

    // Productos: exige uno, y el total cambia al capturar.
    await tocar(tester, find.text('Siguiente'));
    await esperar(tester, find.text('Agrega al menos un producto'));
    await _agregar(tester, 'cemento gris', 'CEMENTO GRIS 50 KG');
    expect(find.text(r'$200.00'), findsOneWidget);
    expect(find.text(r'$232.00'), findsOneWidget);
    await tester.enterText(_numero('Cantidad'), '10');
    await tester.pump();
    expect(find.text(r'$2,000.00'), findsOneWidget);
    expect(find.text(r'$2,320.00'), findsOneWidget);
    await tocar(tester, find.byTooltip('Menos'));
    expect(find.text(r'$2,088.00'), findsOneWidget);
    await tocar(tester, find.byTooltip('Más'));

    // Precio vacío y nota.
    await _agregar(tester, 'disco de corte', 'DISCO DE CORTE 14 IN');
    expect(find.text('Falta precio'), findsOneWidget);
    await _agregar(tester, 'entregar temprano', 'Usar como nota');
    await tester.scrollUntilVisible(
      find.text('ENTREGAR TEMPRANO'),
      100,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Nota'), findsOneWidget);

    // Quitar se puede deshacer.
    await tocar(tester, find.text('Quitar'));
    expect(find.text('ENTREGAR TEMPRANO'), findsNothing);
    await tocar(tester, find.text('Deshacer'));
    expect(find.text('ENTREGAR TEMPRANO'), findsOneWidget);
    await tocar(tester, find.text('Siguiente'));

    // Total: 10% y el IVA usual del cliente, que se puede quitar.
    expect(find.text('1 producto sin precio'), findsOneWidget);
    expect(find.text(r'$2,320.00'), findsOneWidget);
    await tocar(tester, find.text('%'));
    await tester.enterText(_numero('Porcentaje de descuento'), '10');
    await tester.pump();
    expect(find.text(r'$2,088.00'), findsOneWidget);
    await tocar(tester, find.byType(Switch));
    expect(find.text(r'$1,800.00'), findsOneWidget);
    expect(find.text('IVA 16%'), findsNothing);
    await tocar(tester, find.byType(Switch));

    // El resumen muestra todo.
    await tocar(tester, find.text('Siguiente'));
    expect(find.text('CONSTRUCTORA EJEMPLO'), findsOneWidget);
    expect(find.text('OFICINAS'), findsOneWidget);
    expect(find.text('CEMENTO GRIS 50 KG'), findsOneWidget);
    expect(find.text('ENTREGAR TEMPRANO'), findsOneWidget);
    // El total, una sola vez. Regresar no sale: va al paso anterior, sin perder nada.
    expect(find.text('Total'), findsNWidgets(2)); // El paso y el importe.
    await tocar(tester, find.byTooltip('Regresar'));
    expect(find.text(r'$2,088.00'), findsOneWidget);
    await tocar(tester, find.text('Siguiente'));
    expect(find.text('CEMENTO GRIS 50 KG'), findsOneWidget);

    // Al salir y volver sigue ahí, con sus listas; se puede empezar de nuevo.
    for (var i = 0; i < 4; i++) {
      await tocar(tester, find.byTooltip('Regresar'));
    }
    await esperar(tester, botonDeNueva);
    await tocar(tester, botonDeNueva);
    await esperar(tester, _con('OFICINAS'));
    await tocar(tester, find.byTooltip('Empezar de nuevo'));
    expect(_escrito(tester, 'Obra'), '');
    await _salirSinNada(tester);
  });

  prueba('COT-2 COT-4 COT-5 captura en la tabla, solo con el teclado', (
    tester,
  ) async {
    await abrirCotizacion(tester, escritorio);

    // La lista de empresas se lee completa: el detalle va debajo del nombre.
    await _escribir(tester, 'Empresa', 'grupo');
    final detalle = find.text('BODEGA 1 · ARQ. MODELO');
    await esperar(tester, detalle);
    expect(
      tester.getRect(detalle).top,
      greaterThanOrEqualTo(tester.getRect(find.text('GRUPO DEMO')).bottom),
    );

    await _escribir(tester, 'Empresa', 'grupo demo');
    await _enter(tester); // Sin esperar la lista: no se pierde ni elige otra.
    await esperar(tester, _con('BODEGA 1'));
    expect(_escrito(tester, 'Contacto'), 'ARQ. MODELO');
    // Con la empresa ya puesta, su lista sigue ofreciendo las demás, hacia abajo.
    await tocar(tester, campo('Empresa'));
    final otra = find.text('TALLER MODELO');
    await esperar(tester, otra);
    expect(
      tester.getRect(otra).top,
      greaterThan(tester.getRect(campo('Empresa')).bottom),
    );
    // Este cliente no usa IVA.
    expect(find.text('El PDF dirá “No incluye IVA”'), findsOneWidget);

    // Enter lleva de producto a cantidad, a precio y al siguiente producto.
    await _escribir(tester, 'Agregar producto', 'pala');
    await _enter(tester);
    await esperar(tester, _numero('Cantidad')); // Ya quedó en la tabla.
    await tester.pumpAndSettle();
    await _teclear(tester, '3');
    await _enter(tester);
    await _teclear(tester, '1,000.50');
    expect(find.text('3,001.50'), findsOneWidget);
    expect(find.text(r'$3,001.50'), findsNWidgets(2)); // Subtotal y total.
    await _enter(tester);
    await _escribir(tester, 'Agregar producto', 'llamar antes');
    await esperar(tester, find.text('Usar como nota'));
    await tocar(tester, find.text('Usar como nota'));
    expect(find.textContaining('LLAMAR ANTES'), findsOneWidget);

    // Descuento en pesos.
    await tocar(
      tester,
      find.descendant(
        of: find.byWidgetPredicate((w) => w is Segmentos),
        matching: find.text(r'$'),
      ),
    );
    await tester.enterText(_numero('Monto de descuento'), '1.50');
    await tester.pump();
    expect(find.text(r'$3,000.00'), findsOneWidget);

    await tocar(tester, find.text('Empezar de nuevo'));
    expect(find.text('PALA CUADRADA'), findsNothing);
    await tocar(tester, enMenu('Inicio'));
  });

  prueba('COT-2 con el teclado: recorre columnas, deshace y rehace', (
    tester,
  ) async {
    await abrirCotizacion(tester, escritorio);
    for (final nombre in ['pala', 'cemento']) {
      await _escribir(tester, 'Agregar producto', nombre);
      await _enter(tester);
      await tester.pumpAndSettle();
      await esperar(
        tester,
        find.textContaining(nombre == 'pala' ? 'PALA CUADRADA' : 'CEMENTO'),
      );
    }
    final precios = _numero('Precio unitario');
    expect(precios, findsNWidgets(2));
    Finder conFoco() => find.byWidgetPredicate(
      (w) => w is EditableText && w.focusNode.hasPrimaryFocus,
    );
    Rect lugar(Finder de) => tester.getRect(de);

    await tocar(tester, precios.first);
    await _teclear(tester, '123');
    await teclear(tester, LogicalKeyboardKey.arrowDown);
    expect(lugar(conFoco()), lugar(precios.last));
    await _teclear(tester, '456');
    await teclear(tester, LogicalKeyboardKey.arrowUp);
    expect(lugar(conFoco()), lugar(precios.first));
    await teclear(tester, LogicalKeyboardKey.enter);
    expect(lugar(conFoco()), lugar(precios.last));
    num? escrito(Finder campo) =>
        num.tryParse(tester.widget<EditableText>(campo).controller.text);
    expect((escrito(precios.first), escrito(precios.last)), (123, 456));

    await deshacer(tester);
    expect(escrito(precios.last), isNot(456));
    expect(escrito(precios.first), 123);
    await deshacer(tester);
    expect(escrito(precios.first), isNot(123));
    await rehacer(tester);
    await rehacer(tester);
    expect((escrito(precios.first), escrito(precios.last)), (123, 456));

    // Quitar todo también se deshace.
    await tocar(tester, find.text('Empezar de nuevo'));
    expect(precios, findsNothing);
    await deshacer(tester);
    expect((escrito(precios.first), escrito(precios.last)), (123, 456));
    await tocar(tester, find.text('Empezar de nuevo'));
    await tocar(tester, enMenu('Inicio'));
  });

  prueba('COT-2 en escritorio: partidas a todo lo ancho, totales abajo y nada '
      'se pierde al angostar', (tester) async {
    await abrirCotizacion(tester, escritorio);
    await _escribir(tester, 'Empresa', 'constructora ejem');
    await _enter(tester);
    await esperar(tester, _con('EDIFICIO MUESTRA'));
    const largo =
        'ANDAMIO TUBULAR CERTIFICADO 2.00 X 1.56 M CON CRUCETAS, RUEDAS CON FRENO Y PLATAFORMA ANTIDERRAPANTE';
    await _escribir(tester, 'Agregar producto', largo);
    await esperar(tester, find.text('Agregar “$largo”'));
    await tocar(tester, find.text('Agregar “$largo”'));
    // Falta su precio: se dice junto a Partidas.
    expect(find.text('1 producto sin precio'), findsOneWidget);
    await tester.enterText(_numero('Precio unitario'), '350');
    await tester.pumpAndSettle();
    expect(find.text('1 producto sin precio'), findsNothing);

    // Una sección debajo de otra, del mismo ancho, y el nombre se lee completo.
    final [datos, partidas] = [
      for (final deLaSeccion in [campo('Empresa'), campo('Agregar producto')])
        tester.getRect(
          find.ancestor(of: deLaSeccion, matching: find.byType(Card)).first,
        ),
    ];
    expect(datos.bottom, lessThan(partidas.top));
    expect(datos.width, partidas.width);
    expect(
      tester.getRect(find.text(largo)).bottom,
      lessThan(tester.getRect(find.text('Total')).top),
    );
    final nombre = tester.renderObject<RenderParagraph>(find.text(largo));
    expect(nombre.didExceedMaxLines, isFalse);
    expect(nombre.text.style!.fontWeight, FontWeight.w400);

    await tocar(tester, find.text('%'));
    await tester.enterText(_numero('Porcentaje de descuento'), '10');
    await tester.pumpAndSettle();
    expect(find.text(r'$365.40'), findsOneWidget);

    await tester.binding.setSurfaceSize(celular);
    await tester.pumpAndSettle();
    expect(find.byType(Menu), findsNothing);
    expect(_escrito(tester, 'Contacto'), 'ING. PRUEBA');
    await tocar(tester, find.text('Productos'));
    expect(find.text(largo), findsOneWidget);
    expect(find.text(r'$365.40'), findsOneWidget);
    await tester.binding.setSurfaceSize(escritorio);
    await tester.pumpAndSettle();
    expect(find.text(r'$365.40'), findsOneWidget);
    await tocar(tester, find.text('Empezar de nuevo'));
    await tocar(tester, enMenu('Inicio'));
  });
}

/// Deja la app en Inicio para la prueba que sigue.
Future<void> _salirSinNada(WidgetTester tester) async {
  await tocar(tester, find.byTooltip('Regresar'));
  await esperar(tester, botonDeNueva);
}

/// Un campo con ese dato escrito.
Finder _con(String dato) =>
    find.descendant(of: find.byType(Campo), matching: find.text(dato));

Finder _numero(String etiqueta) => find.descendant(
  of: find.byWidgetPredicate((w) => w is CampoNumero && w.etiqueta == etiqueta),
  matching: find.byType(EditableText),
);

String _escrito(WidgetTester tester, String nombre) =>
    tester.widget<Campo>(campo(nombre)).controller.text;

Future<void> _escribir(WidgetTester tester, String nombre, String dato) async {
  await tester.enterText(campo(nombre), dato);
  await tester.pump();
}

Future<void> _enter(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

/// Escribe donde esté el cursor.
Future<void> _teclear(WidgetTester tester, String texto) async {
  tester.testTextInput.enterText(texto);
  await tester.pump();
}

Future<void> _elegirEmpresa(
  WidgetTester tester,
  String buscado,
  String empresa,
) async {
  await tocar(tester, campo('Empresa'));
  await tester.enterText(find.byType(TextField), buscado);
  await esperar(tester, find.text('Parecidos'));
  await tocar(tester, find.text(empresa));
}

Future<void> _agregar(
  WidgetTester tester,
  String buscado,
  String elegido,
) async {
  await tocar(tester, find.text('Agregar producto o nota'));
  await tester.enterText(find.byType(TextField), buscado);
  await esperar(tester, find.text('Usar como nota'));
  await tocar(tester, find.text(elegido));
}
