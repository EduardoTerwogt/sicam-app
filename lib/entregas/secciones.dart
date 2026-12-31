import 'package:material_ui/material_ui.dart';

import 'copia.dart';
import 'costos.dart';
import 'historial.dart';
import 'maquinaria.dart';
import 'pendientes.dart';

/// Un módulo de entregas: se abre desde Inicio, el menú de escritorio o la barra del celular.
typedef Seccion = ({
  String nombre,
  String titulo,
  IconData icono,
  Color color,
  Widget Function(Copia) abrir,
});

/// En el orden del menú.
const List<Seccion> secciones = [
  (
    nombre: 'Entregas',
    titulo: 'Entregas pendientes',
    icono: Icons.local_shipping_outlined,
    color: Color(0xFFDB7200),
    abrir: Pendientes.new,
  ),
  (
    nombre: 'Historial',
    titulo: 'Historial de entregas',
    icono: Icons.history,
    color: Color(0xFF1E9E54),
    abrir: Historial.new,
  ),
  (
    nombre: 'Costos',
    titulo: 'Registrar costos',
    icono: Icons.receipt_long_outlined,
    color: Color(0xFFD6336C),
    abrir: Costos.new,
  ),
  (
    nombre: 'Maquinaria',
    titulo: 'Control de maquinaria',
    icono: Icons.agriculture_outlined,
    color: Color(0xFFA9780A),
    abrir: Maquinaria.new,
  ),
];
