import 'package:material_ui/material_ui.dart';

import 'estilo.dart';

const _gris = (Color(0xFFEEF1F3), Color(0xFF4A565D));
const _azul = (Color(0xFFEDF3FD), Color(0xFF24539F));
const _verde = (Color(0xFFEAF5F0), Color(0xFF1D6148));

/// Un estatus con su color de la guía de pantallas.
class Etiqueta extends StatelessWidget {
  const Etiqueta(this.estatus, {super.key});

  final String estatus;

  @override
  Widget build(BuildContext context) {
    final (claro, oscuro) = switch (estatus) {
      'Entregado' || 'En uso' => _verde,
      'En parte' => _azul,
      'Falta precio' => (ambarClaro, ambar),
      'Cancelado' => (rojoClaro, rojo),
      _ => _gris,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: claro,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(estatus, style: TextStyle(fontSize: 12, color: oscuro)),
    );
  }
}
