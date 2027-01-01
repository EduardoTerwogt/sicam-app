import 'dart:math';

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import 'campo.dart' show asterisco;
import 'cotizador/calculos.dart' show cifra;
import 'estilo.dart';
import 'teclado.dart';

/// Una tarjeta con su encabezado: un título, o los filtros de una tabla.
class TarjetaConCabecera extends StatelessWidget {
  const TarjetaConCabecera({
    super.key,
    this.titulo,
    this.cabecera,
    required this.child,
  });

  final String? titulo;

  /// A la derecha del título, o todo el encabezado si no hay título.
  final Widget? cabecera;
  final Widget child;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (titulo != null || cabecera != null)
          Container(
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            decoration: const BoxDecoration(
              border: Border(bottom: BorderSide(color: linea)),
            ),
            child: titulo == null
                ? cabecera
                : Row(
                    children: [
                      Expanded(
                        child: Text(
                          titulo!,
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      ?cabecera,
                    ],
                  ),
          ),
        Flexible(child: child),
      ],
    ),
  );
}

/// Una tabla de escritorio a todo lo ancho. Con [detalle], se reduce y el detalle ocupa la
/// mayor parte. Si no caben juntos queda solo uno de los dos.
class ConDetalle extends StatelessWidget {
  const ConDetalle({
    super.key,
    required this.tabla,
    required this.detalle,
    required this.alCerrar,
  });

  final Widget tabla;

  /// Su `key` dice de qué renglón es.
  final Widget? detalle;
  final VoidCallback alCerrar;

