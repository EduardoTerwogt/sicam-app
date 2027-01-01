import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/cotizador/buscador.dart';
import 'package:sicam/cotizador/cotizacion.dart';
import 'package:sicam/cotizador/sin_senal.dart';
import 'package:sicam/entregas/copia.dart';
import 'package:sicam/entregas/envio.dart';
import 'package:sicam/entregas/por_enviar.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

Map<String, dynamic> _producto(String nombre, [int veces = 0]) => {
  'id': nombre,
  'nombre': nombre,
  'unitario': 10,
  'veces': veces,
  'otros': <Map<String, dynamic>>[],
};

final _catalogo = CatalogoLocal({
  'huella': 'h',
  'hasta': '2027-01-01T00:00:00Z',
  'productos': [
    _producto('PALA REDONDA', 2),
    _producto('PALA CUADRADA', 5),
    _producto('VARÍLLA 3/8'),
    _producto('VARILLA 1/2'),
    _producto('CEMENTO GRIS 50KG'),
  ],
  'empresas': [
    {
      'id': 'e1',
      'nombre': 'PEÑA SA',
      'otros': [
        {'id': 'e0', 'nombre': 'PENIA Y SOCIOS'},
      ],
      'iva_usual': false,
      'usada_en': '2026-12-01',
      'ultima': {'obra': 'o1', 'contacto': 'c1'},
      'obras': [
        {
          'id': 'o1',
          'nombre': 'BODEGA',
          'contactos': ['c1'],
        },
      ],
      'contactos': [
        {'id': 'c1', 'nombre': 'ANA', 'correo': null, 'telefono': '55'},
      ],
    },
    {
      'id': 'e2',
      'nombre': 'SIN USAR',
      'otros': <Map<String, dynamic>>[],
      'iva_usual': null,
      'usada_en': null,
      'ultima': {'obra': null, 'contacto': null},
      'obras': <Map<String, dynamic>>[],
      'contactos': <Map<String, dynamic>>[],
    },
  ],
});

List<Object?> _nombres(String texto, [Catalogo catalogo = .productos]) => [
  for (final f in _catalogo.buscar(catalogo, texto)) f['nombre'],
];

