import 'package:flutter_test/flutter_test.dart';
import 'package:sicam/cotizador/calculos.dart';

const partidas = [
  Partida(cantidad: 3, precio: 100.10),
  Partida(cantidad: 2, precio: 50),
];
const diezPorCiento = (tipo: TipoDescuento.porcentaje, valor: 10.0);
const cienPesos = (tipo: TipoDescuento.monto, valor: 100.0);

void main() {
  test('COT-4: total con y sin IVA', () {
    expect(calcularTotales(partidas, conIva: true), (
      subtotal: 400.30,
      descuento: 0.0,
      iva: 64.05,
      total: 464.35,
    ));
    expect(calcularTotales(partidas, conIva: false), (
      subtotal: 400.30,
      descuento: 0.0,
      iva: null,
      total: 400.30,
    ));
  });

  test('COT-4: el descuento en % o en monto se resta antes del IVA', () {
    expect(calcularTotales(partidas, conIva: true, descuento: diezPorCiento), (
      subtotal: 400.30,
      descuento: 40.03,
      iva: 57.64,
      total: 417.91,
    ));
    expect(calcularTotales(partidas, conIva: true, descuento: cienPesos), (
      subtotal: 400.30,
      descuento: 100.0,
      iva: 48.05,
      total: 348.35,
    ));
    expect(
      calcularTotales(partidas, conIva: false, descuento: cienPesos).total,
      300.30,
    );
    expect(
      calcularTotales(partidas, conIva: false, descuento: diezPorCiento).total,
      360.27,
    );
  });

  test('COT-4: redondea a centavos solo al final', () {
    // Redondear cada importe daría 0.99.
    const tercios = Partida(cantidad: 1, precio: 0.333);
    expect(calcularTotales(List.filled(3, tercios), conIva: false).total, 1.00);
    expect(aCentavos(1.005), 1.01);
    expect(aCentavos(1.0049), 1.00);
    expect(aCentavos(-1.005), -1.01);
    // Una resta deja más error: aquí 6.744999999999948.
    const mediaPieza = Partida(cantidad: 1.9, precio: 147.39, costoSinIva: 124);
    expect(aCentavos(mediaPieza.utilidad!), 6.75);
  });

  test('COT-2: los precios se leen en pesos', () {
    expect(pesos(0), r'$0.00');
    expect(pesos(200), r'$200.00');
    expect(pesos(1234567.5), r'$1,234,567.50');
  });

  test('COT-5: notas y productos sin precio no suman ni salen en cero', () {
    const nota = Partida();
    const sinPrecio = Partida(cantidad: 5);
    expect(nota.importe, isNull);
    expect(sinPrecio.importe, isNull);
    expect(
      calcularTotales([...partidas, nota, sinPrecio], conIva: true),
      calcularTotales(partidas, conIva: true),
    );
    expect(calcularTotales([nota, sinPrecio], conIva: true).total, 0);
  });

  test('VEN-2: al cancelar, el % se recalcula y el monto se conserva', () {
    const conCancelado = [
      Partida(cantidad: 3, cancelado: 1, precio: 100.10),
      Partida(cantidad: 2, cancelado: 2, precio: 50),
    ];
    expect(
      calcularTotales(conCancelado, conIva: true, descuento: diezPorCiento),
      (subtotal: 200.20, descuento: 20.02, iva: 28.83, total: 209.01),
    );
    expect(calcularTotales(conCancelado, conIva: true, descuento: cienPesos), (
      subtotal: 200.20,
      descuento: 100.0,
      iva: 16.03,
      total: 116.23,
    ));
  });

  test('VEN-2: un folio cancelado queda en cero, no en negativo', () {
    const todo = [Partida(cantidad: 2, cancelado: 2, precio: 50)];
    expect(calcularTotales(todo, conIva: true, descuento: cienPesos), (
      subtotal: 0.0,
      descuento: 0.0,
      iva: 0.0,
      total: 0.0,
    ));
  });

  test('CIE-3: utilidad = venta sin IVA - costo con IVA', () {
    const p = Partida(cantidad: 3, precio: 100, costoSinIva: 50);
    expect(aCentavos(p.utilidad!), 126); // 300 - 174
    const cancelada = Partida(
      cantidad: 3,
      cancelado: 1,
      precio: 100,
      costoSinIva: 50,
    );
    expect(aCentavos(cancelada.utilidad!), 84); // 200 - 116
    expect(const Partida(cantidad: 3, precio: 100).utilidad, isNull);
  });

  test(
    'CIE-3: el descuento baja la utilidad del folio, no la del producto',
    () {
      const p = Partida(cantidad: 3, precio: 100, costoSinIva: 50);
      const nota = Partida();
      const cancelada = Partida(cantidad: 1, cancelado: 1, precio: 80);
      const folio = [p, p, nota, cancelada];
      expect(utilidadDelFolio(folio), 252); // 126 + 126
      expect(utilidadDelFolio(folio, descuento: diezPorCiento), 192); // - 60
      expect(utilidadDelFolio(folio, descuento: cienPesos), 152);
      expect(aCentavos(p.utilidad!), 126);
    },
  );

  test('CIE-3: sin todos los costos, la utilidad del folio queda vacía', () {
    const conCosto = Partida(cantidad: 3, precio: 100, costoSinIva: 50);
    const sinCosto = Partida(cantidad: 1, precio: 80);
    expect(utilidadDelFolio([conCosto, sinCosto]), isNull);
  });
}