  @override
  Widget build(BuildContext context) {
    final escritorio = enEscritorio(context);
    final detalle = this.detalle;
    final juntos = MediaQuery.sizeOf(context).width >= 1200;
    return PopScope(
      // Regresar cierra primero el detalle.
      canPop: detalle == null,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) alCerrar();
      },
      child: Padding(
        padding: escritorio
            ? margenDeEscritorio
            : EdgeInsets.all(detalle == null ? 0 : 16),
        child: LayoutBuilder(
          builder: (context, espacio) => Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Sin lugar para los dos, la tabla se oculta pero sigue ahí: al cerrar no se vuelve
              // a pedir.
              Offstage(
                offstage: !juntos && detalle != null,
                child: SizedBox(
                  width: detalle == null || !juntos ? espacio.maxWidth : 288,
                  child: tabla,
                ),
              ),
              if (detalle != null)
                Expanded(
                  key: const ValueKey('detalle'),
                  child: Padding(
                    padding: EdgeInsets.only(left: juntos ? 10 : 0),
                    child: AlLado(
                      child: _Abrir(key: detalle.key, child: detalle),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// El detalle está junto a su tabla, no en otra pantalla.
class AlLado extends InheritedWidget {
  const AlLado({super.key, required super.child});

  static AlLado? de(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AlLado>();

  @override
  bool updateShouldNotify(AlLado anterior) => false;
}

class _Abrir extends StatelessWidget {
  const _Abrir({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder(
    tween: Tween(begin: 0.0, end: 1.0),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    curve: Curves.easeOut,
    builder: (_, avance, contenido) => Opacity(
      opacity: avance,
      child: Transform.translate(
        offset: Offset(12 * (1 - avance), 0),
        child: contenido,
      ),
    ),
    child: child,
  );
}

/// Lo que se desplaza en un detalle, junto a su tabla o en otra pantalla.
class ListaDeDetalle extends StatelessWidget {
  const ListaDeDetalle(this.children, {super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => ListView.separated(
    padding: EdgeInsets.all(AlLado.de(context) == null ? 16 : 0),
    itemCount: children.length,
    separatorBuilder: (_, _) =>
        SizedBox(height: enEscritorio(context) ? 10 : 16),
    itemBuilder: (_, i) => children[i],
  );
}

/// [ancho] es su parte del renglón; reducida, la tabla solo deja las de [alReducir]. La de
/// [dinero] mide siempre lo mismo.
typedef Columna = ({String nombre, int ancho, bool alReducir, bool dinero});

/// Un renglón de [Tabla]. Reducida, solo quedan título, empresa y estatus.
typedef FilaDeTabla = ({
  String clave,
  String titulo,
  String? fecha,
  String empresa,
  String? obra,
  List<Widget> estatus,

  /// La última columna: un total o un texto.
  Widget? ultimo,
});

/// Lo que rodea el contenido de un módulo.
const margenDeEscritorio = EdgeInsets.symmetric(horizontal: 16, vertical: 12);

Columna columna(
  String nombre,
  int ancho, {
  bool alReducir = false,
  bool dinero = false,
}) => (nombre: nombre, ancho: ancho, alReducir: alReducir, dinero: dinero);

class Tabla extends StatefulWidget {
  const Tabla({
    super.key,
    required this.columnas,
    required this.filas,
    required this.alTocar,
    this.elegida,
    this.recorrer = true,
    this.deProductos = false,
    this.vacio,
    this.pie,
  });

  /// En el orden de [FilaDeTabla].
  final List<Columna> columnas;
  final List<FilaDeTabla> filas;
  final ValueChanged<String> alTocar;

  /// La que tiene su detalle abierto.
  final String? elegida;

  /// Falso si tocar una fila lleva a otra pantalla: con las flechas no se abre.
  final bool recorrer;

  /// El título es un producto: va sin negritas.
  final bool deProductos;

  /// En lugar de la tabla, si no hay filas.
  final Widget? vacio;
  final String? pie;

  @override
  State<Tabla> createState() => _TablaState();
}

class _TablaState extends State<Tabla> {
  /// La última que se abrió.
  late String? _vista = widget.elegida;
  final _renglonVisto = GlobalKey();

  @override
  void didUpdateWidget(Tabla anterior) {
    super.didUpdateWidget(anterior);
    if (widget.elegida == anterior.elegida) return;
    _vista = widget.elegida ?? anterior.elegida;
    // Al reducirse cambian de alto los renglones: el que se tocó no se debe ir de la vista.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final renglon = _renglonVisto.currentContext;
      if (renglon != null) _mostrar(renglon);
    });
  }

  bool get _reducida => widget.elegida != null;

  @override
  Widget build(BuildContext context) {
    if (widget.filas.isEmpty && widget.vacio != null) {
      return SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        child: widget.vacio,
      );
    }
    final chica = Theme.of(context).textTheme.bodySmall!;
    return _recorrida(
      Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _renglon(
            alto: 32,
            celdas: [
              for (final c in widget.columnas)
                if (!_reducida || c.alReducir)
                  Text(
                    c.nombre,
                    style: chica,
                    textAlign:
                        c.dinero || _reducida && c != widget.columnas.first
                        ? TextAlign.right
                        : null,
                  ),
            ],
          ),
          Flexible(
            child: ListView.builder(
              shrinkWrap: true,
              // Lo que se pudo mover un renglón al reducirse.
              scrollCacheExtent: const ScrollCacheExtent.pixels(1000),
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: widget.filas.length + (widget.pie == null ? 0 : 1),
              itemBuilder: (context, i) => i == widget.filas.length
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(widget.pie!, style: chica),
                    )
                  : _fila(context, widget.filas[i], par: i.isOdd),
            ),
          ),
        ],
      ),
    );
  }

  /// Con las flechas se abre la de junto. En Inicio no: ahí abrir lleva a otra pantalla.
  Widget _recorrida(Widget tabla) =>
      !widget.recorrer ||
          context.findAncestorWidgetOfExactType<ConDetalle>() == null
      ? tabla
      : ConFlechas(
          mover: (pasos) {
            final filas = widget.filas;
            if (filas.isEmpty) return;
            final i = filas.indexWhere((f) => f.clave == widget.elegida);
            final otra = i < 0 ? 0 : (i + pasos).clamp(0, filas.length - 1);
            if (otra != i) widget.alTocar(filas[otra].clave);
          },
          child: tabla,
        );

  Widget _fila(BuildContext context, FilaDeTabla fila, {required bool par}) {
    final chica = Theme.of(context).textTheme.bodySmall;
    final abierta = fila.clave == widget.elegida;
    final titulo = Text(
      fila.titulo,
      style: widget.deProductos ? null : negrita,
    );
    Widget estatus(WrapAlignment lado) => Wrap(
      alignment: lado,
      spacing: 4,
      runSpacing: 4,
      children: fila.estatus,
    );
    return Semantics(
      key: fila.clave == _vista ? _renglonVisto : null,
      button: true,
      selected: abierta,
      expanded: abierta,
      child: Material(
        color: abierta
            ? abierto
            : par
            ? folioPar
            : Colors.white,
        child: InkWell(
          hoverColor: abierta ? abierto : alPasar,
          onTap: () => widget.alTocar(fila.clave),
          child: _renglon(
            alto: 36,
            celdas: _reducida
                ? [
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        titulo,
                        Text(
                          fila.empresa,
                          style: chica,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                    estatus(WrapAlignment.end),
                  ]
                : [
                    titulo,
                    if (fila.fecha case final fecha?)
                      Text(fecha, style: const TextStyle(color: textoSuave)),
                    Text(fila.empresa),
                    Text(
                      fila.obra ?? '',
                      style: const TextStyle(color: textoSuave),
                    ),
                    estatus(WrapAlignment.start),
                    ?fila.ultimo,
                  ],
          ),
        ),
      ),
    );
  }

  Widget _renglon({required double alto, required List<Widget> celdas}) =>
      Container(
        constraints: BoxConstraints(minHeight: alto),
        padding: EdgeInsets.symmetric(
          horizontal: _reducida ? 12 : 16,
          vertical: 5,
        ),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: linea)),
        ),
        child: Row(
          spacing: _reducida ? 8 : 16,
          children: [
            for (final (i, celda) in celdas.indexed)
              if (_reducida && i > 0)
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 148),
                  child: celda,
                )
              else if (!_reducida && widget.columnas[i].dinero)
                SizedBox(width: anchoDeDinero, child: celda)
              else
                Expanded(
                  flex: _reducida ? 1 : widget.columnas[i].ancho,
                  child: celda,
                ),
          ],
        ),
      );
}

const anchoDeDinero = 124.0;

/// Un importe en una columna: el signo a la izquierda y la cifra a la derecha.
class Dinero extends StatelessWidget {
  const Dinero(this.importe, {super.key, this.estilo});

  final double importe;
  final TextStyle? estilo;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 24),
    child: Row(
      spacing: 4,
      children: [
        Text(
          importe < 0 ? r'−$' : r'$',
          style: const TextStyle(color: textoSuave),
        ),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(cifra(importe.abs()), style: numeros.merge(estilo)),
          ),
        ),
      ],
    ),
  );
}

/// Una columna de una [Hoja], además de la del producto. Las de [dinero] van a la derecha y
/// las demás, al centro.
typedef ColumnaDeHoja = ({String nombre, double ancho, bool dinero});

