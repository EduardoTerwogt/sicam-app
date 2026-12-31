import 'package:material_ui/material_ui.dart';

import 'cotizador/cotizar.dart';
import 'cotizador/folios.dart';
import 'cotizador/generada.dart';
import 'entregas/copia.dart';
import 'entregas/secciones.dart';
import 'estilo.dart';

/// Una pantalla que se abre desde Inicio o desde el menú de escritorio.
typedef Modulo = ({
  String titulo,
  IconData icono,
  Widget Function(Copia) abrir,
});

final Modulo cotizacionNueva = (
  titulo: 'Nueva cotización',
  icono: Icons.add,
  abrir: (_) => const Cotizar(generar: generar),
);

final Modulo folios = (
  titulo: 'Folios',
  icono: Icons.description_outlined,
  abrir: (_) => const Folios(),
);

final List<Modulo> modulosDeEntregas = [
  for (final s in secciones)
    (
      titulo: s.titulo,
      icono: s.icono,
      abrir: (copia) => Scaffold(
        appBar: AppBar(title: Text(s.titulo)),
        body: s.abrir(copia),
      ),
    ),
];

/// Lleva su módulo, para que el menú sepa en cuál se está. [alMomento], sin deslizarse.
Route<void> rutaDe(Modulo modulo, Copia copia, {bool alMomento = false}) =>
    _Ruta(
      alMomento: alMomento,
      settings: RouteSettings(arguments: modulo),
      builder: (_) => modulo.abrir(copia),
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
    notifyListeners();
  }
}

const _ancho = 236.0;

/// Pone el menú a la izquierda si, con él, todavía caben las tablas.
class ConMenu extends StatelessWidget {
  const ConMenu({super.key, required this.menu, required this.child});

  final Widget menu;
  final Widget child;

  /// El operador nunca lo tiene.
  static bool de(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_HayMenu>()?.hay ?? false;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, espacio) {
      final hay = espacio.maxWidth >= anchoDeEscritorio + _ancho;
      return Row(
        children: [
          if (hay) menu,
          Expanded(
            key: const ValueKey(
              'contenido',
            ), // No se reinicia al poner o quitar el menú.
            child: _HayMenu(hay, child: child),
          ),
        ],
      );
    },
  );
}

class _HayMenu extends InheritedWidget {
  const _HayMenu(this.hay, {required super.child});

  final bool hay;

  @override
  bool updateShouldNotify(_HayMenu anterior) => hay != anterior.hay;
}

/// El menú fijo de escritorio. El logo regresa a Inicio.
class Menu extends StatelessWidget {
  const Menu(this.recorrido, this.copia, {super.key});

  final Recorrido recorrido;
  final Copia copia;

  /// Sin [modulo], a Inicio.
  void _ir(BuildContext context, [Modulo? modulo]) {
    final navegador = recorrido.navigator!;
    final arriba = recorrido._arriba!;
    if (arriba.settings.arguments == modulo &&
        arriba.isFirst == (modulo == null)) {
      return;
    }
    // Mientras se guarda no se sale: si falla, hay que decirlo.
    if (arriba.popDisposition == RoutePopDisposition.doNotPop) {
      navegador.maybePop();
      return;
    }
    // "Deshacer" ya no tendría dónde.
    ScaffoldMessenger.of(context).clearSnackBars();
    if (modulo == null) return navegador.popUntil((ruta) => ruta.isFirst);
    navegador.pushAndRemoveUntil(
      rutaDe(modulo, copia, alMomento: true),
      (ruta) => ruta.isFirst,
    );
  }

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: const Border(right: BorderSide(color: linea)),
    child: SizedBox(
      width: _ancho,
      child: ListenableBuilder(
        listenable: recorrido,
        builder: (context, _) => ListView(
          padding: const EdgeInsets.symmetric(vertical: 22, horizontal: 12),
          children: [
            Align(
              alignment: Alignment.centerLeft,
              child: IconButton(
                tooltip: 'Inicio',
                onPressed: () => _ir(context),
                icon: const Logo(56),
              ),
            ),
            const SizedBox(height: 14),
            for (final m in [cotizacionNueva, folios, ...modulosDeEntregas])
              ListTile(
                minTileHeight: 48,
                horizontalTitleGap: 12,
                contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                shape: esquinas,
                selected: m == recorrido.modulo,
                selectedTileColor: const Color(0xFFEAF2F4),
                selectedColor: verde,
                iconColor: textoSuave,
                leading: Icon(m.icono, size: 21),
                title: Text(m.titulo, style: const TextStyle(letterSpacing: 0)),
                onTap: () => _ir(context, m),
              ),
          ],
        ),
      ),
    ),
  );
}
