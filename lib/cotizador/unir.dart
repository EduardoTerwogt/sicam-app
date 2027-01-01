import 'package:material_ui/material_ui.dart';

import '../campo.dart';
import '../deshacer.dart';
import '../entregas/lista.dart' show sinResultados;
import '../estilo.dart';
import '../tabla.dart';
import '../teclado.dart';
import 'catalogo.dart';
import 'folios.dart' show Fila, Traer;
import 'guardar.dart';

/// Elige los repetidos de [queda], que es un [que]: producto, empresa, obra o contacto. Cada fila de
/// [buscar] lleva `id` y `nombre`.
Formulario formularioDeUnir({
  required String que,
  required String tabla,
  required String id,
  required String queda,
  required Future<List<Fila>> Function(String texto) buscar,
}) => (
  de: ('unir', id),
  sola: true,
  titulo: nombreDeUnir(que),
  campos: (alGuardar) =>
      _Unir(que, tabla, id, queda, buscar, alGuardar: alGuardar),
);

bool _esElla(String que) => que == 'empresa' || que == 'obra';

String nombreDeUnir(String que) =>
    _esElla(que) ? 'Unir repetida' : 'Unir repetido';

/// Regresa de unidos a separados, o al revés. Al volver a unir dos empresas, las obras y los contactos
/// que se habían unido entre ellas siguen separados.
Paso _paso(
  String nombre,
  String tabla,
  String queda,
  List<String> ids, {
  required bool unidos,
}) => Paso(nombre: nombre, () async {
  await (unidos ? separar(tabla, ids) : unir(tabla, queda, ids));
  return _paso(nombre, tabla, queda, ids, unidos: !unidos);
});

typedef _Elegidos = Map<String, String>;

class _Unir extends StatefulWidget {
  const _Unir(
    this.que,
    this.tabla,
    this.id,
    this.queda,
    this.buscar, {
    required this.alGuardar,
  });

  final String que;
  final String tabla;
  final String id;
  final String queda;
  final Future<List<Fila>> Function(String texto) buscar;
  final VoidCallback alGuardar;

  @override
  State<_Unir> createState() => _UnirState();
}

class _UnirState extends State<_Unir>
    with BuscaConPausa, Escrito<_Elegidos, _Unir> {
  bool _guardando = false;
  String? _error;

  /// El nombre de cada uno, por su id. Se siguen viendo aunque se busque otra cosa.
  @override
  _Elegidos get inicial => const {};

  void _elegir(String id, String nombre, bool si) => escribir({
    for (final MapEntry(:key, :value) in ahora.entries)
      if (key != id) key: value,
    if (si) id: nombre,
  }, null);

  Future<void> _guardar() async {
    setState(() {
      _guardando = true;
      _error = null;
    });
    final avisos = ScaffoldMessenger.of(context);
    final _Unir(:tabla, :id, :alGuardar) = widget;
    final ids = [...ahora.keys];
    final aviso = ids.length == 1
        ? '${ahora.values.single} ${_esElla(widget.que) ? 'unida' : 'unido'}'
        : '${ids.length} registros unidos';
    try {
      await unir(tabla, id, ids);
      alGuardar();
      avisarGuardado(avisos, (
        aviso: aviso,
        paso: _paso(aviso, tabla, id, ids, unidos: true),
      ));
    } on NoGuardado catch (error) {
      if (!mounted) {
        avisos.showSnackBar(SnackBar(content: Text(error.mensaje)));
        return;
      }
      setState(() => _error = error.mensaje);
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  String get _boton => switch (ahora.length) {
    0 => _esElla(widget.que) ? 'Elige las repetidas' : 'Elige los repetidos',
    final n when widget.queda.length > 22 =>
      'Unir $n a ${_esElla(widget.que) ? 'esta' : 'este'} ${widget.que}',
    final n => 'Unir $n a ${widget.queda}',
  };

  @override
  Widget build(BuildContext context) => NoSalir(
    mientras: _guardando,
    child: AbsorbPointer(
      absorbing: _guardando,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 8,
                children: [
                  if (enEscritorio(
                    context,
                  )) // En el celular ya está en la barra.
                    Text(
                      nombreDeUnir(widget.que),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  Text('Se queda: ${widget.queda}'),
                  CampoDeBusqueda(
                    busca,
                    sugerencia: 'Buscar',
                    alCambiar: alBuscar,
                  ),
                ],
              ),
            ),
            Flexible(
              child: Traer(
                key: ValueKey(buscado),
                pedir: () => widget.buscar(buscado),
                mostrar: _lista,
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 8,
                children: [
                  if (_error case final error?)
                    Text(error, style: const TextStyle(color: rojo)),
                  Accion(
                    FilledButton(
                      onPressed: _guardando || ahora.isEmpty ? null : _guardar,
                      child: Text(_boton),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _lista(List<Fila> filas) {
    final hallados = {for (final fila in filas) fila['id']};
    final opciones = [
      for (final MapEntry(:key, :value) in ahora.entries)
        if (!hallados.contains(key)) (id: key, nombre: value),
      for (final fila in filas)
        if (fila['id'] != widget.id)
          (id: fila['id'] as String, nombre: fila['nombre'] as String),
    ];
    if (opciones.isEmpty) return sinResultados;
    return ListView.builder(
      shrinkWrap: true,
      itemCount: opciones.length,
      itemBuilder: (_, i) {
        final (:id, :nombre) = opciones[i];
        return CheckboxListTile(
          controlAffinity: ListTileControlAffinity.leading,
          title: Text(nombre),
          value: ahora.containsKey(id),
          onChanged: (si) => _elegir(id, nombre, si!),
        );
      },
    );
  }
}

/// Los que ya están unidos, y cómo separarlos.
class Unidos extends StatefulWidget {
  const Unidos(this.unidos, {super.key});

  /// Cada uno con `tabla`, `id`, `nombre`, `queda` y, si es obra o contacto, `en`.
  final List<Fila> unidos;

  @override
  State<Unidos> createState() => _UnidosState();
}

class _UnidosState extends State<Unidos> {
  bool _guardando = false;

  Future<void> _separar(Fila unido) async {
    final avisos = ScaffoldMessenger.of(context);
    final {
      'tabla': String tabla,
      'id': String id,
      'nombre': String nombre,
      'queda': String queda,
    } = unido;
    setState(() => _guardando = true);
    try {
      await separar(tabla, [id]);
      final ella = tabla == 'empresas' || tabla == 'obras';
      final aviso = '$nombre ${ella ? 'separada' : 'separado'}';
      avisarGuardado(avisos, (
        aviso: aviso,
        paso: _paso(aviso, tabla, queda, [id], unidos: false),
      ));
    } on NoGuardado catch (error) {
      avisos
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(error.mensaje)));
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) => NoSalir(
    mientras: _guardando,
    child: SeccionDeDetalle('Unidos', [
      for (final unido in widget.unidos)
        ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 4,
          ),
          title: Text(unido['nombre'] as String),
          subtitle: switch (unido['en']) {
            final String en => Text(
              '${unido['tabla'] == 'obras' ? 'Obra' : 'Contacto'}, ahora $en',
            ),
            _ => null,
          },
          trailing: TextButton(
            onPressed: _guardando ? null : () => _separar(unido),
            child: const Text('Separar'),
          ),
        ),
    ]),
  );
}
