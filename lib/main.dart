import 'package:material_ui/material_ui.dart';

import 'administracion/acceso.dart';
import 'barra.dart';
import 'entregas/copia.dart';
import 'entregas/secciones.dart';
import 'estilo.dart';
import 'inicio.dart';
import 'menu.dart';

void main() {
  runApp(const SicamApp());
}

class SicamApp extends StatelessWidget {
  const SicamApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'SICAM',
      theme: estiloDeCelular,
      builder: conMedidas,
      debugShowCheckedModeBanner: false,
      home: Acceso(abrir: (permiso) => Principal(permiso: permiso)),
    );
  }
}

/// Lo primero que ve cada quien. Los módulos se suman con sus tickets.
class Principal extends StatefulWidget {
  const Principal({super.key, required this.permiso});

  final String permiso;

  @override
  State<Principal> createState() => _PrincipalState();
}

class _PrincipalState extends State<Principal> {
  /// Una para todas las pantallas, mientras alguien esté dentro.
  final _copia = Copia(usuario: quienEntro());

  final _recorrido = Recorrido();

  /// La que ve el operador.
  int _seccion = 0;

  @override
  void dispose() {
    _recorrido.dispose();
    _copia.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.permiso == 'total'
      ? _conMenu()
      : _pantalla(
          secciones[_seccion].titulo,
          secciones[_seccion].abrir(_copia),
          menu: NavigationBar(
            selectedIndex: _seccion,
            onDestinationSelected: (i) => setState(() => _seccion = i),
            destinations: [
              for (final s in secciones)
                NavigationDestination(icon: Icon(s.icono), label: s.nombre),
            ],
          ),
        );

  /// Las pantallas se abren dentro, para que en escritorio el menú se quede.
  Widget _conMenu() => ConMenu(
    menu: Menu(_recorrido, _copia),
    usuario: MenuDeUsuario(_copia),
    child: NavigatorPopHandler(
      onPopWithResult: (_) => _recorrido.navigator!.maybePop(),
      child: Navigator(
        observers: [_recorrido],
        onGenerateRoute: (_) => MaterialPageRoute<void>(
          builder: (context) => ConMenu.de(context)
              ? Scaffold(
                  appBar: barra(
                    context,
                    'Inicio',
                    acciones: [nuevaCotizacion(context, _copia)],
                  ),
                  body: Inicio(_copia, _recorrido),
                )
              : _pantalla('Inicio', Inicio(_copia, _recorrido)),
        ),
      ),
    ),
  );

  Widget _pantalla(String titulo, Widget contenido, {Widget? menu}) => Scaffold(
    appBar: AppBar(
      leadingWidth: 98,
      leading: const Padding(
        padding: EdgeInsets.only(left: 16, right: 6),
        child: Logo(76),
      ),
      title: Text(titulo),
      actions: [
        IconButton(
          tooltip: 'Salir',
          icon: const Icon(Icons.logout, color: textoSuave),
          onPressed: () => pedirSalir(context, _copia),
        ),
      ],
    ),
    body: contenido,
    bottomNavigationBar: menu,
  );
}
