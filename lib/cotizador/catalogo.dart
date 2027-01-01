import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../barra.dart';
import '../campo.dart';
import '../deshacer.dart';
import '../entregas/lista.dart' show margenDeBusqueda, sinResultados;
import '../estilo.dart';
import '../tabla.dart';
import '../teclado.dart';
import 'folios.dart' show Fila, Traer;
import 'guardar.dart';
import 'unir.dart';

/// Cuántos se piden a la vez.
const _tope = 100;

/// Un buscador que espera a que se deje de escribir.
mixin BuscaConPausa<W extends StatefulWidget> on State<W> {
  final busca = TextEditingController();
  Timer? _pausa;

  /// Lo que se está buscando.
  String buscado = '';

  void alCambiarBusqueda() {}

  void alBuscar(String valor) {
    _pausa?.cancel();
    _pausa = Timer(const Duration(milliseconds: 200), () {
      if (valor.trim() == buscado) return;
      setState(() {
        buscado = valor.trim();
        alCambiarBusqueda();
      });
    });
  }

  @override
  void dispose() {
    _pausa?.cancel();
    busca.dispose();
    super.dispose();
  }
}

/// Un catálogo: lista con buscador y, al tocar un renglón, su detalle, donde se corrige.
class Catalogo extends StatefulWidget {
  const Catalogo({
    super.key,
    required this.titulo,
    required this.deUno,
    required this.sugerencia,
    required this.buscar,
    required this.columnas,
    required this.enTabla,
    required this.enCelular,
    required this.detalle,
  });

  final String titulo;

  /// El título del detalle en el celular.
  final String deUno;
  final String sugerencia;

  /// Hasta 100. Cada fila lleva su `id`.
  final Future<List<Fila>> Function(String texto) buscar;
  final List<Columna> columnas;
  final FilaDeTabla Function(Fila) enTabla;
  final Widget Function(Fila, VoidCallback alTocar) enCelular;
  final Widget Function(String id) detalle;

  @override
  State<Catalogo> createState() => _CatalogoState();
}

class _CatalogoState extends State<Catalogo> with BuscaConPausa {
  /// Con otra búsqueda es otra lista; al cambiar el ancho es la misma.
  GlobalKey _lista = GlobalKey();
  String? _elegido;

  /// El abierto junto al detalle de escritorio. Si llegan datos nuevos, lo escrito sigue ahí.
  Formulario? _formulario;

  void _elegir(String? id) => setState(() {
    _elegido = id;
    _formulario = null;
  });

  void _corregir(Formulario? formulario) {
    // Tocar otra vez el mismo no borra lo escrito.
    if (formulario?.de != _formulario?.de) {
      setState(() => _formulario = formulario);
    }
  }

  @override
  void alCambiarBusqueda() {
    _elegido = _formulario = null;
    _lista = GlobalKey();
  }

  Widget get _campo => CampoDeBusqueda(
    busca,
    sugerencia: widget.sugerencia,
    alCambiar: alBuscar,
  );

  Widget _traer(Widget Function(List<Fila>) mostrar) => Traer(
    key: _lista,
    clave: (widget.titulo, buscado),
    pedir: () => widget.buscar(buscado),
    mostrar: mostrar,
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    // Igual que en Folios: el teclado tapa la lista, no la encoge.
    resizeToAvoidBottomInset: false,
    appBar: barra(context, widget.titulo),
    body: ConDetalle(
      tabla: enEscritorio(context) ? _tabla() : _enCelular(),
      detalle: switch (_elegido) {
        final id? => KeyedSubtree(key: ValueKey(id), child: widget.detalle(id)),
        null => null,
      },
      // Primero, lo que se corrige.
      alCerrar: () => _formulario == null ? _elegir(null) : _corregir(null),
    ),
  );

  Widget _tabla() => Align(
    alignment: Alignment.topCenter,
    child: TarjetaConCabecera(
      cabecera: _campo,
      child: _traer(
        (filas) => Tabla(
          columnas: widget.columnas,
          vacio: sinResultados,
          elegida: _elegido,
          alTocar: (id) => _elegir(id == _elegido ? null : id),
          pie: filas.length == _tope ? _soloCien : null,
          filas: [for (final fila in filas) widget.enTabla(fila)],
        ),
      ),
    ),
  );

