import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../estilo.dart';
import 'buscador.dart';
import 'calculos.dart';
import 'campos.dart';
import 'cotizacion.dart';

/// Desde este ancho se captura en una tabla, como en la hoja; con menos, en 4 pasos.
const _anchoDeTabla = 1000.0;

const _pasos = ['Datos', 'Productos', 'Total', 'Resumen'];

Future<Cliente> _traerCliente(String empresaId) async {
  final fila = await Supabase.instance.client
      .from('empresas')
      .select(
        'iva_usual, obras(id, nombre, unida_a, obra_contactos(contacto_id, quitado_en)), '
        'contactos(id, nombre, correo, telefono, unida_a), versiones(obra_id, contacto_id)',
      )
      .eq('id', empresaId)
      .order('nombre', referencedTable: 'obras', ascending: true)
      .order('nombre', referencedTable: 'contactos', ascending: true)
      .order('creado_en', referencedTable: 'versiones')
      .limit(1, referencedTable: 'versiones')
      .single()
      .timeout(const Duration(seconds: 10));
  final ultima = (fila['versiones'] as List).firstOrNull as Map?;
  final obras = [
    for (final Map o in fila['obras'] as List)
      if (o['unida_a'] == null)
        (
          id: o['id'] as String,
          nombre: o['nombre'] as String,
          contactos: {
            for (final Map c in o['obra_contactos'] as List)
              if (c['quitado_en'] == null) c['contacto_id'] as String,
          },
        ),
  ];
  final contactos = [
    for (final Map c in fila['contactos'] as List)
      if (c['unida_a'] == null)
        (
          id: c['id'] as String,
          nombre: c['nombre'] as String,
          correo: c['correo'] as String?,
          telefono: c['telefono'] as String?,
        ),
  ];
  return (
    ivaUsual: fila['iva_usual'] as bool?,
    obras: obras,
    contactos: contactos,
    ultimaObra: obras
        .where((o) => o.id == ultima?['obra_id'])
        .firstOrNull
        ?.nombre,
    ultimoContacto: contactos
        .where((c) => c.id == ultima?['contacto_id'])
        .firstOrNull
        ?.nombre,
  );
}

/// Captura una cotización y la guarda en el equipo mientras tanto: si la app se cierra,
/// sigue donde iba.
class Cotizar extends StatefulWidget {
  const Cotizar({super.key, this.generar});

  /// Guarda el folio y regresa la pantalla que sigue. Si falla, el texto del error es el
  /// aviso, y lo capturado se queda. Sin él, el botón sale apagado.
  final Future<Widget> Function(Cotizacion)? generar;

  @override
  State<Cotizar> createState() => _CotizarState();
}

class _CotizarState extends State<Cotizar> {
  static final _equipo = SharedPreferencesGotrueAsyncStorage();

  /// Cada quien tiene el suyo, aunque compartan equipo.
  final _borrador =
      'cotizacion-${Supabase.instance.client.auth.currentUser?.id}';
  Future<void> _guardado = Future.value();
  bool _avisado = false;

  /// Vacía mientras se lee el borrador.
  Cotizacion? _abierta;
  Cotizacion get _cotizacion => _abierta!;
  int _paso = 0;
  bool _enTabla = false;

  /// Ya se intentó avanzar: se marca lo que falta.
  bool _revisado = false;
  bool _generando = false;

  /// Qué volver a pedir si no llegaron los datos del cliente.
  VoidCallback? _reintentar;

  @override
  void initState() {
    super.initState();
    _abrir();
  }

  @override
  void dispose() {
    _abierta?.removeListener(_alCambiar);
    super.dispose();
  }

  Future<void> _abrir() async {
    var cotizacion = Cotizacion();
    try {
      final texto = await _equipo.getItem(key: _borrador);
      if (texto != null) {
        cotizacion = Cotizacion.deBorrador(
          jsonDecode(texto) as Map<String, dynamic>,
        );
      }
    } catch (error, pila) {
      debugPrint('Borrador: $error\n$pila');
      if (mounted) _avisar('No se pudo recuperar lo que estabas capturando.');
    }
    if (!mounted) return;
    _usar(cotizacion);
    _pedirCliente(proponer: false);
  }

