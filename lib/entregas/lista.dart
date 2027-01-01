import 'package:material_ui/material_ui.dart';

import '../cotizador/campos.dart' show escribirNumero;
import '../barra.dart';
import '../campo.dart';
import '../estilo.dart';
import '../etiqueta.dart';
import '../tabla.dart';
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
    this.productos,
    this.tope,
    this.resumen,
    this.alTocar,
    this.tarjeta,
  });

  final Copia copia;
  final bool Function(Folio) cuales;
  final Widget Function(Folio) detalle;

  /// Lo que se ve si no hay ninguno.
  final Widget vacio;

  /// Los que se buscan de cada folio. Si no se dice, los que se ven en su detalle.
  final Iterable<Partida> Function(Folio)? productos;

  /// Cuántos se ven a la vez. Los demás se buscan.
  final int? tope;

  /// Lo que se dice de cada folio en lugar de su estatus: el nombre de la columna y el texto.
  final ({String columna, String Function(Folio) de})? resumen;

  /// En lugar de abrir su detalle.
  final void Function(BuildContext, Folio)? alTocar;

  /// En el celular, en lugar de su renglón. Recibe también lo que se busca.
  final Widget Function(BuildContext, Folio, String)? tarjeta;

  @override
  State<ListaDeFolios> createState() => _ListaDeFoliosState();
}

class _ListaDeFoliosState extends State<ListaDeFolios> {
  int get _tope => widget.tope ?? _copia.folios!.length;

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