  Widget _enCelular() => Column(
    children: [
      Padding(padding: margenDeBusqueda, child: _campo),
      Expanded(
        child: _traer(
          (filas) => ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              28 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            children: [
              if (filas.isEmpty)
                sinResultados
              else
                Renglones([
                  for (final fila in filas)
                    widget.enCelular(fila, () => _abrir(fila['id'] as String)),
                ]),
              if (filas.length == _tope)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(
                    _soloCien,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        ),
      ),
    ],
  );

  void _abrir(String id) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (context) => Scaffold(
        appBar: barra(context, widget.deUno),
        body: widget.detalle(id),
      ),
    ),
  );
}

/// SIC801 · 28-dic-2026. La fecha puede faltar en lo que viene de las hojas.
String deFolio(Object? folio, Object? fecha) => [?folio, ?fecha].join(' · ');

const _soloCien = 'Solo se muestran $_tope. Busca para encontrar otro.';

/// Lo que se captura para corregir algo. [campos] recibe qué hacer al guardarse.
typedef Formulario = ({
  /// De qué es, para marcar su renglón.
  Object de,

  /// En escritorio ocupa el lugar de las tablas, no su derecha.
  bool sola,
  String titulo,
  Widget Function(VoidCallback alGuardar) campos,
});

enum Lado { izquierda, centro, dinero }

/// Con [alCorregir] en falso se oculta mientras se corrige, para que quepan las demás.
typedef ColumnaDeCatalogo = ({
  String nombre,
  int ancho,
  Lado lado,
  bool alCorregir,
});

ColumnaDeCatalogo columnaDeCatalogo(
  String nombre, {
  int ancho = 1,
  Lado lado = Lado.izquierda,
  bool alCorregir = true,
}) => (nombre: nombre, ancho: ancho, lado: lado, alCorregir: alCorregir);

/// Las [celdas] son de la tabla de escritorio; [titulo] y [lineas], del celular.
typedef RenglonDeCatalogo = ({
  List<Widget> celdas,
  String titulo,
  List<String> lineas,
  Formulario? corregir,
});

typedef TablaDeCatalogo = ({
  String nombre,
  String vacia,
  List<ColumnaDeCatalogo> columnas,
  List<RenglonDeCatalogo> renglones,
});

/// Con [reemplaza], en el celular toma el lugar del que está abierto.
void _abrir(
  BuildContext context,
  Formulario formulario, {
  bool reemplaza = false,
}) {
  // El aviso de lo anterior taparía "Guardar".
  ScaffoldMessenger.of(context).removeCurrentSnackBar();
  // Sin él, el detalle se abrió en otra pantalla: ventana angosta o celular.
  final catalogo = context.findAncestorStateOfType<_CatalogoState>();
  if (catalogo != null) return catalogo._corregir(formulario);
  final ruta = MaterialPageRoute<void>(
    builder: (context) {
      final campos = formulario.campos(() {
        // Si justo estaba saliendo, no cierra también el detalle.
        if (context.mounted && ModalRoute.of(context)!.isCurrent) {
          Navigator.pop(context);
        }
      });
      return Scaffold(
        appBar: barra(context, formulario.titulo),
        body: formulario.sola
            ? Padding(
                padding: const EdgeInsets.all(16),
                child: Align(alignment: Alignment.topCenter, child: campos),
              )
            : ListView(padding: const EdgeInsets.all(16), children: [campos]),
      );
    },
  );
  final navegador = Navigator.of(context);
  reemplaza ? navegador.pushReplacement(ruta) : navegador.push(ruta);
}

/// Los datos de un registro, su historial y, al corregirlo, el formulario: en escritorio, a la
/// derecha; en el celular, en otra pantalla.
class DetalleDeCatalogo extends StatelessWidget {
  const DetalleDeCatalogo({
    super.key,
    required this.titulo,
    required this.datos,
    required this.tablas,
    required this.editar,
    required this.unir,
    required this.unidos,
  });

  final String titulo;
  final FilaDeDatos datos;
  final List<TablaDeCatalogo> tablas;
  final Formulario editar;
  final Formulario unir;

  /// Lo que recibe [Unidos].
  final List<Fila> unidos;