  void _usar(Cotizacion cotizacion) {
    _abierta?.removeListener(_alCambiar);
    cotizacion.addListener(_alCambiar);
    setState(() {
      _abierta = cotizacion;
      _paso = 0;
      _revisado = false;
      _reintentar = null;
    });
  }

  void _alCambiar() {
    setState(() {});
    _guardarBorrador();
  }

  void _guardarBorrador() {
    final texto = _cotizacion.vacia ? null : jsonEncode(_cotizacion.borrador());
    _guardado = _guardado
        .then(
          (_) => texto == null
              ? _equipo.removeItem(key: _borrador)
              : _equipo.setItem(key: _borrador, value: texto),
        )
        .catchError((Object error) {
          debugPrint('Borrador: $error');
          if (!mounted || _avisado) return;
          _avisado = true;
          _avisar('Si cierras la app, se pierde lo capturado.');
        });
  }

  void _avisar(String texto, {VoidCallback? deshacer}) {
    ScaffoldMessenger.of(context)
      ..clearSnackBars()
      ..showSnackBar(
        SnackBar(
          content: Text(texto),
          behavior: SnackBarBehavior.floating,
          width: _enTabla ? 420 : null,
          // En el celular, arriba de "Siguiente".
          margin: _enTabla ? null : const EdgeInsets.fromLTRB(16, 0, 16, 92),
          persist: false,
          action: deshacer == null
              ? null
              : SnackBarAction(label: 'Deshacer', onPressed: deshacer),
        ),
      );
  }

  // Lo que se elige ----------------------------------------------------------

  void _elegirEmpresa(Elegido elegido) {
    _cotizacion.elegirEmpresa(elegido.id, elegido.nombre);
    _pedirCliente(proponer: true);
  }

  Future<void> _pedirCliente({required bool proponer}) async {
    final cotizacion = _cotizacion;
    final id = cotizacion.empresaId;
    setState(() => _reintentar = null);
    if (id == null) return;
    // Si mientras tanto se eligió otra empresa, esta respuesta ya no sirve.
    bool vigente() =>
        mounted && _abierta == cotizacion && cotizacion.empresaId == id;
    try {
      final cliente = await _traerCliente(id);
      if (vigente()) cotizacion.recibirCliente(cliente, proponer: proponer);
    } catch (error) {
      debugPrint('Cliente: $error');
      if (vigente()) {
        setState(() => _reintentar = () => _pedirCliente(proponer: proponer));
      }
    }
  }

  Future<Elegido?> _buscar(Catalogo catalogo) => Navigator.push<Elegido>(
    context,
    MaterialPageRoute(builder: (_) => Buscador(catalogo)),
  );

  Future<void> _buscarEmpresa() async {
    final elegido = await _buscar(Catalogo.empresas);
    if (elegido != null && mounted) _elegirEmpresa(elegido);
  }

  /// Agrega un producto o una nota, o cambia el de [anterior].
  Future<void> _buscarProducto([Renglon? anterior]) async {
    final elegido = await _buscar(Catalogo.productos);
    if (elegido == null || !mounted) return;
    final nuevo = _renglonDe(elegido, cantidad: anterior?.cantidad);
    if (anterior == null) return _cotizacion.agregar(nuevo);
    _cotizacion.cambiar(() {
      final renglones = _cotizacion.renglones;
      renglones[renglones.indexOf(anterior)] = nuevo;
    });
  }

  void _quitar(Renglon renglon) {
    final cotizacion = _cotizacion;
    final lugar = cotizacion.renglones.indexOf(renglon);
    cotizacion.quitar(renglon);
    _avisar(
      renglon.esNota ? 'Nota quitada' : 'Producto quitado',
      deshacer: () => cotizacion.agregar(
        renglon,
        lugar.clamp(0, cotizacion.renglones.length),
      ),
    );
  }

  void _empezarDeNuevo() {
    final anterior = _cotizacion;
    _usar(Cotizacion());
    _guardarBorrador();
    _avisar(
      'Cotización vacía',
      deshacer: () {
        if (!mounted) return;
        _usar(anterior);
        _guardarBorrador();
      },
    );
  }

