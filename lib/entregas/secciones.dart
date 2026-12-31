import 'package:material_ui/material_ui.dart';

import 'copia.dart';
import 'maquinaria.dart';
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
    nombre: 'Maquinaria',
    titulo: 'Control de maquinaria',
    icono: Icons.agriculture_outlined,
    abrir: Maquinaria.new,
  ),
];
