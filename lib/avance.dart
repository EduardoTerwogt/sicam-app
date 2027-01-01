import 'package:material_ui/material_ui.dart';

import 'cotizador/campos.dart';
import 'estilo.dart';

/// Cuánto se ha entregado de un producto, en pocas letras. [enHoja], su columna ya dice que son
/// entregadas y junto está la cantidad. En el celular solo se dice lo que no es entrega completa.
class Avance extends StatelessWidget {
  const Avance({
    super.key,
    required this.pedido,
    required this.entregado,
    required this.cancelado,
    required this.estatus,
    this.enHoja = false,
    this.conEntregas = false,
  });

  /// Nulo si se pidió sin cantidad: se entrega completo.
  final num? pedido;
  final num entregado;
  final num cancelado;

  /// El de la base.
  final String estatus;
  final bool enHoja;

  /// Su folio ya tuvo una entrega: lo que no se llevó se marca. Si no, basta el estatus del folio.
  final bool conEntregas;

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
    final palabras = switch (estatus) {
      'Cancelado' => estatus,
      // Sin cantidad no hay número que lo diga.
      'Entregado' when enHoja && pedido == null => estatus,
      _ => [
        if (piezas.isNotEmpty)
          piezas
        else if (estatus == 'Pendiente' && conEntregas)
          estatus,
        if (cancelado > 0)
          '${_escribir(cancelado)} ${cancelado == 1 ? 'cancelada' : 'canceladas'}',
      ].join(' · '),
    };
    if (palabras.isEmpty) return const SizedBox.shrink();
    final color = switch (estatus) {
      'En parte' => morado,
      'Pendiente' when conEntregas => ambar,
      _ => null,
    };
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        palabras,
        style: numeros.copyWith(
          fontSize: enHoja
              ? null
              : Theme.of(context).textTheme.bodySmall!.fontSize,
          color: color ?? (enHoja ? null : textoSuave),
          fontWeight: color == null ? null : FontWeight.w600,
        ),
      ),
    );
  }
}
