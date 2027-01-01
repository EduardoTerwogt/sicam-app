import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'campo.dart' show CampoDeBusqueda;
import 'cotizador/campos.dart' show CampoNumero, CampoVivo;
import 'deshacer.dart';

/// Mientras se guarda no se sale: si falla, hay que decirlo.
class NoSalir extends StatefulWidget {
  const NoSalir({super.key, required this.mientras, required this.child});

  final bool mientras;
  final Widget child;

  static final Set<Object> _ahora = {};
  static bool get hay => _ahora.isNotEmpty;

  @override
  State<NoSalir> createState() => _NoSalirState();
}

class _NoSalirState extends State<NoSalir> {
  @override
  void dispose() {
    NoSalir._ahora.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    widget.mientras ? NoSalir._ahora.add(this) : NoSalir._ahora.remove(this);
    return PopScope(canPop: !widget.mientras, child: widget.child);
  }
}

/// Algo que se recorre con las flechas: arriba y abajo llaman a [mover] con -1 o 1. Izquierda y
/// derecha pasan de la lista a su detalle.
class ConFlechas extends StatefulWidget {
  const ConFlechas({
    super.key,
    this.enDetalle = false,
    required this.mover,
    required this.child,
  });

  final bool enDetalle;
  final ValueChanged<int> mover;
  final Widget child;

  static final List<_ConFlechasState> _todas = [];
  static bool _vaElDetalle = false;

  /// Las de la pantalla que se ve: una lista y, si está abierto, su detalle.
  static _ConFlechasState? _de({required bool detalle}) => _todas
      .where(
        (una) =>
            una.widget.enDetalle == detalle &&
            (ModalRoute.isCurrentOf(una.context) ?? true),
      )
      .lastOrNull;

  @override
  State<ConFlechas> createState() => _ConFlechasState();
}

class _ConFlechasState extends State<ConFlechas> {
  @override
  void initState() {
    super.initState();
    ConFlechas._todas.add(this);
  }

  @override
  void dispose() {
    ConFlechas._todas.remove(this);
    if (widget.enDetalle) ConFlechas._vaElDetalle = false;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => ConFlechas._vaElDetalle = widget.enDetalle,
    child: widget.child,
  );
}

