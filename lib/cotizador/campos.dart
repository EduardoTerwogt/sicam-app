import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../campo.dart';
import 'calculos.dart' show cifra;
import '../estilo.dart';
import 'buscador.dart';

/// Algo que se puede elegir en la lista de un [CampoVivo]. [texto] queda escrito.
class Opcion {
  Opcion(
    this.texto, {
    this.etiqueta,
    this.detalle = '',
    this.detalleAbajo = false,
    this.icono,
    required this.alElegir,
  });

  final String texto;

  /// Lo que se lee en la lista, si no es [texto].
  final String? etiqueta;
  final String detalle;

  /// Si es largo: a la derecha no cabría junto al texto.
  final bool detalleAbajo;
  final IconData? icono;
  final VoidCallback alElegir;
}

/// Para obras y contactos: filtra al escribir. Si no es ninguna, lo primero es dejar lo
/// escrito: así, terminar de escribir nunca lo cambia por otro.
List<Opcion> opcionesDeLista(
  Iterable<String> nombres,
  String texto,
  ValueChanged<String> alElegir,
) {
  final buscado = texto.trim().toUpperCase();
  bool igual(String nombre) => nombre.trim().toUpperCase() == buscado;
  final exacto = nombres.any(igual);
  final visibles = exacto
      ? [...nombres.where(igual), ...nombres.where((n) => !igual(n))]
      : nombres.where((n) => n.toUpperCase().contains(buscado));
  return [
    if (visibles.isNotEmpty && buscado.isNotEmpty && !exacto)
      Opcion(texto, etiqueta: 'Usar “$texto”', alElegir: () => alElegir(texto)),
    for (final nombre in visibles)
      Opcion(nombre, alElegir: () => alElegir(nombre)),
  ];
}

/// Para empresas y productos: lo mismo que ofrece el [Buscador], sin salir de la tabla.
Future<List<Opcion>> opcionesDeCatalogo(
  Catalogo catalogo,
  String escrito,
  ValueChanged<Elegido> alElegir,
) async {
  final texto = escrito.trim();
  var filas = await buscarEn(catalogo, texto);
  // Ya está elegida: al tocar el campo se ven también las demás, para cambiarla.
  if (catalogo == .empresas &&
      texto.isNotEmpty &&
      filas.any((fila) => fila['igual'] as bool)) {
    final vistas = {for (final fila in filas) fila['id']};
    filas = [
      ...filas,
      for (final fila in await buscarEn(catalogo, ''))
        if (!vistas.contains(fila['id'])) fila,
    ];
  }
  return [
    for (final fila in filas)
      Opcion(
        fila['nombre'] as String,
        detalle: catalogo.detalle(fila),
        detalleAbajo: catalogo == .empresas,
        alElegir: () => alElegir(elegidoDe(fila)),
      ),
    for (final (:elegido, :etiqueta) in nuevosDe(catalogo, texto, filas))
      Opcion(
        texto,
        etiqueta: etiqueta,
        icono: elegido.esNota ? Icons.edit_outlined : Icons.add,
        alElegir: () => alElegir(elegido),
      ),
  ];
}

/// Un [Campo] cuyo valor también cambia solo, por ejemplo al elegir la empresa. Con
/// [opciones] muestra una lista mientras se escribe.
class CampoVivo extends StatefulWidget {
  const CampoVivo(
    this.nombre, {
    super.key,
    required this.valor,
    required this.alCambiar,
    this.opciones,
    this.enLaBase = false,
    this.dependeDe = const [],
    this.alTerminar,
    this.obligatorio = false,
    this.error,
    this.sugerencia,
    this.teclado,
    this.enMayusculas = false,
    this.foco,
    this.alTocar,
    this.icono,
    this.sinNombre = false,
  });

  final String nombre;
  final String valor;
  final ValueChanged<String> alCambiar;

  final FutureOr<List<Opcion>> Function(String texto)? opciones;

  /// Las opciones se preguntan a la base: espera a que se deje de escribir.
  final bool enLaBase;

