import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../administracion/acceso.dart';
import '../archivos.dart';
import '../avance.dart';
import '../estilo.dart';
import '../etiqueta.dart';
import '../pdf.dart';
import '../recientes.dart';
import 'calculos.dart';
import 'campos.dart';
import 'cotizacion.dart';
import 'cotizar.dart';
import 'generada.dart';
import 'guardar.dart';

typedef Fila = Map<String, dynamic>;

/// Cuántos se piden a la vez.
const _tope = 100;

enum Filtro {
  todos('Todos', null),
  pendientes('Pendientes', ['Pendiente', 'En parte']),
  entregados('Entregados', ['Entregado']),
  cancelados('Cancelados', ['Cancelado']);

  const Filtro(this.nombre, this.estatus);

  final String nombre;
  final List<String>? estatus;
}

Future<List<Fila>> buscarFolios(String texto, {Filtro filtro = .todos}) async =>
    (await Supabase.instance.client
            .rpc<List<dynamic>>(
              'buscar_folios',
              params: {
                'texto': texto,
                'solo': filtro.estatus,
                'cuantos': _tope,
              },
            )
            .timeout(const Duration(seconds: 10)))
        .cast();

Object _claveDe(String texto, Filtro filtro) =>
    texto.isEmpty && filtro == .todos ? ultimosFolios : (texto, filtro);

Future<Fila> _traerFolio(String folio) => Supabase.instance.client
    .rpc<Fila>('abrir_folio', params: {'folio_pedido': folio})
    .timeout(const Duration(seconds: 10));

Future<List<Fila>> _preciosPorCompletar(String folio) async =>
    (await Supabase.instance.client
            .rpc<List<dynamic>>(
              'precios_por_completar',
              params: {'folio_pedido': folio},
            )
            .timeout(const Duration(seconds: 10)))
        .cast();

Future<List<Fila>> _porCancelar(String folio) => Supabase.instance.client
    .from('partidas_estado')
    .select('partida_id, descripcion, falta, folios!inner()')
    .eq('folios.folio', folio)
    .eq('pendiente', true)
    .order('orden', ascending: true)
    .timeout(const Duration(seconds: 10));

/// Cambió algo de un folio: todo lo que se está viendo se vuelve a pedir.
final _cambios = ValueNotifier(0);

/// Pide algo a la base y lo muestra. Si falla, lo dice y deja reintentar. Con [clave], mientras
/// llega se ve lo que se tenía.
class _Traer<T extends Object> extends StatefulWidget {
  const _Traer({
    super.key,
    this.clave,
    required this.pedir,
    required this.mostrar,
  });

  final Object? clave;
  final Future<T> Function() pedir;
  final Widget Function(T) mostrar;

  @override
  State<_Traer<T>> createState() => _TraerState<T>();
}

class _TraerState<T extends Object> extends State<_Traer<T>> {
  late Future<T> _pedido = _pedir();

  Future<T> _pedir() async {
    final clave = widget.clave;
    if (clave == null) return widget.pedir();
    try {
      return await foliosRecientes.traer(clave, widget.pedir);
    } catch (error) {
      final visto = foliosRecientes.leer<T>(clave);
      if (visto == null || !sinConexion(error) || !mounted) rethrow;
      ScaffoldMessenger.of(context)
        ..clearSnackBars()
        ..showSnackBar(
          const SnackBar(
            content: Text('Sin conexión. Es lo último que se vio.'),
            behavior: SnackBarBehavior.floating,
          ),
        );
      return visto;
    }
  }

  void _recargar() => setState(() {
    _pedido = _pedir();
  });

  @override
  void initState() {
    super.initState();
    _cambios.addListener(_recargar);
  }