  // Avanzar ------------------------------------------------------------------

  /// Va a [paso], o al primero que esté incompleto.
  void _irA(int paso) {
    final faltanDatos = _cotizacion.faltaDatos != null;
    final faltaProductos = _cotizacion.faltaProductos;
    FocusScope.of(context).unfocus();
    setState(() {
      if (paso > 0 && faltanDatos) {
        _paso = 0;
        _revisado = true;
      } else if (paso > 1 && faltaProductos != null) {
        _paso = 1;
        _avisar(faltaProductos);
      } else {
        _paso = paso;
      }
    });
  }

  bool _completa() {
    if (_cotizacion.faltaDatos != null) {
      setState(() => _revisado = true);
      return false;
    }
    if (_cotizacion.faltaProductos case final falta?) {
      _avisar(falta);
      return false;
    }
    return true;
  }

  Future<void> _generar() async {
    if (_generando || !_completa()) return;
    FocusScope.of(context).unfocus();
    setState(() => _generando = true);
    try {
      final siguiente = await widget.generar!(_cotizacion);
      _abierta!.removeListener(_alCambiar);
      await _guardado;
      try {
        await _equipo.removeItem(key: _borrador);
      } catch (error) {
        // El folio ya existe; repetirlo con la misma clave no crea otro.
        debugPrint('Borrador: $error');
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      await Navigator.pushReplacement(
        context,
        MaterialPageRoute<void>(builder: (_) => siguiente),
      );
    } catch (error, pila) {
      debugPrint('Generar: $error\n$pila');
      if (!mounted) return;
      setState(() => _generando = false);
      _guardarBorrador();
      _avisar('$error');
    }
  }

  // Pantalla -----------------------------------------------------------------

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, espacio) {
      _enTabla = espacio.maxWidth >= _anchoDeTabla;
      return _pantalla();
    },
  );

  Widget _pantalla() {
    final enTabla = _enTabla;
    return PopScope(
      canPop: !_generando && (enTabla || _paso == 0),
      onPopInvokedWithResult: (salio, _) {
        if (!salio && !_generando) setState(() => _paso--);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Nueva cotización'),
          actions: [
            if (_abierta?.vacia == false)
              if (enTabla)
                TextButton(
                  style: TextButton.styleFrom(
                    backgroundColor: Colors.transparent,
                  ),
                  onPressed: _generando ? null : _empezarDeNuevo,
                  child: const Text('Empezar de nuevo'),
                )
              else
                IconButton(
                  tooltip: 'Empezar de nuevo',
                  icon: const Icon(Icons.restart_alt),
                  onPressed: _generando ? null : _empezarDeNuevo,
                ),
            if (enTabla) ...[
              const SizedBox(width: 10),
              SizedBox(width: 200, child: _botonGenerar()),
              const SizedBox(width: 32),
            ],
          ],
        ),
        body: _abierta == null
            ? const Center(child: CircularProgressIndicator())
            : AbsorbPointer(
                absorbing: _generando,
                child: enTabla ? _tabla() : _enPasos(),
              ),
      ),
    );
  }

  Widget _botonGenerar() => FilledButton(
    onPressed: widget.generar == null || _generando || _abierta == null
        ? null
        : _generar,
    child: Text(_generando ? 'Generando…' : 'Generar cotización'),
  );

  Widget _tabla() => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(32, 22, 32, 28),
    child: Column(
      spacing: 18,
      children: [
        _Datos(
          _cotizacion,
          enTabla: true,
          revisado: _revisado,
          alElegirEmpresa: _elegirEmpresa,
          reintentar: _reintentar,
        ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 18,
          children: [
            Expanded(child: _Tabla(_cotizacion, alQuitar: _quitar)),
            SizedBox(width: 330, child: _Total(_cotizacion)),
          ],
        ),
      ],
    ),
  );

  Widget _enPasos() => Column(
    children: [
      _Pasos(actual: _paso, alTocar: _generando ? null : _irA),
      Expanded(
        child: ListView(
          key: ValueKey(_paso), // Cada paso empieza arriba.
          padding: const EdgeInsets.all(16),
          children: switch (_paso) {
            0 => [
              _Datos(
                _cotizacion,
                enTabla: false,
                revisado: _revisado,
                alElegirEmpresa: _elegirEmpresa,
                alTocarEmpresa: _buscarEmpresa,
                reintentar: _reintentar,
              ),
            ],
            1 => _productos(),
            2 => [_Total(_cotizacion)],
            _ => [_Resumen(_cotizacion, alEditar: _irA)],
          },
        ),
      ),
      Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              if (_paso == 1)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Total',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        pesos(_cotizacion.totales.total),
                        style: _estiloTotal,
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: _paso == 3
                    ? _botonGenerar()
                    : FilledButton(
                        onPressed: () => _irA(_paso + 1),
                        child: const Text('Siguiente'),
                      ),
              ),
            ],
          ),
        ),
      ),
    ],
  );

  List<Widget> _productos() => [
    if (_cotizacion.renglones.isEmpty)
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Column(
          spacing: 8,
          children: [
            Icon(Icons.search, size: 36, color: verde),
            Text(
              'Sin productos',
              style: TextStyle(fontWeight: FontWeight.w500),
            ),
          ],
        ),
      ),
    for (final (i, renglon) in _cotizacion.renglones.indexed)
      Padding(
        key: ObjectKey(renglon),
        padding: const EdgeInsets.only(bottom: 14),
        child: _TarjetaRenglon(
          _cotizacion,
          renglon,
          numero: i + 1,
          alTocar: () => _buscarProducto(renglon),
          alQuitar: () => _quitar(renglon),
        ),
      ),
    TextButton.icon(
      onPressed: _buscarProducto,
      icon: const Icon(Icons.add, size: 20),
      label: const Text('Agregar producto o nota'),
    ),
  ];
}

