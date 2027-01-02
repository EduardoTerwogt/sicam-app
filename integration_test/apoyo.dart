import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart'
    show
        Checkbox,
        FilledButton,
        Icons,
        Image,
        ListTile,
        Scrollable,
        ScrollableState,
        SizedBox,
        Tooltip,
        ValueKey;
import 'package:printing/printing.dart';
import 'package:sicam/administracion/acceso.dart' show esCelular;
import 'package:sicam/campo.dart';
import 'package:sicam/cotizador/cotizacion.dart';
import 'package:sicam/cotizador/guardar.dart';
import 'package:sicam/entregas/copia.dart' show baseLocal;
import 'package:sicam/entregas/registrar.dart';
import 'package:sicam/main.dart' as app;
import 'package:sicam/menu.dart' show Menu;
import 'package:sicam/recientes.dart' show seGuardo;
import 'package:sicam/tabla.dart' show Tabla;
import 'package:supabase_flutter/supabase_flutter.dart';

/// En `true`, la app no alcanza la base. Cada prueba empieza con señal.
bool sinSenal = false;

class _Red extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) =>
      super.createHttpClient(context)
        ..findProxy = (_) => sinSenal ? 'PROXY 127.0.0.1:1' : 'DIRECT';
}

/// Abre la app, sin nadie dentro, y corre [pasos]. Si algo falla, guarda una captura de la pantalla.
void prueba(String nombre, Future<void> Function(WidgetTester) pasos) {
  final equipo = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(nombre, (tester) async {
    try {
      await abrirApp(tester);
      await pasos(tester);
      // Un error dibujado en la pantalla no detiene los pasos: se revisa al final.
      final error = tester.takeException();
      if (error != null) throw error;
    } catch (_) {
      // test_driver/integration_test.dart la recibe y la escribe en build/capturas.
      try {
        (equipo.reportData ??= {})[nombre] = await _captura(tester);
      } catch (error) {
        debugPrint('No se pudo guardar la captura: $error');
      }
      rethrow;
    }
  });
}

/// La abre sin nadie dentro.
Future<void> abrirApp(WidgetTester tester) async {
  sinSenal = false;
  esCelular = false; // Solo la prueba de cotizar sin señal lo enciende.
  HttpOverrides.global = _Red();
  // Lo que dejó sin enviar o a medias una corrida que falló era para otra base, ya borrada.
  await baseLocal.customStatement('delete from envios');
  await baseLocal.customStatement('delete from borradores');
  app.main();
  await tester.pump();
  await esperar(tester, _entradaOSalida);
  if (_salir.evaluate().isNotEmpty) await salir(tester);
}

/// Cierra la app y la abre otra vez; [mientras], está cerrada.
Future<void> reabrirApp(
  WidgetTester tester, [
  Future<void> Function()? mientras,
]) async {
  await tester.pumpWidget(const SizedBox());
  await Supabase.instance.dispose();
  await mientras?.call();
  app.main();
  await tester.pump();
}

final _entrar = find.widgetWithText(FilledButton, 'Entrar');

/// En el celular, el botón "Salir"; con el menú de escritorio, el del usuario.
final _salir = find.byWidgetPredicate(
  (w) => w is Tooltip && (w.message == 'Salir' || w.message == 'Usuario'),
);
final _entradaOSalida = find.byWidgetPredicate(
  (w) =>
      w is Campo && w.nombre == 'Usuario' ||
      w is Tooltip && (w.message == 'Salir' || w.message == 'Usuario'),
);

/// Los usuarios inventados de seed.sql: vendedor, operador y desactivado.
Future<void> entrar(
  WidgetTester tester,
  String usuario, [
  String contrasena = 'inventada',
]) async {
  await tester.enterText(find.widgetWithText(Campo, 'Usuario'), usuario);
  await tester.enterText(find.widgetWithText(Campo, 'Contraseña'), contrasena);
  await tester.tap(_entrar);
  await tester.pump();
}

/// El botón que empieza una cotización: Inicio ya se ve, en el celular y en escritorio.
final botonDeNueva = find.ancestor(
  of: find.text('Nueva cotización'),
  matching: find.bySubtype<FilledButton>(),
);

/// En el celular: abre un módulo desde Inicio, con la barra si está en otro.
Future<void> irA(WidgetTester tester, String titulo) async {
  await _aInicio(tester);
  final renglon = find.widgetWithText(ListTile, titulo);
  await esperar(tester, renglon);
  await tocar(tester, renglon);
}