  @override
  void dispose() {
    _cambios.removeListener(_recargar);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _pedido,
    initialData: foliosRecientes.leer<T>(widget.clave),
    builder: (_, respuesta) {
      // Al volver a pedir, lo anterior se queda a la vista hasta que llegue lo nuevo.
      if (respuesta.connectionState != ConnectionState.done &&
          !respuesta.hasData) {
        return const Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      if (respuesta.error case final error?) {
        debugPrint('Folios: $error\n${respuesta.stackTrace}');
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 14,
          children: [
            Text(switch (error) {
              _ when sinConexion(error) => 'Sin conexión.',
              PostgrestException(:final code) =>
                'No se pudo consultar. Error $code.',
              _ => 'No se pudo consultar.',
            }),
            TextButton(onPressed: _recargar, child: const Text('Reintentar')),
          ],
        );
      }
      return widget.mostrar(respuesta.requireData);
    },
  );
}

/// Los tres más nuevos, para Inicio.
class UltimosFolios extends StatelessWidget {
  const UltimosFolios({super.key, required this.alAbrir});

  final ValueChanged<String> alAbrir;

  @override
  Widget build(BuildContext context) => _Traer(
    clave: ultimosFolios,
    // Los mismos que muestra Folios: al entrar ahí ya están, igual que el detalle de estos.
    pedir: () async {
      final quien = quienPide;
      final filas = await buscarFolios('');
      if (quien != quienPide) return filas; // Ya salió.
      unawaited(recordarUltimos(filas, quien));
      unawaited(_adelantar(filas.take(3)));
      return filas;
    },
    mostrar: (filas) => _Lista(filas.take(3).toList(), alAbrir: alAbrir),
  );

  static Future<void> _adelantar(Iterable<Fila> filas) async {
    try {
      for (final fila in filas) {
        final folio = fila['folio'] as String;
        await foliosRecientes.leerOTraer(folio, () => _traerFolio(folio));
      }
    } catch (error) {
      debugPrint('Adelantar folios: $error'); // Al abrirlo se pide otra vez.
    }
  }
}

/// Busca un folio por número, empresa, obra, fecha o estatus.
class Folios extends StatefulWidget {
  const Folios({super.key});

  @override
  State<Folios> createState() => _FoliosState();
}

class _FoliosState extends State<Folios> {
  Timer? _pausa;
  String _texto = '';
  Filtro _filtro = .todos;
  String? _elegido;

  @override
  void dispose() {
    _pausa?.cancel();
    super.dispose();
  }

  void _alEscribir(String valor) {
    _pausa?.cancel();
    _pausa = Timer(
      const Duration(milliseconds: 200),
      () => setState(() => _texto = valor.trim()),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    // En una ventana baja, el teclado no dejaría lugar ni para buscar: tapa la lista.
    resizeToAvoidBottomInset: false,
    appBar: AppBar(title: const Text('Folios')),
    body: LayoutBuilder(
      builder: (_, espacio) {
        final enEscritorio = espacio.maxWidth >= anchoDeEscritorio;
        final buscar = TextField(
          autocorrect: false,
          decoration: const InputDecoration(
            hintText: 'Folio, empresa, obra o fecha',
            prefixIcon: Icon(Icons.search, color: textoSuave),
          ),
          onChanged: _alEscribir,
        );
        final filtros = _Filtros(
          _filtro,
          alElegir: (filtro) => setState(() => _filtro = filtro),
        );
        // Con otra búsqueda es otra lista: lo que llegue tarde de la anterior no se usa.
        final lista = _Traer(
          key: ValueKey((_texto, _filtro)),
          clave: _claveDe(_texto, _filtro),
          pedir: () => buscarFolios(_texto, filtro: _filtro),
          mostrar: (filas) => enEscritorio
              ? _conDetalle(filas)
              : _Desplazable(
                  _Lista(
                    filas,
                    alAbrir: (folio) => Navigator.push(
                      context,
                      MaterialPageRoute<void>(
                        builder: (_) => PantallaFolio(folio),
                      ),
                    ),
                  ),
                ),
        );
        final margen = enEscritorio ? 32.0 : 16.0;
        // Buscar se queda fijo: si se fuera con la lista, perdería lo escrito.
        return Padding(
          padding: EdgeInsets.fromLTRB(margen, 16, margen, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 14,
            children: [
              if (enEscritorio)
                Row(
                  spacing: 20,
                  children: [
                    Expanded(child: buscar),
                    SizedBox(width: 400, child: filtros),
                  ],
                )
              else ...[
                buscar,
                filtros,
              ],
              Expanded(child: lista),
            ],
          ),
        );
      },
    ),
  );

  Widget _conDetalle(List<Fila> filas) {
    final folios = filas.map((fila) => fila['folio'] as String);
    final elegido = folios.contains(_elegido) ? _elegido : folios.firstOrNull;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 20,
      children: [
        // Cada lado se mueve solo: el detalle se ve aunque el folio esté muy abajo.
        Expanded(
          child: _Desplazable(
            _Lista(
              filas,
              enTabla: true,
              elegido: elegido,
              alAbrir: (folio) => setState(() => _elegido = folio),
            ),
          ),
        ),
        SizedBox(
          width: 400,
          child: elegido == null
              ? null
              : _Desplazable(DetalleFolio(elegido), key: ValueKey(elegido)),
        ),
      ],
    );
  }
}

