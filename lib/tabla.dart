import 'package:material_ui/material_ui.dart';

import 'campo.dart' show asterisco;
import 'cotizador/calculos.dart' show cifra;
import 'estilo.dart';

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
      // En una ventana angosta, regresar cierra el detalle.
      canPop: escritorio || detalle == null,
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
                      alCerrar,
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
  const AlLado(this.cerrar, {super.key, required super.child});

  final VoidCallback cerrar;

  static AlLado? de(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<AlLado>();

  @override
  bool updateShouldNotify(AlLado anterior) => false;
}

/// Cierra el detalle que está junto a su tabla. En otra pantalla no hace falta.
class BotonDeCerrar extends StatelessWidget {
  const BotonDeCerrar({super.key});

  @override
  Widget build(BuildContext context) => switch (AlLado.de(context)) {
    final alLado? => SizedBox.square(
      dimension: 32,
      child: IconButton(
        tooltip: 'Cerrar',
        padding: EdgeInsets.zero,
        icon: const Icon(Icons.close, size: 18, color: textoSuave),
        onPressed: alLado.cerrar,
      ),
    ),
    null => const SizedBox.shrink(),
  };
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
    separatorBuilder: (_, _) => const SizedBox(height: 16),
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
      if (renglon == null) return;
      for (final orilla in [
        ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      ]) {
        Scrollable.ensureVisible(renglon, alignmentPolicy: orilla);
      }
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
    return Column(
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
                  textAlign: c.dinero || _reducida && c != widget.columnas.first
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
    );
  }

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
    (nombre: nombre, ancho: anchoDeDinero, dinero: true);

/// Un renglón de una [Hoja]. [bajo] aclara algo del producto.
typedef RenglonDeHoja = ({
  String nombre,
  String? bajo,
  List<Widget?> celdas,
  bool tachado,
  bool elegido,
  VoidCallback? alTocar,
});

typedef SeccionDeHoja = ({
  String titulo,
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
    this.color,
    this.alTocar,
  });

  /// Nulo en el encabezado.
  final int? numero;
  final List<ColumnaDeHoja> columnas;
  final Widget producto;
  final List<Widget?> celdas;
  final Color? color;
  final VoidCallback? alTocar;

  /// El encabezado con los nombres de las columnas.
  FilaDeHoja.encabezado(this.columnas, this.producto, {super.key})
    : numero = null,
      celdas = [for (final c in columnas) Text(c.nombre)],
      color = Colors.white,
      alTocar = null;

  @override
  Widget build(BuildContext context) {
    final numero = this.numero;
    final chica = Theme.of(context).textTheme.bodySmall!;
    final fila = Container(
      constraints: BoxConstraints(minHeight: numero == null ? 32 : 22),
      padding: const EdgeInsets.only(right: 16),
      decoration: numero == null
          ? const BoxDecoration(
              border: Border.symmetric(horizontal: BorderSide(color: linea)),
            )
          : null,
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: Text(
              numero == null ? '#' : '$numero',
              textAlign: TextAlign.center,
              style: numero == null
                  ? chica
                  : numeros.copyWith(color: textoSuave),
            ),
          ),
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
    return Material(
      color:
          color ??
          (numero != null && numero.isEven ? renglonPar : Colors.white),
      child: numero == null
          ? DefaultTextStyle.merge(style: chica, child: fila)
          : alTocar == null
          ? fila
          : InkWell(hoverColor: alPasar, onTap: alTocar, child: fila),
    );
  }
}

/// "Productos 30", para el encabezado de una lista.
class TituloConCuenta extends StatelessWidget {
  const TituloConCuenta(this.titulo, this.cuantos, {super.key});

  final String titulo;
  final int cuantos;

  @override
  Widget build(BuildContext context) => Text.rich(
    TextSpan(
      text: titulo,
      children: [
        TextSpan(
          text: ' $cuantos',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
    style: Theme.of(context).textTheme.titleMedium,
  );
}

/// El detalle de un folio en escritorio: una sola tarjeta de todo el alto, con sus datos
/// arriba, los productos al centro y lo demás abajo.
class DetalleEnHoja extends StatelessWidget {
  const DetalleEnHoja({
    super.key,
    required this.titulo,
    this.estatus = const [],
    this.acciones = const [],
    required this.datos,
    required this.secciones,
    this.pie,
  });

  final String titulo;
  final List<Widget> estatus;
  final List<Widget> acciones;

  /// Nombre y valor.
  final List<(String, String)> datos;
  final List<SeccionDeHoja> secciones;
  final Widget? pie;

  @override
  Widget build(BuildContext context) => Padding(
    padding: AlLado.de(context) == null ? margenDeEscritorio : EdgeInsets.zero,
    child: Card(
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, espacio) {
          // En una ventana baja todo se desplaza junto: si no, no quedaría lugar para productos.
          final junto = espacio.maxHeight < 420;
          final arriba = _cabecera(context);
          final abajo = pie == null
              ? null
              : Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(16, 10, 0, 10),
                  decoration: const BoxDecoration(
                    border: Border(top: BorderSide(color: linea)),
                  ),
                  child: pie,
                );
          return Column(
            children: [
              if (!junto) arriba,
              Expanded(
                child: CustomScrollView(
                  slivers: [
                    if (junto) SliverToBoxAdapter(child: arriba),
                    for (final seccion in secciones) _seccion(seccion),
                    if (junto && abajo != null)
                      SliverToBoxAdapter(child: abajo),
                  ],
                ),
              ),
              if (!junto) ?abajo,
            ],
          );
        },
      ),
    ),
  );