Future<void> _aInicio(WidgetTester tester) async {
  final barra = find.byIcon(Icons.home_outlined).hitTestable();
  if (find.byType(Menu).evaluate().isEmpty && barra.evaluate().isNotEmpty) {
    await tocar(tester, barra);
  }
}

Future<void> salir(WidgetTester tester) async {
  await _aInicio(tester);
  final conMenu = find.byTooltip('Usuario').evaluate().isNotEmpty;
  await tocar(tester, _salir);
  if (conMenu) await tocar(tester, find.text('Salir'));
  await esperar(tester, _entrar);
}

Finder campo(String nombre) => find.byWidgetPredicate(
  (w) => w is Campo && w.nombre == nombre,
  description: 'el campo $nombre',
);

Future<void> buscar(WidgetTester tester, String texto) async {
  await tester.enterText(find.byType(CampoDeBusqueda), texto);
  await tester.pumpAndSettle();
}

/// Toca, moviendo la pantalla si hace falta, y espera a que se quede quieta.
Future<void> tocar(WidgetTester tester, Finder donde) async {
  await esperar(tester, donde);
  await tester.ensureVisible(donde);
  await tester.pump();
  // Mientras se cierra la pantalla anterior o lo tapa un aviso, todavía no se puede tocar.
  for (var i = 0; i < 80 && donde.hitTestable().evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await tester.tap(donde);
  await tester.pumpAndSettle();
}

/// Recorre la lista hasta que se vea: si no está a la mano, desde arriba.
Future<void> bajarA(WidgetTester tester, Finder donde) async {
  if (donde.evaluate().isEmpty) {
    tester
        .state<ScrollableState>(find.byType(Scrollable).last)
        .position
        .jumpTo(0);
    await tester.pump();
  }
  await tester.scrollUntilVisible(
    donde,
    200,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.pumpAndSettle();
}

const celular = Size(390, 844);
const escritorio = Size(1280, 800);

/// Una tecla, con [con] apretada.
Future<void> teclear(
  WidgetTester tester,
  LogicalKeyboardKey tecla, {
  List<LogicalKeyboardKey> con = const [],
}) async {
  for (final otra in con) {
    await tester.sendKeyDownEvent(otra);
  }
  await tester.sendKeyEvent(tecla);
  for (final otra in con) {
    await tester.sendKeyUpEvent(otra);
  }
  await tester.pumpAndSettle();
}

Future<void> deshacer(WidgetTester tester) => teclear(
  tester,
  LogicalKeyboardKey.keyZ,
  con: [LogicalKeyboardKey.controlLeft],
);

Future<void> rehacer(WidgetTester tester) => teclear(
  tester,
  LogicalKeyboardKey.keyZ,
  con: [LogicalKeyboardKey.metaLeft, LogicalKeyboardKey.shiftLeft],
);

/// En el menú de escritorio.
Finder enMenu(String modulo) => find.descendant(
  of: find.byType(Menu),
  matching: find.widgetWithText(ListTile, modulo),
);

/// Un texto del detalle de escritorio; los módulos del menú pueden decir lo mismo.
Finder enDetalle(Pattern texto) => find.descendant(
  of: find.byKey(const ValueKey('detalle')),
  matching: find.textContaining(texto),
);

/// Un renglón de la tabla de escritorio. Otras pruebas dejan folios: desde arriba, baja hasta él.
Future<Finder> filaDe(WidgetTester tester, String texto) async {
  final tabla = find.descendant(
    of: find.byType(Tabla),
    matching: find.byType(Scrollable),
  );
  await esperar(tester, tabla);
  final fila = find.descendant(of: tabla, matching: find.text(texto));
  // Con la rueda del ratón, media vista a la vez: de más se saltaría renglones.
  final rueda = TestPointer(1, PointerDeviceKind.mouse)
    ..hover(tester.getCenter(tabla));
  Future<void> girar(double cuanto) async {
    await tester.sendEventToBinding(rueda.scroll(Offset(0, cuanto)));
    await tester.pumpAndSettle();
  }

  final lista = tester.state<ScrollableState>(tabla).position;
  // Lo recién guardado tarda en llegar a la tabla.
  final limite = DateTime.now().add(const Duration(seconds: 15));
  do {
    await girar(-lista.pixels);
    while (fila.evaluate().isEmpty && lista.extentAfter > 0) {
      await girar(lista.viewportDimension / 2);
    }
  } while (fila.evaluate().isEmpty && DateTime.now().isBefore(limite));
  await tester.ensureVisible(fila);
  await tester.pumpAndSettle();
  return fila;
}

Future<void> tocarFila(WidgetTester tester, String texto) async {
  await tester.tap(await filaDe(tester, texto));
  await tester.pumpAndSettle();
}

/// Entra como vendedor y abre una cotización vacía, aunque otra prueba dejara un borrador.
Future<void> abrirCotizacion(WidgetTester tester, Size pantalla) async {
  await tester.binding.setSurfaceSize(pantalla);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await entrar(tester, 'vendedor');
  await esperar(tester, botonDeNueva);
  await tocar(tester, botonDeNueva);
  await esperar(tester, campo('Empresa'));
  final vaciar = pantalla == celular
      ? find.byTooltip('Empezar de nuevo')
      : find.text('Empezar de nuevo');
  if (vaciar.evaluate().isNotEmpty) await tocar(tester, vaciar);
}

/// En la tabla de escritorio: escribe en un campo que busca y toca una opción.
Future<void> elegir(
  WidgetTester tester,
  String nombre,
  String escrito,
  String opcion,
) async {
  await tester.enterText(campo(nombre), escrito);
  final fila = find.widgetWithText(ListTile, opcion);
  await esperar(tester, fila);
  await tocar(tester, fila);
}

/// Un folio nuevo con 10 palas y 4 cementos, sin pasar por las pantallas.
Future<String> folioNuevo({double? precioDePala = 180}) =>
    guardar(nuevaClave(), {
      'empresa': {'id': null, 'nombre': 'GRUPO DEMO'},
      'obra': {'id': null, 'nombre': 'BODEGA 1'},
      'contacto': {
        'id': null,
        'nombre': 'ARQ. MODELO',
        'correo': '',
        'telefono': '5500000001',
      },
      'con_iva': false,
      'descuento_tipo': null,
      'descuento': null,
      'partidas': [
        {'nombre': 'PALA CUADRADA', 'cantidad': 10, 'unitario': precioDePala},
        {'nombre': 'CEMENTO GRIS 50 KG', 'cantidad': 4, 'unitario': 200},
      ],
    });

/// Genera un folio con 10 palas y 4 cementos, y entra como operador hasta verlo en pendientes.
Future<String> folioPorEntregar(
  WidgetTester tester, {
  double? precioDePala = 180,
}) async {
  await entrar(tester, 'vendedor');
  await esperar(tester, botonDeNueva);
  final folio = await folioNuevo(precioDePala: precioDePala);
  await salir(tester);
  await entrar(tester, 'operador');
  await irA(tester, 'Entregas pendientes');
  await esperar(tester, find.textContaining(folio));
  return folio;
}

/// Toma siempre la misma foto. La cámara de verdad se prueba con Patrol, en Android.
class _CamaraFingida extends ImagePickerPlatform {
  _CamaraFingida(this.hay);

  final bool hay;

  @override
  bool supportsImageSource(ImageSource source) => hay;

  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => XFile.fromData(
    base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
    ),
  );
}

/// Con [hay] en falso, un equipo sin cámara: ahí las entregas solo se consultan.
void fingirCamara({bool hay = true}) {
  final camara = ImagePickerPlatform.instance;
  ImagePickerPlatform.instance = _CamaraFingida(hay);
  addTearDown(() => ImagePickerPlatform.instance = camara);
}

/// Marca todos los productos pendientes, completos.
Future<void> elegirTodo(WidgetTester tester) async {
  final sinMarcar = find.byWidgetPredicate(
    (w) => w is Checkbox && w.value == false,
  );
  while (sinMarcar.evaluate().isNotEmpty) {
    await tocar(tester, sinMarcar.first);
  }
}

/// Desde el folio: quién recibe, firma, [fotos] y guardar. Los productos ya se eligieron.
/// Termina en "Entrega guardada", con el comprobante.
Future<void> terminarEntrega(
  WidgetTester tester,
  Future<void> Function() tomarFoto, {
  int fotos = 2,
}) async {
  await tocar(tester, find.text('Siguiente'));
  await tocar(tester, find.text('Es el contacto: ARQ. MODELO'));
  await firmar(tester);
  await tocar(tester, find.text('Siguiente'));
  for (var foto = 1; foto <= fotos; foto++) {
    await tester.tap(find.textContaining('Foto $foto'));
    await tomarFoto();
    await esperar(tester, fotoTomada(foto));
  }
  await guardarLaEntrega(tester);
}

Finder fotoTomada(int foto) => find.byWidgetPredicate(
  (w) => w is Image && w.semanticLabel == 'Foto $foto tomada',
  description: 'la foto $foto',
);

Future<void> firmar(WidgetTester tester) async {
  final espacio = find.byType(EspacioParaFirmar);
  await tester.ensureVisible(espacio);
  await tester.pump();
  await tester.dragFrom(
    tester.getCenter(espacio) - const Offset(60, 30),
    const Offset(120, 60),
  );
  await tester.pumpAndSettle();
}

Future<void> guardarLaEntrega(WidgetTester tester) async {
  await tocar(tester, find.text('Siguiente'));
  await tester.tap(find.text('Guardar entrega'));
  await esperarQueSeVaya(tester, find.byType(Registrar));
  await esperar(tester, find.text('Entrega guardada'));
  await esperar(tester, find.text('Sin precios')); // El comprobante ya está.
}

/// Abre un PDF, espera a ver la hoja dibujada y regresa.
Future<void> verHoja(WidgetTester tester, Finder archivo) async {
  await tocar(tester, archivo);
  final hoja = find.descendant(
    of: find.byType(PdfPreview),
    matching: find.byType(Image),
  );
  await esperar(tester, hoja, hay: findsWidgets);
  // Todos los PDF son tamaño carta.
  expect(tester.getSize(hoja.first).aspectRatio, closeTo(8.5 / 11, .005));
  await volver(tester);
}

/// Desde el folio: el servidor crea el PDF final solo, en unos segundos.
Future<void> esperarFinal(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await bajarA(tester, find.text('Archivos'));
  final actualizar = find.byTooltip('Actualizar');
  for (var i = 0; i < 30 && actualizar.evaluate().isNotEmpty; i++) {
    // Adelanta la revisión de cada 30 segundos: aparece solo, sin tocar nada.
    seGuardo.value++;
    await tester.pump(const Duration(milliseconds: 500));
  }
  await tester.pumpAndSettle();
  expect(actualizar, findsNothing);
  expect(find.text('Final.pdf'), findsOneWidget);
}

/// A la pantalla anterior, sin que se vean las dos a la vez.
Future<void> volver(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Regresar'));
  await tester.pumpAndSettle();
}

/// Espera a que no falte nada por enviar.
Future<void> esperarQueSeEnvie(WidgetTester tester) async {
  for (var i = 0; i < 250 && (await baseLocal.leerEnvios()).isNotEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  await esperarQueSeVaya(
    tester,
    find.textContaining(RegExp('por enviar|Enviando')),
  );
}

/// Espera a que aparezca, como lo haría una persona mientras la base contesta. Mientras cambia de
/// pantalla, un aviso se ve en las dos: espera a que quede uno.
Future<void> esperar(
  WidgetTester tester,
  Finder buscado, {
  Matcher hay = findsOneWidget,
}) async {
  final limite = DateTime.now().add(const Duration(seconds: 15));
  while (!hay.matches(buscado, {}) && DateTime.now().isBefore(limite)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(buscado, hay);
}

/// Espera a que ya no esté.
Future<void> esperarQueSeVaya(
  WidgetTester tester,
  Finder buscado, {
  int segundos = 25,
}) async {
  final limite = DateTime.now().add(Duration(seconds: segundos));
  while (buscado.evaluate().isNotEmpty && DateTime.now().isBefore(limite)) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(buscado, findsNothing);
}

Future<String> _captura(WidgetTester tester) async {
  await tester.pump();
  final pantalla = tester.binding.renderViews.first;
  // La captura propia de integration_test no existe en Windows ni en Linux.
  // ignore: invalid_use_of_protected_member
  final capa = pantalla.layer! as OffsetLayer;
  final imagen = await capa.toImage(
    Offset.zero & pantalla.flutterView.physicalSize,
  );
  final png = await imagen.toByteData(format: ImageByteFormat.png);
  return base64Encode(png!.buffer.asUint8List());
}