const ColumnaDeHoja cantidades = (nombre: 'Cantidad', ancho: 96, dinero: false);
ColumnaDeHoja columnaDeDinero(String nombre) =>
    (nombre: nombre, ancho: 124, dinero: true);

/// Un renglón de una [Hoja]. [bajo] aclara algo del producto.
typedef RenglonDeHoja = ({
  String nombre,
  String? bajo,
  List<Widget?> celdas,
  bool tachado,
  bool elegido,
  VoidCallback? alTocar,
});

/// De qué son unos productos: lo entregado se ve en verde y lo pendiente, en ámbar, muy suaves.
enum Tono {
  neutro(Colors.white, renglonPar, folioPar, texto),
  entregado(
    Color(0xFFF3FAF6),
    Color(0xFFF7FCF9),
    Color(0xFFF7FCF9),
    Color(0xFF2C6B49),
    (Icons.check, listo),
  ),
  pendiente(
    Color(0xFFFFF9EE),
    Color(0xFFFFFCF6),
    Color(0xFFFFFCF6),
    Color(0xFF80591C),
    (Icons.schedule, Color(0xFFC27A00)),
  );

  const Tono(
    this.cabeza,
    this.par,
    this.parEnCelular,
    this.letra, [
    this.icono,
  ]);

  /// El fondo del título.
  final Color cabeza;

  /// El fondo de los renglones pares.
  final Color par;
  final Color parEnCelular;

  /// El título en el celular, donde no lleva ícono.
  final Color letra;
  final (IconData, Color)? icono;
}

typedef SeccionDeHoja = ({
  String titulo,
  Tono tono,

  /// Las notas no cuentan.
  int cuantos,
  List<ColumnaDeHoja> columnas,
  List<RenglonDeHoja> renglones,
});

/// El encabezado de los productos en escritorio, o uno de sus renglones: así miden lo mismo.
class FilaDeHoja extends StatelessWidget {
  const FilaDeHoja({
    super.key,
    this.numero,
    required this.columnas,
    required this.producto,
    required this.celdas,
    this.elegido = false,
    this.tono = Tono.neutro,
    this.alTocar,
  });

  /// Nulo en el encabezado.
  final int? numero;
  final List<ColumnaDeHoja> columnas;
  final Widget producto;
  final List<Widget?> celdas;
  final bool elegido;
  final Tono tono;
  final VoidCallback? alTocar;

  /// El encabezado con los nombres de las columnas.
  FilaDeHoja.encabezado(this.columnas, this.producto, {super.key})
    : numero = null,
      celdas = [for (final c in columnas) Text(c.nombre)],
      elegido = false,
      tono = Tono.neutro,
      alTocar = null;