class _Desplazable extends StatelessWidget {
  const _Desplazable(this.contenido, {super.key});

  final Widget contenido;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    // Lo que tape el teclado se alcanza subiendo la lista.
    padding: EdgeInsets.only(
      bottom: 28 + MediaQuery.viewInsetsOf(context).bottom,
    ),
    child: contenido,
  );
}

class _Filtros extends StatelessWidget {
  const _Filtros(this.actual, {required this.alElegir});

  final Filtro actual;
  final ValueChanged<Filtro> alElegir;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(2),
    decoration: BoxDecoration(
      color: grisClaro,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        for (final filtro in Filtro.values)
          Expanded(
            child: Semantics(
              selected: filtro == actual,
              child: TextButton(
                style: TextButton.styleFrom(
                  padding: EdgeInsets.zero,
                  backgroundColor: filtro == actual
                      ? Colors.white
                      : Colors.transparent,
                  foregroundColor: filtro == actual ? verde : textoSuave,
                  textStyle: const TextStyle(
                    fontFamily: 'Roboto',
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                onPressed: () => alElegir(filtro),
                child: Text(filtro.nombre, maxLines: 1),
              ),
            ),
          ),
      ],
    ),
  );
}

class _Lista extends StatelessWidget {
  const _Lista(
    this.filas, {
    required this.alAbrir,
    this.enTabla = false,
    this.elegido,
  });

  final List<Fila> filas;
  final ValueChanged<String> alAbrir;
  final bool enTabla;
  final String? elegido;

  @override
  Widget build(BuildContext context) {
    if (filas.isEmpty) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(
          child: Text('Sin folios', style: TextStyle(color: textoSuave)),
        ),
      );
    }
    return Column(
      spacing: 14,
      children: [
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              if (enTabla)
                const DefaultTextStyle(
                  style: TextStyle(fontSize: 12, color: textoSuave),
                  child: _Columnas(
                    alto: 38,
                    folio: Text('Folio'),
                    fecha: Text('Fecha'),
                    empresa: Text('Empresa y obra'),
                    estatus: Text('Estatus'),
                    total: Text('Total'),
                  ),
                ),
              ...ListTile.divideTiles(
                color: linea,
                tiles: [
                  for (final fila in filas)
                    enTabla ? _renglon(context, fila) : _tarjeta(context, fila),
                ],
              ),
            ],
          ),
        ),
        if (filas.length == _tope)
          Text(
            'Solo se muestran $_tope. Busca para encontrar otro.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
      ],
    );
  }

  static Widget _estatus(Fila fila) => Wrap(
    spacing: 6,
    runSpacing: 4,
    children: [
      Etiqueta(fila['estatus'] as String),
      if (fila['falta_precio'] as bool) const Etiqueta('Falta precio'),
    ],
  );

  Widget _tarjeta(BuildContext context, Fila fila) => ListTile(
    title: Text(
      '${fila['folio']} · ${fila['empresa']}',
      style: const TextStyle(fontWeight: FontWeight.w500),
    ),
    subtitle: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 5,
      children: [
        Text(
          [?fila['obra'], fila['fecha']].join(' · '),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        _estatus(fila),
      ],
    ),
    onTap: () => alAbrir(fila['folio'] as String),
  );

  Widget _renglon(BuildContext context, Fila fila) => Semantics(
    selected: fila['folio'] == elegido,
    button: true,
    child: Material(
      color: fila['folio'] == elegido ? const Color(0xFFEEF5F6) : Colors.white,
      child: InkWell(
        onTap: () => alAbrir(fila['folio'] as String),
        child: _Columnas(
          alto: 50,
          folio: Text(
            fila['folio'] as String,
            style: const TextStyle(fontWeight: FontWeight.w500),
          ),
          fecha: Text(
            fila['fecha'] as String,
            style: const TextStyle(color: textoSuave),
          ),
          empresa: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(fila['empresa'] as String),
              if (fila['obra'] case final String obra)
                Text(obra, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
          estatus: _estatus(fila),
          total: Text(pesos(fila['total'] as num), style: numeros),
        ),
      ),
    ),
  );
}

