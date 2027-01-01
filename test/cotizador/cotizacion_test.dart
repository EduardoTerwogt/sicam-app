import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/cotizador/calculos.dart';
import 'package:sicam/cotizador/campos.dart';
import 'package:sicam/cotizador/cotizacion.dart';

const Cliente _ejemplo = (
  ivaUsual: false,
  obras: [
    (id: 'o1', nombre: 'EDIFICIO', contactos: {'c1', 'c2'}),
    (id: 'o2', nombre: 'OFICINAS', contactos: {'c1'}),
  ],
  contactos: [
    (id: 'c1', nombre: 'ING. PRUEBA', correo: 'p@example.com', telefono: '1'),
    (id: 'c2', nombre: 'LIC. FICTICIA', correo: null, telefono: '2'),
    (id: 'c3', nombre: 'SIN OBRA', correo: null, telefono: '3'),
  ],
  ultimaObra: 'EDIFICIO',
  ultimoContacto: 'LIC. FICTICIA',
);

Cotizacion _con(Cliente cliente) => Cotizacion()
  ..elegirEmpresa('e1', 'EJEMPLO')
  ..recibirCliente(cliente);

List<String> _nombres(Cotizacion c) => [for (final k in c.contactos) k.nombre];

void main() {
  test('COT-2: al elegir empresa propone lo último y lo usual', () {
    final c = _con(_ejemplo);
    expect(
      (c.obra, c.contacto, c.telefono, c.correo, c.conIva),
      ('EDIFICIO', 'LIC. FICTICIA', '2', '', false),
    );
  });

  test('COT-2: lo que ya se escribió no se cambia por lo propuesto', () {
    final c = Cotizacion()
      ..elegirEmpresa('e1', 'EJEMPLO')
      ..escribirContacto('NUEVO')
      ..recibirCliente(_ejemplo);
    expect((c.obra, c.contacto), ('', 'NUEVO'));
  });

  test('COT-2: cada obra muestra solo sus contactos', () {
    final c = _con(_ejemplo);
    expect(_nombres(c), ['ING. PRUEBA', 'LIC. FICTICIA']);
    c
      ..escribirObra('oficinas ')
      ..confirmar();
    expect(_nombres(c), ['ING. PRUEBA']);
    // La anterior no es de esta obra, que solo tiene a uno.
    expect(
      (c.contacto, c.telefono, c.correo),
      ('ING. PRUEBA', '1', 'p@example.com'),
    );
    c.escribirObra('');
    expect(_nombres(c), hasLength(3));
  });

  test('COT-2: el teléfono sigue al contacto, salvo el escrito a mano', () {
    final c = _con(_ejemplo)
      ..escribirContacto('LIC. FICTICIA JR')
      ..confirmar();
    expect(c.telefono, '');
    c
      ..telefono = '99'
      ..escribirContacto('OTRO')
      ..confirmar();
    expect(c.telefono, '99', reason: 'se corrigió el nombre de alguien nuevo');
    c
      ..escribirContacto('SIN OBRA')
      ..confirmar();
    expect(c.telefono, '3');
  });

  test(
    'COT-2: pasar por el nombre de otra obra al escribir no cambia nada',
    () {
      final c = _con(_ejemplo)..escribirObra('OFICINAS');
      c
        ..escribirObra('OFICINAS NUEVAS')
        ..confirmar();
      expect((c.contacto, c.telefono), ('LIC. FICTICIA', '2'));
    },
  );

  test('COT-2: pasar por el nombre de otro contacto conserva lo escrito', () {
    final c = Cotizacion()
      ..elegirEmpresa('e1', 'EJEMPLO')
      ..recibirCliente((
        ivaUsual: null,
        obras: const [],
        contactos: _ejemplo.contactos,
        ultimaObra: null,
        ultimoContacto: null,
      ))
      ..telefono = '99'
      ..escribirContacto('SIN OBRA');
    c
      ..escribirContacto('SIN OBRA DOS')
      ..confirmar();
    expect(c.telefono, '99');
  });

  test('COT-2: el IVA cambiado a mano gana al usual que llega después', () {
    final c = Cotizacion()
      ..elegirEmpresa('e1', 'EJEMPLO')
      ..cambiarIva(true)
      ..recibirCliente(_ejemplo);
    expect(c.conIva, isTrue);
  });

  test('COT-2: lo usual también llega a un borrador guardado antes', () {
    final c = Cotizacion()..elegirEmpresa('e1', 'EJEMPLO');
    final otra = Cotizacion.deBorrador(
      jsonDecode(jsonEncode(c.borrador())) as Map<String, dynamic>,
    )..recibirCliente(_ejemplo);
    expect((otra.contacto, otra.conIva), ('LIC. FICTICIA', false));
  });

  test('COT-2: al regresar, una obra a medio escribir sigue sin confirmar', () {
    final c = _con(_ejemplo)..confirmar();
    final antes = c.contacto;
    c.escribirObra('oficinas');
    final escrita =
        jsonDecode(jsonEncode(c.borrador())) as Map<String, dynamic>;
    c.confirmar();
    final confirmado = c.contacto;
    expect(confirmado, isNot(antes));
    c
      ..volverA(escrita)
      ..recibirCliente(_ejemplo);
    expect(c.contacto, antes);
    c.confirmar();
    expect(c.contacto, confirmado);
  });

  test('COT-2: volver a escribir el nombre deja elegida a la empresa', () {
    final c = _con(_ejemplo)..escribirEmpresa('EJEMPLOX');
    expect(c.empresaId, isNull);
    c.escribirEmpresa('EJEMPLO');
    expect((c.empresaId, c.faltaEmpresa), ('e1', null));
  });

  test('COT-2: al cambiar de empresa no quedan datos de la anterior', () {
    final c = _con(_ejemplo);
    c.escribirEmpresa('EJEMPL');
    expect(c.faltaEmpresa, isNotNull);
    expect(c.obras, isEmpty);
    c.elegirEmpresa('e1', 'EJEMPLO');
    expect(c.contacto, 'LIC. FICTICIA', reason: 'es la misma');
    c.elegirEmpresa(null, 'OTRA');
    expect((c.obra, c.contacto, c.telefono), ('', '', ''));
  });

  test('COT-2: exige empresa, contacto, teléfono y un producto', () {
    final c = Cotizacion();
    expect(c.faltaDatos, 'Elige una empresa');
    c.elegirEmpresa(null, 'NUEVA');
    expect(c.faltaDatos, 'Escribe el contacto');
    c.escribirContacto('ALGUIEN');
    expect(c.faltaDatos, 'Escribe el teléfono');
    c.telefono = '55';
    expect(c.faltaDatos, isNull);
    c.agregar(Renglon(nombre: 'UNA NOTA', esNota: true));
    expect(c.faltaProductos, 'Agrega al menos un producto');
    final pala = Renglon(nombre: 'PALA', cantidad: 0);
    c.agregar(pala);
    expect(c.faltaProductos, 'La cantidad no puede ser cero');
    pala.cantidad = 2;
    expect(c.faltaProductos, isNull);
  });

  test('COT-4 COT-5: el borrador regresa idéntico', () {
    final c = _con(_ejemplo)
      ..tipoDescuento = TipoDescuento.porcentaje
      ..valorDescuento = 10
      ..agregar(
        Renglon(productoId: 'p1', nombre: 'CEMENTO', cantidad: 2, precio: 200),
      )
      ..agregar(Renglon(nombre: 'SIN PRECIO', cantidad: 1))
      ..agregar(Renglon(nombre: 'UNA NOTA', esNota: true))
      ..porAgregar = 'PAL';
    final otra = Cotizacion.deBorrador(
      jsonDecode(jsonEncode(c.borrador())) as Map<String, dynamic>,
    )..recibirCliente(_ejemplo);
    expect(otra.borrador(), c.borrador());
    expect(otra.totales, c.totales);
    expect(otra.totales.total, 360);
    expect(otra.sinPrecio, 1);
    expect(otra.faltaDatos, isNull);
    expect(c.aJson().containsKey('clave'), isFalse);
    expect(c.clave, hasLength(36));
    expect(c.clave, isNot(Cotizacion().clave));
  });

  test('COT-5: lee y escribe números', () {
    expect(leerNumero(''), isNull);
    expect(leerNumero('.'), isNull);
    expect(leerNumero('12.'), 12);
    expect(leerNumero('.5'), 0.5);
    expect(escribirNumero(200), '200');
    expect(escribirNumero(150.5), '150.5');
  });

  test('COT-3: terminar de escribir no cambia una obra nueva por otra', () {
    List<String> lista(String texto) => [
      for (final o in opcionesDeLista(
        ['EDIFICIO MUESTRA', 'OFICINAS'],
        texto,
        (_) {},
      ))
        o.texto,
    ];
    expect(lista(''), ['EDIFICIO MUESTRA', 'OFICINAS']);
    expect(lista('EDIFICIO'), ['EDIFICIO', 'EDIFICIO MUESTRA']);
    expect(lista('OFICINAS').first, 'OFICINAS');
    expect(lista('NAVE'), isEmpty);
  });

  test(
    'VEN-2: al cancelar, el descuento en % se recalcula y el monto se queda',
    () {
      final c = Cotizacion()
        ..cambiarIva(false)
        ..agregar(Renglon(nombre: 'A', cantidad: 10, precio: 100))
        ..agregar(Renglon(nombre: 'FLETE', precio: 50));
      c
        ..tipoDescuento = TipoDescuento.porcentaje
        ..valorDescuento = 10;
      double sin(double piezas) =>
          c.totalesSin([(cantidad: piezas, precio: 100)]).total;
      expect((c.totales.total, sin(4), sin(10)), (900, 540, 0));
      c.tipoDescuento = TipoDescuento.monto;
      expect((sin(4), sin(10)), (590, 0));
      c.renglones.first.cancelado = 4;
      expect(c.totales.total, 590);
    },
  );

  group('COT-7: al modificar un folio', () {
    Map<String, dynamic> folio() => {
      'folio': 'SIC900',
      'marca': 'm',
      'version': 3,
      'empresa': {'id': 'e1', 'nombre': 'EJEMPLO'},
      'obra': null,
      'contacto': {
        'id': 'c1',
        'nombre': 'ING. PRUEBA',
        'telefono': '1',
        'correo': '',
      },
      'con_iva': false,
      'descuento_tipo': null,
      'descuento': null,
      'partidas': [
        for (final (id, falta, entregado, precio) in const [
          ('a', 6, 4, 100),
          ('b', 0, 2, null),
          ('c', null, null, 50),
        ])
          {
            'partida': id,
            'producto_id': 'p$id',
            'nombre': id,
            'nota': null,
            'cantidad': falta,
            'unitario': precio,
            'con_entrega': true,
            'entregado': entregado,
          },
        {
          'partida': 'd',
          'producto_id': 'pd',
          'nombre': 'd',
          'nota': null,
          'cantidad': 3,
          'unitario': 10,
          'con_entrega': false,
          'entregado': null,
        },
      ],
    };
    List<String> nombres(List<Renglon> renglones) => [
      for (final r in renglones) r.nombre,
    ];

    test('separa lo entregado y guarda el total de piezas', () {
      final c = Cotizacion.porModificar(folio());
      expect(nombres(c.entregados), ['a', 'b', 'c']);
      expect(nombres(c.porEntregar), ['a', 'd']);
      expect([for (final r in c.entregados) r.precioFijo], [true, false, true]);
      expect(c.empresaId, 'e1');
      expect(c.totales.total, 1030);
      expect(c.faltaProductos, isNull);

      c.cambiar(() => c.renglones.first.cantidad = 1);
      expect(c.totales.total, 530);
      expect(
        [
          for (final p in c.aJson()['partidas'] as List)
            ((p as Map)['partida'], p['cantidad']),
        ],
        [('a', 5.0), ('b', 2.0), ('c', null), ('d', 3.0)],
      );
    });

    test('los decimales se suman sin error', () {
      final c = Cotizacion.porModificar(
        folio()
          ..['partidas'] = [
            {
              'partida': 'a',
              'nombre': 'ARENA',
              'cantidad': 2.2,
              'unitario': 1,
              'con_entrega': true,
              'entregado': 1.1,
            },
          ],
      );
      expect(c.renglones.single.total, 3.3);
    });

    test('quitar algo entregado solo quita lo que falta', () {
      final c = Cotizacion.porModificar(folio());
      final antes = c.borrador();
      c
        ..quitar(c.renglones.last)
        ..quitar(c.renglones.first);
      expect(nombres(c.entregados), ['a', 'b', 'c']);
      expect(c.porEntregar, isEmpty);
      expect(c.totales.total, 400);
      expect(c.faltaProductos, isNull);

      c.volverA(jsonDecode(jsonEncode(antes)) as Map<String, dynamic>);
      expect(nombres(c.porEntregar), ['a', 'd']);
      expect(c.totales.total, 1030);
    });

    test('lo que falta de algo entregado no se queda sin cantidad', () {
      final c = Cotizacion.porModificar(folio());
      for (final cantidad in [null, 0.0]) {
        c.cambiar(() => c.renglones.first.cantidad = cantidad);
        expect(c.faltaProductos, 'La cantidad no puede ser cero');
      }
    });
  });
}