  @override
  Widget build(BuildContext context) {
    final numero = this.numero;
    final chica = letraDeCelda(context);
    const curva = BorderRadius.all(Radius.circular(7));
    final fila = Container(
      constraints: BoxConstraints(minHeight: numero == null ? 30 : 22),
      padding: const EdgeInsets.only(right: 12),
      child: Row(
        children: [
          SizedBox(
            width: 40,
            child: Text(
              numero == null ? '#' : '$numero',
              textAlign: TextAlign.center,
              style: numero == null
                  ? chica
                  : numeros.copyWith(color: textoSuave),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: producto,
            ),
          ),
          for (final (i, columna) in columnas.indexed)
            SizedBox(
              width: columna.ancho,
              child: Align(
                alignment: columna.dinero
                    ? Alignment.centerRight
                    : Alignment.center,
                heightFactor: 1,
                child: celdas[i],
              ),
            ),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: numero == null
          ? DefaultTextStyle.merge(style: chica, child: fila)
          : Material(
              color: elegido
                  ? abierto
                  : numero.isEven
                  ? tono.par
                  : Colors.white,
              borderRadius: curva,
              child: alTocar == null
                  ? fila
                  : InkWell(
                      borderRadius: curva,
                      hoverColor: alPasar,
                      onTap: alTocar,
                      child: fila,
                    ),
            ),
    );
  }
}

/// La letra más chica de escritorio: nombres de columnas y de datos.
TextStyle letraDeCelda(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall!
        .copyWith(fontSize: 11, height: 14 / 11);

/// Un grupo de archivos al final de un detalle de escritorio.
typedef GrupoDeArchivos = ({String titulo, List<Widget> renglones});

/// El detalle de un folio en escritorio: sus datos siempre a la vista y, abajo, los productos y
/// los archivos, que se desplazan juntos.
class DetalleEnHoja extends StatefulWidget {
  const DetalleEnHoja({
    super.key,
    required this.titulo,
    this.estatus = const [],
    this.acciones = const [],
    required this.datos,
    required this.secciones,
    this.abiertas,
    this.totales,
    this.grupos = const [],
    this.aLado,
  });

  final String titulo;
  final List<Widget> estatus;
  final List<Widget> acciones;
  final List<FilaDeDatos> datos;
  final List<SeccionDeHoja> secciones;

  /// Cómo se ven los productos al entrar; un clic en su título los abre o los cierra. Nulo si
  /// siempre están abiertos.
  final bool? abiertas;

  /// Al pie de los productos, siempre a la vista.
  final Widget? totales;
  final List<GrupoDeArchivos> grupos;

  /// A la derecha de los productos.
  final Widget? aLado;

  @override
  State<DetalleEnHoja> createState() => _DetalleEnHojaState();
}

class _DetalleEnHojaState extends State<DetalleEnHoja> {
  /// Las secciones que ya se abrieron o cerraron, por su título.
  final Map<String, bool> _tocadas = {};

  @override
  Widget build(BuildContext context) {
    final DetalleEnHoja(:secciones, :grupos, :aLado) = widget;
    // Si no caben dos listas juntas, van una debajo de otra.
    final juntas =
        secciones.length == 2 && MediaQuery.sizeOf(context).width >= 1200;
    return Padding(
      padding: AlLado.de(context) == null
          ? margenDeEscritorio
          : EdgeInsets.zero,
      child: LayoutBuilder(
        builder: (context, espacio) {
          // En una ventana baja todo se desplaza: si no, no quedaría lugar para productos.
          final todo = espacio.maxHeight < 420 && aLado == null;
          final arriba = Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 10,
              children: [
                CabezaDeDetalle(
                  widget.titulo,
                  estatus: widget.estatus,
                  acciones: widget.acciones,
                ),
                FranjaDeDatos(widget.datos),
              ],
            ),
          );
          final hoja = CustomScrollView(
            slivers: [
              if (todo) SliverToBoxAdapter(child: arriba),
              if (juntas)
                SliverCrossAxisGroup(
                  slivers: [
                    for (final (i, seccion) in secciones.indexed)
                      SliverPadding(
                        padding: EdgeInsets.only(
                          left: i == 0 ? 0 : 6,
                          right: i == 0 ? 6 : 0,
                          bottom: 12,
                        ),
                        sliver: _seccion(seccion),
                      ),
                  ],
                )
              else
                for (final seccion in secciones)
                  SliverPadding(
                    padding: const EdgeInsets.only(bottom: 12),
                    sliver: _seccion(seccion),
                  ),
              if (grupos.isNotEmpty)
                SliverToBoxAdapter(
                  child: _Reticula([for (final g in grupos) _grupo(g)]),
                ),
            ],
          );
          return Column(
            children: [
              if (!todo) arriba,
              Expanded(
                child: aLado == null
                    ? hoja
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 12,
                        children: [
                          Expanded(child: hoja),
                          SizedBox(
                            width: 250,
                            child: SingleChildScrollView(child: aLado),
                          ),
                        ],
                      ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _seccion(SeccionDeHoja seccion) {
    final plegable = widget.abiertas != null;
    final abierta = _tocadas[seccion.titulo] ?? widget.abiertas ?? true;
    final totales = widget.totales;
    final arriba = _curva.topLeft;
    final cuerpo = SliverMainAxisGroup(
      slivers: [
        PinnedHeaderSliver(
          // Bajo las esquinas redondas no se asoman los renglones.
          child: ColoredBox(
            color: fondo,
            child: Material(
              color: Colors.white,
              clipBehavior: Clip.antiAlias,
              borderRadius: abierta || totales != null
                  ? BorderRadius.vertical(top: arriba)
                  : _curva,
              child: Column(
                children: [
                  if (plegable)
                    CabezaDeSeccion(
                      seccion,
                      abierta: abierta,
                      alTocar: () =>
                          setState(() => _tocadas[seccion.titulo] = !abierta),
                    ),
                  if (abierta)
                    FilaDeHoja.encabezado(
                      seccion.columnas,
                      Text(
                        plegable
                            ? 'Producto'
                            : '${seccion.titulo} · ${seccion.cuantos}',
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        if (abierta) ...[
          SliverList.builder(
            itemCount: seccion.renglones.length,
            itemBuilder: (context, i) =>
                _renglon(context, i + 1, seccion, seccion.renglones[i]),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 8)),
        ],
      ],
    );
    return DecoratedSliver(
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: _curva,
      ),
      sliver: DecoratedSliver(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: _curva,
          border: Border.all(color: linea),
        ),
        sliver: totales == null
            ? cuerpo
            : _ConPie(cuerpo: cuerpo, pie: totales),
      ),
    );
  }

  Widget _renglon(
    BuildContext context,
    int numero,
    SeccionDeHoja seccion,
    RenglonDeHoja renglon,
  ) => _ALaVista(
    renglon.elegido,
    child: FilaDeHoja(
      numero: numero,
      columnas: seccion.columnas,
      tono: seccion.tono,
      elegido: renglon.elegido,
      alTocar: renglon.alTocar,
      producto: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(renglon.nombre, style: renglon.tachado ? tachado : null),
          if (renglon.bajo case final bajo?)
            Text(bajo, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
      celdas: renglon.celdas,
    ),
  );

  Widget _grupo(GrupoDeArchivos grupo) => Card(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
          child: Text(
            grupo.titulo,
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        ...grupo.renglones,
      ],
    ),
  );
}

/// Al elegirse, la lista se mueve para que se vea completo.
class _ALaVista extends StatefulWidget {
  const _ALaVista(this.elegido, {required this.child});

  final bool elegido;
  final Widget child;

  @override
  State<_ALaVista> createState() => _ALaVistaState();
}

class _ALaVistaState extends State<_ALaVista> {
  @override
  void didUpdateWidget(_ALaVista anterior) {
    super.didUpdateWidget(anterior);
    if (!widget.elegido || anterior.elegido) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _mostrar(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Mueve la lista solo si hace falta.
void _mostrar(BuildContext renglon) {
  for (final orilla in [
    ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
    ScrollPositionAlignmentPolicy.keepVisibleAtStart,
  ]) {
    Scrollable.ensureVisible(renglon, alignmentPolicy: orilla);
  }
}

/// La de una tarjeta de escritorio.
const _curva = BorderRadius.all(Radius.circular(curvaDeEscritorio));

/// El título de unos productos; al tocarlo se abren o se cierran.
class CabezaDeSeccion extends StatelessWidget {
  const CabezaDeSeccion(
    this.seccion, {
    super.key,
    required this.abierta,
    required this.alTocar,
  });

  final SeccionDeHoja seccion;
  final bool abierta;
  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => Material(
    color: seccion.tono.cabeza,
    child: Semantics(
      button: true,
      expanded: abierta,
      child: InkWell(
        onTap: alTocar,
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          padding: const EdgeInsets.only(left: 16, right: 12),
          child: Row(
            spacing: 8,
            children: [
              if (seccion.tono.icono case (final icono, final color))
                Icon(icono, size: 17, color: color),
              Expanded(
                child: Text.rich(
                  TextSpan(
                    text: seccion.titulo,
                    children: [
                      TextSpan(
                        text: '  ${seccion.cuantos}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ),
              CircleAvatar(
                radius: 13,
                backgroundColor: const Color(0x0F14212B),
                child: _Flecha(abierta, tamano: 18),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

/// Hacia abajo si está cerrado y hacia arriba si está abierto.
class _Flecha extends StatelessWidget {
  const _Flecha(this.abierto, {required this.tamano, this.color = texto});

  final bool abierto;
  final double tamano;
  final Color color;

  @override
  Widget build(BuildContext context) => AnimatedRotation(
    turns: abierto ? 0.5 : 0,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 150),
    child: Icon(Icons.expand_more, size: tamano, color: color),
  );
}

enum _Parte { cuerpo, pie }

/// [cuerpo] y, debajo, [pie]. Mientras no se llega al final, el pie se queda en la orilla de abajo
/// y los renglones pasan por detrás.
class _ConPie
    extends SlottedMultiChildRenderObjectWidget<_Parte, RenderObject> {
  const _ConPie({required this.cuerpo, required this.pie});

  /// Un sliver.
  final Widget cuerpo;
  final Widget pie;

  @override
  Iterable<_Parte> get slots => _Parte.values;

  @override
  Widget childForSlot(_Parte parte) => switch (parte) {
    _Parte.cuerpo => cuerpo,
    _Parte.pie => pie,
  };

  @override
  _RenderConPie createRenderObject(BuildContext context) => _RenderConPie();
}

class _RenderConPie extends RenderSliver
    with
        RenderSliverHelpers,
        SlottedContainerRenderObjectMixin<_Parte, RenderObject> {
  RenderSliver get _cuerpo => childForSlot(_Parte.cuerpo)! as RenderSliver;
  RenderBox get _pie => childForSlot(_Parte.pie)! as RenderBox;

  /// Dónde se dibuja el pie.
  double _lugar = 0;

  @override
  void performLayout() {
    _cuerpo.layout(constraints, parentUsesSize: true);
    final cuerpo = _cuerpo.geometry!;
    if (cuerpo.scrollOffsetCorrection != null) {
      geometry = SliverGeometry(
        scrollOffsetCorrection: cuerpo.scrollOffsetCorrection,
      );
      return;
    }
    _pie.layout(constraints.asBoxConstraints(), parentUsesSize: true);
    final alto = _pie.size.height;
    final cabe = constraints.remainingPaintExtent;
    final suyo = cuerpo.scrollExtent - constraints.scrollOffset;
    _lugar = min(suyo, max(cabe - alto, 0));
    final total = cuerpo.scrollExtent + alto;
    geometry = SliverGeometry(
      scrollExtent: total,
      paintExtent: max(cuerpo.paintExtent, _lugar + alto).clamp(0, cabe),
      layoutExtent: (suyo + alto).clamp(0, cabe),
      maxPaintExtent: total,
      cacheExtent: calculateCacheOffset(constraints, from: 0, to: total),
      hasVisualOverflow: true,
    );
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!geometry!.visible) return;
    if (_cuerpo.geometry!.visible) context.paintChild(_cuerpo, offset);
    context.paintChild(_pie, offset + Offset(0, _lugar));
  }

  @override
  bool hitTestChildren(
    SliverHitTestResult result, {
    required double mainAxisPosition,
    required double crossAxisPosition,
  }) =>
      hitTestBoxChild(
        BoxHitTestResult.wrap(result),
        _pie,
        mainAxisPosition: mainAxisPosition,
        crossAxisPosition: crossAxisPosition,
      ) ||
      // Lo que tapa el pie no se puede tocar.
      mainAxisPosition < _lugar &&
          _cuerpo.hitTest(
            result,
            mainAxisPosition: mainAxisPosition,
            crossAxisPosition: crossAxisPosition,
          );

  @override
  double childMainAxisPosition(RenderObject child) =>
      child == _pie ? _lugar : 0;

  @override
  double childScrollOffset(RenderObject child) =>
      child == _pie ? _cuerpo.geometry!.scrollExtent : 0;

  @override
  void applyPaintTransform(RenderObject child, Matrix4 transform) {
    if (child == _pie) applyPaintTransformForBoxChild(_pie, transform);
  }
}

/// Arriba de un detalle de escritorio: de qué es, su estatus y lo que se puede hacer.
class CabezaDeDetalle extends StatelessWidget {
  const CabezaDeDetalle(
    this.titulo, {
    super.key,
    this.estatus = const [],
    this.acciones = const [],
  });

  final String titulo;
  final List<Widget> estatus;
  final List<Widget> acciones;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 34),
    padding: const EdgeInsets.only(left: 4),
    child: Row(
      spacing: 10,
      children: [
        Expanded(
          child: Wrap(
            spacing: 10,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(titulo, style: Theme.of(context).textTheme.headlineSmall),
              ...estatus,
            ],
          ),
        ),
        ...acciones,
      ],
    ),
  );
}

/// Nombre y valor de cada dato.
typedef FilaDeDatos = List<(String, String)>;

/// Los datos de un detalle de escritorio, en celdas.
class FranjaDeDatos extends StatelessWidget {
  const FranjaDeDatos(this.filas, {super.key});

  final List<FilaDeDatos> filas;

  /// Hasta cinco por fila, con las mismas columnas en todas.
  static const _anchos = [12, 11, 10, 9, 14];

  @override
  Widget build(BuildContext context) {
    final conAlgo = filas.where((fila) => fila.isNotEmpty);
    return Card(
      child: Column(
        children: [
          for (final (i, fila) in conAlgo.indexed) ...[
            if (i > 0) const Divider(),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (i, (nombre, valor)) in fila.indexed)
                    Expanded(
                      flex: switch (fila.length) {
                        // La última toma lo que sobra.
                        4 when i == 3 => _anchos[3] + _anchos[4],
                        _ => _anchos[i],
                      },
                      child: Container(
                        padding: const EdgeInsets.fromLTRB(16, 7, 16, 8),
                        decoration: i == 0
                            ? null
                            : const BoxDecoration(
                                border: Border(left: BorderSide(color: linea)),
                              ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 1,
                          children: [
                            Text(nombre, style: letraDeCelda(context)),
                            Text(valor, style: numeros),
                          ],
                        ),
                      ),
                    ),
                  if (fila.length < 4)
                    Spacer(
                      flex: _anchos
                          .skip(fila.length)
                          .fold(0, (suma, ancho) => suma + ancho),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Un archivo de un [GrupoDeArchivos]: qué es y, a la derecha, cómo abrirlo.
class RenglonDeArchivo extends StatelessWidget {
  const RenglonDeArchivo(
    this.titulo,
    this.detalle, {
    super.key,
    this.alTocar,
    this.derecha = const [],
  });

  final String titulo;
  final String detalle;
  final VoidCallback? alTocar;
  final List<Widget> derecha;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 44),
    margin: const EdgeInsets.symmetric(horizontal: 16),
    padding: const EdgeInsets.symmetric(vertical: 5),
    decoration: const BoxDecoration(
      border: Border(top: BorderSide(color: linea)),
    ),
    child: Row(
      spacing: 10,
      children: [
        Expanded(
          child: Semantics(
            button: alTocar != null,
            child: InkWell(
              onTap: alTocar,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(titulo),
                  Text(detalle, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ),
          ),
        ),
        ...derecha,
      ],
    ),
  );
}

/// La letra de las listas compactas del celular.
const letraCompacta = TextStyle(fontSize: 14, height: 20 / 14);

const tachado = TextStyle(
  color: Color(0xFF6B7885),
  decoration: TextDecoration.lineThrough,
);

/// `Material` pone su propia letra: hay que dársela.
TextStyle letraDeRenglon(BuildContext context) =>
    Theme.of(context).textTheme.bodyMedium!.merge(letraCompacta);

/// Los productos en el celular: uno por renglón, para ver muchos sin desplazarse.
class ListaCompacta extends StatefulWidget {
  const ListaCompacta(
    this.titulo,
    this.renglones, {
    super.key,
    this.tono = Tono.neutro,
    this.abierta,
    this.alEditar,
    this.pie,
  });

  final String titulo;
  final List<RenglonCompacto> renglones;
  final Tono tono;

  /// Cómo se ve al entrar; al tocar el título se abre o se cierra. Nulo si siempre está abierta.
  final bool? abierta;
  final VoidCallback? alEditar;
  final Widget? pie;

  @override
  State<ListaCompacta> createState() => _ListaCompactaState();
}

class _ListaCompactaState extends State<ListaCompacta>
    with AutomaticKeepAliveClientMixin {
  late bool _abierta = widget.abierta ?? true;

  // Al desplazarse lejos y volver, sigue como se dejó.
  @override
  bool get wantKeepAlive => widget.abierta != null;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final ListaCompacta(:tono, :pie, :alEditar) = widget;
    final plegable = widget.abierta != null;
    final titulo = Container(
      constraints: const BoxConstraints(minHeight: 44),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
      child: Row(
        spacing: 8,
        children: [
          Expanded(
            child: Text(
              widget.titulo,
              style: Theme.of(context).textTheme.bodyMedium!
                  .merge(negrita)
                  .copyWith(color: tono.letra),
            ),
          ),
          if (alEditar != null) _Editar(alEditar),
          if (plegable) _Flecha(_abierta, tamano: 24, color: tono.letra),
        ],
      ),
    );
    return Card(
      clipBehavior: Clip.antiAlias,
      child: DefaultTextStyle.merge(
        style: letraCompacta,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: tono.cabeza,
              child: plegable
                  ? Semantics(
                      button: true,
                      expanded: _abierta,
                      child: InkWell(
                        onTap: () => setState(() => _abierta = !_abierta),
                        child: titulo,
                      ),
                    )
                  : titulo,
            ),
            if (_abierta)
              for (final (i, renglon) in widget.renglones.indexed)
                Material(
                  color: i.isOdd ? tono.parEnCelular : Colors.white,
                  textStyle: letraDeRenglon(context),
                  child: renglon,
                ),
            if (pie != null)
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 14),
                padding: const EdgeInsets.symmetric(vertical: 8),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: linea)),
                ),
                child: pie,
              )
            else if (_abierta)
              const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

/// El nombre va en una línea; al tocarlo se lee completo, salvo que [alTocar] haga otra cosa.
class RenglonCompacto extends StatefulWidget {
  const RenglonCompacto(
    this.nombre, {
    super.key,
    this.cantidad,
    this.marca,
    this.derecha,
    this.tachado = false,
    this.alTocar,
  });

  final String nombre;

  /// A la izquierda. Vacía conserva su lugar.
  final String? cantidad;
  final Widget? marca;
  final String? derecha;
  final bool tachado;
  final VoidCallback? alTocar;

  @override
  State<RenglonCompacto> createState() => _RenglonCompactoState();
}

class _RenglonCompactoState extends State<RenglonCompacto> {
  bool _completo = false;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: widget.alTocar ?? () => setState(() => _completo = !_completo),
    child: Container(
      constraints: BoxConstraints(minHeight: widget.alTocar == null ? 26 : 40),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      child: Row(
        spacing: 8,
        children: [
          if (widget.cantidad case final cantidad?)
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 32),
              child: Text(
                cantidad,
                textAlign: TextAlign.center,
                style: numeros.copyWith(color: textoSuave),
              ),
            ),
          Expanded(
            child: Text(
              widget.nombre,
              style: widget.tachado ? tachado : null,
              maxLines: _completo ? null : 1,
              overflow: _completo ? null : TextOverflow.ellipsis,
            ),
          ),
          if (widget.marca != null || widget.derecha != null)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxWidth: MediaQuery.sizeOf(context).width * 0.5,
              ),
              // Si no caben en un renglón, van uno debajo del otro.
              child: Wrap(
                alignment: WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 8,
                children: [
                  ?widget.marca,
                  if (widget.derecha case final derecha?)
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(derecha, style: numeros),
                    ),
                ],
              ),
            ),
          if (widget.alTocar != null)
            const Icon(Icons.chevron_right, size: 20, color: acento),
        ],
      ),
    ),
  );
}

class _Editar extends StatelessWidget {
  const _Editar(this.alTocar);

  final VoidCallback alTocar;

  @override
  Widget build(BuildContext context) => TextButton(
    style: botonSinFondo.copyWith(
      minimumSize: const WidgetStatePropertyAll(Size(44, 28)),
      padding: const WidgetStatePropertyAll(EdgeInsets.only(left: 12)),
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    onPressed: alTocar,
    child: const Text('Editar'),
  );
}

/// De quién es, en el celular: la empresa, su obra y lo que haga falta.
class FichaCompacta extends StatelessWidget {
  const FichaCompacta({
    super.key,
    required this.titulo,
    this.lineas = const [],
    this.bajo = '',
    this.estatus = const [],
    this.datos = const [],
    this.alEditar,
    this.contenido,
  });

  final String titulo;
  final List<String> lineas;
  final String bajo;
  final List<Widget> estatus;
  final List<(String, String)> datos;
  final VoidCallback? alEditar;
  final Widget? contenido;

  @override
  Widget build(BuildContext context) => Card(
    child: DefaultTextStyle.merge(
      style: letraCompacta,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 4,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 8,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(titulo, style: negrita),
                      for (final linea in lineas)
                        if (linea.isNotEmpty) Text(linea),
                      if (bajo.isNotEmpty)
                        Text(
                          bajo,
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                if (estatus.isNotEmpty)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    spacing: 4,
                    children: estatus,
                  ),
                if (alEditar case final editar?) _Editar(editar),
              ],
            ),
            for (final (nombre, valor) in datos) Dato(nombre, valor),
            ?contenido,
          ],
        ),
      ),
    ),
  );
}

/// Reparte [children] en columnas iguales de al menos 250, las que quepan.
class _Reticula extends StatelessWidget {
  const _Reticula(this.children);

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, espacio) {
      final caben = ((espacio.maxWidth + 12) / (250 + 12)).floor().clamp(
        1,
        children.length,
      );
      return Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final uno in children)
            SizedBox(
              // Hacia abajo: por una fracción se iría a otro renglón.
              width: ((espacio.maxWidth - 12 * (caben - 1)) / caben)
                  .floorToDouble(),
              child: uno,
            ),
        ],
      );
    },
  );
}

/// Lo principal de un detalle: qué es, su estatus y sus datos.
class Ficha extends StatelessWidget {
  const Ficha({
    super.key,
    required this.titulo,
    this.estatus = const [],
    this.datos = const [],
  });

  final String titulo;
  final List<Widget> estatus;

  /// Nombre y valor.
  final List<(String, String)> datos;

  @override
  Widget build(BuildContext context) {
    if (enEscritorio(context)) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          CabezaDeDetalle(titulo, estatus: estatus),
          if (datos.isNotEmpty)
            FranjaDeDatos([
              if (datos.length > 5) ...[
                datos.sublist(0, 4),
                datos.sublist(4),
              ] else
                datos,
            ]),
        ],
      );
    }
    return Tarjeta([
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Expanded(
            // Si no caben juntos, el estatus va abajo.
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(titulo, style: Theme.of(context).textTheme.titleMedium),
                Wrap(spacing: 4, runSpacing: 4, children: estatus),
              ],
            ),
          ),
        ],
      ),
      for (final (nombre, valor) in datos) Dato(nombre, valor),
    ]);
  }
}

class Tarjeta extends StatelessWidget {
  const Tarjeta(this.children, {super.key});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: children,
      ),
    ),
  );
}

