import 'package:material_ui/material_ui.dart';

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
  });

  final String nombre;
  final TextEditingController controller;

  /// Lo que se avisa si queda vacío. Sin él, el dato es opcional.
  final String? falta;
  final bool oculto;
  final Iterable<String>? autofillHints;

  /// Solo en el último campo: qué hacer al terminar de escribir.
  final VoidCallback? alTerminar;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        Text(nombre, style: Theme.of(context).textTheme.bodySmall),
        TextFormField(
          controller: controller,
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
