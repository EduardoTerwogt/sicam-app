import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'estilo.dart';

/// Los nombres se guardan en mayúsculas, como en las hojas.
final mayusculas = TextInputFormatter.withFunction(
  (_, nuevo) => nuevo.copyWith(text: nuevo.text.toUpperCase()),
);

final largoDeNombre = LengthLimitingTextInputFormatter(200);

/// Como lo guarda la base: en mayúsculas y sin espacios de más.
String nombreLimpio(String escrito) =>
    escrito.trim().replaceAll(RegExp(r'\s+'), ' ').toUpperCase();

/// Marca lo obligatorio.
const asterisco = TextSpan(
  text: ' *',
  style: TextStyle(color: rojo),
);

/// Un dato que se escribe: su nombre arriba y, si falta, el aviso abajo.
class Campo extends StatelessWidget {
  const Campo(
    this.nombre, {
    super.key,
    required this.controller,
    this.falta,
    this.oculto = false,
    this.autofillHints,
    this.alTerminar,
    this.foco,
    this.obligatorio = false,
    this.error,
    this.sugerencia,
    this.teclado,
    this.formatos,
    this.alCambiar,
    this.alTocar,
    this.icono,
    this.sinNombre = false,
  });

  final String nombre;
  final TextEditingController controller;

  /// Lo que se avisa si queda vacío. Sin él, el dato es opcional.
  final String? falta;
  final bool oculto;
  final Iterable<String>? autofillHints;

  /// Solo en el último campo: qué hacer al terminar de escribir.
  final VoidCallback? alTerminar;

  final FocusNode? foco;

  /// Pone el asterisco rojo.
  final bool obligatorio;

  /// Un aviso que ya se conoce, sin esperar a revisar el formulario.
  final String? error;
  final String? sugerencia;
  final TextInputType? teclado;
  final List<TextInputFormatter>? formatos;
  final ValueChanged<String>? alCambiar;

  /// Con esto no se escribe aquí: al tocarlo se abre otra pantalla.
  final VoidCallback? alTocar;
  final IconData? icono;

  /// El nombre no se escribe arriba: basta la [sugerencia].
  final bool sinNombre;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: enEscritorio(context) ? 2 : 4,
      children: [
        if (!sinNombre)
          Text.rich(
            TextSpan(text: nombre, children: [if (obligatorio) asterisco]),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        TextFormField(
          controller: controller,
          focusNode: foco,
          forceErrorText: error,
          readOnly: alTocar != null,
          onTap: alTocar,
          decoration: InputDecoration(
            hintText: sugerencia,
            suffixIcon: icono == null ? null : Icon(icono, color: textoSuave),
          ),
          keyboardType: teclado,
          inputFormatters: formatos,
          onChanged: alCambiar,
          obscureText: oculto,
          autocorrect: false,
          enableSuggestions: !oculto,
          autofillHints: autofillHints,
          textInputAction: alTerminar == null
              ? TextInputAction.next
              : TextInputAction.done,
          onFieldSubmitted: (_) => alTerminar?.call(),
          validator: (escrito) => escrito!.trim().isEmpty ? falta : null,
        ),
      ],
    ),
  );
}

/// El buscador de todas las listas.
class CampoDeBusqueda extends StatelessWidget {
  const CampoDeBusqueda(
    this.texto, {
    super.key,
    this.sugerencia = 'Folio, empresa o producto',
    required this.alCambiar,
  });

  final TextEditingController texto;

  /// En el celular.
  final String sugerencia;
  final ValueChanged<String> alCambiar;

  @override
  Widget build(BuildContext context) => TextField(
    controller: texto,
    autocorrect: false,
    decoration: InputDecoration(
      hintText: enEscritorio(context) ? 'Buscar' : sugerencia,
      prefixIcon: const Icon(Icons.search, color: textoSuave),
    ),
    onChanged: alCambiar,
    // En Android el dedo no quita el foco, y las flechas seguirían en el buscador.
    onTapOutside: (_) => FocusManager.instance.primaryFocus?.unfocus(),
  );
}