  @override
  Widget build(BuildContext context) {
    final botones = [
      for (final (nombre, formulario) in [
        ('Editar', editar),
        (unir.titulo, unir),
      ])
        TextButton(
          onPressed: () => _abrir(context, formulario),
          child: Text(nombre),
        ),
    ];
    final catalogo = context.findAncestorStateOfType<_CatalogoState>();
    final abierto = catalogo?._formulario;
    final formulario = abierto == null
        ? null
        : KeyedSubtree(
            // Al cambiar el ancho de la ventana, lo escrito sigue ahí.
            key: GlobalObjectKey(abierto.campos),
            child: abierto.campos(() {
              // Si ya se abrió otro, no lo cierra.
              if (catalogo!.mounted && catalogo._formulario?.de == abierto.de) {
                catalogo._corregir(null);
              }
            }),
          );
    if (!enEscritorio(context) && formulario != null) {
      return abierto!.sola ? formulario : ListaDeDetalle([formulario]);
    }
    if (!enEscritorio(context)) {
      return ListaDeDetalle([
        FichaCompacta(titulo: titulo, datos: datos),
        for (final tabla in tablas)
          if (tabla.renglones.isNotEmpty)
            SeccionDeDetalle(tabla.nombre, [
              for (final r in tabla.renglones)
                ListTile(
                  title: Text(r.titulo),
                  subtitle: r.lineas.isEmpty ? null : Text(r.lineas.join('\n')),
                  trailing: r.corregir == null
                      ? null
                      : const Icon(Icons.chevron_right, color: acento),
                  onTap: r.corregir == null
                      ? null
                      : () => _abrir(context, r.corregir!),
                ),
            ]),
        if (unidos.isNotEmpty) Unidos(unidos),
        ...botones,
      ]);
    }
    final corregibles = [
      for (final tabla in tablas)
        for (final r in tabla.renglones) ?r.corregir,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        CabezaDeDetalle(
          titulo,
          acciones: abierto?.sola ?? false ? const [] : botones,
        ),
        FranjaDeDatos([datos]),
        if (abierto?.sola ?? false)
          Flexible(child: formulario!)
        else
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 12,
              children: [
                Expanded(
                  child: ConFlechas(
                    enDetalle: true,
                    mover: (pasos) {
                      if (corregibles.isEmpty) return;
                      final i = corregibles.indexWhere(
                        (f) => f.de == abierto?.de,
                      );
                      final otro = i < 0
                          ? 0
                          : (i + pasos).clamp(0, corregibles.length - 1);
                      if (otro != i) _abrir(context, corregibles[otro]);
                    },
                    child: ListaDeDetalle([
                      for (final tabla in tablas)
                        _Historial(
                          tabla,
                          abierto: abierto?.de,
                          alTocar: (formulario) => _abrir(context, formulario),
                        ),
                      if (unidos.isNotEmpty) Unidos(unidos),
                    ]),
                  ),
                ),
                if (abierto != null)
                  SizedBox(
                    width: 250,
                    child: SingleChildScrollView(child: formulario),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Una tabla del detalle de escritorio.
class _Historial extends StatelessWidget {
  const _Historial(this.tabla, {required this.abierto, required this.alTocar});

  final TablaDeCatalogo tabla;

  /// De qué es el formulario abierto.
  final Object? abierto;
  final ValueChanged<Formulario> alTocar;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 0, 8, 4),
            child: Text.rich(
              TextSpan(
                text: tabla.nombre,
                children: [
                  TextSpan(
                    text: '  ${tabla.renglones.length}',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ],
              ),
              style: Theme.of(context).textTheme.titleMedium,
            ),
          ),
          if (tabla.renglones.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 6),
              child: Text(
                tabla.vacia,
                style: const TextStyle(color: textoSuave),
              ),
            )
          else ...[
            _fila([
              for (final c in tabla.columnas)
                Text(c.nombre, style: letraDeCelda(context)),
            ], alto: 26),
            for (final (i, r) in tabla.renglones.indexed) _renglon(i, r),
          ],
        ],
      ),
    ),
  );

  Widget _renglon(int i, RenglonDeCatalogo renglon) {
    const curva = BorderRadius.all(Radius.circular(7));
    final corregir = renglon.corregir;
    return Material(
      color: corregir != null && corregir.de == abierto
          ? elegido
          : i.isOdd
          ? renglonPar
          : Colors.white,
      borderRadius: curva,
      child: InkWell(
        borderRadius: curva,
        hoverColor: alPasar,
        onTap: corregir == null ? null : () => alTocar(corregir),
        child: _fila(renglon.celdas, alto: 28),
      ),
    );
  }

  Widget _fila(List<Widget> celdas, {required double alto}) => Container(
    constraints: BoxConstraints(minHeight: alto),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    child: Row(
      spacing: 8,
      children: [
        for (final (i, c) in tabla.columnas.indexed)
          if (abierto == null || c.alCorregir)
            if (c.lado == Lado.dinero)
              SizedBox(
                width: abierto == null ? anchoDeDinero : 92,
                child: Align(
                  alignment: Alignment.centerRight,
                  heightFactor: 1,
                  child: celdas[i],
                ),
              )
            else
              Expanded(
                flex: c.ancho,
                child: Align(
                  alignment: c.lado == Lado.centro
                      ? Alignment.center
                      : Alignment.centerLeft,
                  heightFactor: 1,
                  child: celdas[i],
                ),
              ),
      ],
    ),
  );
}

