import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../campo.dart';
import '../entregas/copia.dart' show Copia;
import '../entregas/entrega.dart' show leerFecha;
import '../estilo.dart';
import '../etiqueta.dart';
import '../tabla.dart';
import 'calculos.dart';
import 'campos.dart';
import 'catalogo.dart';
import 'cotizacion.dart' show nuevaClave;
import 'folios.dart' show Fila, Traer;
import 'guardar.dart';
import 'unir.dart';

Future<List<Fila>> _buscar(String texto) async =>
    (await Supabase.instance.client
            .rpc<List<dynamic>>('catalogo_productos', params: {'texto': texto})
            .timeout(const Duration(seconds: 10)))
        .cast();

Future<Fila> _traer(String id) => Supabase.instance.client
    .rpc<Fila>('consultar_producto', params: {'cual': id})
    .timeout(const Duration(seconds: 10));

/// El catálogo de productos: precio, historial y costos, que se pueden corregir.
class Productos extends StatelessWidget {
  const Productos(this.copia, {super.key});

  final Copia copia;

  static Widget _fecha(Object? fecha) =>
      Text(fecha as String? ?? '', style: const TextStyle(color: textoSuave));

  @override
  Widget build(BuildContext context) => Catalogo(
    titulo: 'Productos',
    deUno: 'Producto',
    sugerencia: 'Producto',
    buscar: _buscar,
    columnas: [
      columna('Producto', 5, alReducir: true),
      columna('Precio', 2, alReducir: true, dinero: true),
      columna('Última cotización', 2),
      columna('Última venta', 2),
      columna('Cambio de precio', 2),
    ],
    enTabla: (p) {
      final nombre = Text(
        p['nombre'] as String,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      );
      final precio = switch (p['unitario']) {
        final num precio => Dinero(precio.toDouble(), estilo: negrita),
        _ => const Text(
          'Sin precio',
          textAlign: TextAlign.right,
          style: TextStyle(color: ambar),
        ),
      };
      return (
        clave: p['id'] as String,
        celdas: [
          nombre,
          precio,
          _fecha(p['cotizacion']),
          _fecha(p['venta']),
          _fecha(p['cambio']),
        ],
        reducida: [
          nombre,
          SizedBox(width: 100, child: precio),
        ],
      );
    },
    enCelular: (p, alTocar) => ListTile(
      title: Text(
        p['nombre'] as String,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Text(
        p['folio_de_venta'] == null
            ? 'Sin ventas'
            : 'Última venta ${deFolio(p['folio_de_venta'], p['venta'])}',
      ),
      trailing: switch (p['unitario']) {
        final num precio => Text(
          pesos(precio),
          style: Theme.of(context).textTheme.bodyMedium!.merge(numeros),
        ),
        _ => const Etiqueta('Sin precio', colores: enAmbar),
      },
      onTap: alTocar,
    ),
    detalle: (id) => Traer(
      clave: id,
      pedir: () => _traer(id),
      mostrar: (datos) => DetalleDeProducto(copia, datos),
    ),
  );
}

class DetalleDeProducto extends StatelessWidget {
  const DetalleDeProducto(this.copia, this.datos, {super.key});

  final Copia copia;
  final Fila datos;

  @override
  Widget build(BuildContext context) {
    final precios = (datos['precios'] as List).cast<Fila>();
    final costos = (datos['costos'] as List).cast<Fila>();
    final DatosDeProducto actual = (
      nombre: datos['nombre'] as String,
      unitario: (datos['unitario'] as num?)?.toDouble(),
    );
    String ultima(String cual) => switch (datos[cual]) {
      {'folio': final folio, 'fecha': final fecha} => deFolio(folio, fecha),
      _ => 'Ninguna',
    };
    return DetalleDeCatalogo(
      titulo: actual.nombre,
      datos: [
        ('Precio', _precio(actual.unitario)),
        ('Última cotización', ultima('cotizacion')),
        ('Última venta', ultima('venta')),
        ('Cambio de precio', datos['cambio'] as String? ?? 'Ninguno'),
      ],
      editar: (
        de: datos['id'] as String,
        sola: false,
        titulo: 'Editar producto',
        campos: (alGuardar) =>
            _Editar(datos['id'] as String, actual, alGuardar: alGuardar),
      ),
      unir: formularioDeUnir(
        que: 'producto',
        tabla: 'productos',
        id: datos['id'] as String,
        queda: actual.nombre,
        buscar: _buscar,
      ),
      unidos: (datos['unidos'] as List).cast(),
      tablas: [
        (
          nombre: 'Costos',
          vacia: 'Sin costos',
          columnas: [
            columnaDeCatalogo('Folio', ancho: 3),
            columnaDeCatalogo('Compra', ancho: 4),
            columnaDeCatalogo('Proveedor', ancho: 6, alCorregir: false),
            columnaDeCatalogo('Piezas', ancho: 2, lado: Lado.centro),
            columnaDeCatalogo('Costo con IVA', lado: Lado.dinero),
            columnaDeCatalogo('Utilidad', lado: Lado.dinero),
          ],
          renglones: [for (final c in costos) _costo(_Costo(c))],
        ),
        (
          nombre: 'Precios',
          vacia: 'Sin precios',
          columnas: [
            columnaDeCatalogo('Fecha', ancho: 2),
            columnaDeCatalogo('Origen', ancho: 5),
            columnaDeCatalogo('Precio', lado: Lado.dinero),
          ],
          renglones: [for (final p in precios) _deHistorial(p)],
        ),
      ],
    );
  }