class _Columnas extends StatelessWidget {
  const _Columnas({
    required this.alto,
    required this.folio,
    required this.fecha,
    required this.empresa,
    required this.estatus,
    required this.total,
  });

  final double alto;
  final Widget folio;
  final Widget fecha;
  final Widget empresa;
  final Widget estatus;
  final Widget total;

  @override
  Widget build(BuildContext context) => Container(
    constraints: BoxConstraints(minHeight: alto),
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
    child: Row(
      spacing: 14,
      children: [
        SizedBox(width: 70, child: folio),
        SizedBox(width: 95, child: fecha),
        Expanded(child: empresa),
        SizedBox(width: 90, child: estatus),
        SizedBox(
          width: 100,
          child: Align(alignment: Alignment.centerRight, child: total),
        ),
      ],
    ),
  );
}

/// Una pantalla angosta que solo se consulta.
class _Consulta extends StatelessWidget {
  const _Consulta(this.titulo, this.contenido);

  final String titulo;
  final Widget contenido;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(titulo)),
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: contenido,
        ),
      ),
    ),
  );
}

class PantallaFolio extends StatelessWidget {
  const PantallaFolio(this.folio, {super.key});

  final String folio;

  @override
  Widget build(BuildContext context) => _Consulta(folio, DetalleFolio(folio));
}

/// Estatus, productos, versiones, entregas y archivos de un folio.
class DetalleFolio extends StatelessWidget {
  const DetalleFolio(this.folio, {super.key});

  final String folio;

  @override
  Widget build(BuildContext context) => _Traer(
    clave: folio,
    pedir: () => _traerFolio(folio),
    mostrar: Detalle.new,
  );
}

class Detalle extends StatelessWidget {
  const Detalle(this.datos, {super.key});

  final Fila datos;

  List<Fila> _lista(String nombre) => (datos[nombre] as List).cast();

