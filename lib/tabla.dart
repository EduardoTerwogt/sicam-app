import 'package:material_ui/material_ui.dart';

import 'campo.dart' show asterisco;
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
            constraints: const BoxConstraints(minHeight: 56),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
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
/// mayor parte. En una ventana angosta queda solo uno de los dos.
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
    return PopScope(
      // En una ventana angosta, regresar cierra el detalle.
      canPop: escritorio || detalle == null,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) alCerrar();
      },
      child: Padding(
        padding: EdgeInsets.all(
          escritorio
              ? 24
              : detalle == null
              ? 0
              : 16,
        ),
        child: LayoutBuilder(
          builder: (context, espacio) => Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Sin lugar para los dos, la tabla se oculta pero sigue ahí: al cerrar no se vuelve
              // a pedir.
              Offstage(
                offstage: !escritorio && detalle != null,
                child: SizedBox(
                  width: detalle == null || !escritorio
                      ? espacio.maxWidth
                      : MediaQuery.sizeOf(context).width >= 1200
                      ? 320
                      : 300,
                  child: tabla,
                ),
              ),
              if (detalle != null)
                Expanded(
                  key: const ValueKey('detalle'),
                  child: Padding(
                    padding: EdgeInsets.only(left: escritorio ? 16 : 0),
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

/// [ancho] es su parte del renglón; reducida, la tabla solo deja las de [alReducir].
typedef Columna = ({String nombre, int ancho, bool alReducir, bool derecha});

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

Columna columna(
  String nombre,
  int ancho, {
  bool alReducir = false,
  bool derecha = false,
}) => (nombre: nombre, ancho: ancho, alReducir: alReducir, derecha: derecha);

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
          alto: 40,
          celdas: [
            for (final c in widget.columnas)
              if (!_reducida || c.alReducir)
                Text(
                  c.nombre,
                  style: chica,
                  textAlign: c.derecha ? TextAlign.right : null,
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
                : _fila(context, widget.filas[i]),
          ),
        ),
      ],
    );
  }

  Widget _fila(BuildContext context, FilaDeTabla fila) {
    final chica = Theme.of(context).textTheme.bodySmall;
    final abierta = fila.clave == widget.elegida;
    Widget conSub(Widget arriba, String? abajo) => Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        arriba,
        if (abajo != null)
          Text(
            abajo,
            style: chica,
            maxLines: _reducida ? 1 : null,
            overflow: _reducida ? TextOverflow.ellipsis : null,
          ),
      ],
    );
    final titulo = Text(
      fila.titulo,
      style: widget.deProductos ? null : negrita,
    );
    final estatus = Wrap(spacing: 4, runSpacing: 4, children: fila.estatus);
    return Semantics(
      key: fila.clave == _vista ? _renglonVisto : null,
      button: true,
      selected: abierta,
      expanded: abierta,
      child: Material(
        color: abierta ? elegido : Colors.white,
        child: InkWell(
          hoverColor: const Color(0xFFF6F9FB),
          onTap: () => widget.alTocar(fila.clave),
          child: _renglon(
            alto: 56,
            celdas: _reducida
                ? [conSub(titulo, fila.empresa), estatus]
                : [
                    titulo,
                    if (fila.fecha case final fecha?)
                      Text(fecha, style: const TextStyle(color: textoSuave)),
                    conSub(Text(fila.empresa), fila.obra),
                    estatus,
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
          horizontal: _reducida ? 16 : 20,
          vertical: 8,
        ),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: linea)),
        ),
        child: Row(
          spacing: 16,
          children: [
            for (final (i, celda) in celdas.indexed)
              Expanded(
                flex: _reducida ? 1 : widget.columnas[i].ancho,
                child: celda,
              ),
          ],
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
      padding: EdgeInsets.all(enEscritorio(context) ? 20 : 16),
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
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 12,
    children: [
      Text(nombre, style: const TextStyle(color: textoSuave)),
      Expanded(
        child: Text(valor, textAlign: TextAlign.right, style: numeros),
      ),
    ],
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
              ? const EdgeInsets.fromLTRB(20, 16, 20, 8)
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
                alto: escritorio ? 32 : 44,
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
