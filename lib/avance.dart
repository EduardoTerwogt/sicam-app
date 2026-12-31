import 'package:material_ui/material_ui.dart';

import 'cotizador/campos.dart';
import 'estilo.dart';

/// Cuánto se ha entregado de un producto, en pocas letras. [enHoja], su columna ya dice que son
/// entregadas y junto está la cantidad.
class Avance extends StatelessWidget {
  const Avance({
    super.key,
    required this.pedido,
    required this.entregado,
    required this.cancelado,
    required this.estatus,
    this.enHoja = false,
  });

  /// Nulo si se pidió sin cantidad: se entrega completo.
  final num? pedido;
  final num entregado;
  final num cancelado;

  /// El de la base.
  final String estatus;
  final bool enHoja;

  static String _escribir(num piezas) => escribirNumero(piezas.toDouble());

  @override
  Widget build(BuildContext context) {
    final completo = estatus == 'Entregado';
    final piezas = pedido == null
        ? ''
        : enHoja || completo && (cancelado > 0 || pedido == 0)
        ? _escribir(entregado)
        : estatus == 'En parte'
        ? '${_escribir(entregado)} de ${_escribir(pedido!)}'
        : '';
    final palabras = estatus == 'Cancelado'
        ? estatus
        : [
            if (piezas.isNotEmpty) piezas,
            if (cancelado > 0)
              '${_escribir(cancelado)} ${cancelado == 1 ? 'cancelada' : 'canceladas'}',
          ].join(' · ');
    final color = switch (estatus) {
      'Entregado' => verdeListo,
      'En parte' => morado,
      _ => null,
    };
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 4,
        children: [
          if (palabras.isNotEmpty)
            Text(
              palabras,
              style: numeros.copyWith(
                fontSize: enHoja
                    ? null
                    : Theme.of(context).textTheme.bodySmall!.fontSize,
                color: color ?? (enHoja ? null : textoSuave),
                fontWeight: color == null ? null : FontWeight.w600,
              ),
            ),
          if (completo && cancelado == 0)
            const Icon(
              Icons.check,
              size: 14,
              color: verdeListo,
              semanticLabel: 'Entregado',
            ),
        ],
      ),
    );
  }
}
