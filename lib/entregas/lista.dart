import 'package:material_ui/material_ui.dart';

import '../estilo.dart';
import '../etiqueta.dart';
import '../tabla.dart';
import 'comprobante.dart' show rutaDeEntrega;
import 'copia.dart';
import 'entrega.dart' show dosCifras;
import 'por_enviar.dart';

/// Los folios guardados en el equipo que cumplen [cuales], también sin señal. Al tocar uno se
/// ve su [detalle]: junto a la tabla en escritorio, y en otra pantalla en el celular.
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

  /// Lo que se dice de cada folio en lugar de su estatus: el nombre de la columna y el texto.
  final ({String columna, String Function(Folio) de})? resumen;

  @override
  State<ListaDeFolios> createState() => _ListaDeFoliosState();
}

class _ListaDeFoliosState extends State<ListaDeFolios> {
  /// Solo donde se puede buscar lo demás.
  int get _tope => widget.conBusqueda ? 100 : widget.copia.folios!.length;

  String? _elegido;
  final _busca = TextEditingController();

  @override
  void dispose() {
    _busca.dispose();
    super.dispose();
  }

  Copia get _copia => widget.copia;

  static Folio? _buscar(List<Folio> folios, String? folio) =>
      folios.where((f) => f.folio == folio).firstOrNull;

  /// Los que tienen todas las palabras, en cualquier orden y con o sin acentos.
  Iterable<Folio>? _encontrados() {
    final folios = _copia.folios?.where(widget.cuales);
    final texto = _busca.text.trim();
    if (texto.isEmpty) return folios;
    final palabras = _sinAcentos(texto).split(RegExp(r'\s+'));
    return folios?.where((f) {
      final donde = _sinAcentos('${f.folio} ${f.empresa} ${f.obra ?? ''}');
      return palabras.every(donde.contains);
    });
  }

  static String _sinAcentos(String texto) =>
      texto.toUpperCase().replaceAllMapped(
        RegExp('[ÁÉÍÓÚÜ]'),
        (letra) => 'AEIOUU'['ÁÉÍÓÚÜ'.indexOf(letra[0]!)],
      );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _copia,
    builder: (context, _) {
      final folios = _encontrados()?.toList();
      if (folios == null) return SinCopia(_copia);
      final elegido = _buscar(folios, _elegido);
      return ConDetalle(
        tabla: ConAvisos(
          _copia,
          child: enEscritorio(context)
              ? _tabla(folios, elegido)
              : _enCelular(folios),
        ),
        detalle: elegido == null
            ? null
            : KeyedSubtree(
                key: ValueKey(elegido.folio),
                child: widget.detalle(elegido),
              ),
        alCerrar: () => setState(() => _elegido = null),
      );
    },
  );

  Widget _campo(String sugerencia) => TextField(
    controller: _busca,
    autocorrect: false,
    decoration: InputDecoration(
      hintText: sugerencia,
      prefixIcon: const Icon(Icons.search, color: textoSuave),
    ),
    onChanged: (_) => setState(() {
      // Lo que esta búsqueda quita se cierra, y no se abre solo al borrarla.
      if (_buscar(_encontrados()?.toList() ?? [], _elegido) == null) {
        _elegido = null;
      }
    }),
  );

  Widget get _nada =>
      _busca.text.trim().isEmpty ? widget.vacio : const Vacio('Sin resultados');

  String? _pie(List<Folio> folios) => folios.length > _tope
      ? 'Solo se muestran $_tope. Busca para encontrar otro.'
      : null;

  Widget _tabla(List<Folio> folios, Folio? elegido) {
    final resumen = widget.resumen;
    return Align(
      alignment: Alignment.topCenter,
      child: TarjetaConCabecera(
        cabecera: widget.conBusqueda ? _campo('Buscar') : null,
        child: RefreshIndicator(
          onRefresh: _copia.actualizar,
          child: Tabla(
            columnas: [
              columna('Folio', 2, alReducir: true),
              columna('Empresa y obra', 5),
              columna(resumen?.columna ?? 'Estatus', 3, alReducir: true),
            ],
            vacio: _nada,
            pie: _pie(folios),
            elegida: elegido?.folio,
            alTocar: (folio) => setState(
              () => _elegido = folio == elegido?.folio ? null : folio,
            ),
            filas: [
              for (final f in folios.take(_tope))
                (
                  clave: f.folio,
                  titulo: f.folio,
                  fecha: null,
                  empresa: f.empresa,
                  obra: f.obra ?? 'Sin obra',
                  estatus: [
                    resumen == null
                        ? Etiqueta(f.estatus)
                        : Etiqueta(resumen.de(f), colores: enAmbar),
                  ],
                  ultimo: null,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _enCelular(List<Folio> folios) => Column(
    children: [
      if (widget.conBusqueda)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: _campo('Folio, empresa u obra'),
        ),
      Expanded(
        child: RefreshIndicator(
          onRefresh: _copia.actualizar,
          child: ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.all(16),
            children: [folios.isEmpty ? _nada : _tarjetas(folios)],
          ),
        ),
      ),
    ],
  );

  Widget _tarjetas(List<Folio> folios) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: [
        ...ListTile.divideTiles(
          color: linea,
          tiles: [
            for (final f in folios.take(_tope))
              ListTile(
                title: Text('${f.folio} · ${f.empresa}', style: negrita),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 6,
                  children: [
                    Text(f.obra ?? 'Sin obra'),
                    if (widget.resumen case final resumen?)
                      Etiqueta(
                        '${resumen.de(f)} ${resumen.columna.toLowerCase()}',
                        colores: enAmbar,
                      )
                    else
                      Etiqueta(f.estatus),
                  ],
                ),
                trailing: const Icon(Icons.chevron_right, color: acento),
                onTap: () => _abrir(f),
              ),
          ],
        ),
        if (_pie(folios) case final pie?)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(pie, style: Theme.of(context).textTheme.bodySmall),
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

/// Una lista con sus avisos abajo: al aparecer o quitarse no mueven lo que se va a tocar.
class ConAvisos extends StatelessWidget {
  const ConAvisos(this.copia, {super.key, required this.child});

  final Copia copia;
  final Widget child;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(child: child),
      SafeArea(
        top: false,
        child: Column(children: [PorEnviar(copia), AvisoDeSenal(copia)]),
      ),
    ],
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