  @override
  Widget build(BuildContext context) {
    final folio = datos['folio'] as String;
    final versiones = _lista('versiones');
    final entregas = _lista('entregas');
    final vigente = versiones.singleWhere((v) => v['vigente'] as bool);
    final cotizacion = Cotizacion.deBorrador(vigente);
    void abrir(String titulo, Widget contenido) => Navigator.push(
      context,
      MaterialPageRoute<void>(builder: (_) => _Consulta(titulo, contenido)),
    );

    /// Abre una pantalla que guarda y al regresar vuelve a pedir todo: aunque diga que no
    /// pudo, quizá sí llegó.
    Future<void> cambiar(
      String titulo,
      Future<List<Fila>> Function(String) pedir,
      Widget Function(List<Fila>) mostrar,
    ) async {
      await Navigator.push(
        context,
        MaterialPageRoute<void>(
          builder: (_) => _Consulta(
            '$folio · $titulo',
            _Traer(pedir: () => pedir(folio), mostrar: mostrar),
          ),
        ),
      );
      _cambios.value++;
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Tarjeta([
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(folio, style: Theme.of(context).textTheme.titleLarge),
                    Text(
                      cotizacion.empresa,
                      style: const TextStyle(color: textoSuave),
                    ),
                  ],
                ),
              ),
              Etiqueta(datos['estatus'] as String),
            ],
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Total', style: TextStyle(color: textoSuave)),
              Text(pesos(cotizacion.totales.total), style: estiloTotal),
            ],
          ),
          if (datos['estatus'] != 'Cancelado')
            Dato('Utilidad', switch (cotizacion.utilidad) {
              final utilidad? => pesos(utilidad),
              null => 'Faltan costos',
            }),
          if (cotizacion.obra.isNotEmpty) Dato('Obra', cotizacion.obra),
          if (cotizacion.contacto.isNotEmpty)
            Dato('Contacto', cotizacion.contacto),
          if (cotizacion.telefono.isNotEmpty)
            Dato('Teléfono', cotizacion.telefono),
          if (cotizacion.correo.isNotEmpty) Dato('Correo', cotizacion.correo),
        ]),
        Tarjeta([
          const Titulo('Productos'),
          for (final p in _lista('productos'))
            Avance(
              nombre: p['nombre'] as String,
              pedido: p['pedido'] as num?,
              entregado: p['entregado'] as num,
              cancelado: p['cancelado'] as num? ?? 0,
              estatus: p['estatus'] as String,
              faltaPrecio: p['falta_precio'] as bool,
            ),
          if (_lista('productos').any((p) => p['falta_precio'] as bool))
            TextButton(
              onPressed: () => cambiar(
                'Precios',
                _preciosPorCompletar,
                (faltan) => _Precios(folio, faltan),
              ),
              child: const Text('Completar precios'),
            ),
        ]),
        _Seccion('Versiones', [
          for (final version in versiones)
            ListTile(
              title: Text('Versión ${version['numero']}'),
              subtitle: Text(
                version['fecha'] as String,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              trailing: version['vigente'] as bool
                  ? const Etiqueta('En uso')
                  : null,
              onTap: () => abrir(
                '$folio · Versión ${version['numero']}',
                Resumen(Cotizacion.deBorrador(version)),
              ),
            ),
        ]),
        if (entregas.isNotEmpty)
          _Seccion('Entregas', [
            for (final (i, entrega) in entregas.indexed)
              ListTile(
                title: Text('Entrega ${i + 1}'),
                subtitle: Text(
                  _resumen(entrega),
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                onTap: () =>
                    abrir('$folio · Entrega ${i + 1}', _Entrega(entrega)),
              ),
          ]),
        _Seccion('Archivos', _archivos(context, folio, vigente, entregas)),
        if (_lista('productos')
            .any((p) => const {'Pendiente', 'En parte'}.contains(p['estatus'])))
          TextButton(
            style: botonDeCancelar,
            onPressed: () => cambiar(
              'Cancelar',
              _porCancelar,
              (faltan) => _Cancelar(folio, faltan),
            ),
            child: const Text('Cancelar'),
          ),
      ],
    );
  }

  static String _resumen(Fila entrega) =>
      [?entrega['fecha'], ?entrega['recibe']].join(' · ');

  List<Widget> _archivos(
    BuildContext context,
    String folio,
    Fila vigente,
    List<Fila> entregas,
  ) {
    ArchivoPdf archivo(
      String nombre,
      String detalle,
      Future<Uint8List> Function() pedir,
    ) => ArchivoPdf(
      nombre: '$folio $nombre.pdf',
      detalle: detalle,
      pedir: pedir,
      enLista: true,
    );

    ArchivoPdf guardadoEnBase(Fila guardado) {
      final fecha = guardado['fecha'] as String;
      final entrega = entregas.indexWhere(
        (e) => e['id'] == guardado['entrega'],
      );
      final (nombre, detalle) = switch (guardado['tipo']) {
        'cotizacion' => (
          'Cotización',
          'Versión ${guardado['version']} · $fecha',
        ),
        'comprobante' when entrega >= 0 => (
          'Comprobante ${entrega + 1}',
          _resumen(entregas[entrega]),
        ),
        'comprobante' => ('Comprobante', fecha),
        _ => ('Final', fecha),
      };
      return archivo(
        nombre,
        detalle,
        () async => descargarArchivo(guardado['ruta'] as String),
      );
    }

    final guardados = _lista('archivos');
    final finales = guardados.where((a) => a['tipo'] == 'final');
    final porCrear = datos['estatus'] != 'Entregado' || datos['final'] == null
        ? null
        : _lista('productos').any((p) => p['falta_precio'] as bool)
        ? 'Falta un precio'
        : datos['final'] == 'fallo'
        ? 'No se ha podido crear. Se intenta de nuevo solo.'
        : 'Creando…';
    return [
      // El de la versión en uso se crea al abrirlo, si aún no existe.
      archivo(
        'Cotización',
        'Versión ${vigente['numero']} · ${vigente['fecha']}',
        () => pdfDeCotizacion(folio, vigente['numero'] as int),
      ),
      for (final guardado in guardados)
        if (switch (guardado['tipo']) {
          'cotizacion' => guardado['version'] != vigente['numero'],
          // Solo el último: los anteriores no llevan una entrega que llegó tarde.
          'final' => porCrear == null && guardado == finales.last,
          _ => true,
        })
          guardadoEnBase(guardado),
      if (porCrear case final estado?)
        ListTile(
          minTileHeight: 60,
          contentPadding: const EdgeInsets.only(left: 16, right: 4),
          leading: const Icon(Icons.description_outlined, color: textoSuave),
          title: Text('$folio Final.pdf'),
          subtitle: Text(estado, style: Theme.of(context).textTheme.bodySmall),
          trailing: IconButton(
            tooltip: 'Actualizar',
            icon: const Icon(Icons.refresh),
            onPressed: () => _cambios.value++,
          ),
        ),
    ];
  }
}