/// Lo que se guardó y cómo regresarlo, si se puede.
typedef Guardado = ({String aviso, Paso? paso});

/// Dice lo que se guardó y ofrece deshacerlo.
void avisarGuardado(ScaffoldMessengerState avisos, Guardado guardado) {
  final paso = guardado.paso;
  if (paso != null) cambios.anotar(paso);
  avisos
    ..clearSnackBars()
    ..showSnackBar(
      SnackBar(
        content: Text(guardado.aviso),
        persist: false,
        action: paso == null
            ? null
            : SnackBarAction(
                label: 'Deshacer',
                onPressed: () async {
                  final aviso = await cambios.deshacer(solo: paso);
                  avisos.showSnackBar(SnackBar(content: Text(aviso!)));
                },
              ),
      ),
    );
}

/// Regresa de [ahora] a [antes], ya guardado. [guardar] recibe lo que hay y lo que debe quedar.
Paso pasoDeCambio<T>(
  String nombre,
  T antes,
  T ahora,
  Future<void> Function(T, T) guardar,
) => Paso(nombre: nombre, () async {
  await guardar(ahora, antes);
  return pasoDeCambio(nombre, ahora, antes, guardar);
});

/// Lo que se escribe en un formulario, que se puede deshacer hasta que se cierra.
mixin Escrito<T, W extends StatefulWidget> on State<W> {
  /// Lo que se veía al abrir, aunque después llegue otra cosa.
  T get inicial;
  late final T antes = inicial;
  late T ahora = antes;

  /// Lo que se escribe seguido en un mismo [campo] se deshace junto.
  void escribir(T nuevo, String? campo) {
    cambios.anotarValor(
      this,
      ahora,
      leer: () => ahora,
      poner: (valor) => setState(() => ahora = valor),
      campo: campo,
    );
    setState(() => ahora = nuevo);
  }

  @override
  void dispose() {
    cambios.olvidar(this);
    super.dispose();
  }
}

/// Los campos de un [Formulario] y su botón.
class CamposDeCatalogo extends StatefulWidget {
  const CamposDeCatalogo({
    super.key,
    this.titulo,
    this.sub,
    required this.campos,
    required this.revisar,
    required this.guardar,
    required this.alGuardar,
    this.unir,
  });

  final String? titulo;
  final String? sub;
  final List<Widget> campos;

  /// Marca lo que falta; regresa si se puede guardar.
  final bool Function() revisar;

  /// Nulo si no había nada que cambiar.
  final Future<Guardado?> Function() guardar;
  final VoidCallback alGuardar;

  /// Si tiene con qué unirse.
  final Formulario? unir;

  @override
  State<CamposDeCatalogo> createState() => _CamposDeCatalogoState();
}

class _CamposDeCatalogoState extends State<CamposDeCatalogo> {
  bool _guardando = false;
  String? _error;

  Future<void> _guardar() async {
    if (_guardando || !widget.revisar()) return;
    setState(() {
      _guardando = true;
      _error = null;
    });
    final avisos = ScaffoldMessenger.of(context);
    try {
      final guardado = await widget.guardar();
      widget.alGuardar();
      if (guardado != null) avisarGuardado(avisos, guardado);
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

  @override
  Widget build(BuildContext context) => NoSalir(
    mientras: _guardando,
    child: AbsorbPointer(
      absorbing: _guardando,
      child: Tarjeta([
        if (enEscritorio(context) && widget.titulo != null ||
            widget.sub != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // En el celular ya está en la barra.
              if (widget.titulo case final titulo? when enEscritorio(context))
                Text(titulo, style: Theme.of(context).textTheme.titleMedium),
              if (widget.sub case final sub?)
                Text(sub, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ...widget.campos,
        if (_error case final error?)
          Text(error, style: const TextStyle(color: rojo)),
        FilledButton(
          onPressed: _guardando ? null : _guardar,
          child: const Text('Guardar'),
        ),
        if (widget.unir case final unir?)
          TextButton(
            onPressed: _guardando
                ? null
                : () => _abrir(context, unir, reemplaza: true),
            child: Text(unir.titulo),
          ),
      ]),
    ),
  );
}