Envio _cotizacion(String clave, {String? folio}) => Envio(
  clave: clave,
  funcion: 'guardar_cotizacion',
  datos: {
    'folio': folio,
    'fecha': '2027-01-01T18:00:00Z',
    'total': 116,
    'empresa': {'id': null, 'nombre': 'PEÑA SA'},
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('COT-1: sin señal busca con errores, acentos y otro orden', () {
    expect(_nombres(''), hasLength(5));
    expect(_nombres('').first, 'PALA CUADRADA'); // La que más se cotiza.
    expect(_nombres('cuadrada pala').first, 'PALA CUADRADA');
    expect(_nombres('plaa redonda').first, 'PALA REDONDA');
    expect(_nombres('sementp').first, 'CEMENTO GRIS 50KG');
    expect(_nombres('varilla 3/8').first, 'VARÍLLA 3/8');
    expect(_nombres('50'), ['CEMENTO GRIS 50KG']);
    expect(_nombres('51'), isEmpty); // Los números no admiten errores.
    expect(_nombres('-'), isEmpty);
    final [exacta, otra] = _catalogo.buscar(.productos, 'varilla  3/8');
    expect((exacta['igual'], otra['igual']), (true, false));
  });

  test('COT-2: sin señal llena los datos del cliente', () {
    final [pena, sinUsar] = _catalogo.buscar(.empresas, '');
    expect((pena['obra'], pena['contacto']), ('BODEGA', 'ANA'));
    expect(sinUsar['obra'], isNull);
    expect(_nombres('pena', .empresas), ['PEÑA SA']);
    expect(_nombres('penia socios', .empresas), ['PEÑA SA']);
    expect(_catalogo.cliente('e0')!.ultimaObra, 'BODEGA');
    final cliente = _catalogo.cliente('e1')!;
    expect(cliente.ivaUsual, isFalse);
    expect((cliente.ultimaObra, cliente.ultimoContacto), ('BODEGA', 'ANA'));
    expect(cliente.obras.single.contactos, {'c1'});
    expect(_catalogo.cliente('otra'), isNull);
  });

  test('COT-9: la cola la manda una vez y dice su folio', () async {
    final base = BaseLocal(NativeDatabase.memory());
    addTearDown(base.close);
    var hayRed = false;
    final llegaron = <String>[];
    final avisos = <List<String>>[];
    final copia = Copia(
      usuario: 'yo',
      base: base,
      pedir: (_) async => throw const SocketException(''),
      reportar: (_, _) async {},
      registrar: (envio) async {
        if (!hayRed) throw const SocketException('');
        llegaron.add(envio.clave);
        return envio.datos['folio'] ?? 'SIC900';
      },
    )..alGenerar = avisos.add;
    addTearDown(copia.dispose);
    await pumpEventQueue();
    await copia.encolar(_cotizacion('a', folio: 'SIC808'));
    await copia.encolar(_cotizacion('b'));
    await pumpEventQueue();
    expect(copia.sinSenal, isTrue);
    expect(copia.porEnviar, hasLength(2));
    hayRed = true;
    await copia.enviar();
    expect(llegaron, ['a', 'b']);
    expect(avisos, [
      ['SIC808', 'SIC900'],
    ]);
    expect(await base.leerEnvios(), isEmpty);
  });

  test('COT-9: la que la base no acepta se puede corregir', () async {
    final base = BaseLocal(NativeDatabase.memory());
    addTearDown(base.close);
    final reportes = <String?>[];
    Copia abrir({bool cotiza = true}) => Copia(
      usuario: 'yo',
      cotiza: cotiza,
      base: base,
      pedir: (_) async => null,
      reportar: (_, motivo) async => reportes.add(motivo),
      registrar: (_) async =>
          throw const PostgrestException(message: 'Falta algo', code: 'P0001'),
    );
    final copia = abrir();
    addTearDown(copia.dispose);
    await pumpEventQueue();
    await copia.encolar(_cotizacion('a'));
    await pumpEventQueue();

    // Sin acceso total no se ve ni estorba, pero sigue guardada.
    final operador = abrir(cotiza: false);
    addTearDown(operador.dispose);
    await pumpEventQueue();
    expect(operador.porEnviar, isEmpty);
    expect(await base.leerEnvios(), hasLength(1));

    final envio = copia.porEnviar.single;
    expect(envio.error, 'Falta algo');
    expect(await copia.retirar(envio), isTrue);
    expect(copia.porEnviar, isEmpty);
    expect(await base.leerEnvios(), isEmpty);
    expect(reportes, ['Falta algo', null]);

    final captura = Cotizacion()
      ..elegirEmpresa('e1', 'PEÑA SA')
      ..agregar(Renglon(nombre: 'PALA', cantidad: 2, precio: 10));
    captura
      ..escribirContacto('ANA')
      ..telefono = '55';
    final otra = Cotizacion.porCorregir('a', {
      ...captura.aJson(),
      'folio': 'SIC808',
    });
    expect((otra.clave, otra.folio, otra.enviada), ('a', 'SIC808', false));
    expect(otra.faltaDatos ?? otra.faltaProductos, isNull);
    expect(otra.aJson(), captura.aJson());
  });

  test('COT-9: el catálogo solo lo lee quien lo bajó, y se borra', () async {
    final base = BaseLocal(NativeDatabase.memory());
    addTearDown(base.close);
    await base.guardarCatalogo('yo', {'huella': '1'});
    expect(await base.leerCatalogo('yo'), {'huella': '1'});
    expect(await base.leerCatalogo('otro'), isNull);
    await base.borrarCatalogo();
    expect(await base.leerCatalogo('yo'), isNull);
  });

  test('COT-9: en la lista se ve con folio o sin él, y su total', () {
    expect(tituloDe(_cotizacion('a', folio: 'SIC808')), 'SIC808 · PEÑA SA');
    expect(tituloDe(_cotizacion('a')), 'PEÑA SA');
    expect(detalleDe(_cotizacion('a')), r'Cotización · $116.00');
  });
}
