import 'package:material_ui/material_ui.dart';

import 'estilo.dart';

/// Hay menú de escritorio: aquí está el de [usuario], para la barra de cada módulo.
class ConUsuario extends InheritedWidget {
  const ConUsuario(this.usuario, {super.key, required super.child});

  /// Nulo si no hay menú.
  final Widget? usuario;

  static Widget? de(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ConUsuario>()?.usuario;

  @override
  bool updateShouldNotify(ConUsuario anterior) =>
      (usuario == null) != (anterior.usuario == null);
}

/// La barra de un módulo. Con el menú no hace falta regresar.
AppBar barra(
  BuildContext context,
  String titulo, {
  List<Widget> acciones = const [],
}) {
  final usuario = ConUsuario.de(context);
  final escritorio = enEscritorio(context);
  return AppBar(
    automaticallyImplyLeading: usuario == null,
    titleSpacing: usuario == null ? null : 24,
    title: Text(titulo),
    actions: [
      for (final accion in [...acciones, ?usuario])
        Padding(
          padding: EdgeInsets.only(left: escritorio ? 8 : 0),
          child: accion,
        ),
      SizedBox(width: escritorio ? 24 : 4),
    ],
  );
}
