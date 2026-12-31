import 'package:material_ui/material_ui.dart';

import 'copia.dart';
import 'costos.dart';
import 'pendientes.dart';

/// Un módulo de entregas: el operador lo abre en el menú de abajo y el vendedor, en Inicio.
typedef Seccion = ({
  String nombre,
  String titulo,
  IconData icono,
  Widget Function(Copia) abrir,
});

/// En el orden del menú.
const List<Seccion> secciones = [
  (
    nombre: 'Entregas',
    titulo: 'Entregas pendientes',
    icono: Icons.local_shipping_outlined,
    abrir: Pendientes.new,
  ),
  (
    nombre: 'Costos',
    titulo: 'Registro de costos',
    icono: Icons.calculate_outlined,
    abrir: Costos.new,
  ),
];