class Dato extends StatelessWidget {
  const Dato(this.nombre, this.valor, {super.key});

  final String nombre;
  final String valor;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    // Si no caben en un renglón, el valor baja al siguiente.
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: 12,
      children: [
        Text(nombre, style: const TextStyle(color: textoSuave)),
        Text(valor, style: numeros),
      ],
    ),
  );
}

class Total extends StatelessWidget {
  const Total(this.importe, {super.key, this.nombre = 'Total'});

  final String nombre;
  final String importe;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    spacing: 12,
    children: [
      Text(nombre, style: Theme.of(context).textTheme.titleMedium),
      Flexible(
        child: FittedBox(child: Text(importe, style: estiloTotal(context))),
      ),
    ],
  );
}

/// Una tarjeta con renglones separados por una línea.
class Renglones extends StatelessWidget {
  const Renglones(this.renglones, {super.key});

  final Iterable<Widget> renglones;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      children: ListTile.divideTiles(color: linea, tiles: renglones).toList(),
    ),
  );
}

/// Al final de un renglón del celular: sus etiquetas y la flecha de que se abre.
class AlFinal extends StatelessWidget {
  const AlFinal(this.etiquetas, {super.key});

  final List<Widget> etiquetas;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 4,
    children: [
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        spacing: 3,
        children: etiquetas,
      ),
      const Icon(Icons.chevron_right, color: acento),
    ],
  );
}