const _numeros = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);
final _estiloTotal = _numeros.copyWith(
  fontSize: 20,
  fontWeight: FontWeight.w500,
  color: verde,
);

Renglon _renglonDe(Elegido elegido, {double? cantidad}) => Renglon(
  productoId: elegido.id,
  nombre: elegido.nombre,
  esNota: elegido.esNota,
  cantidad: elegido.esNota ? null : cantidad ?? 1,
  precio: elegido.precio,
);

class _Pasos extends StatelessWidget {
  const _Pasos({required this.actual, required this.alTocar});

  final int actual;
  final ValueChanged<int>? alTocar;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(bottom: BorderSide(color: linea)),
    ),
    child: Row(
      children: [
        for (final (i, nombre) in _pasos.indexed)
          Expanded(
            child: Semantics(
              selected: i == actual,
              button: true,
              child: InkWell(
                onTap: alTocar == null ? null : () => alTocar!(i),
                child: SizedBox(
                  height: 60,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    spacing: 4,
                    children: [
                      CircleAvatar(
                        radius: 12,
                        backgroundColor: i <= actual ? verde : grisClaro,
                        foregroundColor: i <= actual
                            ? Colors.white
                            : textoSuave,
                        child: i < actual
                            ? const Icon(Icons.check, size: 14)
                            : Text(
                                '${i + 1}',
                                style: const TextStyle(fontSize: 12),
                              ),
                      ),
                      Text(
                        nombre,
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: i == actual ? FontWeight.w500 : null,
                          color: i == actual ? verde : textoSuave,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

class _Tarjeta extends StatelessWidget {
  const _Tarjeta(this.children);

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

class _Datos extends StatelessWidget {
  const _Datos(
    this.cotizacion, {
    required this.enTabla,
    required this.revisado,
    required this.alElegirEmpresa,
    this.alTocarEmpresa,
    this.reintentar,
  });

  final Cotizacion cotizacion;
  final bool enTabla;
  final bool revisado;
  final ValueChanged<Elegido> alElegirEmpresa;

  /// En el celular se busca en otra pantalla; en la tabla, ahí mismo.
  final VoidCallback? alTocarEmpresa;
  final VoidCallback? reintentar;

  @override
  Widget build(BuildContext context) {
    final c = cotizacion;
    final obras = [for (final o in c.obras) o.nombre];
    final contactos = [for (final k in c.contactos) k.nombre];
    final empresa = CampoVivo(
      'Empresa',
      valor: c.empresa,
      alCambiar: c.escribirEmpresa,
      obligatorio: true,
      error: revisado ? c.faltaEmpresa : null,
      sugerencia: 'Buscar o escribir empresa',
      enMayusculas: true,
      icono: Icons.search,
      alTocar: alTocarEmpresa,
      enLaBase: true,
      opciones: alTocarEmpresa != null
          ? null
          : (texto) =>
                opcionesDeCatalogo(Catalogo.empresas, texto, alElegirEmpresa),
    );
    final obra = CampoVivo(
      key: ValueKey('obra $obras'), // Otra lista: se vuelve a filtrar.
      'Obra',
      valor: c.obra,
      alCambiar: c.escribirObra,
      sugerencia: 'Opcional',
      enMayusculas: true,
      opciones: (texto) => opcionesDeLista(obras, texto, c.escribirObra),
    );
    final contacto = CampoVivo(
      key: ValueKey('contacto $contactos'),
      'Contacto',
      valor: c.contacto,
      alCambiar: c.escribirContacto,
      obligatorio: true,
      error: revisado ? c.faltaContacto : null,
      enMayusculas: true,
      opciones: (texto) =>
          opcionesDeLista(contactos, texto, c.escribirContacto),
    );
    final telefono = CampoVivo(
      'Teléfono',
      valor: c.telefono,
      alCambiar: (escrito) => c.cambiar(() => c.telefono = escrito),
      obligatorio: true,
      error: revisado ? c.faltaTelefono : null,
      teclado: TextInputType.phone,
    );
    final correo = CampoVivo(
      'Correo',
      valor: c.correo,
      alCambiar: (escrito) => c.cambiar(() => c.correo = escrito),
      sugerencia: 'Opcional',
      teclado: TextInputType.emailAddress,
    );
    final falla = [
      if (reintentar != null)
        Row(
          spacing: 12,
          children: [
            const Expanded(
              child: Text(
                'No se pudieron traer sus obras y contactos. Revisa tu conexión.',
                style: TextStyle(fontSize: 13, color: rojo),
              ),
            ),
            TextButton(onPressed: reintentar, child: const Text('Reintentar')),
          ],
        ),
    ];
    if (!enTabla) {
      return _Tarjeta([empresa, ...falla, obra, contacto, telefono, correo]);
    }
    return _Tarjeta([
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 14,
        children: [
          Expanded(child: empresa),
          Expanded(child: obra),
        ],
      ),
      ...falla,
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 14,
        children: [
          Expanded(child: contacto),
          Expanded(child: telefono),
          Expanded(flex: 2, child: correo),
        ],
      ),
    ]);
  }
}

/// El importe, o "Falta precio".
class _Importe extends StatelessWidget {
  const _Importe(this.renglon);

  final Renglon renglon;

  @override
  Widget build(BuildContext context) {
    if (renglon.faltaPrecio) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: ambarClaro,
          borderRadius: BorderRadius.circular(7),
        ),
        child: const Text(
          'Falta precio',
          style: TextStyle(fontSize: 12, color: ambar),
        ),
      );
    }
    return Text(switch (renglon.partida.importe) {
      final importe? => pesos(importe),
      null => '',
    }, style: _numeros.copyWith(fontWeight: FontWeight.w500));
  }
}

class _TarjetaRenglon extends StatelessWidget {
  const _TarjetaRenglon(
    this.cotizacion,
    this.renglon, {
    required this.numero,
    required this.alTocar,
    required this.alQuitar,
  });

  final Cotizacion cotizacion;
  final Renglon renglon;
  final int numero;
  final VoidCallback alTocar;
  final VoidCallback alQuitar;

  void _sumar(double piezas) => cotizacion.cambiar(() {
    final nueva = (renglon.cantidad ?? 0) + piezas;
    if (nueva > 0) renglon.cantidad = nueva;
  });

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(16, 6, 8, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 6,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: alTocar,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 48),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      heightFactor: 1,
                      child: Text(
                        '$numero. ${renglon.nombre}',
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Quitar',
                icon: const Icon(Icons.delete_outline, color: textoSuave),
                onPressed: alQuitar,
              ),
            ],
          ),
          if (renglon.esNota)
            Text('Nota', style: Theme.of(context).textTheme.bodySmall)
          else ...[
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                spacing: 10,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: grisClaro,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          tooltip: 'Menos',
                          icon: const Icon(Icons.remove, size: 18),
                          onPressed: () => _sumar(-1),
                        ),
                        SizedBox(
                          width: 48,
                          child: CampoNumero(
                            'Cantidad',
                            valor: renglon.cantidad,
                            alineado: TextAlign.center,
                            decoracion: _sinBorde(),
                            alCambiar: (valor) => cotizacion.cambiar(
                              () => renglon.cantidad = valor,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Más',
                          icon: const Icon(Icons.add, size: 18),
                          onPressed: () => _sumar(1),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: CampoNumero(
                      'Precio unitario',
                      valor: renglon.precio,
                      decoracion: const InputDecoration(
                        hintText: 'Precio',
                        prefixText: r'$ ',
                      ),
                      alCambiar: (valor) =>
                          cotizacion.cambiar(() => renglon.precio = valor),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Importe', style: Theme.of(context).textTheme.bodySmall),
                  _Importe(renglon),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

InputDecoration _sinBorde([String? sugerencia]) => InputDecoration(
  hintText: sugerencia,
  filled: false,
  enabledBorder: InputBorder.none,
  contentPadding: const EdgeInsets.symmetric(horizontal: 4),
);

/// La captura de escritorio. Con Enter: producto, cantidad, precio y otro producto.
class _Tabla extends StatefulWidget {
  const _Tabla(this.cotizacion, {required this.alQuitar});

  final Cotizacion cotizacion;
  final ValueChanged<Renglon> alQuitar;

  @override
  State<_Tabla> createState() => _TablaState();
}

class _TablaState extends State<_Tabla> {
  final _nuevo = FocusNode();
  String _escrito = '';

  /// El que se acaba de agregar: el cursor pasa a su cantidad.
  Renglon? _reciente;
  int _agregados = 0;

  @override
  void dispose() {
    _nuevo.dispose();
    super.dispose();
  }

  void _agregar(Elegido elegido) {
    final renglon = _renglonDe(elegido);
    setState(() {
      _escrito = '';
      _agregados++;
      _reciente = renglon;
    });
    widget.cotizacion.agregar(renglon);
    // Una nota no lleva cantidad: sigue otro producto.
    if (renglon.esNota) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _nuevo.requestFocus(),
      );
    }
  }

  @override
  Widget build(BuildContext context) => Card(
    child: Column(
      children: [
        _fila(
          alto: 38,
          estilo: const TextStyle(fontSize: 12, color: textoSuave),
          producto: const Text('Producto'),
          cantidad: const Text('Cantidad'),
          precio: const Text('Precio'),
          importe: const Text('Importe'),
        ),
        for (final renglon in widget.cotizacion.renglones)
          _RenglonDeTabla(
            widget.cotizacion,
            renglon,
            key: ObjectKey(renglon),
            enfocar: renglon == _reciente,
            alTerminar: _nuevo.requestFocus,
            alQuitar: () => widget.alQuitar(renglon),
          ),
        Padding(
          padding: const EdgeInsets.all(14),
          child: CampoVivo(
            key: ValueKey(_agregados),
            'Agregar producto',
            valor: _escrito,
            alCambiar: (texto) => setState(() => _escrito = texto),
            foco: _nuevo,
            sugerencia: 'Buscar o escribir producto o nota',
            enMayusculas: true,
            enLaBase: true,
            opciones: (texto) =>
                opcionesDeCatalogo(Catalogo.productos, texto, _agregar),
          ),
        ),
      ],
    ),
  );
}

Widget _fila({
  required double alto,
  TextStyle? estilo,
  required Widget producto,
  Widget? cantidad,
  Widget? precio,
  Widget? importe,
  Widget? quitar,
}) {
  Widget columna(double ancho, Widget? contenido) => SizedBox(
    width: ancho,
    child: Align(alignment: Alignment.centerRight, child: contenido),
  );
  final fila = Container(
    constraints: BoxConstraints(minHeight: alto),
    padding: const EdgeInsets.only(left: 14),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: linea)),
    ),
    child: Row(
      spacing: 10,
      children: [
        Expanded(child: producto),
        columna(84, cantidad),
        columna(104, precio),
        columna(110, importe),
        SizedBox(width: 48, child: quitar),
      ],
    ),
  );
  return estilo == null
      ? fila
      : DefaultTextStyle.merge(style: estilo, child: fila);
}

class _RenglonDeTabla extends StatefulWidget {
  const _RenglonDeTabla(
    this.cotizacion,
    this.renglon, {
    super.key,
    required this.enfocar,
    required this.alTerminar,
    required this.alQuitar,
  });

  final Cotizacion cotizacion;
  final Renglon renglon;
  final bool enfocar;
  final VoidCallback alTerminar;
  final VoidCallback alQuitar;

  @override
  State<_RenglonDeTabla> createState() => _RenglonDeTablaState();
}

class _RenglonDeTablaState extends State<_RenglonDeTabla> {
  final _cantidad = FocusNode();
  final _precio = FocusNode();

  @override
  void initState() {
    super.initState();
    if (widget.enfocar && !widget.renglon.esNota) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _cantidad.requestFocus(),
      );
    }
  }

  @override
  void dispose() {
    _cantidad.dispose();
    _precio.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final renglon = widget.renglon;
    return _fila(
      alto: 50,
      producto: Text(renglon.nombre),
      cantidad: renglon.esNota
          ? null
          : CampoNumero(
              'Cantidad',
              valor: renglon.cantidad,
              foco: _cantidad,
              decoracion: _sinBorde(),
              alCambiar: (valor) =>
                  widget.cotizacion.cambiar(() => renglon.cantidad = valor),
              alTerminar: _precio.requestFocus,
            ),
      precio: renglon.esNota
          ? null
          : CampoNumero(
              'Precio unitario',
              valor: renglon.precio,
              foco: _precio,
              decoracion: _sinBorde('Precio'),
              alCambiar: (valor) =>
                  widget.cotizacion.cambiar(() => renglon.precio = valor),
              alTerminar: widget.alTerminar,
            ),
      importe: renglon.esNota ? null : _Importe(renglon),
      quitar: IconButton(
        tooltip: 'Quitar',
        icon: const Icon(Icons.close, size: 18, color: textoSuave),
        onPressed: widget.alQuitar,
      ),
    );
  }
}