/// Una lista con su título, donde cada renglón se abre.
class _Seccion extends StatelessWidget {
  const _Seccion(this.titulo, this.renglones);

  final String titulo;
  final List<Widget> renglones;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Titulo(titulo),
        ),
        ...ListTile.divideTiles(color: linea, tiles: renglones),
      ],
    ),
  );
}

class _Entrega extends StatelessWidget {
  const _Entrega(this.entrega);

  final Fila entrega;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 14,
    children: [
      Tarjeta([
        for (final (nombre, valor) in [
          ('Fecha', [?entrega['fecha'], ?entrega['hora']].join(' ')),
          ('Recibió', entrega['recibe']),
          ('Teléfono', entrega['telefono']),
          ('Comentarios', entrega['comentarios']),
        ])
          if (valor case final String valor when valor.isNotEmpty)
            Dato(nombre, valor),
      ]),
      Tarjeta([
        const Titulo('Productos'),
        for (final producto in (entrega['productos'] as List).cast<Fila>())
          Row(
            spacing: 10,
            children: [
              Expanded(child: Text(producto['nombre'] as String)),
              if (producto['cantidad'] case final num cantidad)
                Text(
                  '${escribirNumero(cantidad.toDouble())} pzas',
                  style: numeros,
                ),
            ],
          ),
      ]),
    ],
  );
}

/// Una pantalla que guarda y regresa. Si no se pudo, se queda y lo dice.
mixin _Guarda<T extends StatefulWidget> on State<T> {
  bool _guardando = false;
  String? _error;

  Future<void> _guardar(Future<void> Function() enviar) async {
    setState(() {
      _guardando = true;
      _error = null;
    });
    try {
      await enviar();
      if (mounted) Navigator.pop(context);
    } on NoGuardado catch (error) {
      if (!mounted) return;
      setState(() {
        _guardando = false;
        _error = error.mensaje;
      });
    }
  }

  List<Widget> get _aviso => [
    if (_error case final error?)
      Text(error, style: const TextStyle(color: rojo)),
  ];

  Widget _contenido(BuildContext context);

  @override
  // Al guardar no se puede salir: hay que saber si quedó.
  Widget build(BuildContext context) =>
      PopScope(canPop: !_guardando, child: _contenido(context));
}

/// Los precios que faltan. Se guardan juntos los que se escriban.
class _Precios extends StatefulWidget {
  const _Precios(this.folio, this.faltan);

