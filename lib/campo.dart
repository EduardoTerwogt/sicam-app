import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'estilo.dart';

/// Los nombres se guardan en mayúsculas, como en las hojas.
final mayusculas = TextInputFormatter.withFunction(
  (_, nuevo) => nuevo.copyWith(text: nuevo.text.toUpperCase()),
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

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        Text.rich(
          TextSpan(
            text: nombre,
            children: [
              if (obligatorio)
                const TextSpan(
                  text: ' *',
                  style: TextStyle(color: rojo),
                ),
            ],
          ),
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
