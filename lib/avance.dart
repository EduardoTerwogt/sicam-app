import 'package:material_ui/material_ui.dart';

import 'cotizador/campos.dart';
import 'estilo.dart';
import 'etiqueta.dart';

/// Cuánto se ha entregado de un producto.
class Avance extends StatelessWidget {
  const Avance({
    super.key,
    required this.nombre,
    required this.pedido,
    required this.entregado,
    required this.cancelado,
    required this.estatus,
    this.faltaPrecio = false,
  });

  final String nombre;

  /// Nulo si se pidió sin cantidad: se entrega completo.
  final num? pedido;
  final num entregado;
  final num cancelado;
  final String estatus;
  final bool faltaPrecio;

  static String _escribir(num piezas) => escribirNumero(piezas.toDouble());

  @override
  Widget build(BuildContext context) {
    final pedido = this.pedido;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            Expanded(child: Text(nombre)),
            if (faltaPrecio) const Etiqueta('Falta precio'),
          ],
        ),
        LinearProgressIndicator(
          value: pedido == null || pedido == 0
              ? (estatus == 'Entregado' ? 1 : 0)
              : (entregado / pedido).clamp(0, 1).toDouble(),
          minHeight: 3,
          borderRadius: BorderRadius.circular(2),
          backgroundColor: linea,
        ),
        Text(
          [
            if (pedido == null || (pedido == 0 && entregado == 0))
              estatus
            else if (pedido == 0)
              '${_escribir(entregado)} entregadas'
            else
              '${_escribir(entregado)} de ${_escribir(pedido)} entregadas',
            if (cancelado > 0) '${_escribir(cancelado)} canceladas',
            if (pedido == 0) 'Ya no está en la cotización',
          ].join(' · '),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }
}
