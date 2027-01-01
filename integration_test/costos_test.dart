import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart' show TextField;
import 'package:sicam/cotizador/campos.dart' show CampoNumero;
import 'package:sicam/cotizador/cotizacion.dart' show nuevaClave;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

/// Los costos de SIC805 con ese proveedor, del más viejo al más nuevo.
Future<List<num>> _costos(String proveedor) async => [
  for (final c
      in await Supabase.instance.client
          .from('costos')
          .select(
            'unitario_sin_iva, proveedores!inner(), partidas!inner(folios!inner())',
          )
          .eq('proveedores.nombre', proveedor)
          .eq('partidas.folios.folio', 'SIC805')
          .order('registrado_en', ascending: true))
    c['unitario_sin_iva'] as num,
];

Future<void> _escribir(
  WidgetTester tester,
  String costo,
  String proveedor,
) async {
  await tester.enterText(
    find.descendant(
      of: find.byType(CampoNumero),
      matching: find.byType(TextField),
    ),
    costo,
  );
  await tester.enterText(campo('Proveedor'), proveedor);
  await tester.pumpAndSettle();
}

/// Todo lo que se ha guardado del rotomartillo de SIC805, del más viejo al más nuevo.
Future<List<num?>> _historial() async => [
  for (final c
      in await Supabase.instance.client
          .from('costos')
          .select('unitario_sin_iva')
          .eq('partida_id', await _rotomartillo())
          .order('registrado_en', ascending: true))
    c['unitario_sin_iva'] as num?,
];

Future<String> _rotomartillo() async =>
    (await Supabase.instance.client
            .from('partidas_estado')
            .select('partida_id')
            .like('descripcion', 'ROTOMARTILLO%')
            .single())['partida_id']
        as String;

