/// Cálculos de una cotización, iguales a los de las hojas de Google.
///
/// Todo se calcula con los decimales completos; [aCentavos] se aplica solo al
/// resultado que se muestra o se guarda.
library;

import 'dart:math';

const tasaIva = 0.16;

/// Redondea a centavos; medio centavo sube. Los 6 decimales quitan el error
/// de los decimales binarios: 1.005 da 1.01, como en las hojas, y no 1.00.
double aCentavos(double valor) =>
    double.parse((valor * 100).toStringAsFixed(6)).round() / 100;

/// 1234.5 se muestra como $1,234.50.
String pesos(num valor) => '\$${aCentavos(valor.toDouble()).toStringAsFixed(2)}'
    .replaceAllMapped(RegExp(r'\B(?=(\d{3})+\.)'), (_) => ',');

/// Sin el signo, que en las tablas va aparte.
String cifra(num valor) => pesos(valor).substring(1);

class Partida {
  const Partida({
    this.cantidad,
    this.cancelado = 0,
    this.precio,
    this.costoSinIva,
  }) : assert(cancelado >= 0 && cancelado <= (cantidad ?? 0));

  /// Vacía en las notas.
  final double? cantidad;

  /// Piezas canceladas; todas, si se canceló el producto.
  final double cancelado;

  /// Precio unitario sin IVA. Vacío mientras falte.
  final double? precio;

  /// Costo unitario sin IVA. Vacío mientras no se registre.
  final double? costoSinIva;

  double get _vigente => (cantidad ?? 0) - cancelado;

  /// Vacío, y no cero, si falta la cantidad o el precio.
  double? get importe =>
      cantidad == null || precio == null ? null : _vigente * precio!;

  /// Venta sin IVA menos costo con IVA, a propósito. No resta el descuento, que
  /// es del folio: ver [utilidadDelFolio]. Vacía si no hay costo. Solo para el
  /// vendedor.
  double? get utilidad => costoSinIva == null
      ? null
      : (importe ?? 0) - _vigente * costoSinIva! * (1 + tasaIva);
}

enum TipoDescuento { porcentaje, monto }

typedef Descuento = ({TipoDescuento tipo, double valor});

/// En centavos. `descuento` es positivo y `iva` queda vacío si no se cobra.
typedef Totales = ({
  double subtotal,
  double descuento,
  double? iva,
  double total,
});

double _subtotal(Iterable<Partida> partidas) =>
    partidas.fold(0, (suma, p) => suma + (p.importe ?? 0));

// Si se cancela casi todo, un descuento en monto no deja el total negativo.
double _aplicar(Descuento? descuento, double subtotal) =>
    min(switch (descuento) {
      null => 0,
      (tipo: TipoDescuento.porcentaje, :final valor) => subtotal * valor / 100,
      (tipo: TipoDescuento.monto, :final valor) => valor,
    }, subtotal);

/// Utilidad de los productos menos el descuento del folio. Vacía si a algún
/// producto no cancelado le falta el costo. Solo para el vendedor.
double? utilidadDelFolio(Iterable<Partida> partidas, {Descuento? descuento}) {
  var suma = 0.0;
  for (final p in partidas.where((p) => p._vigente > 0)) {
    final utilidad = p.utilidad;
    if (utilidad == null) return null;
    suma += utilidad;
  }
  return aCentavos(suma - _aplicar(descuento, _subtotal(partidas)));
}

Totales calcularTotales(
  Iterable<Partida> partidas, {
  required bool conIva,
  Descuento? descuento,
}) {
  final subtotal = _subtotal(partidas);
  final aplicado = _aplicar(descuento, subtotal);
  final base = subtotal - aplicado;
  final iva = conIva ? base * tasaIva : null;
  return (
    subtotal: aCentavos(subtotal),
    descuento: aCentavos(aplicado),
    iva: iva == null ? null : aCentavos(iva),
    total: aCentavos(base + (iva ?? 0)),
  );
}