  final String folio;
  final List<Fila> faltan;

  @override
  State<_Precios> createState() => _PreciosState();
}

class _PreciosState extends State<_Precios> with _Guarda {
  final Map<String, double> _precios = {};

  @override
  Widget _contenido(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 14,
    children: [
      Tarjeta([
        if (widget.faltan.isEmpty) const Text('Ya no falta ningún precio'),
        for (final {
              'id': String id,
              'nombre': String nombre,
              'cantidad': num? cantidad,
            }
            in widget.faltan)
          Row(
            spacing: 12,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(nombre),
                    if (cantidad != null)
                      Text(
                        '${escribirNumero(cantidad.toDouble())} pzas',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                  ],
                ),
              ),
              SizedBox(
                width: 130,
                child: CampoNumero(
                  'Precio de $nombre',
                  valor: _precios[id],
                  alCambiar: (precio) => setState(() {
                    precio == null
                        ? _precios.remove(id)
                        : _precios[id] = precio;
                  }),
                  decoracion: const InputDecoration(
                    hintText: 'Precio',
                    prefixText: r'$ ',
                  ),
                ),
              ),
            ],
          ),
      ]),
      ..._aviso,
      FilledButton(
        onPressed: _guardando || _precios.isEmpty
            ? null
            : () => _guardar(() => completarPrecios(widget.folio, _precios)),
        child: Text(_guardando ? 'Guardando…' : 'Guardar precios'),
      ),
    ],
  );
}

/// Lo que falta entregar de un folio, para cancelar algunos productos o todos.
class _Cancelar extends StatefulWidget {
  const _Cancelar(this.folio, this.faltan);

  final String folio;
  final List<Fila> faltan;

  @override
  State<_Cancelar> createState() => _CancelarState();
}

class _CancelarState extends State<_Cancelar> with _Guarda {
  final Set<Fila> _elegidos = {};

  Future<void> _confirmar(String pregunta, Iterable<Fila> partidas) async {
    final si = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(pregunta),
        content: const Text(
          'Ya no se entregará y no se puede deshacer. Lo ya entregado no cambia.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('No'),
          ),
          TextButton(
            style: botonDeCancelar,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Sí, cancelar'),
          ),
        ],
      ),
    );
    if (!mounted || si != true) return;
    await _guardar(
      () => cancelar(widget.folio, [
        for (final partida in partidas) partida['partida_id'] as String,
      ]),
    );
  }

  @override
  Widget _contenido(BuildContext context) {
    final faltan = widget.faltan;
    if (faltan.isEmpty) return const Text('Ya no falta entregar nada');
    final cuantos = _elegidos.length;
    final elegidos = cuantos == 1 ? '1 producto' : '$cuantos productos';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: ListTile.divideTiles(
              color: linea,
              tiles: [
                for (final partida in faltan)
                  CheckboxListTile(
                    title: Text(partida['descripcion'] as String),
                    subtitle: switch (partida['falta']) {
                      final num falta => Text(
                        'Pendientes: ${escribirNumero(falta.toDouble())}',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      _ => null,
                    },
                    value: _elegidos.contains(partida),
                    onChanged: _guardando
                        ? null
                        : (elegido) => setState(() {
                            elegido!
                                ? _elegidos.add(partida)
                                : _elegidos.remove(partida);
                          }),
                  ),
              ],
            ).toList(),
          ),
        ),
        ..._aviso,
        TextButton(
          style: botonDeCancelar,
          onPressed: _guardando || cuantos == 0
              ? null
              : () => _confirmar('¿Cancelar $elegidos?', _elegidos),
          child: Text(switch (cuantos) {
            _ when _guardando => 'Cancelando…',
            0 => 'Elige qué cancelar',
            _ => 'Cancelar $elegidos',
          }),
        ),
        TextButton(
          onPressed: _guardando
              ? null
              : () => _confirmar(
                  '¿Cancelar todo lo que falta de ${widget.folio}?',
                  faltan,
                ),
          child: const Text('Cancelar todo lo que falta'),
        ),
      ],
    );
  }
}
