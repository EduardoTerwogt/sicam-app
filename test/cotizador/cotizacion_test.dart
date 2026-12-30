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
  ..recibirCliente(cliente, proponer: true);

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
      ..recibirCliente(_ejemplo, proponer: true);
    expect((c.obra, c.contacto), ('', 'NUEVO'));
  });

  test('COT-2: cada obra muestra solo sus contactos', () {
    final c = _con(_ejemplo);
    expect(_nombres(c), ['ING. PRUEBA', 'LIC. FICTICIA']);
    c.escribirObra('oficinas ');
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
    final c = _con(_ejemplo)..escribirContacto('LIC. FICTICIA JR');
    expect(c.telefono, '');
    c.telefono = '99';
    c.escribirContacto('OTRO');
    expect(c.telefono, '99');
    c.escribirContacto('SIN OBRA');
    expect(c.telefono, '3');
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
      ..agregar(Renglon(nombre: 'UNA NOTA', esNota: true));
    final otra = Cotizacion.deBorrador(
      jsonDecode(jsonEncode(c.borrador())) as Map<String, dynamic>,
    )..recibirCliente(_ejemplo, proponer: false);
    expect(otra.borrador(), c.borrador());
    expect(otra.totales, c.totales);
    expect(otra.totales.total, 360);
    expect(otra.sinPrecio, 1);
    expect(otra.faltaDatos, isNull);
    expect(c.aJson().containsKey('clave'), isFalse);
    expect(c.clave, hasLength(32));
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
}
