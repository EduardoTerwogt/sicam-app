import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/cotizador/campos.dart' show CampoNumero;
import 'package:sicam/cotizador/cotizacion.dart' show nuevaClave;
import 'package:sicam/cotizador/folios.dart' show DetalleFolio;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

Finder _numero(String nombre) => find.descendant(
  of: find.byWidgetPredicate((w) => w is CampoNumero && w.etiqueta == nombre),
  matching: find.byType(EditableText),
);

Future<void> _escribir(WidgetTester tester, Finder donde, String texto) async {
  await tester.enterText(donde, texto);
  await tester.pumpAndSettle();
}

/// Entrega unas palas desde otro equipo: esta app no sabe que pasó.
Future<void> _entregarPalas(String folio, int cuantas) async {
  final base = Supabase.instance.client;
  final [pala] = await base
      .from('partidas_estado')
      .select('partida_id, folios!inner()')
      .eq('folios.folio', folio)
      .eq('descripcion', 'PALA CUADRADA');
  final clave = nuevaClave();
  final huella = clave.replaceAll('-', '');
  final archivos = [
    'firma-$huella.png',
    for (final foto in [1, 2]) 'foto$foto-$huella.jpg',
  ];
  for (final archivo in archivos) {
    await base.storage
        .from('archivos')
        .uploadBinary(
          '$folio/entrega-$clave/$archivo',
          Uint8List.fromList([1]),
          fileOptions: FileOptions(
            contentType: archivo.endsWith('png') ? 'image/png' : 'image/jpeg',
          ),
        );
  }
  await base.rpc<void>(
    'guardar_entrega',
    params: {
      'clave': clave,
      'datos': {
        'folio': folio,
        'recibe': 'SR. RECIBE',
        'telefono': '5500000009',
        'fecha': DateTime.now().toUtc().toIso8601String(),
        'partidas': [
          {'id': pala['partida_id'], 'cantidad': cuantas},
        ],
        'archivos': archivos,
      },
    },
  );
}

void main() {
  prueba(
    'COT-7 COT-8: modifica un folio con una entrega, y regresa a la versión anterior',
    (tester) async {
      await tester.binding.setSurfaceSize(escritorio);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await entrar(tester, 'vendedor');
      await esperar(tester, enMenu('Folios'));
      final folio = await folioNuevo();
      await _entregarPalas(folio, 4);
      await tocar(tester, enMenu('Folios'));
      await tocarFila(tester, folio);
      final modificar = find.text('Modificar');
      await esperar(tester, modificar);

      // Sin señal no se abre.
      sinSenal = true;
      await tocar(tester, modificar);
      await esperar(tester, find.text('Modificar necesita señal'));
      sinSenal = false;
      await tocar(tester, modificar);
      await esperar(tester, find.text('Modificar $folio'));

      // Lo entregado va aparte y cerrado; de las palas solo cambian las que faltan, no su precio.
      expect(find.text('Por entregar · 2'), findsOneWidget);
      expect(_numero('Precio unitario'), findsOneWidget);
      expect(find.text('PALA CUADRADA'), findsOneWidget);
      await tocar(tester, find.textContaining('Ya entregado'));
      expect(find.text('PALA CUADRADA'), findsNWidgets(2));
      expect(_numero('Precio unitario'), findsOneWidget);
      // Cambia la empresa: no se puede.
      await tester.tap(campo('Empresa'), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(find.text('TALLER MODELO'), findsNothing);

      final guardar = find.text('Guardar versión 2');
      await tocar(tester, guardar);
      expect(find.text('No hay cambios por guardar'), findsOneWidget);

      // Salir descarta, y se puede deshacer.
      await _escribir(tester, _numero('Cantidad').last, '6');
      expect(find.text(r'$3,000.00'), findsWidgets);
      await tocar(tester, enMenu('Inicio')); // También por el menú.
      await esperar(tester, find.text('Cambios descartados'));
      await tocar(tester, find.text('Deshacer'));
      await esperar(tester, guardar);
      expect(find.text(r'$3,000.00'), findsWidgets);

      await tester.tap(guardar);
      await esperar(tester, find.text('$folio actualizado'));
      await tocar(tester, find.text('Ver folio'));
      await esperar(tester, find.text('Versión 2'));
      Finder total(String cuanto) => find.descendant(
        of: find.byType(DetalleFolio),
        matching: find.text(cuanto),
      );
      await esperar(tester, total(r'$3,000.00').last);

      await tocar(tester, find.text('Usar esta'));
      await esperar(tester, find.text('Versión 1 en uso'));
      await esperarQueSeVaya(tester, total(r'$3,000.00'));
      expect(total(r'$2,600.00'), findsWidgets);
      await tocar(tester, find.text('Deshacer'));
      await esperar(
        tester,
        find.text('Cambio deshecho · Versión en uso de $folio'),
      );
      await esperarQueSeVaya(tester, total(r'$2,600.00'));
      expect(total(r'$3,000.00'), findsWidgets);
      await tocar(tester, enMenu('Inicio'));
    },
  );

  prueba(
    'COT-7 COT-8: en el celular quita un producto, y el operador ve solo lo vigente',
    (tester) async {
      await tester.binding.setSurfaceSize(celular);
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await entrar(tester, 'vendedor');
      await esperar(tester, botonDeNueva);
      final folio = await folioNuevo();
      await irA(tester, 'Folios');
      await esperar(tester, find.textContaining(folio));
      await tocar(tester, find.textContaining(folio));
      await esperar(tester, find.text('Modificar'));
      await tocar(tester, find.text('Modificar'));

      // Empieza en los productos, sin la barra de módulos.
      await esperar(tester, find.text('Agregar producto o nota'));
      expect(find.byIcon(Icons.home_outlined), findsNothing);
      await tocar(tester, find.text('CEMENTO GRIS 50 KG'));
      await tocar(tester, find.text('Quitar'));
      await tocar(tester, find.text('PALA CUADRADA'));
      await _escribir(tester, _numero('Cantidad'), '12');
      await tocar(tester, find.text('Siguiente'));
      await tocar(tester, find.text('Siguiente'));
      expect(find.text(r'$2,160.00'), findsWidgets);
      await tester.tap(find.text('Guardar versión 2'));
      await esperar(tester, find.text('$folio actualizado'));
      await tocar(tester, find.text('Ver folio'));
      await esperar(tester, find.text('Usar esta'));

      // Ya se entregaron más palas que las de la versión 1.
      await _entregarPalas(folio, 11);
      await tocar(tester, find.text('Usar esta'));
      await esperar(
        tester,
        find.text('La versión 1 cambia algo ya entregado: PALA CUADRADA'),
      );
      await volver(tester);
      await salir(tester);

      await entrar(tester, 'operador');
      await irA(tester, 'Entregas pendientes');
      await esperar(tester, find.textContaining(folio));
      await tocar(tester, find.textContaining(folio));
      await esperar(tester, find.textContaining('PALA CUADRADA').first);
      expect(find.text('CEMENTO GRIS 50 KG'), findsNothing);
      expect(find.textContaining(r'$'), findsNothing);
      await volver(tester);
      await salir(tester);
    },
  );
}
