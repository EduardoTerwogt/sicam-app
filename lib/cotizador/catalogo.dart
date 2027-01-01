import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../barra.dart';
import '../campo.dart';
import '../entregas/lista.dart' show margenDeBusqueda, sinResultados;
import '../estilo.dart';
import '../tabla.dart';
import 'folios.dart' show Fila, Traer;
import 'guardar.dart';

/// Cuántos se piden a la vez.
const _tope = 100;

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

class _CatalogoState extends State<Catalogo> {
  final _busca = TextEditingController();
  Timer? _pausa;
  String _texto = '';

  /// Con otra búsqueda es otra lista; al cambiar el ancho es la misma.
  GlobalKey _lista = GlobalKey();
  String? _elegido;

  @override
  void dispose() {
    _pausa?.cancel();
    _busca.dispose();
    super.dispose();
  }

  void _alEscribir(String valor) {
    _pausa?.cancel();
    _pausa = Timer(const Duration(milliseconds: 200), () {
      final texto = valor.trim();
      if (texto == _texto) return;
      setState(() {
        _texto = texto;
        _elegido = null;
        _lista = GlobalKey();
      });
    });
  }

  Widget get _campo => CampoDeBusqueda(
    _busca,
    sugerencia: widget.sugerencia,
    alCambiar: _alEscribir,
  );

  Widget _traer(Widget Function(List<Fila>) mostrar) => Traer(
    key: _lista,
    clave: (widget.titulo, _texto),
    pedir: () => widget.buscar(_texto),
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
      alCerrar: () => setState(() => _elegido = null),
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
          alTocar: (id) =>
              setState(() => _elegido = id == _elegido ? null : id),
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
      builder: (_) => Scaffold(
        appBar: AppBar(title: Text(widget.deUno)),
        body: widget.detalle(id),
      ),
    ),
  );
}

const _soloCien = 'Solo se muestran $_tope. Busca para encontrar otro.';

/// Lo que se captura para corregir algo. [campos] recibe qué hacer al guardarse.
typedef Formulario = ({
  /// De qué es, para marcar su renglón.
  Object de,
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

/// Los datos de un registro, su historial y, al corregirlo, el formulario: en escritorio, a la
/// derecha; en el celular, en otra pantalla.
class DetalleDeCatalogo extends StatefulWidget {
  const DetalleDeCatalogo({
    super.key,
    required this.titulo,
    required this.datos,
    required this.tablas,
    required this.editar,
  });

  final String titulo;
  final FilaDeDatos datos;
  final List<TablaDeCatalogo> tablas;
  final Formulario editar;

  @override
  State<DetalleDeCatalogo> createState() => _DetalleDeCatalogoState();
}

class _DetalleDeCatalogoState extends State<DetalleDeCatalogo> {
  /// El abierto en escritorio. Si llegan datos nuevos, lo escrito sigue ahí.
  Formulario? _abierto;

  void _abrir(Formulario formulario) {
    // El aviso de lo anterior taparía "Guardar".
    ScaffoldMessenger.of(context).removeCurrentSnackBar();
    if (enEscritorio(context)) return setState(() => _abierto = formulario);
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: Text(formulario.titulo)),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              formulario.campos(() {
                // Si justo estaba saliendo, no cierra también el detalle.
                if (context.mounted && ModalRoute.of(context)!.isCurrent) {
                  Navigator.pop(context);
                }
              }),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final editar = TextButton(
      onPressed: () => _abrir(widget.editar),
      child: const Text('Editar'),
    );
    if (!enEscritorio(context)) {
      return ListaDeDetalle([
        FichaCompacta(titulo: widget.titulo, datos: widget.datos),
        for (final tabla in widget.tablas)
          if (tabla.renglones.isNotEmpty)
            SeccionDeDetalle(tabla.nombre, [
              for (final r in tabla.renglones)
                ListTile(
                  title: Text(r.titulo),
                  subtitle: Text(r.lineas.join('\n')),
                  trailing: r.corregir == null
                      ? null
                      : const Icon(Icons.chevron_right, color: acento),
                  onTap: r.corregir == null ? null : () => _abrir(r.corregir!),
                ),
            ]),
        editar,
      ]);
    }
    final abierto = _abierto;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 10,
      children: [
        CabezaDeDetalle(widget.titulo, acciones: [editar]),
        FranjaDeDatos([widget.datos]),
        Expanded(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 12,
            children: [
              Expanded(
                child: ListaDeDetalle([
                  for (final tabla in widget.tablas)
                    _Historial(tabla, abierto: abierto?.de, alTocar: _abrir),
                ]),
              ),
              if (abierto != null)
                SizedBox(
                  width: 250,
                  child: SingleChildScrollView(
                    child: KeyedSubtree(
                      key: ValueKey(abierto.de),
                      child: abierto.campos(() {
                        if (mounted) setState(() => _abierto = null);
                      }),
                    ),
                  ),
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

/// Lo que se guardó y cómo regresarlo.
typedef Guardado = ({String aviso, Future<void> Function() deshacer});

/// Los campos de un [Formulario] y su botón.
class CamposDeCatalogo extends StatefulWidget {
  const CamposDeCatalogo({
    super.key,
    required this.titulo,
    this.sub,
    required this.campos,
    required this.revisar,
    required this.guardar,
    required this.alGuardar,
  });

  final String titulo;
  final String? sub;
  final List<Widget> campos;

  /// Marca lo que falta; regresa si se puede guardar.
  final bool Function() revisar;

  /// Nulo si no había nada que cambiar.
  final Future<Guardado?> Function() guardar;
  final VoidCallback alGuardar;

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
      if (guardado != null) _avisar(avisos, guardado);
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

  static void _avisar(ScaffoldMessengerState avisos, Guardado guardado) =>
      avisos
        ..clearSnackBars()
        ..showSnackBar(
          SnackBar(
            content: Text(guardado.aviso),
            persist: false,
            action: SnackBarAction(
              label: 'Deshacer',
              onPressed: () async {
                try {
                  await guardado.deshacer();
                } on NoGuardado catch (error) {
                  avisos.showSnackBar(SnackBar(content: Text(error.mensaje)));
                }
              },
            ),
          ),
        );

  @override
  Widget build(BuildContext context) => PopScope(
    // Al guardar no se puede salir: hay que saber si quedó.
    canPop: !_guardando,
    child: AbsorbPointer(
      absorbing: _guardando,
      child: Tarjeta([
        if (enEscritorio(context) || widget.sub != null)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // En el celular ya está en la barra.
              if (enEscritorio(context))
                Text(
                  widget.titulo,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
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
      ]),
    ),
  );
}
