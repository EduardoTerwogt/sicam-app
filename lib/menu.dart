import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'administracion/acceso.dart';
import 'administracion/administracion.dart';
import 'barra.dart';
import 'cotizador/cotizar.dart';
import 'cotizador/folios.dart';
import 'cotizador/clientes.dart';
import 'cotizador/productos.dart';
import 'cotizador/sin_senal.dart';
import 'entregas/comprobante.dart' show rutaDeEntrega;
import 'entregas/copia.dart';
import 'entregas/por_enviar.dart';
import 'entregas/secciones.dart';
import 'estilo.dart';
import 'teclado.dart';
import 'pdf.dart' show rutaFinal;

/// Una pantalla que se abre desde Inicio o desde el menú de escritorio.
typedef Modulo = Seccion;

final Modulo cotizacionNueva = (
  nombre: 'Nueva cotización',
  titulo: 'Nueva cotización',
  icono: Icons.add,
  color: const Color(0xFF0E93A8),
  abrir: Cotizar.nueva,
);

final Modulo folios = (
  nombre: 'Folios',
  titulo: 'Folios',
  icono: Icons.description_outlined,
  color: const Color(0xFF7A5AF8),
  abrir: Folios.new,
);

final Modulo productos = (
  nombre: 'Productos',
  titulo: 'Productos',
  icono: Icons.inventory_2_outlined,
  color: const Color(0xFF3F6BD8),
  abrir: Productos.new,
);

final Modulo clientes = (
  nombre: 'Clientes',
  titulo: 'Clientes',
  icono: Icons.business_outlined,
  color: const Color(0xFF0B8F6A),
  abrir: Clientes.new,
);

/// Solo con acceso total.
final catalogos = [productos, clientes];

final Modulo usuarios = (
  nombre: 'Usuarios',
  titulo: 'Administración', // En el celular trae también los envíos con error.
  icono: Icons.group_outlined,
  color: const Color(0xFF5B6B7A),
  abrir: (_) => const Administracion(),
);

final Modulo enviosConError = (
  nombre: 'Envíos con error',
  titulo: 'Envíos con error',
  icono: Icons.warning_amber,
  color: rojo,
  abrir: (_) => const Administracion(deErrores: true),
);

final List<Modulo> modulosDeEntregas = [
  for (final s in secciones)
    (
      // En el menú, "Pendientes" ya está bajo "Entregas".
      nombre: s.nombre == 'Entregas' ? 'Pendientes' : s.nombre,
      titulo: s.titulo,
      icono: s.icono,
      color: s.color,
      abrir: (copia) => Builder(
        builder: (context) =>
            Scaffold(appBar: barra(context, s.titulo), body: s.abrir(copia)),
      ),
    ),
];

/// Lleva su módulo, para que el menú sepa en cuál se está. [alMomento], sin deslizarse.
/// Con [pantalla] se abre esa, por ejemplo Folios con uno ya elegido.
Route<void> rutaDe(
  Modulo modulo,
  Copia copia, {
  bool alMomento = false,
  Widget? pantalla,
}) => _Ruta(
  alMomento: alMomento,
  settings: RouteSettings(arguments: modulo),
  builder: (_) => pantalla ?? modulo.abrir(copia),
);

class _Ruta extends MaterialPageRoute<void> {
  _Ruta({required this.alMomento, super.settings, required super.builder});

  final bool alMomento;

  @override
  Duration get transitionDuration =>
      alMomento ? Duration.zero : super.transitionDuration;

  @override
  Duration get reverseTransitionDuration =>
      alMomento ? Duration.zero : super.reverseTransitionDuration;
}

/// Dónde está quien usa la app.
class Recorrido extends NavigatorObserver with ChangeNotifier {
  Route<dynamic>? _arriba;

  /// Vacío en Inicio. El detalle de un folio sigue siendo su módulo.
  Modulo? modulo;

  /// Se está registrando una entrega o modificando un folio: la barra de módulos no estorba.
  bool _capturando = false;

  /// Se terminó una cotización o una entrega.
  bool _enFinal = false;

  /// Se ve la barra del celular: en los módulos, sus detalles y las pantallas finales, no donde se
  /// captura en pasos.
  bool get conBarra =>
      _enFinal || modulo != null && modulo != cotizacionNueva && !_capturando;