class _Dato extends StatelessWidget {
  const _Dato(this.nombre, this.valor);

  final String nombre;
  final String valor;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 12,
    children: [
      Text(nombre, style: Theme.of(context).textTheme.bodySmall),
      Expanded(
        child: Text(valor, textAlign: TextAlign.right, style: _numeros),
      ),
    ],
  );
}

/// Subtotal, descuento, IVA y total.
class _Sumas extends StatelessWidget {
  const _Sumas(this.cotizacion);

  final Cotizacion cotizacion;

  @override
  Widget build(BuildContext context) {
    final totales = cotizacion.totales;
    final porcentaje = cotizacion.tipoDescuento == TipoDescuento.porcentaje;
    return Column(
      spacing: 12,
      children: [
        _Dato('Subtotal', pesos(totales.subtotal)),
        if (totales.descuento > 0)
          _Dato(
            porcentaje
                ? 'Descuento ${escribirNumero(cotizacion.valorDescuento)}%'
                : 'Descuento',
            '−${pesos(totales.descuento)}',
          ),
        if (totales.iva case final iva?) _Dato('IVA 16%', pesos(iva)),
        const Divider(height: 1, color: linea),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text('Total', style: TextStyle(fontWeight: FontWeight.w500)),
            Text(pesos(totales.total), style: _estiloTotal),
          ],
        ),
      ],
    );
  }
}

