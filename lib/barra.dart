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

/// La barra de todas las pantallas. [ocupada], no se toca nada. [detalle] va junto al título; en el
/// celular, bajo él. [context] es el de la pantalla.
AppBar barra(
  BuildContext context,
  String titulo, {
  String? detalle,
  List<Widget> acciones = const [],
  bool ocupada = false,
}) {
  final usuario = ConUsuario.de(context);
  final escritorio = enEscritorio(context);
  final esInicio = ModalRoute.of(context)?.isFirst ?? true;
  return AppBar(
    automaticallyImplyLeading: false,
    leading: esInicio ? null : const Regresar(),
    titleSpacing: esInicio ? 16 : 0,
    title: detalle == null
        ? Text(titulo)
        : Flex(
            direction: escritorio ? Axis.horizontal : Axis.vertical,
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: escritorio
                ? CrossAxisAlignment.center
                : CrossAxisAlignment.start,
            spacing: escritorio ? 10 : 0,
            children: [
              Text(titulo),
              Text(
                detalle,
                style: escritorio
                    ? const TextStyle(color: verde).merge(numeros)
                    : Theme.of(context).textTheme.bodySmall?.merge(numeros),
              ),
            ],
          ),
    actions: [
      for (final accion in [...acciones, ?usuario])
        Padding(
          padding: EdgeInsets.only(left: escritorio ? 8 : 0),
          child: AbsorbPointer(
            absorbing: ocupada,
            // Como el título: con letra muy grande no cabrían.
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.34,
              child: accion,
            ),
          ),
        ),
      SizedBox(width: escritorio ? 16 : 4),
    ],
  );
}

/// Siempre arriba a la izquierda. Escape hace lo mismo.
class Regresar extends StatelessWidget {
  const Regresar({super.key});

  @override
  Widget build(BuildContext context) {
    final escritorio = enEscritorio(context);
    return Center(
      child: SizedBox.square(
        dimension: escritorio ? 32 : 48,
        child: IconButton(
          tooltip: 'Regresar',
          style: escritorio
              ? IconButton.styleFrom(backgroundColor: const Color(0xFFE6ECF1))
              : null,
          padding: EdgeInsets.zero,
          color: escritorio ? const Color(0xFF465361) : verde,
          icon: Icon(Icons.chevron_left, size: escritorio ? 24 : 32),
          onPressed: () => Navigator.maybePop(context),
        ),
      ),
    );
  }
}
