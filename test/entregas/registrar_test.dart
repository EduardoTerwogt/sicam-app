import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sicam/cotizador/cotizacion.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/cotizador/guardar.dart';
import 'package:sicam/entregas/entrega.dart';
import 'package:sicam/entregas/registrar.dart';
import 'package:sicam/estilo.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Folio _folio(Map<String, num?> falta, {List<String> entregas = const []}) =>
    Folio({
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
      'entregas': [
        for (final id in entregas) <String, dynamic>{'id': id},
      ],
    });

void main() {
  test('ENT-3: la fecha se lee como en las hojas', () {
    expect(fechaYHora(DateTime(2027, 1, 8, 9, 5)), '08-ene-27, 09:05');
  });

  test('ENT-2: entregar todo toma lo pendiente, con o sin cantidad', () {
    final entrega = Entrega()
      ..entregarTodo(_folio({'pala': 4, 'flete': null, 'disco': 0}));
    expect(entrega.piezas, {'pala': 4, 'flete': null});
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
    expect(vuelta.fotos, [foto, null, null]);
    expect(vuelta.firmada, isTrue);
    expect(vuelta.conFotos, isFalse);

    await base.quitarBorrador('yo');
    expect(await base.leerBorrador('yo'), isEmpty);
    expect(await base.leerBorrador('otro'), hasLength(1));
  });

  test('ENT-3: reconoce una entrega que sí llegó al servidor', () {
    const id = '0f1e2d3c-4b5a-6978-8796-a5b4c3d2e1f0';
    expect(_folio({'pala': 1}, entregas: [id]).entregas, {id});
    // Escrita igual que en la base, para poder compararlas.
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
    String? aviso;

    setUpAll(() async {
      SharedPreferences.setMockInitialValues({});
      await Supabase.initialize(url: 'http://localhost', publishableKey: 'x');
    });

    Map<String, dynamic> datos(num falta, {List<String> entregas = const []}) =>
        {
          'huella': '$falta$entregas',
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
              'entregas': [
                for (final id in entregas) <String, dynamic>{'id': id},
              ],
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
    Future<void> abrir(
      WidgetTester tester,
      Entrega borrador, {
      Future<void> Function(String, Entrega)? guardar,
    }) async {
      aviso = null;
      base = BaseLocal(NativeDatabase.memory());
      await base.guardarBorrador('null-f1', Entrega.datos, borrador.borrador());
      for (final i in [0, 1]) {
        await base.guardarBorrador(
          'null-f1',
          borrador.parteDeFoto(i),
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==',
          ),
        );
      }
      copia = Copia(base: base, pedir: (_) async => servidor);
      await copia.actualizar();
      await tester.pumpWidget(
        MaterialApp(
          theme: estilo,
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () async => aviso = await Navigator.push<String>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => Registrar(
                      copia,
                      copia.folios!.first,
                      guardar: guardar ?? (_, _) async {},
                    ),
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

    Future<void> cerrar(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      copia.dispose();
      await base.close();
    }

    /// Dibujar la firma y leer la letra del PDF pide tiempo real.
    Future<void> guardarEntrega(WidgetTester tester) async {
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

    testWidgets('ENT-2, ENT-4: al guardar descuenta y ofrece el comprobante', (
      tester,
    ) async {
      servidor = datos(4);
      Uint8List? enviado;
      await abrir(
        tester,
        llena(),
        guardar: (_, entrega) async => enviado = entrega.comprobante,
      );
      await guardarEntrega(tester);
      expect(find.text('Entrega guardada'), findsOneWidget);
      expect(find.text('SIC801 Comprobante 1.pdf'), findsOneWidget);
      expect(utf8.decode(enviado!.sublist(0, 5)), '%PDF-');
      expect(copia.folios!.first.pendientes.single.falta, 1);
      expect(await base.leerBorrador('null-f1'), isEmpty);
      await tester.tap(find.text('Más entregas'));
      await tester.pumpAndSettle();
      expect(find.text('ABRIR'), findsOneWidget);
      await cerrar(tester);
    });

    testWidgets('ENT-4: reintentar envía el mismo comprobante', (tester) async {
      servidor = datos(4);
      final enviados = <(DateTime, Uint8List)>[];
      await abrir(
        tester,
        llena(),
        guardar: (_, entrega) async {
          enviados.add((entrega.fecha!, entrega.comprobante!));
          if (enviados.length == 1) throw const NoGuardado('Sin conexión.');
        },
      );
      await guardarEntrega(tester);
      await guardarEntrega(tester);
      expect(find.text('Entrega guardada'), findsOneWidget);
      expect(enviados.last, enviados.first);
      await cerrar(tester);
    });

    testWidgets('ENT-3: si falla lo dice y conserva lo capturado', (
      tester,
    ) async {
      servidor = datos(4);
      await abrir(
        tester,
        llena(),
        guardar: (_, _) async => throw const NoGuardado('Sin conexión.'),
      );
      await guardarEntrega(tester);
      expect(find.text('Sin conexión.'), findsOneWidget);
      expect(find.text('Guardar entrega'), findsOneWidget);
      expect(await base.leerBorrador('null-f1'), hasLength(3));
      await cerrar(tester);
    });

    testWidgets('ENT-3: avisa si una entrega sin respuesta sí había llegado', (
      tester,
    ) async {
      final igual = llena();
      igual.fotos
        ..[0] = null
        ..[1] = null;
      servidor = datos(1, entregas: [igual.clave]);
      await abrir(tester, igual); // Nunca se anotó como enviada: pudo cambiar.
      expect(aviso, 'Ya se había guardado, sin tus últimos cambios');
      expect(await base.leerBorrador('null-f1'), isEmpty);
      await cerrar(tester);
    });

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
      expect(find.text('Completo'), findsOneWidget);

      servidor = {'huella': 'x', 'folios': <Object>[]};
      await copia.actualizar();
      await tester.pumpAndSettle();
      expect(find.text('Este folio ya no está pendiente.'), findsOneWidget);
      await tester.tap(find.text('Siguiente'));
      await tester.pumpAndSettle();
      expect(find.text('Elige al menos un producto'), findsOneWidget);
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
      expect(find.bySemanticsLabel('Foto opcional tomada'), findsOneWidget);
      expect(
        await base.leerBorrador('null-f1'),
        contains(entrega.parteDeFoto(2)),
      );
      await cerrar(tester);
    });
  });
}

class _FotoPerdida extends ImagePickerPlatform {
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