class _Total extends StatelessWidget {
  const _Total(this.cotizacion);

  final Cotizacion cotizacion;

  @override
  Widget build(BuildContext context) {
    final c = cotizacion;
    final porcentaje = c.tipoDescuento == TipoDescuento.porcentaje;
    return Column(
      spacing: 14,
      children: [
        _Tarjeta([
          const Text(
            'Descuento',
            style: TextStyle(fontWeight: FontWeight.w500),
          ),
          SegmentedButton<TipoDescuento?>(
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              backgroundColor: grisClaro,
              selectedBackgroundColor: verde,
              selectedForegroundColor: Colors.white,
              side: BorderSide.none,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              textStyle: const TextStyle(
                fontFamily: 'Roboto',
                fontSize: 13,
                fontWeight: FontWeight.w500,
              ),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            segments: const [
              ButtonSegment(value: null, label: Text('Sin descuento')),
              ButtonSegment(value: TipoDescuento.porcentaje, label: Text('%')),
              ButtonSegment(value: TipoDescuento.monto, label: Text(r'$')),
            ],
            selected: {c.tipoDescuento},
            // El número no se conserva: 10% no es lo mismo que $10.
            onSelectionChanged: (elegido) => c.cambiar(() {
              c.tipoDescuento = elegido.single;
              c.valorDescuento = null;
            }),
          ),
          if (c.tipoDescuento case final tipo?)
            CampoNumero(
              key: ValueKey(tipo),
              porcentaje ? 'Porcentaje de descuento' : 'Monto de descuento',
              valor: c.valorDescuento,
              maximo: porcentaje ? 100 : 999999999,
              alineado: TextAlign.left,
              decoracion: InputDecoration(
                hintText: porcentaje ? 'Porcentaje' : 'Monto',
              ),
              alCambiar: (valor) => c.cambiar(() => c.valorDescuento = valor),
            ),
        ]),
        _Tarjeta([
          MergeSemantics(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'IVA',
                        style: TextStyle(fontWeight: FontWeight.w500),
                      ),
                      Text(
                        c.conIva
                            ? 'Se suma 16%'
                            : 'El PDF dirá “No incluye IVA”',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                Switch(
                  value: c.conIva,
                  onChanged: (valor) => c.cambiar(() => c.conIva = valor),
                ),
              ],
            ),
          ),
        ]),
        _Tarjeta([_Sumas(c)]),
        if (c.sinPrecio > 0)
          Row(
            spacing: 10,
            children: [
              const Icon(Icons.warning_amber, size: 18, color: ambar),
              Text(
                c.sinPrecio == 1
                    ? '1 producto sin precio'
                    : '${c.sinPrecio} productos sin precio',
                style: const TextStyle(fontSize: 13, color: ambar),
              ),
            ],
          ),
      ],
    );
  }
}

