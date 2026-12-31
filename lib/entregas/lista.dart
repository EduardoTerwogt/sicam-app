import 'package:material_ui/material_ui.dart';

import '../estilo.dart';
import '../etiqueta.dart';
import 'comprobante.dart' show rutaDeEntrega;
import 'copia.dart';
import 'entrega.dart' show dosCifras;
import 'por_enviar.dart';

/// Los folios guardados en el equipo que cumplen [cuales], también sin señal. Al tocar uno se
/// ve su [detalle]: a la derecha en escritorio, y en otra pantalla en el celular.
class ListaDeFolios extends StatefulWidget {
  const ListaDeFolios(
    this.copia, {
    super.key,
    required this.cuales,
    required this.detalle,
    required this.vacio,
    this.conBusqueda = false,
    this.resumen,
  });

  final Copia copia;
  final bool Function(Folio) cuales;
  final Widget Function(Folio) detalle;

  /// Lo que se ve si no hay ninguno.
  final Widget vacio;
  final bool conBusqueda;

  /// Lo que se lee bajo cada folio. Sin él, la obra y el estatus.
  final String Function(Folio)? resumen;

  @override
  State<ListaDeFolios> createState() => _ListaDeFoliosState();
}

class _ListaDeFoliosState extends State<ListaDeFolios> {
  /// Solo donde se puede buscar lo demás.
  int get _tope => widget.conBusqueda ? 100 : widget.copia.folios!.length;

  String? _elegido;
  String _busca = '';

  Copia get _copia => widget.copia;

  static Folio? _buscar(List<Folio> folios, String? folio) =>
      folios.where((f) => f.folio == folio).firstOrNull;

  /// Todas las palabras, en cualquier orden y con o sin acentos.
  bool _encontrado(Folio f) {
    final donde = _sinAcentos('${f.folio} ${f.empresa} ${f.obra ?? ''}');
    return _sinAcentos(_busca).split(RegExp(r'\s+')).every(donde.contains);
  }

  static String _sinAcentos(String texto) =>
      texto.toUpperCase().replaceAllMapped(
        RegExp('[ÁÉÍÓÚÜ]'),
        (letra) => 'AEIOUU'['ÁÉÍÓÚÜ'.indexOf(letra[0]!)],
      );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, espacio) {
      final ancha = espacio.maxWidth >= anchoDeEscritorio;
      return ListenableBuilder(
        listenable: _copia,
        builder: (context, _) {
          final folios = _copia.folios
              ?.where((f) => widget.cuales(f) && _encontrado(f))
              .toList();
          if (folios == null) return SinCopia(_copia);
          // El primero se queda elegido: si llega otro, no cambia lo que se está viendo.
          if (ancha) _elegido ??= folios.firstOrNull?.folio;
          final elegido = !ancha
              ? null
              : _buscar(folios, _elegido) ??
                    // Lo elegido no está en esta búsqueda.
                    (widget.conBusqueda ? folios.firstOrNull : null);
          final lista = Column(
            children: [
              Expanded(
                child: RefreshIndicator(
                  onRefresh: _copia.actualizar,
                  child: ListView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    children: [
                      if (folios.isEmpty && _busca.isNotEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 44),
                          child: Center(child: Text('Sin resultados')),
                        )
                      else if (folios.isEmpty)
                        widget.vacio
                      else
                        _lista(folios, elegido, ancha),
                    ],
                  ),
                ),
              ),
              // Abajo: al aparecer o quitarse no mueve lo que se va a tocar.
              SafeArea(
                top: false,
                child: Column(
                  children: [PorEnviar(_copia), AvisoDeSenal(_copia)],
                ),
              ),
            ],
          );
          final izquierda = !widget.conBusqueda
              ? lista
              : Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                      child: TextField(
                        autocorrect: false,
                        decoration: const InputDecoration(
                          hintText: 'Folio, empresa u obra',
                          prefixIcon: Icon(Icons.search, color: textoSuave),
                        ),
                        onChanged: (valor) =>
                            setState(() => _busca = valor.trim()),
                      ),
                    ),
                    Expanded(child: lista),
                  ],
                );
          return Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(child: izquierda),
              if (ancha && folios.isNotEmpty)
                SizedBox(
                  width: 400,
                  child: elegido == null
                      ? widget.vacio
                      : KeyedSubtree(
                          key: ValueKey(elegido.folio),
                          child: widget.detalle(elegido),
                        ),
                ),
            ],
          );
        },
      );
    },
  );

  Widget _lista(List<Folio> folios, Folio? elegido, bool ancha) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        ...ListTile.divideTiles(
          color: linea,
          tiles: [
            for (final f in folios.take(_tope))
              ListTile(
                title: Text(
                  '${f.folio} · ${f.empresa}',
                  style: const TextStyle(fontWeight: FontWeight.w500),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 4,
                  children: [
                    Text(
                      widget.resumen?.call(f) ?? f.obra ?? 'Sin obra',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (widget.resumen == null && f.estatus != 'Pendiente')
                      Etiqueta(f.estatus),
                  ],
                ),
                trailing: ancha
                    ? null
                    : const Icon(Icons.chevron_right, color: textoSuave),
                selected: f == elegido,
                selectedTileColor: const Color(0xFFEEF5F6),
                selectedColor: texto,
                onTap: () {
                  setState(() => _elegido = f.folio);
                  if (!ancha) _abrir(f);
                },
              ),
          ],
        ),
        if (folios.length > _tope)
          Padding(
            padding: const EdgeInsets.all(14),
            child: Text(
              'Solo se muestran $_tope. Busca para encontrar otro.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    ),
  );

  /// Sigue al día mientras está abierta: el folio puede entregarse o cambiar.
  void _abrir(Folio folio) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      settings: rutaDeEntrega,
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(folio.folio)),
        body: ListenableBuilder(
          listenable: _copia,
          builder: (context, _) {
            final actual = _buscar(_copia.folios!, folio.folio);
            return actual == null || !widget.cuales(actual)
                ? widget.vacio
                : widget.detalle(actual);
          },
        ),
      ),
    ),
  );
}

/// Todavía no hay nada guardado en el equipo.
class SinCopia extends StatelessWidget {
  const SinCopia(this.copia, {super.key});

  final Copia copia;

  @override
  Widget build(BuildContext context) => Center(
    child: copia.aviso == null
        ? const CircularProgressIndicator()
        : Column(
            mainAxisSize: MainAxisSize.min,
            spacing: 16,
            children: [
              Text(copia.aviso!, style: const TextStyle(color: rojo)),
              TextButton(
                onPressed: copia.actualizar,
                child: const Text('Reintentar'),
              ),
            ],
          ),
  );
}

/// Qué tan reciente es lo que se ve, solo si no se pudo actualizar.
class AvisoDeSenal extends StatelessWidget {
  const AvisoDeSenal(this.copia, {super.key});

  final Copia copia;

  @override
  Widget build(BuildContext context) {
    final aviso = copia.aviso;
    if (aviso == null) return const SizedBox.shrink();
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        child: Row(
          spacing: 10,
          children: [
            const Icon(Icons.cloud_off, size: 18, color: textoSuave),
            Expanded(
              child: Text(
                '$aviso · Datos de ${_hora(copia.recibida!)}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

String _hora(DateTime cuando) {
  final hora = '${dosCifras(cuando.hour)}:${dosCifras(cuando.minute)}';
  return DateUtils.isSameDay(cuando, DateTime.now())
      ? hora
      : '${dosCifras(cuando.day)}/${dosCifras(cuando.month)} $hora';
}