void main() {
  prueba(
    'CIE-3: recorre los productos con flechas, guarda uno y lo deshace con '
    'el teclado',
    (tester) async {
      await tester.binding.setSurfaceSize(escritorio);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await entrar(tester, 'vendedor');
      await esperar(tester, enMenu('Costos'));
      await tocar(tester, enMenu('Costos'));
      await filaDe(tester, 'SIC805');
      await esperarQueSeVaya(tester, find.textContaining('Actualizando'));
      // Arriba y abajo recorren los folios; a la derecha, sus productos.
      const abajo = LogicalKeyboardKey.arrowDown;
      const arriba = LogicalKeyboardKey.arrowUp;
      final enRoto = find.text('SIC805 · 1 pieza');
      final enRevolvedora = find.text('SIC805 · 2 piezas');
      await tocarFila(tester, 'SIC805');
      await teclear(tester, abajo);
      expect(find.textContaining('SIC805 · '), findsNothing);
      await teclear(tester, arriba);
      expect(find.textContaining('SIC805 · '), findsOneWidget);
      await teclear(tester, LogicalKeyboardKey.arrowRight);
      await teclear(tester, arriba);
      await teclear(tester, abajo);
      expect(enRevolvedora, findsOneWidget);
      await teclear(tester, arriba);
      expect(enRoto, findsOneWidget);

      // Lo escrito en cada uno se conserva, y se puede deshacer.
      await _escribir(tester, '70', 'PROVEEDOR UNO');
      await teclear(tester, abajo);
      await _escribir(tester, '80', 'PROVEEDOR DOS');
      await teclear(tester, arriba);
      expect(enRoto, findsOneWidget);
      await esperar(tester, find.text(r'$11.20'));
      await teclear(tester, abajo);
      await esperar(tester, find.text(r'$12.80'));
      await deshacer(tester);
      await esperarQueSeVaya(tester, find.text('PROVEEDOR DOS'));
      await rehacer(tester);
      await esperar(tester, find.text('PROVEEDOR DOS'));
      await teclear(tester, arriba);

      // Al guardar pasa al siguiente. Deshacer lo regresa sin costo, con lo que se había escrito.
      await tocar(tester, find.text('Guardar'));
      await esperar(tester, enRevolvedora);
      expect(enRoto, findsNothing);
      await esperarQueSeEnvie(tester);
      await deshacer(tester);
      await esperar(tester, find.textContaining('Cambio deshecho · Costo de'));
      await esperar(tester, enRoto);
      await esperar(tester, find.text(r'$11.20'));
      await esperarQueSeEnvie(tester);
      // Nada se borra: queda como un cambio más.
      expect(await _historial(), [70, null]);

      await rehacer(tester);
      await esperar(tester, enRevolvedora);
      await esperarQueSeEnvie(tester);
      await deshacer(tester);
      await esperar(tester, enRoto);
      await esperarQueSeEnvie(tester);
      expect(await _historial(), [70, null, 70, null]);

      // Escape regresa: primero cierra el detalle y luego va a Inicio.
      await teclear(tester, LogicalKeyboardKey.escape);
      expect(find.text('Guardar'), findsNothing);
      await filaDe(tester, 'SIC805');
      await teclear(tester, LogicalKeyboardKey.escape);
      await esperar(tester, find.text('Últimos folios'));
    },
  );

  prueba('CIE-3: el operador registra costos sin señal y sin ver precios', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'operador');
    await irA(tester, 'Registrar costos');
    // Los productos van juntos por folio, y se captura al tocar uno.
    await bajarA(tester, find.text('SIC805 · GRUPO DEMO'));
    await esperarQueSeVaya(tester, find.textContaining('Actualizando'));

    sinSenal = true;
    // SIC803 ya tiene su costo, y SIC802 no se ha entregado.
    expect(find.textContaining('SIC803'), findsNothing);
    expect(find.textContaining('SIC802'), findsNothing);
    expect(find.textContaining('ROTOMARTILLO'), findsOneWidget);
    // Solo se ve el producto que se busca.
    await buscar(tester, 'revolvedora');
    expect(find.textContaining('ROTOMARTILLO'), findsNothing);
    await tocar(tester, find.textContaining('REVOLVEDORA'));
    expect(find.text('SIC805 · 2 piezas'), findsOneWidget);

    // Si falta algo, lo marca.
    await tocar(tester, find.text('Guardar'));
    expect(find.text('Escribe el costo'), findsOneWidget);
    expect(find.text('Escribe el proveedor'), findsOneWidget);

    // Lo escrito sigue ahí al salir y volver.
    await _escribir(tester, '1000.5', 'ferre');
    await volver(tester);
    await buscar(tester, '');
    await tocar(tester, find.textContaining('REVOLVEDORA'));
    expect(find.text(r'$160.08'), findsOneWidget); // IVA por pieza
    expect(find.text(r'$1,160.58'), findsOneWidget); // Con IVA
    expect(find.text(r'$2,321.16'), findsOneWidget); // Por 2 piezas
    // Se vende en 2500, 5000 las dos: nunca se ve.
    expect(find.textContaining(RegExp('2,?500|5,?000')), findsNothing);
    expect(
      find.textContaining(RegExp('precio|utilidad', caseSensitive: false)),
      findsNothing,
    );
    await tocar(tester, campo('Proveedor'));
    await tocar(tester, find.text('FERRETERÍA FICTICIA'));
    await tocar(tester, find.text('Guardar'));

    // Ya no falta, y está por enviar.
    await esperar(tester, find.text('Costo guardado'));
    expect(find.textContaining('REVOLVEDORA'), findsNothing);
    // Se equivocó: lo corrige.
    await tocar(tester, find.text('Corregir'));
    expect(find.text(r'$1,160.58'), findsOneWidget);
    await _escribir(tester, '900', 'CASA DE PRUEBA');
    await tocar(tester, find.text('Guardar'));
    // El aviso queda encima unos segundos.
    await esperarQueSeVaya(tester, find.text('Costo guardado'));
    await esperar(tester, find.text('2 por enviar'));
    await tocar(tester, find.text('2 por enviar'));
    expect(find.text('SIC805 · Costo'), findsNWidgets(2));
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();

    // Vuelve la señal: se envía solo, y se conservan los dos.
    sinSenal = false;
    await esperarQueSeEnvie(tester);
    expect(await _costos('FERRETERÍA FICTICIA'), [1000.5]);
    expect(await _costos('CASA DE PRUEBA'), [900]);
    await esperarQueSeVaya(tester, find.textContaining('Sin señal'));
    expect(find.textContaining('ROTOMARTILLO'), findsOneWidget);
    expect(find.textContaining('REVOLVEDORA'), findsNothing);
  });

  prueba('CIE-3: el vendedor registra un costo en escritorio', (tester) async {
    await tester.binding.setSurfaceSize(escritorio);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, enMenu('Costos'));
    await tocar(tester, enMenu('Costos'));
    await filaDe(tester, 'SIC801');
    await esperarQueSeVaya(tester, find.textContaining('Actualizando'));
    expect(find.text('Guardar'), findsNothing); // Nada abierto al entrar.
    await tocarFila(tester, 'SIC801');
    // Se captura ahí mismo, sin salir de la tabla. El flete no tiene piezas.
    expect(find.text('Guardar'), findsOneWidget);
    expect(find.text('Total costo'), findsNothing);
    await tocarFila(tester, 'SIC805');
    await tocar(tester, find.textContaining('ROTOMARTILLO').first);
    await _escribir(tester, '300', 'RENTAS DE PRUEBA');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.text('Costo guardado'));
    await esperarQueSeEnvie(tester);
    expect(await _costos('RENTAS DE PRUEBA'), [300]);

    // Otra persona lo corrige: deshacer el de aquí no lo pisa, y lo dice.
    final base = Supabase.instance.client;
    await base.rpc<void>(
      'guardar_costo',
      params: {
        'clave': nuevaClave(),
        'datos': {
          'folio': 'SIC805',
          'partida': await _rotomartillo(),
          'fecha': DateTime.now().toUtc().toIso8601String(),
          'proveedor': 'OTRA PERSONA',
          'unitario': 350,
        },
      },
    );
    await deshacer(tester);
    await esperar(tester, find.textContaining('el costo cambió después'));
    await esperarQueSeEnvie(tester);
    expect((await _historial()).last, 350);
    await tocar(tester, enMenu('Inicio'));
  });
}
