import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/cotizador/cotizacion.dart';
import 'package:sicam/cotizador/cotizar.dart' show Piezas;
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/entregas/entrega.dart';
import 'package:sicam/entregas/registrar.dart';
import 'package:sicam/estilo.dart';

Folio _folio(Map<String, num?> falta) => Folio({
  'id': 'SIC801',
  'folio': 'SIC801',
  'estatus': 'Pendiente',
  'empresa': 'GRUPO DEMO',
  'partidas': [
    for (final MapEntry(:key, :value) in falta.entries)
      {
        'id': key,
        'descripcion': key.toUpperCase(),
        'falta': value,
        'pendiente': value != 0,
      },
  ],
  'entregas': <Object>[],
});

void main() {
  test('ENT-3: las fotos son de la cámara, si no se compila otra cosa', () {
    expect(fuenteDeFotos, ImageSource.camera);
  });

  test('ENT-3: la fecha se lee como en las hojas', () {
    expect(fechaYHora(DateTime(2027, 1, 8, 9, 5)), '08-ene-27, 09:05');
  });

  test('ENT-2: pide al menos un producto y cuántas piezas', () {
    final entrega = Entrega()..piezas.addAll({'pala': 4, 'flete': null});
    expect(entrega.faltaProductos, isNull);
    expect(Entrega().faltaProductos, 'Elige al menos un producto');
    entrega.piezas['pala'] = 0;
    expect(entrega.faltaProductos, 'Escribe cuántas piezas');
  });

  test('ENT-2: si lo pendiente cambia, no queda más de lo que falta', () {
    final entrega = Entrega()
      ..piezas.addAll({'pala': 3, 'disco': 2, 'flete': null, 'cal': null});
    expect(
      entrega.ajustar(
        _folio({'pala': 4, 'disco': 2, 'flete': null, 'cal': null}),
      ),
      isFalse,
    );
    expect(
      entrega.ajustar(_folio({'pala': 1, 'disco': 0, 'flete': null, 'cal': 5})),
      isTrue,
    );
    expect(entrega.piezas, {'pala': 1, 'flete': null, 'cal': 5});
  });

  test('ENT-3: lo capturado vuelve igual del equipo', () async {
    final base = BaseLocal(NativeDatabase.memory());
    addTearDown(base.close);
    final foto = Uint8List.fromList([1, 2, 3]);
    final entrega = Entrega()
      ..paso = 2
      ..tomando = 1
      ..recibe = 'SR. RECIBE'
      ..telefono = '55'
      ..comentarios = 'ñ'
      ..fecha = DateTime.utc(2026, 12, 30)
      ..piezas.addAll({'pala': 2.5, 'flete': null})
      ..firma.add([const Offset(1, 2), const Offset(3.5, 4)]);
    await base.guardarBorrador('yo', Entrega.datos, entrega.borrador());
    await base.guardarBorrador('yo', entrega.parteDeFoto(0), foto);
    await base.guardarBorrador('otro', Entrega.datos, utf8.encode('x'));

    final vuelta = Entrega.deBorrador(await base.leerBorrador('yo'));
    expect(vuelta.borrador(), entrega.borrador());
    expect(vuelta.fotos, [foto, null, null, null, null]);
    expect(vuelta.firmada, isTrue);
    expect(vuelta.conFotos, isFalse);

    await base.quitarBorrador('yo');
    expect(await base.leerBorrador('yo'), isEmpty);
    expect(await base.leerBorrador('otro'), hasLength(1));
  });

  test('ENT-3: la clave se escribe igual que en la base', () {
    expect(
      nuevaClave(),
      matches(r'^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$'),
    );
  });

  test('ENT-3: un toque suelto no es una firma', () {
    expect((Entrega()..firma.add([Offset.zero])).firmada, isFalse);
  });

  testWidgets('ENT-3: la firma queda como imagen', (tester) async {
    final entrega = Entrega()
      ..firma.add([const Offset(10, 10), const Offset(200, 100)]);
    final png = await tester.runAsync(entrega.imagenDeFirma);
    expect(png!.sublist(1, 4), utf8.encode('PNG'));
    expect(await tester.runAsync(entrega.imagenDeFirma), png);
  });

  group('En la pantalla', () {
    late BaseLocal base;
    late Map<String, dynamic> servidor;
    late Copia copia;

    Map<String, dynamic> datos(num falta) => {
      'huella': '$falta',
      'folios': [
        {
          'id': 'f1',
          'folio': 'SIC801',
          'estatus': 'Pendiente',
          'empresa': 'GRUPO DEMO',
          'partidas': [
            {
              'id': 'pala',
              'descripcion': 'PALA',
              'falta': falta,
              'pendiente': true,
            },
          ],
          'entregas': <Object>[],
        },
      ],
    };

    Entrega llena() => Entrega()
      ..paso = 3
      ..piezas['pala'] = 3
      ..recibe = 'SR. RECIBE'
      ..telefono = '55'
      ..firma.add([const Offset(1, 2), const Offset(3, 4)]);

    /// Abre la captura con [borrador] en el equipo.
    Future<void> abrir(WidgetTester tester, Entrega borrador) async {
      base = _BaseLenta(NativeDatabase.memory());
      await base.guardarBorrador('yo-f1', Entrega.datos, borrador.borrador());
      for (final i in [0, 1]) {
        await base.guardarBorrador(
          'yo-f1',
          borrador.parteDeFoto(i),
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
          ),
        );
      }
      copia = Copia(
        usuario: 'yo',
        base: base,
        pedir: (_) async => servidor,
        subir: (_, _) async => throw TimeoutException(''),
      );
      await copia.actualizar();
      await tester.pumpWidget(
        MaterialApp(
          theme: estiloDeCelular,
          builder: conMedidas,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute<void>(
                    builder: (_) => Registrar(copia, copia.folios!.first),
                  ),
                ),
                child: const Text('ABRIR'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('ABRIR'));
      await tester.pumpAndSettle();
    }

    /// Dibujar la firma y el PDF pide tiempo real.
    Future<void> guardar(WidgetTester tester) async {
      await tester.tap(find.text('Guardar entrega'));
      await tester.pump();
      final limite = DateTime.now().add(const Duration(seconds: 10));
      while (find.text('Guardando…').evaluate().isNotEmpty &&
          DateTime.now().isBefore(limite)) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
    }

    Future<void> cerrar(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      copia.dispose();
      await base.close();
    }

    testWidgets(
      'ENT-4, ENT-7: guarda sin señal, descuenta y ofrece el comprobante',
      (tester) async {
        servidor = datos(4);
        await abrir(tester, llena());
        await guardar(tester);
        expect(find.text('Entrega guardada'), findsOneWidget);
        expect(find.text('Se envía sola al volver la señal'), findsOneWidget);
        expect(find.text('SIC801 Comprobante 1.pdf'), findsOneWidget);
        final envio = copia.porEnviar.single;
        expect(envio.datos['folio'], 'SIC801');
        final archivos = await base.leerBorrador(envio.clave);
        expect(archivos, hasLength(4));
        final pdf = archivos.keys.singleWhere((ruta) => ruta.endsWith('.pdf'));
        expect(utf8.decode(archivos[pdf]!.sublist(0, 5)), '%PDF-');
        expect(copia.folios!.first.pendientes.single.falta, 1);
        expect(await base.leerBorrador('yo-f1'), isEmpty);
        await tester.tap(find.text('Más entregas'));
        await tester.pumpAndSettle();
        expect(find.text('ABRIR'), findsOneWidget);
        await cerrar(tester);
      },
    );

    testWidgets(
      'ENT-3: si no se puede guardar lo dice y conserva lo capturado',
      (tester) async {
        servidor = datos(4);
        await abrir(tester, llena());
        await base.customStatement('drop table envios');
        await guardar(tester);
        expect(
          find.text('No se pudo guardar en este equipo. Intenta de nuevo.'),
          findsOneWidget,
        );
        expect(find.text('Guardar entrega'), findsOneWidget);
        expect(await base.leerBorrador('yo-f1'), hasLength(3));
        await cerrar(tester);
      },
    );

    testWidgets('ENT-2: si lo pendiente baja o se cancela, lo dice', (
      tester,
    ) async {
      servidor = datos(4);
      await abrir(tester, llena());
      servidor = datos(2);
      await copia.actualizar();
      await tester.pumpAndSettle();
      expect(
        find.text('Cambió lo pendiente. Revisa los productos.'),
        findsOneWidget,
      );
      expect(
        find.byWidgetPredicate((w) => w is Piezas && w.valor == 2),
        findsOneWidget,
      );

      servidor = {'huella': 'x', 'folios': <Object>[]};
      await copia.actualizar();
      await tester.pumpAndSettle();
      expect(find.text('Este folio ya no está pendiente.'), findsOneWidget);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Elige al menos un producto'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('ENT-3: al verse una foto ya se puede tomar la que sigue', (
      tester,
    ) async {
      final camara = ImagePickerPlatform.instance;
      ImagePickerPlatform.instance = _FotoPerdida();
      addTearDown(() => ImagePickerPlatform.instance = camara);
      servidor = datos(4);
      await abrir(tester, llena()..paso = 2);
      final lenta = (base as _BaseLenta)..espera = Completer();
      await tester.scrollUntilVisible(
        find.text('Foto 3'),
        100,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Foto 3'));
      await tester.pump(const Duration(milliseconds: 100));
      // Algo más redibuja la pantalla mientras se guarda.
      servidor = datos(3);
      await copia.actualizar();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Foto 3'), findsOneWidget);
      lenta.espera!.complete();
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Foto 3 tomada'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('ENT-3: sin las fotos 1 y 2 no avanza; una quitada no vuelve', (
      tester,
    ) async {
      final camara = ImagePickerPlatform.instance;
      ImagePickerPlatform.instance = _FotoPerdida();
      addTearDown(() => ImagePickerPlatform.instance = camara);
      servidor = datos(4);
      final entrega = llena()..paso = 2;
      await abrir(tester, entrega);
      expect(find.text('2 de 2'), findsOneWidget);
      expect(find.text('0 de 3'), findsOneWidget);

      await tester.tap(find.byTooltip('Quitar Foto 2'));
      await tester.pumpAndSettle();
      expect(
        await base.leerBorrador('yo-f1'),
        isNot(contains(entrega.parteDeFoto(1))),
      );
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('1 de 2'), findsOneWidget);
      expect(find.text('Las fotos 1 y 2 son obligatorias'), findsOneWidget);

      await tester.tap(find.textContaining('Foto 2'));
      await tester.pumpAndSettle();
      expect(find.text('Las fotos 1 y 2 son obligatorias'), findsNothing);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Guardar entrega'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('ENT-3: recupera la foto si Android cerró la app', (
      tester,
    ) async {
      final camara = ImagePickerPlatform.instance;
      final fingida = _FotoPerdida();
      ImagePickerPlatform.instance = fingida;
      addTearDown(() => ImagePickerPlatform.instance = camara);
      tester.view
        ..physicalSize = const Size(400, 1200)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      servidor = datos(4);
      final entrega = llena()
        ..paso = 2
        ..tomando = 2;
      await tester.runAsync(() => abrir(tester, entrega));
      await tester.pumpAndSettle();
      expect(find.bySemanticsLabel('Foto 3 tomada'), findsOneWidget);
      expect(
        await base.leerBorrador('yo-f1'),
        contains(entrega.parteDeFoto(2)),
      );
      await cerrar(tester);
    });
  });
}

/// Con [espera], tarda en guardar.
class _BaseLenta extends BaseLocal {
  _BaseLenta(super.base);

  Completer<void>? espera;

  @override
  Future<void> guardarBorrador(
    String clave,
    String parte,
    Uint8List contenido,
  ) async {
    if (parte != Entrega.datos) await espera?.future;
    await super.guardarBorrador(clave, parte, contenido);
  }
}

class _FotoPerdida extends ImagePickerPlatform {
  @override
  Future<XFile?> getImageFromSource({
    required ImageSource source,
    ImagePickerOptions options = const ImagePickerOptions(),
  }) async => (await getLostData()).file;

  @override
  Future<LostDataResponse> getLostData() async {
    final foto = XFile.fromData(
      base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
      ),
    );
    return LostDataResponse(file: foto, files: [foto]);
  }
}