  static String _precio(num? precio) =>
      precio == null ? 'Sin precio' : pesos(precio);

  RenglonDeCatalogo _costo(_Costo c) => (
    celdas: [
      Text(c.folio),
      Text(c.fecha),
      Text(c.proveedor),
      Text(escribirNumero(c.vigentes), style: numeros),
      Dinero(c.unitario * (1 + tasaIva), estilo: negrita),
      if (c.utilidad(c.unitario) case final utilidad?)
        Dinero(utilidad, estilo: negrita)
      else
        const SizedBox.shrink(),
    ],
    titulo: deFolio(c.folio, c.proveedor),
    lineas: [
      [
        if (c.fecha.isNotEmpty) c.fecha,
        ?c.piezas,
        '${pesos(c.unitario * (1 + tasaIva))} con IVA',
      ].join(' · '),
      if (c.utilidad(c.unitario) case final utilidad?)
        'Utilidad ${pesos(utilidad)}',
    ],
    corregir: (
      de: c.id,
      sola: false,
      titulo: 'Corregir costo',
      campos: (alGuardar) =>
          _Corregir(copia, c, datos['nombre'] as String, alGuardar: alGuardar),
    ),
  );

  static RenglonDeCatalogo _deHistorial(Fila p) {
    final precio = p['unitario'] as num?;
    final fecha = p['fecha'] as String;
    final origen =
        p['folio'] as String? ??
        switch (p['quien']) {
          final String quien => 'Editado por $quien',
          _ => '',
        };
    return (
      celdas: [
        Text(fecha),
        Text(origen),
        precio == null
            ? const Text('Sin precio')
            : Dinero(precio.toDouble(), estilo: negrita),
      ],
      titulo: _precio(precio),
      lineas: [
        [fecha, if (origen.isNotEmpty) origen].join(' · '),
      ],
      corregir: null,
    );
  }
}

/// Lo que costó un producto en un folio.
extension type _Costo(Fila datos) {
  String get id => datos['id'] as String;
  String get folio => datos['folio'] as String;
  double get unitario => (datos['unitario'] as num).toDouble();
  String get proveedor => datos['proveedor'] as String? ?? '';
  String get fecha => datos['fecha'] as String? ?? '';
  double? _numero(String cual) => (datos[cual] as num?)?.toDouble();

  /// Sin las canceladas. Nulo si se pidió sin cantidad.
  double? get vigentes => switch (_numero('cantidad')) {
    null => null,
    final cantidad => cantidad - (_numero('cancelado') ?? 0),
  };
  String? get piezas => switch (vigentes) {
    null => null,
    1 => '1 pieza',
    final n => '${escribirNumero(n)} piezas',
  };

  /// Nula si falta la cantidad o el precio de venta: no se puede saber.
  double? utilidad(double costo) => switch (vigentes) {
    final cantidad? when _numero('precio') != null => Partida(
      cantidad: cantidad,
      precio: _numero('precio'),
      costoSinIva: costo,
    ).utilidad,
    _ => null,
  };
}

class _Editar extends StatefulWidget {
  const _Editar(this.id, this.antes, {required this.alGuardar});

  final String id;
  final DatosDeProducto antes;
  final VoidCallback alGuardar;

  @override
  State<_Editar> createState() => _EditarState();
}

class _EditarState extends State<_Editar>
    with Escrito<DatosDeProducto, _Editar> {
  bool _revisado = false;

  @override
  DatosDeProducto get inicial => widget.antes;

  bool get _faltaNombre => ahora.nombre.trim().isEmpty;
  bool get _precioEnCero => ahora.unitario == 0;

  Future<Guardado?> _guardar() async {
    final id = widget.id;
    Future<void> guardar(DatosDeProducto antes, DatosDeProducto ahora) =>
        editarProducto(id, antes: antes, ahora: ahora);
    final queda = (
      nombre: nombreLimpio(ahora.nombre),
      unitario: ahora.unitario,
    );
    if (queda == antes) return null;
    await guardar(antes, queda);
    return (
      aviso: 'Producto guardado',
      paso: pasoDeCambio(queda.nombre, antes, queda, guardar),
    );
  }

  @override
  Widget build(BuildContext context) => CamposDeCatalogo(
    titulo: 'Editar producto',
    revisar: () {
      setState(() => _revisado = true);
      return !_faltaNombre && !_precioEnCero;
    },
    guardar: _guardar,
    alGuardar: widget.alGuardar,
    campos: [
      CampoVivo(
        'Nombre',
        valor: ahora.nombre,
        obligatorio: true,
        enMayusculas: true,
        error: _revisado && _faltaNombre ? 'Escribe el nombre' : null,
        alCambiar: (nombre) =>
            escribir((nombre: nombre, unitario: ahora.unitario), 'nombre'),
      ),
      CampoDeDinero(
        'Precio',
        valor: ahora.unitario,
        sugerencia: 'Opcional',
        error: _revisado && _precioEnCero ? 'Debe ser mayor que cero' : null,
        alCambiar: (precio) =>
            escribir((nombre: ahora.nombre, unitario: precio), 'precio'),
      ),
    ],
  );
}

class _Corregir extends StatefulWidget {
  const _Corregir(
    this.copia,
    this.costo,
    this.producto, {
    required this.alGuardar,
  });