  /// Cuántas veces se regresó a Inicio.
  int vueltas = 0;

  @override
  void didChangeTop(Route<dynamic> topRoute, Route<dynamic>? previousTopRoute) {
    _arriba = topRoute;
    if (previousTopRoute == null) return; // Apenas se abre la app.
    if (topRoute.isFirst) {
      modulo = null;
      // Cerrar una hoja, como "Por enviar", no es regresar.
      if (previousTopRoute is PageRoute) vueltas++;
    } else if (topRoute.settings.arguments case final Modulo abierto) {
      modulo = abierto;
    }
    if (topRoute is PageRoute) {
      _capturando = const [
        rutaDeEntrega,
        rutaDeModificar,
      ].any((ruta) => ruta.name == topRoute.settings.name);
      _enFinal = topRoute.settings.name == rutaFinal.name;
    }
    notifyListeners();
  }

  /// Sin [abrir], a Inicio.
  void ir(BuildContext context, Copia copia, [Modulo? abrir]) {
    final navegador = navigator!;
    final arriba = _arriba!;
    if (arriba.settings.arguments == abrir &&
        arriba.isFirst == (abrir == null)) {
      return;
    }
    // Mientras se guarda no se sale: si falla, hay que decirlo.
    if (NoSalir.hay) return;
    // "Deshacer" ya no tendría dónde.
    ScaffoldMessenger.of(context).clearSnackBars();
    if (abrir == null) return navegador.popUntil((ruta) => ruta.isFirst);
    navegador.pushAndRemoveUntil(
      rutaDe(abrir, copia, alMomento: true),
      (ruta) => ruta.isFirst,
    );
  }
}

/// Los módulos abajo, en el celular. [child] no se reinicia al poner o quitar la barra.
class ConBarra extends StatelessWidget {
  const ConBarra(this.recorrido, this.copia, {super.key, required this.child});

