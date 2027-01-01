import 'package:material_ui/material_ui.dart';

import 'administracion/acceso.dart';
import 'barra.dart';
import 'cotizador/sin_senal.dart';
import 'deshacer.dart';
import 'entregas/copia.dart';
import 'estilo.dart';
import 'inicio.dart';
import 'menu.dart';
import 'teclado.dart';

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
      home: Acceso(
        // Con otro permiso se empieza de nuevo: nada queda de lo que se veía.
        abrir: (permiso) => Principal(key: ValueKey(permiso), permiso: permiso),
      ),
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
  late final _copia = Copia(
    usuario: quienEntro(),
    cotiza: widget.permiso == 'total',
  );

  final _recorrido = Recorrido();
  CatalogoAlDia? _catalogo;

  @override
  void initState() {
    super.initState();
    _copia
      ..alRechazar = _avisar
      ..alGenerar = (folios) => _avisar(
        '${folios.join(', ')} ${folios.length == 1 ? 'enviado' : 'enviados'}. Ya tiene${folios.length == 1 ? '' : 'n'} su PDF',
      );
    if (esCelular && widget.permiso == 'total') {
      _catalogo = CatalogoAlDia(_copia.usuario);
    } else {
      olvidarCatalogo(); // Por si quedó algo de quien estuvo antes.
    }
  }

  void _avisar(String texto) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(SnackBar(content: Text(texto)));
  }

  @override
  void dispose() {
    cambios.vaciar(); // Quien entre después no deshace lo de otro.
    _catalogo?.cerrar();
    _recorrido.dispose();
    _copia.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vende = widget.permiso == 'total';
    final inicio = Inicio(_copia, vende: vende);
    // Las pantallas se abren dentro, para que el menú o la barra se queden.
    return Teclado(
      navegador: () => _recorrido.navigator,
      child: ConMenu(
        menu: vende ? Menu(_recorrido, _copia) : null,
        usuario: MenuDeUsuario(_copia),
        child: ConBarra(
          _recorrido,
          _copia,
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
                        body: InicioDeEscritorio(_copia, _recorrido),
                      )
                    : _pantalla(inicio),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pantalla(Widget contenido) => Scaffold(
    appBar: AppBar(
      leadingWidth: 98,
      leading: const Padding(
        padding: EdgeInsets.only(left: 16, right: 6),
        child: Logo(76),
      ),
      title: const Text('Inicio'),
      actions: [
        IconButton(
          tooltip: 'Salir',
          icon: const Icon(Icons.logout, color: textoSuave),
          onPressed: () => pedirSalir(context, _copia),
        ),
      ],
    ),
    body: contenido,
  );
}