  /// Si esto cambia, las opciones también.
  final List<String> dependeDe;

  /// Se eligió una opción o se salió del campo.
  final VoidCallback? alTerminar;
  final bool obligatorio;
  final String? error;
  final String? sugerencia;
  final TextInputType? teclado;
  final bool enMayusculas;
  final FocusNode? foco;
  final VoidCallback? alTocar;
  final IconData? icono;
  final bool sinNombre;

  @override
  State<CampoVivo> createState() => _CampoVivoState();
}

class _Texto extends TextEditingController {
  _Texto(String texto) : super(text: texto);

  void avisar() => notifyListeners();
}

class _CampoVivoState extends State<CampoVivo> {
  late final _controller = _Texto(widget.valor);
  final _propio = FocusNode();
  FocusNode get _foco => widget.foco ?? _propio;

  /// El texto al que corresponden las opciones que se ven.
  String? _opcionesDe;
  int _resaltada = 0;
  String? _errorAlBuscar;
  String? _pedido;
  Future<List<Opcion>>? _respuesta;

  // RawAutocomplete solo pide opciones cuando cambia el texto. Para pedirlas de nuevo se
  // crea otro, y el campo pasa a él sin perder el cursor.
  final _campoQueQueda = GlobalKey();
  int _lista = 0;

  @override
  void initState() {
    super.initState();
    _foco.addListener(_alCambiarFoco);
  }