  Widget _seccion(SeccionDeHoja seccion) => SliverMainAxisGroup(
    slivers: [
      PinnedHeaderSliver(
        child: FilaDeHoja.encabezado(
          seccion.columnas,
          TituloConCuenta(seccion.titulo, seccion.renglones.length),
        ),
      ),
      SliverList.builder(
        itemCount: seccion.renglones.length,
        itemBuilder: (context, i) {
          final renglon = seccion.renglones[i];
          return FilaDeHoja(
            numero: i + 1,
            columnas: seccion.columnas,
            color: renglon.elegido ? abierto : null,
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
          );
        },
      ),
    ],
  );

  Widget _cabecera(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 8, 8, 10),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Row(
          spacing: 10,
          children: [
            Text(titulo, style: Theme.of(context).textTheme.titleMedium),
            Expanded(child: Wrap(spacing: 4, runSpacing: 4, children: estatus)),
            ...acciones,
            const BotonDeCerrar(),
          ],
        ),
        Wrap(
          spacing: 24,
          runSpacing: 6,
          children: [
            for (final (nombre, valor) in datos)
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(nombre, style: Theme.of(context).textTheme.bodySmall),
                  Text(valor, style: numeros),
                ],
              ),
          ],
        ),
      ],
    ),
  );
}

/// Al pie de un detalle de escritorio: un título y sus enlaces.
class Enlaces extends StatelessWidget {
  const Enlaces(this.titulo, this.enlaces, {super.key});

  final String titulo;
  final List<Widget> enlaces;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(titulo, style: Theme.of(context).textTheme.bodySmall),
      ...enlaces,
    ],
  );
}

class Enlace extends StatelessWidget {
  const Enlace(this.texto, {super.key, required this.alTocar, this.color});

  final String texto;
  final VoidCallback? alTocar;
  final Color? color;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: alTocar,
      child: Text(texto, style: TextStyle(color: color ?? acento)),
    ),
  );
}

/// La letra de las listas compactas del celular.
const letraCompacta = TextStyle(fontSize: 14, height: 20 / 14);

const tachado = TextStyle(
  color: Color(0xFF6B7885),
  decoration: TextDecoration.lineThrough,
);

/// Los productos en el celular: uno por renglón, para ver muchos sin desplazarse.
class ListaCompacta extends StatelessWidget {
  const ListaCompacta(
    this.titulo,
    this.renglones, {
    super.key,
    this.alEditar,
    this.pie,
  });

  final String titulo;
  final List<RenglonCompacto> renglones;
  final VoidCallback? alEditar;
  final Widget? pie;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: DefaultTextStyle.merge(
      style: letraCompacta,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 4),
              child: Row(
                children: [
                  Expanded(child: Text(titulo, style: negrita)),
                  if (alEditar case final editar?) _Editar(editar),
                ],
              ),
            ),
            for (final (i, renglon) in renglones.indexed)
              Material(
                color: i.isOdd ? folioPar : Colors.white,
                child: renglon,
              ),
            if (pie case final pie?)
              Container(
                margin: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                padding: const EdgeInsets.only(top: 6),
                decoration: const BoxDecoration(
                  border: Border(top: BorderSide(color: linea)),
                ),
                child: pie,
              ),
          ],
        ),
      ),
    ),
  );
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
              constraints: const BoxConstraints(minWidth: 26),
              child: Text(
                cantidad,
                textAlign: TextAlign.right,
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
                const BotonDeCerrar(),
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

/// Reparte [children] en columnas iguales de al menos [minimo], las que quepan.
class Reticula extends StatelessWidget {
  const Reticula({
    super.key,
    required this.minimo,
    this.renglon = 16,
    required this.children,
  });

  final double minimo;
  final double renglon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, espacio) {
      final caben = ((espacio.maxWidth + 16) / (minimo + 16)).floor().clamp(
        1,
        children.length,
      );
      return Wrap(
        spacing: 16,
        runSpacing: renglon,
        children: [
          for (final uno in children)
            SizedBox(
              // Hacia abajo: por una fracción se iría a otro renglón.
              width: ((espacio.maxWidth - 16 * (caben - 1)) / caben)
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
    this.bajo,
    this.estatus = const [],
    this.datos = const [],
    this.total,
  });

  final String titulo;
  final String? bajo;
  final List<Widget> estatus;

  /// Nombre y valor.
  final List<(String, String)> datos;
  final String? total;

  @override
  Widget build(BuildContext context) {
    final letra = Theme.of(context).textTheme;
    final escritorio = enEscritorio(context);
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
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(titulo, style: letra.titleMedium),
                    if (bajo case final bajo?)
                      Text(bajo, style: letra.bodySmall),
                  ],
                ),
                Wrap(spacing: 4, runSpacing: 4, children: estatus),
              ],
            ),
          ),
          const BotonDeCerrar(),
        ],
      ),
      if (datos.isNotEmpty)
        if (escritorio)
          Reticula(
            minimo: 150,
            renglon: 12,
            children: [
              for (final (nombre, valor) in datos)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(nombre, style: letra.bodySmall),
                    Text(valor, style: numeros),
                  ],
                ),
            ],
          )
        else
          for (final (nombre, valor) in datos) Dato(nombre, valor),
      if (total case final total?) ...[const Divider(), Total(total)],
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