  final Recorrido recorrido;
  final Copia copia;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: recorrido,
    builder: (context, _) {
      final hay =
          recorrido.conBarra &&
          !ConMenu.de(context) &&
          MediaQuery.viewInsetsOf(context).bottom == 0;
      return Column(
        children: [
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeBottom: hay,
              child: child,
            ),
          ),
          if (hay) _barra(context),
        ],
      );
    },
  );

  Widget _barra(BuildContext context) => Material(
    color: Colors.white,
    shape: const Border(top: BorderSide(color: linea)),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.3,
          child: Row(
            children: [
              ...modulosDeEntregas.take(2).map((m) => _boton(context, m)),
              _boton(context, null),
              ...modulosDeEntregas.skip(2).map((m) => _boton(context, m)),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _boton(BuildContext context, Modulo? modulo) {
    final aqui = modulo == recorrido.modulo;
    final color = aqui ? verde : textoSuave;
    // En la barra cabe "Entregas"; en el menú, "Pendientes" ya está bajo "Entregas".
    final nombre = modulo == null
        ? 'Inicio'
        : modulo == modulosDeEntregas.first
        ? secciones.first.nombre
        : modulo.nombre;
    return Expanded(
      child: Semantics(
        button: true,
        selected: aqui,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => recorrido.ir(context, copia, modulo),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 3,
              children: [
                Icon(modulo?.icono ?? Icons.home_outlined, color: color),
                FittedBox(
                  child: Text(
                    nombre,
                    style: TextStyle(
                      fontSize: 12,
                      height: 16 / 12,
                      color: color,
                      fontWeight: aqui ? FontWeight.w600 : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

const _ancho = 212.0;

/// Pone el menú a la izquierda si la ventana es de escritorio.
class ConMenu extends StatelessWidget {
  const ConMenu({
    super.key,
    required this.menu,
    required this.usuario,
    required this.child,
  });

  /// Nulo para el operador, que no lo tiene.
  final Widget? menu;
  final Widget usuario;
  final Widget child;

  static bool de(BuildContext context) => ConUsuario.de(context) != null;

  @override
  Widget build(BuildContext context) {
    final hay = menu != null && enEscritorio(context);
    return Row(
      children: [
        if (hay) menu!,
        Expanded(
          key: const ValueKey(
            'contenido',
          ), // No se reinicia al poner o quitar el menú.
          child: ConUsuario(hay ? usuario : null, child: child),
        ),
      ],
    );
  }
}

/// Quién entró. Al tocarlo se puede salir.
class MenuDeUsuario extends StatelessWidget {
  const MenuDeUsuario(this.copia, {super.key});

  final Copia copia;

  @override
  Widget build(BuildContext context) {
    final nombre =
        Supabase.instance.client.auth.currentUser?.email?.split('@').first ??
        '';
    return PopupMenuButton<void>(
      tooltip: 'Usuario',
      position: PopupMenuPosition.under,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      itemBuilder: (_) => [
        PopupMenuItem(
          height: 36,
          onTap: () => pedirSalir(context, copia),
          child: const Text('Salir'),
        ),
      ],
      child: Row(
        spacing: 8,
        children: [
          CircleAvatar(
            radius: 16,
            backgroundColor: cotizacionNueva.color,
            child: Text(
              nombre.substring(0, nombre.length.clamp(0, 2)).toUpperCase(),
              style: Theme.of(context).textTheme.bodySmall
                  ?.merge(negrita)
                  .copyWith(color: Colors.white),
            ),
          ),
          Text(nombre),
        ],
      ),
    );
  }
}

Future<void> pedirSalir(BuildContext context, Copia copia) async {
  if (!await puedeSalir(context, copia) || !context.mounted) return;
  if (esCelular && !await olvidarBorrador(context)) return;
  await salir();
}

/// El botón que empieza una cotización.
Widget nuevaCotizacion(BuildContext context, Copia copia) => FilledButton.icon(
  onPressed: () => Navigator.push(context, rutaDe(cotizacionNueva, copia)),
  icon: Icon(cotizacionNueva.icono, size: 20),
  label: Text(cotizacionNueva.titulo),
);

/// El color de un módulo, con su ícono.
class IconoDeModulo extends StatelessWidget {
  const IconoDeModulo(this.icono, this.color, {super.key, this.lado = 24});

  final IconData icono;
  final Color color;
  final double lado;

  @override
  Widget build(BuildContext context) => Container(
    width: lado,
    height: lado,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(lado * 0.28),
    ),
    child: Icon(icono, size: lado * 0.62, color: Colors.white),
  );
}

/// El menú fijo de escritorio. El logo regresa a Inicio.
class Menu extends StatelessWidget {
  const Menu(this.recorrido, this.copia, {super.key});

  final Recorrido recorrido;
  final Copia copia;

  @override
  Widget build(BuildContext context) => Material(
    color: const Color(0xFFEBF0F5),
    shape: const Border(right: BorderSide(color: linea)),
    child: SizedBox(
      width: _ancho,
      child: ListenableBuilder(
        listenable: recorrido,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 16),
          children: [
            SizedBox(
              height: 56,
              child: Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  onTap: () => recorrido.ir(context, copia),
                  child: const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 8),
                    child: Logo(104),
                  ),
                ),
              ),
            ),
            ..._grupo(context, 'Principal', [null, cotizacionNueva, folios]),
            ..._grupo(context, 'Entregas', modulosDeEntregas.take(2)),
            ..._grupo(context, 'Operación', modulosDeEntregas.skip(2)),
            ..._grupo(context, 'Catálogos', catalogos),
            ..._grupo(context, 'Administración', [usuarios, enviosConError]),
          ],
        ),
      ),
    ),
  );

  /// Un módulo nulo es Inicio.
  List<Widget> _grupo(
    BuildContext context,
    String nombre,
    Iterable<Modulo?> modulos,
  ) => [
    Padding(
      padding: const EdgeInsets.fromLTRB(8, 16, 8, 4),
      child: Text(nombre, style: Theme.of(context).textTheme.bodySmall),
    ),
    for (final m in modulos)
      Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: ListTile(
          minTileHeight: 36,
          minVerticalPadding: 0,
          horizontalTitleGap: 12,
          minLeadingWidth: 24,
          contentPadding: const EdgeInsets.symmetric(horizontal: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
          selected: m == recorrido.modulo,
          selectedTileColor: verde,
          selectedColor: Colors.white,
          leading: IconoDeModulo(
            m?.icono ?? Icons.home_outlined,
            m?.color ?? const Color(0xFF1677F2),
          ),
          title: Text(
            m?.nombre ?? 'Inicio',
            style: m == recorrido.modulo ? negrita : null,
          ),
          onTap: () => recorrido.ir(context, copia, m),
        ),
      ),
  ];
}