/// Lo que se ve en una lista sin nada.
class Vacio extends StatelessWidget {
  const Vacio(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 44),
    child: Center(
      heightFactor: 1,
      child: Text(texto, style: const TextStyle(color: textoSuave)),
    ),
  );
}

/// Una lista con su título, donde cada renglón se abre.
class SeccionDeDetalle extends StatelessWidget {
  const SeccionDeDetalle(this.titulo, this.renglones, {super.key});

  final String titulo;
  final List<Widget> renglones;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: enEscritorio(context)
              ? const EdgeInsets.fromLTRB(16, 12, 16, 6)
              : const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Text(titulo, style: Theme.of(context).textTheme.titleMedium),
        ),
        ...ListTile.divideTiles(color: linea, tiles: renglones),
      ],
    ),
  );
}

/// Un botón que en escritorio no ocupa todo el ancho.
class Accion extends StatelessWidget {
  const Accion(this.boton, {super.key});

  final Widget boton;

  @override
  Widget build(BuildContext context) => enEscritorio(context)
      ? Align(
          alignment: Alignment.centerRight,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 160),
            child: boton,
          ),
        )
      : boton;
}

/// Se elige una de pocas opciones, a la vista.
class Segmentos<T> extends StatelessWidget {
  const Segmentos(
    this.opciones, {
    super.key,
    required this.elegida,
    required this.alElegir,
    this.chica = false,
  });