class _Resumen extends StatelessWidget {
  const _Resumen(this.cotizacion, {required this.alEditar});

  final Cotizacion cotizacion;
  final ValueChanged<int> alEditar;

  Widget _titulo(int paso) => Row(
    children: [
      Expanded(
        child: Text(
          _pasos[paso],
          style: const TextStyle(fontWeight: FontWeight.w500),
        ),
      ),
      TextButton(
        style: TextButton.styleFrom(backgroundColor: Colors.transparent),
        onPressed: () => alEditar(paso),
        child: const Text('Editar'),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final c = cotizacion;
    return Column(
      spacing: 14,
      children: [
        _Tarjeta([
          _titulo(0),
          Text(
            c.empresa,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w500),
          ),
          if (c.obra.isNotEmpty) _Dato('Obra', c.obra),
          _Dato('Contacto', c.contacto),
          _Dato('Teléfono', c.telefono),
          if (c.correo.isNotEmpty) _Dato('Correo', c.correo),
        ]),
        _Tarjeta([
          _titulo(1),
          for (final renglon in c.renglones)
            Row(
              spacing: 10,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(renglon.nombre),
                      if (!renglon.esNota)
                        Text(
                          [
                            if (renglon.cantidad case final cantidad?)
                              '${escribirNumero(cantidad)} pzas',
                            if (renglon.precio case final precio?)
                              pesos(precio),
                          ].join(' · '),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
                if (!renglon.esNota) _Importe(renglon),
              ],
            ),
        ]),
        _Tarjeta([_Sumas(c)]),
      ],
    );
  }
}