  @override
  void didUpdateWidget(CampoVivo anterior) {
    super.didUpdateWidget(anterior);
    if (!listEquals(widget.dependeDe, anterior.dependeDe)) {
      _lista++;
      _respuesta = null;
      _opcionesDe = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _controller.avisar();
      });
    }
    if (widget.valor != _controller.text) _controller.text = widget.valor;
  }

  void _alCambiarFoco() {
    if (!_foco.hasFocus) widget.alTerminar?.call();
  }

  @override
  void dispose() {
    _foco.removeListener(_alCambiarFoco);
    _controller.dispose();
    _propio.dispose();
    super.dispose();
  }

  /// Se pregunta una vez por texto, aunque el cursor se mueva.
  Future<List<Opcion>> _opciones(String texto) {
    if (texto != _pedido || _respuesta == null) {
      _pedido = texto;
      _respuesta = _buscar(texto);
    }
    return _respuesta!;
  }

  Future<List<Opcion>> _buscar(String texto) async {
    bool vigente() => mounted && texto == _controller.text;
    try {
      if (widget.enLaBase && texto.isNotEmpty) {
        await Future<void>.delayed(const Duration(milliseconds: 150));
        if (!vigente()) return const [];
      }
      final opciones = await widget.opciones!(texto);
      if (!vigente()) return const [];
      _opcionesDe = texto;
      if (_errorAlBuscar != null) setState(() => _errorAlBuscar = null);
      return opciones;
    } catch (error) {
      debugPrint('${widget.nombre}: $error');
      if (vigente()) {
        _respuesta = null;
        setState(() => _errorAlBuscar = avisoDeBusqueda(error));
      }
      return const [];
    }
  }

  Future<void> _alTerminar(VoidCallback elegirResaltada) async {
    final texto = _controller.text;
    // Con el campo vacío, Enter lo salta; solo elige si antes se bajó con las flechas.
    if (texto.isNotEmpty || _resaltada > 0) {
      if (_opcionesDe != texto) {
        // Se escribió más rápido que la respuesta: se espera para no elegir otra cosa.
        _foco.requestFocus();
        final opciones = await _opciones(texto);
        if (!mounted || _controller.text != texto || _opcionesDe != texto) {
          return;
        }
        if (opciones.isNotEmpty) _elegir(opciones.first);
      } else {
        elegirResaltada();
      }
    }
    _foco.nextFocus();
  }

  void _elegir(Opcion opcion) {
    if (_controller.text != opcion.texto) _controller.text = opcion.texto;
    opcion.alElegir();
    widget.alTerminar?.call();
  }

  Widget _campo([VoidCallback? elegirResaltada]) => Campo(
    key: _campoQueQueda,
    widget.nombre,
    controller: _controller,
    foco: _foco,
    obligatorio: widget.obligatorio,
    error: _errorAlBuscar ?? widget.error,
    sugerencia: widget.sugerencia,
    teclado: widget.teclado,
    formatos: [largoDeNombre, if (widget.enMayusculas) mayusculas],
    alCambiar: widget.alCambiar,
    alTocar: widget.alTocar,
    icono: widget.icono,
    sinNombre: widget.sinNombre,
    alTerminar: elegirResaltada == null
        ? null
        : () => _alTerminar(elegirResaltada),
  );

  @override
  Widget build(BuildContext context) {
    if (widget.opciones == null) return _campo();
    return Actions(
      // Sin sugerencias abiertas, Escape regresa.
      actions: {
        DismissIntent: CallbackAction<DismissIntent>(
          onInvoke: (_) => Navigator.maybePop(context),
        ),
      },
      child: RawAutocomplete<Opcion>(
        key: ValueKey(_lista),
        textEditingController: _controller,
        focusNode: _foco,
        displayStringForOption: (opcion) => opcion.texto,
        optionsBuilder: (valor) => _opciones(valor.text),
        onSelected: _elegir,
        fieldViewBuilder: (_, _, _, elegirResaltada) => _campo(elegirResaltada),
        optionsViewBuilder: (context, elegir, opciones) {
          _resaltada = AutocompleteHighlightedOption.of(context);
          return Material(
            elevation: 3,
            borderRadius: BorderRadius.circular(12),
            clipBehavior: Clip.antiAlias,
            color: Colors.white,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 300),
              child: ListView(
                shrinkWrap: true,
                padding: const EdgeInsets.all(6),
                children: [
                  for (final (i, opcion) in opciones.indexed)
                    _FilaOpcion(
                      opcion,
                      resaltada: i == _resaltada,
                      mostrar: i > 0,
                      alTocar: () => elegir(opcion),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _FilaOpcion extends StatelessWidget {
  const _FilaOpcion(
    this.opcion, {
    required this.resaltada,
    required this.mostrar,
    required this.alTocar,
  });

  final Opcion opcion;
  final bool resaltada;

  /// Al bajar con las flechas, la lista se mueve para que se vea.
  final bool mostrar;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) {
    final detalle = opcion.detalle.isEmpty
        ? null
        : Text(opcion.detalle, style: Theme.of(context).textTheme.bodySmall);
    if (resaltada && mostrar) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        // Solo la lista: Scrollable.ensureVisible movería también la página.
        Scrollable.of(context).position
            .ensureVisible(context.findRenderObject()!, alignment: 0.5);
      });
    }
    return ListTile(
      minTileHeight: enEscritorio(context) ? 32 : 48,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      selected: resaltada,
      selectedTileColor: grisClaro,
      leading: opcion.icono == null
          ? null
          : Icon(opcion.icono, size: 20, color: acento),
      title: Text(opcion.etiqueta ?? opcion.texto),
      subtitle: opcion.detalleAbajo ? detalle : null,
      trailing: opcion.detalleAbajo ? null : detalle,
      onTap: alTocar,
    );
  }
}

/// Lee lo escrito en un [CampoNumero]; vacío si no hay número.
double? leerNumero(String escrito) => double.tryParse(escrito);

String escribirNumero(double? valor) => switch (valor) {
  null => '',
  _ when valor == valor.roundToDouble() => valor.toStringAsFixed(0),
  _ => '$valor',
};

/// Un importe con su nombre arriba.
class CampoDeDinero extends StatelessWidget {
  const CampoDeDinero(
    this.nombre, {
    super.key,
    required this.valor,
    required this.alCambiar,
    this.obligatorio = false,
    this.sugerencia,
    this.error,
    this.foco,
  });

  final String nombre;
  final double? valor;
  final ValueChanged<double?> alCambiar;
  final bool obligatorio;
  final String? sugerencia;
  final String? error;
  final FocusNode? foco;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 4,
    children: [
      Text.rich(
        TextSpan(text: nombre, children: [if (obligatorio) asterisco]),
        style: Theme.of(context).textTheme.bodySmall,
      ),
      CampoNumero(
        nombre,
        valor: valor,
        foco: foco,
        alineado: TextAlign.left,
        decoracion: InputDecoration(
          prefixText: r'$ ',
          hintText: sugerencia,
          errorText: error,
        ),
        alCambiar: alCambiar,
      ),
    ],
  );
}

/// Cantidades y dinero. Acepta "1,250.50" y no deja escribir otra cosa que un número.
class CampoNumero extends StatefulWidget {
  const CampoNumero(
    this.etiqueta, {
    super.key,
    required this.valor,
    required this.alCambiar,
    this.maximo = 999999999,
    this.decoracion = const InputDecoration(),
    this.alineado = TextAlign.right,
    this.foco,
    this.alTerminar,
    this.estilo,
    this.dinero = false,
    String? columna,
  }) : columna = columna ?? etiqueta;

  final String etiqueta;

  /// En una tabla, la que se recorre con las flechas.
  final String columna;
  final double? valor;
  final ValueChanged<double?> alCambiar;
  final double maximo;
  final InputDecoration decoracion;
  final TextAlign alineado;
  final FocusNode? foco;
  final VoidCallback? alTerminar;
  final TextStyle? estilo;

  /// Mientras no se escribe en él, con centavos: "1,250.50".
  final bool dinero;

  @override
  State<CampoNumero> createState() => _CampoNumeroState();
}

class _CampoNumeroState extends State<CampoNumero> {
  static final _soloDigitos = RegExp(r'^\d*\.?\d*$');
  static final _numero = RegExp(r'^\d*\.?\d{0,6}$');
  late final _controller = TextEditingController(text: _escrito);
  bool _escribiendo = false;

  String get _escrito => switch (widget.valor) {
    final valor? when widget.dinero && !_escribiendo => cifra(valor),
    final valor => escribirNumero(valor),
  };

  @override
  void didUpdateWidget(CampoNumero anterior) {
    super.didUpdateWidget(anterior);
    // Lo que se está escribiendo no se toca: "12." ya vale 12.
    if (!_escribiendo || widget.valor != leerNumero(_controller.text)) {
      if (_controller.text != _escrito) _controller.text = _escrito;
    }
  }

  void _alEnfocar(bool enfocado) {
    _escribiendo = enfocado;
    if (_controller.text == _escrito) return;
    _controller.value = TextEditingValue(
      text: _escrito,
      selection: TextSelection(baseOffset: 0, extentOffset: _escrito.length),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  TextEditingValue _limpiar(TextEditingValue antes, TextEditingValue ahora) {
    final texto = ahora.text.replaceAll(RegExp(r'[,$\s]'), '');
    // Un precio de la base puede traer más decimales: siempre se puede acortar.
    final acorta =
        texto.length < antes.text.length && _soloDigitos.hasMatch(texto);
    if (!acorta && !_numero.hasMatch(texto) ||
        (leerNumero(texto) ?? 0) > widget.maximo) {
      return antes;
    }
    return texto == ahora.text
        ? ahora
        : TextEditingValue(
            text: texto,
            selection: TextSelection.collapsed(offset: texto.length),
          );
  }

  @override
  Widget build(BuildContext context) => Semantics(
    label: widget.etiqueta,
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _alEnfocar,
      child: TextField(
        controller: _controller,
        focusNode: widget.foco,
        textAlign: widget.alineado,
        decoration: widget.decoracion,
        style: numeros.merge(widget.estilo),
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next,
        inputFormatters: [TextInputFormatter.withFunction(_limpiar)],
        onChanged: (escrito) => widget.alCambiar(leerNumero(escrito)),
        onEditingComplete: widget.alTerminar,
      ),
    ),
  );
}