  final Map<T, String> opciones;
  final T elegida;
  final ValueChanged<T> alElegir;
  final bool chica;

  @override
  Widget build(BuildContext context) {
    final escritorio = enEscritorio(context);
    final letra = Theme.of(context).textTheme;
    final curva = BorderRadius.circular(escritorio ? 9 : 12);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: riel, borderRadius: curva),
      child: Row(
        spacing: 2,
        children: [
          for (final MapEntry(key: valor, value: nombre) in opciones.entries)
            Expanded(
              // Lo que mide cada nombre, para que quepan en el celular.
              flex: nombre.length + 4,
              child: _segmento(
                nombre,
                activo: valor == elegida,
                alto: escritorio ? 26 : 44,
                letra: escritorio && !chica
                    ? letra.bodyMedium!
                    : letra.bodySmall!,
                alTocar: () => alElegir(valor),
              ),
            ),
        ],
      ),
    );
  }

  Widget _segmento(
    String nombre, {
    required bool activo,
    required double alto,
    required TextStyle letra,
    required VoidCallback alTocar,
  }) {
    const curva = BorderRadius.all(Radius.circular(8));
    return Semantics(
      selected: activo,
      button: true,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: curva,
          boxShadow: [
            if (activo)
              const BoxShadow(
                color: Color(0x2E14212B),
                offset: Offset(0, 1),
                blurRadius: 3,
              ),
          ],
        ),
        child: Material(
          color: activo ? Colors.white : riel,
          borderRadius: curva,
          child: InkWell(
            borderRadius: curva,
            onTap: alTocar,
            child: Container(
              constraints: BoxConstraints(minHeight: alto),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  nombre,
                  style: activo
                      ? letra.merge(negrita).copyWith(color: verde)
                      : letra.copyWith(color: const Color(0xFF465361)),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// El nombre de una sección, con una acción discreta si la lleva.
class Titulo extends StatelessWidget {
  const Titulo(
    this.texto, {
    super.key,
    this.accion,
    this.alTocar,
    this.obligatorio = false,
  });

  final String texto;
  final String? accion;
  final VoidCallback? alTocar;
  final bool obligatorio;

  @override
  Widget build(BuildContext context) {
    final titulo = Text.rich(
      TextSpan(text: texto, children: [if (obligatorio) asterisco]),
      style: Theme.of(context).textTheme.titleMedium,
    );
    if (accion == null) return titulo;
    return Row(
      children: [
        Expanded(child: titulo),
        TextButton(
          style: botonSinFondo,
          onPressed: alTocar,
          child: Text(accion!),
        ),
      ],
    );
  }
}
