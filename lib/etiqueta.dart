import 'package:material_ui/material_ui.dart';

import 'estilo.dart';

const _gris = (Color(0xFFE6EBF0), Color(0xFF465361));
const _azul = (Color(0xFFDCEBFF), Color(0xFF1257C9));
const _morado = (Color(0xFFEAE3FF), Color(0xFF5B3BD1));
const enVerde = (Color(0xFFD2F5DF), Color(0xFF0B7038));
const enAmbar = (ambarClaro, ambar);
const enRojo = (Color(0xFFFFE0DE), Color(0xFFB81F17));

/// Un estatus con su color de la guía de pantallas.
class Etiqueta extends StatelessWidget {
  const Etiqueta(this.estatus, {super.key, this.colores});

  final String estatus;

  /// Fondo y letra. Sin ellos, los del estatus.
  final (Color, Color)? colores;

  @override
  Widget build(BuildContext context) {
    final (claro, oscuro) =
        colores ??
        switch (estatus) {
          'Entregado' || 'Sin pendientes' || 'En uso' => enVerde,
          'Pendiente' || 'En obra' => _azul,
          'En parte' => _morado,
          'Falta precio' => enAmbar,
          'Cancelado' => enRojo,
          _ => _gris,
        };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      decoration: BoxDecoration(
        color: claro,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        estatus == 'En parte' ? 'Parcial' : estatus,
        style: Theme.of(context).textTheme.bodySmall
            ?.merge(negrita)
            .copyWith(color: oscuro),
      ),
    );
  }
}