  Iterable<Folio>? _encontrados() {
    final folios = _copia.folios?.where(widget.cuales);
    if (_busca.text.trim().isEmpty) return folios;
    final productos =
        widget.productos ??
        (f) => f.partidas.where((p) => p.pendiente || p.conEntrega);
    return folios?.where(
      (f) => coincide(_busca.text, [
        ...f.datos,
        for (final p in productos(f)) p.descripcion,
      ]),
    );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _copia,
    builder: (context, _) {
      final folios = _encontrados()?.toList();
      if (folios == null) return SinCopia(_copia);
      // Solo escribir otra búsqueda cierra lo abierto: un dato que llega no interrumpe una captura.
      final elegido = _buscar(
        _copia.folios!.where(widget.cuales).toList(),
        _elegido,
      );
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

  Widget get _campo => CampoDeBusqueda(
    _busca,
    alCambiar: (_) => setState(() {
      // Lo que esta búsqueda quita se cierra, y no se abre solo al borrarla.
      if (_buscar(_encontrados()?.toList() ?? [], _elegido) == null) {
        _elegido = null;
      }
    }),
  );

  Widget get _nada => _busca.text.trim().isEmpty ? widget.vacio : sinResultados;

  String? _pie(List<Folio> folios) => folios.length > _tope
      ? 'Solo se muestran $_tope. Busca para encontrar otro.'
      : null;

  Widget _tabla(List<Folio> folios, Folio? elegido) {
    final resumen = widget.resumen;
    return Align(
      alignment: Alignment.topCenter,
      child: TarjetaConCabecera(
        cabecera: _campo,
        child: RefreshIndicator(
          onRefresh: _copia.actualizar,
          child: Tabla(
            columnas: [
              columna('Folio', 2, alReducir: true),
              columna('Empresa', 4),
              columna('Obra', 4),
              columna(resumen?.columna ?? '', 3, alReducir: true),
            ],
            vacio: _nada,
            pie: _pie(folios),
            elegida: elegido?.folio,
            recorrer: widget.alTocar == null,
            alTocar: (folio) => widget.alTocar != null
                ? widget.alTocar!(context, _buscar(folios, folio)!)
                : setState(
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
                  estatus: resumen == null
                      ? _parcial(f)
                      : [Etiqueta(resumen.de(f), colores: enAmbar)],
                  ultimo: null,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _enCelular(List<Folio> folios) {
    final tarjeta = widget.tarjeta;
    return Column(
      children: [
        Padding(padding: margenDeBusqueda, child: _campo),
        Expanded(
          child: RefreshIndicator(
            onRefresh: _copia.actualizar,
            child: ListView.separated(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.all(16),
              itemCount: tarjeta == null || folios.isEmpty ? 1 : folios.length,
              separatorBuilder: (_, _) => const SizedBox(height: 16),
              itemBuilder: (context, i) => folios.isEmpty
                  ? _nada
                  : tarjeta == null
                  ? _renglones(folios)
                  : tarjeta(context, folios[i], _busca.text),
            ),
          ),
        ),
      ],
    );
  }

  Widget _renglones(List<Folio> folios) {
    return Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Renglones([
          for (final f in folios.take(_tope))
            ListTile(
              title: Text('${f.folio} · ${f.empresa}', style: negrita),
              subtitle: Text(f.obra ?? 'Sin obra'),
              trailing: AlFinal(_parcial(f)),
              onTap: () => (widget.alTocar ?? _abrir)(context, f),
            ),
        ]),
        if (_pie(folios) case final pie?)
          Text(pie, style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }

  /// Los demás estatus no aportan: ya se sabe por el módulo.
  static List<Widget> _parcial(Folio folio) => [
    if (folio.estatus == 'En parte') Etiqueta(folio.estatus),
  ];

  /// Sigue al día mientras está abierta: el folio puede entregarse o cambiar.
  void _abrir(BuildContext context, Folio folio) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: barra(context, folio.folio),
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

const sinResultados = Vacio('Sin resultados');
const margenDeBusqueda = EdgeInsets.fromLTRB(16, 16, 16, 0);

/// Si entre [donde] están todas las palabras de [busqueda], en cualquier orden y con o sin acentos.
bool coincide(String busqueda, Iterable<String> donde) {
  final todo = _sinAcentos(donde.join(' '));
  return _sinAcentos(busqueda)
      .trim()
      .split(RegExp(r'\s+'))
      .every(todo.contains);
}

String _sinAcentos(String texto) => texto.toUpperCase().replaceAllMapped(
  RegExp('[ÁÉÍÓÚÜÑ]'),
  (letra) => 'AEIOUUN'['ÁÉÍÓÚÜÑ'.indexOf(letra[0]!)],
);

/// Un folio con sus productos en una o dos listas, sin precios.
class DetalleDeEntregas extends StatelessWidget {
  const DetalleDeEntregas(
    this.folio, {
    super.key,
    this.recibio = const [],
    required this.abiertas,
    required this.listas,
    this.comprobantes = const [],
  });

  final Folio folio;

  /// Los datos de la última entrega.
  final FilaDeDatos recibio;

  /// Si los productos se ven al entrar.
  final bool abiertas;

  /// Qué son los productos, cuántas piezas y si van tachados.
  final List<
    ({String titulo, Tono tono, bool ya, List<(String, num?)> productos})
  >
  listas;
  final List<Widget> comprobantes;

  static String _piezas(num? cuantas) =>
      cuantas == null ? '' : escribirNumero(cuantas.toDouble());

  @override
  Widget build(BuildContext context) {
    final estatus = _ListaDeFoliosState._parcial(folio);
    final conAlgo = listas.where((l) => l.productos.isNotEmpty);
    final contacto = [
      if (folio.contacto case final contacto?) ('Contacto', contacto),
      if (folio.telefono case final telefono?) ('Teléfono', telefono),
    ];
    if (enEscritorio(context)) {
      return DetalleEnHoja(
        titulo: folio.folio,
        estatus: estatus,
        datos: [
          [
            ('Empresa', folio.empresa),
            if (folio.obra case final obra?) ('Obra', obra),
            ...contacto,
          ],
          recibio,
        ],
        abiertas: abiertas,
        secciones: [
          for (final lista in conAlgo)
            (
              titulo: lista.titulo,
              tono: lista.tono,
              cuantos: lista.productos.length,
              columnas: const [cantidades],
              renglones: [
                for (final (nombre, cuantas) in lista.productos)
                  (
                    nombre: nombre,
                    bajo: null,
                    celdas: [
                      Text(
                        _piezas(cuantas),
                        style: lista.ya
                            ? numeros.copyWith(color: tachado.color)
                            : numeros,
                      ),
                    ],
                    tachado: lista.ya,
                    elegido: false,
                    alTocar: null,
                  ),
              ],
            ),
        ],
        grupos: [
          if (comprobantes.isNotEmpty)
            (titulo: 'Entregas', renglones: comprobantes),
        ],
      );
    }
    return ListaDeDetalle([
      FichaCompacta(
        titulo: folio.empresa,
        lineas: [folio.obra ?? ''],
        estatus: estatus,
        datos: recibio.isEmpty ? contacto : recibio,
      ),
      if (comprobantes.isNotEmpty) Renglones(comprobantes),
      for (final lista in conAlgo)
        ListaCompacta(
          key: ValueKey(lista.titulo),
          lista.titulo,
          tono: lista.tono,
          abierta: abiertas,
          [
            for (final (nombre, cuantas) in lista.productos)
              RenglonCompacto(
                nombre,
                derecha: _piezas(cuantas),
                tachado: lista.ya,
              ),
          ],
        ),
    ]);
  }
}

/// A quién y cuándo se entregó. Sin lo que no se escribió.
FilaDeDatos datosDeEntrega({
  String? recibe,
  String? fecha,
  String? telefono,
  String? comentarios,
}) => [
  for (final (nombre, valor) in [
    ('Entregado a', recibe),
    ('Fecha de entrega', fecha),
    ('Teléfono', telefono),
    ('Comentarios', comentarios),
  ])
    if (valor != null && valor.trim().isNotEmpty) (nombre, valor),
];

/// Lo entregado y lo que falta de un folio, para sus listas.
extension ProductosDeEntrega on Folio {
  /// Lo que se busca además de sus productos.
  List<String> get datos => [folio, empresa, ?obra];

  List<(String, num?)> get porEntregar => [
    for (final p in pendientes) (p.descripcion, p.falta),
  ];
  List<(String, num?)> get entregados => [
    for (final p in partidas)
      if (p.conEntrega) (p.descripcion, p.pedido == null ? null : p.entregado),
  ];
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