/// Una tabla donde se escribe: arriba, abajo y Enter pasan al mismo dato de otro renglón.
class ConColumnas extends StatelessWidget {
  const ConColumnas({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Donde lo que se escribe no se anota en [cambios]: cada campo deshace lo suyo.
class DeshaceCadaCampo extends StatelessWidget {
  const DeshaceCadaCampo({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Lo que hace el teclado en todas las pantallas: Escape regresa, Cmd+Z o Ctrl+Z deshace y las
/// flechas recorren.
class Teclado extends StatefulWidget {
  const Teclado({super.key, required this.navegador, required this.child});

  final NavigatorState? Function() navegador;
  final Widget child;

  @override
  State<Teclado> createState() => _TecladoState();
}

class _TecladoState extends State<Teclado> {
  DateTime _ultima = DateTime(0);

  @override
  Widget build(BuildContext context) => Focus(
    canRequestFocus: false,
    skipTraversal: true,
    onKeyEvent: _alTeclear,
    child: widget.child,
  );

  KeyEventResult _alTeclear(FocusNode _, KeyEvent evento) {
    if (evento is KeyUpEvent) return KeyEventResult.ignored;
    final tecla = evento.logicalKey;
    final teclado = HardwareKeyboard.instance;
    final foco = FocusManager.instance.primaryFocus?.context;
    final escribe = foco?.findAncestorWidgetOfExactType<EditableText>() != null;
    final busca =
        foco?.findAncestorWidgetOfExactType<CampoDeBusqueda>() != null;

    if (teclado.isAltPressed) return KeyEventResult.ignored;
    if (teclado.isMetaPressed || teclado.isControlPressed) {
      final z = tecla == LogicalKeyboardKey.keyZ;
      // Lo que se busca no es un cambio: ahí se deshace lo escrito, como en cualquier campo.
      final suyo =
          escribe &&
          (busca ||
              foco!.findAncestorWidgetOfExactType<DeshaceCadaCampo>() != null);
      if (suyo || !z && tecla != LogicalKeyboardKey.keyY) {
        return KeyEventResult.ignored;
      }
      _deshacer(
        rehacer: !z || teclado.isShiftPressed,
        sostenida: evento is KeyRepeatEvent,
      );
      return KeyEventResult.handled;
    }
    if (teclado.isShiftPressed) return KeyEventResult.ignored;

    switch (tecla) {
      case LogicalKeyboardKey.escape when evento is KeyDownEvent:
        // Un campo con sugerencias abiertas primero las cierra.
        foco?.findAncestorWidgetOfExactType<CampoVivo>()?.opciones == null
            ? widget.navegador()?.maybePop()
            : Actions.maybeInvoke(foco!, const DismissIntent());
        return KeyEventResult.handled;
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        // En el último renglón, Enter sigue con la captura.
        return _enColumna(foco, 1) ?? false
            ? KeyEventResult.handled
            : KeyEventResult.ignored;
      case LogicalKeyboardKey.arrowUp || LogicalKeyboardKey.arrowDown:
        final pasos = tecla == LogicalKeyboardKey.arrowUp ? -1 : 1;
        if (_enColumna(foco, pasos) != null) return KeyEventResult.handled;
        final detalle = ConFlechas._de(detalle: true);
        final enDetalle = detalle != null && ConFlechas._vaElDetalle;
        final cual = enDetalle ? detalle : ConFlechas._de(detalle: false);
        // Al escribir, solo desde el buscador o dentro de lo que se recorre.
        if (cual == null ||
            escribe &&
                !busca &&
                foco!.findAncestorStateOfType<_ConFlechasState>() != cual) {
          return KeyEventResult.ignored;
        }
        if (busca) FocusManager.instance.primaryFocus!.unfocus();
        // Con la tecla sostenida, cada folio que pasa se pide a la base.
        final ahora = DateTime.now();
        if (evento is KeyDownEvent ||
            ahora.difference(_ultima) > const Duration(milliseconds: 100)) {
          _ultima = ahora;
          cual.widget.mover(pasos);
        }
        return KeyEventResult.handled;
      case LogicalKeyboardKey.arrowLeft || LogicalKeyboardKey.arrowRight
          when !escribe && ConFlechas._de(detalle: true) != null:
        ConFlechas._vaElDetalle = tecla == LogicalKeyboardKey.arrowRight;
        return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _deshacer({
    required bool rehacer,
    required bool sostenida,
  }) async {
    if (NoSalir.hay) return;
    final avisos = ScaffoldMessenger.of(context);
    final aviso = await cambios.deshacer(
      rehacer: rehacer,
      sostenida: sostenida,
    );
    if (aviso != null) avisar(avisos, aviso);
  }

  /// Nulo si no se está en una columna; falso si ya no hay más renglones.
  static bool? _enColumna(BuildContext? foco, int pasos) {
    final tabla = foco?.findAncestorWidgetOfExactType<ConColumnas>();
    final campo = foco?.findAncestorWidgetOfExactType<CampoNumero>();
    if (tabla == null || campo == null) return null;
    final focos = <FocusNode>[];
    void visitar(Element uno) {
      final widget = uno.widget;
      if (widget is CampoNumero && widget.columna != campo.columna) return;
      if (widget is EditableText) return focos.add(widget.focusNode);
      uno.visitChildElements(visitar);
    }

    foco!.visitAncestorElements((uno) {
      if (uno.widget != tabla) return true;
      visitar(uno);
      return false;
    });
    final otro = focos.indexOf(FocusManager.instance.primaryFocus!) + pasos;
    if (otro < 0 || otro >= focos.length) return false;
    focos[otro].requestFocus();
    return true;
  }
}

/// Un aviso abajo, en cualquier pantalla.
void avisar(
  ScaffoldMessengerState avisos,
  String texto, [
  SnackBarAction? accion,
]) => avisos
  ..clearSnackBars()
  ..showSnackBar(
    SnackBar(
      content: Text(texto),
      behavior: SnackBarBehavior.floating,
      width: MediaQuery.sizeOf(avisos.context).width >= 600 ? 420 : null,
      persist: false,
      action: accion,
    ),
  );

/// Dice qué se guardó y ofrece "Deshacer", igual que Cmd+Z o Ctrl+Z.
void avisarConDeshacer(ScaffoldMessengerState avisos, String texto, Paso paso) {
  cambios.anotar(paso);
  avisar(
    avisos,
    texto,
    SnackBarAction(
      label: 'Deshacer',
      onPressed: () async {
        final aviso = await cambios.deshacer(este: paso);
        if (avisos.mounted) avisar(avisos, aviso!);
      },
    ),
  );
}
