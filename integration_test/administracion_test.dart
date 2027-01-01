import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sicam/administracion/acceso.dart' show quienEntro;
import 'package:sicam/archivos.dart';
import 'package:sicam/cotizador/cotizacion.dart' show nuevaClave;
import 'package:sicam/entregas/copia.dart' show baseLocal;
import 'package:sicam/entregas/envio.dart';
import 'package:sicam/recientes.dart' show seGuardo;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'apoyo.dart';

Finder _renglon(String titulo) => find.widgetWithText(ListTile, titulo);

void main() {
  prueba('ADM-1: da de alta un usuario, entra, lo desactiva y deja de entrar', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(escritorio);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await esperar(tester, enMenu('Usuarios'));
    await tocar(tester, enMenu('Usuarios'));
    await filaDe(tester, 'operador');

    await tocar(tester, find.text('Nuevo usuario'));
    await tocar(tester, find.text('Guardar'));
    expect(find.text('Escribe el usuario'), findsOneWidget);
    expect(find.text('Escribe la contraseña'), findsOneWidget);
    await tester.enterText(campo('Usuario'), ' Ayudante ');
    await tester.enterText(campo('Contraseña'), 'corta12');
    await tocar(tester, find.text('Guardar'));
    expect(find.text('La contraseña lleva 8 caracteres o más'), findsOneWidget);
    await tocar(tester, campo('Contraseña')); // "Guardar" le quitó el cursor.
    await tester.enterText(campo('Contraseña'), 'primera 1');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.text('Usuario guardado'));
    // Queda abierto, para revisarlo.
    await esperar(tester, campo('Contraseña nueva'));
    expect(find.text('Aún no entra'), findsOneWidget);

    // Le cambia la contraseña.
    await tester.enterText(campo('Contraseña nueva'), 'segunda 2');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.text('Contraseña guardada'));

    await salir(tester);
    await entrar(tester, 'ayudante', 'primera 1');
    await esperar(tester, find.text('Usuario o contraseña incorrectos'));
    await entrar(tester, 'ayudante', 'segunda 2');
    await esperar(tester, find.text('Entregas pendientes'));
    expect(botonDeNueva, findsNothing);
    await salir(tester);

    // Lo desactiva, se arrepiente y lo vuelve a desactivar.
    await entrar(tester, 'vendedor');
    await esperar(tester, enMenu('Usuarios'));
    await tocar(tester, enMenu('Usuarios'));
    await tocarFila(tester, 'ayudante');
    expect(find.text('Aún no entra'), findsNothing);
    await tocar(tester, find.text('Desactivar'));
    await esperar(tester, find.text('Activar'));
    await deshacer(tester);
    await esperar(tester, find.text('Desactivar'));
    await tocar(tester, find.text('Desactivar'));
    await esperar(tester, find.text('Activar'));

    // A sí mismo, no.
    await tocarFila(tester, 'vendedor');
    await tocar(tester, find.text('Desactivar'));
    await esperar(tester, find.text('No puedes desactivar tu propio usuario'));
    await tocar(tester, find.text('Operador').last);
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, find.text('No puedes quitarte el permiso total'));

    await salir(tester);
    await entrar(tester, 'ayudante', 'segunda 2');
    await esperar(tester, find.text('Usuario desactivado'));
  });

  prueba('ADM-1: con la app abierta, al desactivarlo sale', (tester) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await entrar(tester, 'vendedor');
    await irA(tester, 'Administración');
    await esperar(tester, find.text('Nuevo usuario'));
    await tocar(tester, find.text('Nuevo usuario'));
    await tester.enterText(campo('Usuario'), 'temporal');
    await tester.enterText(campo('Contraseña'), 'inventada');
    await tocar(tester, find.text('Guardar'));
    await esperar(tester, _renglon('temporal'));
    await salir(tester);
    await entrar(tester, 'temporal');
    await esperar(tester, find.text('Entregas pendientes'));
    final id = quienEntro();

    // Alguien lo desactiva desde otro equipo.
    final otro = SupabaseClient(
      const String.fromEnvironment('API_URL'),
      const String.fromEnvironment('PUBLISHABLE_KEY'),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(otro.dispose);
    await otro.auth.signInWithPassword(
      email: 'vendedor@sicam.internal',
      password: 'inventada',
    );
    await otro.rpc<void>(
      'cambiar_usuario',
      params: {'quien': id, 'activo': false},
    );
    seGuardo.value++; // Adelanta la revisión de cada 30 segundos.
    await esperar(tester, find.text('Usuario desactivado'));
  });

  prueba('ADM-1: ve un envío con error y lo reintenta', (tester) async {
    await tester.binding.setSurfaceSize(celular);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final folio = await folioPorEntregar(tester);
    final partida = await Supabase.instance.client
        .from('partidas')
        .select('id, folios!inner()')
        .eq('folios.folio', folio)
        .limit(1)
        .single();

    // Las fotos no llegaron al servidor.
    final clave = nuevaClave();
    final archivos = [
      for (final (parte, tipo) in [
        ('firma', 'png'),
        ('foto1', 'jpg'),
        ('foto2', 'jpg'),
      ])
        '$parte-${'0' * 32}.$tipo',
    ];
    final envio = Envio(
      clave: clave,
      funcion: 'guardar_entrega',
      datos: {
        'folio': folio,
        'fecha': DateTime.now().toUtc().toIso8601String(),
        'recibe': 'ARQ. MODELO',
        'telefono': '55',
        'comentarios': '',
        'partidas': [
          {'id': partida['id'], 'cantidad': 1},
        ],
        'archivos': archivos,
      },
    );
    await baseLocal.encolar(envio, de: quienEntro());
    await reabrirApp(tester);
    await esperar(tester, find.text('1 por enviar'));
    await tocar(tester, find.text('1 por enviar'));
    await esperar(tester, find.text('Faltan la firma o las fotos'));
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    await tocar(tester, find.byTooltip('Salir'));
    await tocar(tester, find.text('Salir'));

    // El vendedor lo ve en la computadora, con qué pasó y a quién.
    await tester.binding.setSurfaceSize(escritorio);
    await esperar(tester, campo('Usuario'));
    await entrar(tester, 'vendedor');
    await esperar(tester, enMenu('Envíos con error'));
    await tocar(tester, enMenu('Envíos con error'));
    await tocarFila(tester, '$folio · Entrega');
    expect(find.text('Faltan la firma o las fotos'), findsOneWidget);
    expect(find.text('operador'), findsOneWidget);
    await tocar(tester, find.text('Reintentar'));
    await esperar(tester, find.text('Reintento pedido'));

    // Ya están las fotos: el celular lo manda y se quita solo de la lista.
    for (final archivo in archivos) {
      await subirArchivo(rutaDeArchivo(folio, clave, archivo), Uint8List(1));
    }
    await salir(tester);
    await tester.binding.setSurfaceSize(celular);
    await tester.pumpAndSettle();
    await entrar(tester, 'operador');
    await esperar(tester, find.text('Entregas pendientes'));
    await esperarQueSeEnvie(tester);
    await salir(tester);
    await entrar(tester, 'vendedor');
    await irA(tester, 'Administración');
    await esperar(tester, _renglon('operador'));
    expect(find.text('$folio · Entrega'), findsNothing);
  });
}