  final Copia copia;
  final _Costo costo;
  final String producto;
  final VoidCallback alGuardar;

  @override
  State<_Corregir> createState() => _CorregirState();
}

/// La fecha, como se escribe.
typedef _Compra = ({double? unitario, String proveedor, String fecha});

class _CorregirState extends State<_Corregir> with Escrito<_Compra, _Corregir> {
  late final _costo = widget.costo;
  bool _revisado = false;

  /// Una por cada cambio que se intenta: reintentar sin conexión no lo duplica.
  final Map<DatosDeCosto, String> _claves = {};

  @override
  _Compra get inicial => (
    unitario: _costo.unitario,
    proveedor: _costo.proveedor,
    fecha: _costo.fecha,
  );

  bool get _faltaCosto => (ahora.unitario ?? 0) <= 0;
  bool get _faltaProveedor => ahora.proveedor.trim().isEmpty;
  String? get _errorDeFecha => switch (leerFecha(ahora.fecha)) {
    null => 'Así: 28-dic-2026',
    final dia when dia.isAfter(DateTime.now()) => 'No puede ser futura',
    _ => null,
  };

  Future<Guardado?> _guardar() async {
    final DatosDeCosto queda = (
      unitario: ahora.unitario!,
      proveedor: nombreLimpio(ahora.proveedor),
      fecha: leerFecha(ahora.fecha)!,
    );
    final DatosDeCosto previo = (
      unitario: _costo.unitario,
      // Solo faltan en lo que viene de las hojas.
      proveedor: antes.proveedor.isEmpty ? queda.proveedor : antes.proveedor,
      fecha: leerFecha(antes.fecha) ?? queda.fecha,
    );
    if (queda == previo &&
        antes.proveedor.isNotEmpty &&
        antes.fecha.isNotEmpty) {
      return null;
    }
    // Cada cambio agrega otro costo: el que sigue corrige a ese.
    var vigente = _claves.putIfAbsent(queda, nuevaClave);
    final claves = <String, String>{}; // Reintentar sin conexión no lo duplica.
    await corregirCosto(vigente, _costo.id, queda);
    return (
      aviso: 'Costo corregido',
      paso: pasoDeCambio('Costo de ${widget.producto}', previo, queda, (
        _,
        queda,
      ) async {
        final clave = claves.putIfAbsent(vigente, nuevaClave);
        await corregirCosto(clave, vigente, queda);
        vigente = clave;
      }),
    );
  }

  @override
  Widget build(BuildContext context) {
    final costo = ahora.unitario ?? 0;
    final (:unitario, :proveedor, :fecha) = ahora;
    void ponerProveedor(String valor) => escribir((
      unitario: unitario,
      proveedor: valor,
      fecha: fecha,
    ), 'proveedor');
    return CamposDeCatalogo(
      titulo: 'Corregir costo',
      sub: [_costo.folio, ?_costo.piezas].join(' · '),
      revisar: () {
        setState(() => _revisado = true);
        return !_faltaCosto && !_faltaProveedor && _errorDeFecha == null;
      },
      guardar: _guardar,
      alGuardar: widget.alGuardar,
      campos: [
        CampoDeDinero(
          'Unitario sin IVA',
          valor: unitario,
          obligatorio: true,
          error: _revisado && _faltaCosto ? 'Escribe el costo' : null,
          alCambiar: (valor) => escribir((
            unitario: valor,
            proveedor: proveedor,
            fecha: fecha,
          ), 'costo'),
        ),
        CampoVivo(
          'Proveedor',
          valor: proveedor,
          obligatorio: true,
          enMayusculas: true,
          error: _revisado && _faltaProveedor ? 'Escribe el proveedor' : null,
          opciones: (texto) =>
              opcionesDeLista(widget.copia.proveedores, texto, ponerProveedor),
          alCambiar: ponerProveedor,
        ),
        CampoVivo(
          'Fecha de compra',
          valor: fecha,
          obligatorio: true,
          error: _revisado ? _errorDeFecha : null,
          alCambiar: (valor) => escribir((
            unitario: unitario,
            proveedor: proveedor,
            fecha: valor,
          ), 'fecha'),
        ),
        Dato('Unitario con IVA', pesos(costo * (1 + tasaIva))),
        if (_costo.utilidad(costo) case final utilidad?)
          Dato('Utilidad', pesos(utilidad)),
      ],
    );
  }
}
