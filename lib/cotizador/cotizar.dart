import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../barra.dart';
import '../campo.dart';
import '../estilo.dart';
import '../etiqueta.dart';
import '../tabla.dart';
import 'buscador.dart';
import 'calculos.dart';
import 'campos.dart';
import 'cotizacion.dart';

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
  const Cotizar({super.key, required this.generar});

  /// Guarda el folio y regresa la pantalla que sigue. Si falla, el texto del error es el
  /// aviso, y lo capturado se queda.
  final Future<Widget> Function(Cotizacion) generar;

  @override
  State<Cotizar> createState() => _CotizarState();
}

class _CotizarState extends State<Cotizar> {
  final _equipo = SharedPreferencesGotrueAsyncStorage();

  /// Cada quien tiene el suyo, aunque compartan equipo.
  final _borrador =
      'cotizacion-${Supabase.instance.client.auth.currentUser?.id}';
  Future<void>? _guardando;
  bool _porGuardar = false;
  bool _avisado = false;

  /// Vacía mientras se lee el borrador.
  Cotizacion? _abierta;
  Cotizacion get _cotizacion => _abierta!;
  int _paso = 0;
  bool _enTabla = false;

  /// Ya se intentó avanzar: se marca lo que falta.
  bool _revisado = false;
  bool _generando = false;

  bool _pidiendoCliente = false;

  /// No llegaron los datos del cliente.
  bool _sinCliente = false;

  @override
  void initState() {
    super.initState();
    _abrir();
    // Lo primero que se ofrece al buscar. Si falla, se pide otra vez al buscar, y ahí se dice.
    for (final catalogo in Catalogo.values) {
      buscarEn(catalogo, '').ignore();
    }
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
    _pedirCliente();
  }

  void _usar(Cotizacion cotizacion) {
    _abierta?.removeListener(_alCambiar);
    cotizacion.addListener(_alCambiar);
    setState(() {
      _abierta = cotizacion;
      _paso = 0;
      _revisado = false;
      _pidiendoCliente = _sinCliente = false;
    });
  }

  void _alCambiar() {
    setState(() {});
    _guardarBorrador();
  }

  /// Una escritura a la vez: lo que cambie mientras tanto se guarda junto, al final.
  void _guardarBorrador() {
    _porGuardar = true;
    _guardando ??= _escribirBorrador().whenComplete(() => _guardando = null);
  }

  Future<void> _escribirBorrador() async {
    while (_porGuardar) {
      _porGuardar = false;
      try {
        if (_cotizacion.vacia) {
          await _equipo.removeItem(key: _borrador);
        } else {
          await _equipo.setItem(
            key: _borrador,
            value: jsonEncode(_cotizacion.borrador()),
          );
        }
      } catch (error) {
        debugPrint('Borrador: $error');
        if (!mounted || _avisado) continue;
        _avisado = true;
        _avisar('Si sales de aquí, se pierde lo capturado.');
      }
    }
  }

  /// El último aviso trae "Deshacer".
  bool _sePuedeDeshacer = false;

  void _avisar(String texto, {VoidCallback? deshacer}) {
    _sePuedeDeshacer = deshacer != null;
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
    _pedirCliente();
  }

  Future<void> _pedirCliente() async {
    final cotizacion = _cotizacion;
    final id = cotizacion.idElegida;
    setState(() {
      _sinCliente = false;
      _pidiendoCliente = id != null;
    });
    if (id == null) return;
    // Si mientras tanto se eligió otra empresa, esta respuesta ya no sirve.
    bool vigente() =>
        mounted && _abierta == cotizacion && cotizacion.idElegida == id;
    try {
      final cliente = await _traerCliente(id);
      if (!vigente()) return;
      _pidiendoCliente = false;
      cotizacion.recibirCliente(cliente);
    } catch (error) {
      debugPrint('Cliente: $error');
      if (!vigente()) return;
      setState(() {
        _pidiendoCliente = false;
        _sinCliente = true;
      });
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
    if (anterior == null) {
      final faltaba = _cotizacion.faltaProductos != null;
      _cotizacion.agregar(nuevo);
      // Ese aviso ya no aplica, y con el teclado abierto taparía "Agregar producto".
      if (faltaba && _cotizacion.faltaProductos == null && !_sePuedeDeshacer) {
        ScaffoldMessenger.of(context).clearSnackBars();
      }
      return;
    }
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

  /// El primer paso incompleto antes de [paso], ya con su aviso; nada si todo está.
  int? _incompleto(int paso) {
    _cotizacion.confirmar(); // Por si se estaba escribiendo en el último campo.
    if (paso > 0 && _cotizacion.faltaDatos != null) {
      setState(() => _revisado = true);
      return 0;
    }
    final suelto = _enTabla ? _cotizacion.porAgregar.trim() : '';
    final falta = suelto.isEmpty
        ? _cotizacion.faltaProductos
        : 'Elige “$suelto” de la lista, o bórralo';
    if (paso > 1 && falta != null) {
      _avisar(falta);
      return 1;
    }
    return null;
  }

  void _irA(int paso) {
    FocusScope.of(context).unfocus();
    final destino = _incompleto(paso) ?? paso;
    setState(() => _paso = destino);
  }

  Future<void> _generar() async {
    if (_generando) return;
    FocusScope.of(context).unfocus();
    if (_pidiendoCliente) {
      return _avisar('Espera un momento: faltan los datos del cliente.');
    }
    if (_incompleto(3) case final paso?) return setState(() => _paso = paso);
    ScaffoldMessenger.of(context).clearSnackBars(); // Ya no se puede deshacer.
    setState(() => _generando = true);
    try {
      final siguiente = await widget.generar(_cotizacion);
      _abierta!.removeListener(_alCambiar);
      await _guardando;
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
  Widget build(BuildContext context) {
    _enTabla = enEscritorio(context);
    return _pantalla();
  }

  Widget _pantalla() {
    final enTabla = _enTabla;
    return PopScope(
      canPop: !_generando && (enTabla || _paso == 0),
      onPopInvokedWithResult: (salio, _) {
        // Al salir, "Deshacer" ya no tendría dónde.
        if (salio) return ScaffoldMessenger.of(context).clearSnackBars();
        if (!_generando) setState(() => _paso--);
      },
      child: Scaffold(
        appBar: barra(
          context,
          'Nueva cotización',
          acciones: [
            if (_abierta?.vacia == false)
              if (enTabla)
                TextButton(
                  style: botonSinFondo,
                  onPressed: _generando ? null : _empezarDeNuevo,
                  child: const Text('Empezar de nuevo'),
                )
              else
                IconButton(
                  tooltip: 'Empezar de nuevo',
                  icon: const Icon(Icons.restart_alt, color: textoSuave),
                  onPressed: _generando ? null : _empezarDeNuevo,
                ),
            if (enTabla) _botonGenerar(),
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
    onPressed: _generando || _abierta == null ? null : _generar,
    child: Text(_generando ? 'Generando…' : 'Generar cotización'),
  );

  Widget _tabla() => SingleChildScrollView(
    padding: const EdgeInsets.all(24),
    child: Column(
      spacing: 16,
      children: [
        _Datos(
          _cotizacion,
          revisado: _revisado,
          alElegirEmpresa: _elegirEmpresa,
          reintentar: _sinCliente ? _pedirCliente : null,
        ),
        _Tabla(key: ObjectKey(_cotizacion), _cotizacion, alQuitar: _quitar),
        _Totales(_cotizacion),
      ],
    ),
  );

  Widget _enPasos() => EnPasos(
    _pasos,
    paso: _paso,
    alTocar: _irA,
    antesDelBoton: _paso == 1
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Total', style: Theme.of(context).textTheme.bodySmall),
              Text(
                pesos(_cotizacion.totales.total),
                style: estiloTotal(context),
              ),
            ],
          )
        : null,
    ultimoBoton: _botonGenerar(),
    children: switch (_paso) {
      0 => [
        _Datos(
          _cotizacion,
          revisado: _revisado,
          alElegirEmpresa: _elegirEmpresa,
          alTocarEmpresa: _buscarEmpresa,
          reintentar: _sinCliente ? _pedirCliente : null,
        ),
      ],
      1 => _productos(),
      2 => [_Total(_cotizacion)],
      _ => [Resumen(_cotizacion, alEditar: _irA)],
    },
  );

  List<Widget> _productos() => [
    if (_cotizacion.renglones.isEmpty)
      const Padding(
        padding: EdgeInsets.symmetric(vertical: 40),
        child: Column(
          spacing: 8,
          children: [
            Icon(Icons.search, size: 36, color: verde),
            Text('Sin productos', style: negrita),
          ],
        ),
      ),
    for (final (i, renglon) in _cotizacion.renglones.indexed)
      Padding(
        key: ObjectKey(renglon),
        padding: const EdgeInsets.only(bottom: 12),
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

Renglon _renglonDe(Elegido elegido, {double? cantidad}) => Renglon(
  productoId: elegido.id,
  nombre: elegido.nombre,
  esNota: elegido.esNota,
  cantidad: elegido.esNota ? null : cantidad ?? 1,
  precio: elegido.precio,
);

/// Una captura en pasos, para el celular: los pasos arriba y el botón que avanza abajo.
class EnPasos extends StatelessWidget {
  const EnPasos(
    this.nombres, {
    super.key,
    required this.paso,
    required this.alTocar,
    required this.ultimoBoton,
    this.antesDelBoton,
    required this.children,
  });

  final List<String> nombres;
  final int paso;
  final ValueChanged<int> alTocar;

  /// En el último paso, en lugar de "Siguiente".
  final Widget ultimoBoton;
  final Widget? antesDelBoton;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Pasos(nombres, actual: paso, alTocar: alTocar),
      Expanded(
        child: ListView(
          key: ValueKey(paso), // Cada paso empieza arriba.
          padding: const EdgeInsets.all(16),
          children: children,
        ),
      ),
      Container(
        color: Colors.white,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              if (antesDelBoton case final antes?) Expanded(child: antes),
              Expanded(
                child: paso == nombres.length - 1
                    ? ultimoBoton
                    : FilledButton(
                        onPressed: () => alTocar(paso + 1),
                        child: const Text('Siguiente'),
                      ),
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

/// En qué paso va una captura. Tocar uno lleva a él.
class Pasos extends StatelessWidget {
  const Pasos(
    this.nombres, {
    super.key,
    required this.actual,
    required this.alTocar,
  });

  final List<String> nombres;
  final int actual;
  final ValueChanged<int> alTocar;

  @override
  Widget build(BuildContext context) {
    final letra = Theme.of(context).textTheme.bodySmall!;
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: linea)),
      ),
      child: Row(
        children: [
          for (final (i, nombre) in nombres.indexed)
            Expanded(
              child: Semantics(
                selected: i == actual,
                button: true,
                child: InkWell(
                  onTap: () => alTocar(i),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 60),
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      spacing: 4,
                      children: [
                        CircleAvatar(
                          radius: 12,
                          backgroundColor: i < actual
                              ? listo
                              : i == actual
                              ? verde
                              : riel,
                          foregroundColor: i <= actual
                              ? Colors.white
                              : textoSuave,
                          child: i < actual
                              ? const Icon(Icons.check, size: 14)
                              : Text(
                                  '${i + 1}',
                                  style: TextStyle(
                                    fontSize: Theme.of(context)
                                        .textTheme
                                        .bodySmall!
                                        .fontSize,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                        ),
                        FittedBox(
                          child: Text(
                            nombre,
                            style: i == actual
                                ? letra.merge(negrita).copyWith(color: verde)
                                : letra,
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
}

class _Datos extends StatelessWidget {
  const _Datos(
    this.cotizacion, {
    required this.revisado,
    required this.alElegirEmpresa,
    this.alTocarEmpresa,
    this.reintentar,
  });

  final Cotizacion cotizacion;
  final bool revisado;
  final ValueChanged<Elegido> alElegirEmpresa;

  /// En el celular se busca en otra pantalla; en la tabla, ahí mismo.
  final VoidCallback? alTocarEmpresa;
  final VoidCallback? reintentar;

  bool get _enTabla => alTocarEmpresa == null;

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
      icono: _enTabla ? null : Icons.search,
      alTocar: alTocarEmpresa,
      enLaBase: true,
      opciones: _enTabla
          ? (texto) =>
                opcionesDeCatalogo(Catalogo.empresas, texto, alElegirEmpresa)
          : null,
    );
    final obra = CampoVivo(
      'Obra',
      valor: c.obra,
      alCambiar: c.escribirObra,
      sugerencia: 'Opcional',
      enMayusculas: true,
      opciones: (texto) => opcionesDeLista(obras, texto, c.escribirObra),
      dependeDe: obras,
      alTerminar: c.confirmar,
    );
    final contacto = CampoVivo(
      'Contacto',
      valor: c.contacto,
      alCambiar: c.escribirContacto,
      obligatorio: true,
      error: revisado ? c.faltaContacto : null,
      enMayusculas: true,
      opciones: (texto) =>
          opcionesDeLista(contactos, texto, c.escribirContacto),
      dependeDe: contactos,
      alTerminar: c.confirmar,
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
                style: TextStyle(color: rojo),
              ),
            ),
            TextButton(onPressed: reintentar, child: const Text('Reintentar')),
          ],
        ),
    ];
    if (!_enTabla) {
      return Tarjeta([empresa, ...falla, obra, contacto, telefono, correo]);
    }
    Widget fila(List<(int, Widget)> campos) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 12,
      children: [
        for (final (ancho, campo) in campos)
          Expanded(flex: ancho, child: campo),
      ],
    );
    return TarjetaConCabecera(
      titulo: 'Datos',
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        child: LayoutBuilder(
          builder: (_, espacio) => Column(
            spacing: 12,
            children: [
              if (espacio.maxWidth >= 850)
                fila([
                  (17, empresa),
                  (13, obra),
                  (12, contacto),
                  (10, telefono),
                  (14, correo),
                ])
              else ...[
                fila([(1, empresa), (1, obra)]),
                fila([(5, contacto), (4, telefono), (6, correo)]),
              ],
              ...falla,
            ],
          ),
        ),
      ),
    );
  }
}

/// El importe, o "Falta precio".
class _Importe extends StatelessWidget {
  const _Importe(this.renglon);

  final Renglon renglon;

  @override
  Widget build(BuildContext context) {
    if (renglon.faltaPrecio) {
      return const Etiqueta('Falta precio');
    }
    return Text(switch (renglon.partida.importe) {
      final importe? => pesos(importe),
      null => '',
    }, style: numeros.merge(negrita));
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
                      child: Text('$numero. ${renglon.nombre}'),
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
                  Piezas(
                    renglon.cantidad,
                    alCambiar: (valor) =>
                        cotizacion.cambiar(() => renglon.cantidad = valor),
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
                  const Text('Importe', style: TextStyle(color: textoSuave)),
                  Flexible(child: FittedBox(child: _Importe(renglon))),
                ],
              ),
            ),
          ],
        ],
      ),
    ),
  );
}

/// Cuántas piezas: se escriben o se cambian de una en una.
class Piezas extends StatelessWidget {
  const Piezas(
    this.valor, {
    super.key,
    required this.alCambiar,
    this.maximo = 999999999,
  });

  final double? valor;
  final ValueChanged<double?> alCambiar;
  final double maximo;

  void _sumar(double piezas) {
    final nueva = (valor ?? 0) + piezas;
    if (nueva > 0) alCambiar(min(nueva, maximo));
  }

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: grisClaro,
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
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
            valor: valor,
            maximo: maximo,
            alineado: TextAlign.center,
            decoracion: _sinBorde(),
            alCambiar: alCambiar,
          ),
        ),
        IconButton(
          tooltip: 'Más',
          icon: const Icon(Icons.add, size: 18),
          onPressed: () => _sumar(1),
        ),
      ],
    ),
  );
}

InputDecoration _sinBorde() => const InputDecoration(
  filled: false,
  enabledBorder: InputBorder.none,
  contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 13),
);

/// La captura de escritorio. Con Enter: producto, cantidad, precio y otro producto.
class _Tabla extends StatefulWidget {
  const _Tabla(this.cotizacion, {super.key, required this.alQuitar});

  final Cotizacion cotizacion;
  final ValueChanged<Renglon> alQuitar;

  @override
  State<_Tabla> createState() => _TablaState();
}

class _TablaState extends State<_Tabla> {
  final _nuevo = FocusNode();

  /// El que se acaba de agregar: el cursor pasa a su cantidad.
  Renglon? _reciente;

  @override
  void dispose() {
    _nuevo.dispose();
    super.dispose();
  }

  void _agregar(Elegido elegido) {
    final renglon = _renglonDe(elegido);
    _reciente = renglon;
    widget.cotizacion
      ..porAgregar = ''
      ..agregar(renglon);
    // Una nota no lleva cantidad: sigue otro producto.
    if (renglon.esNota) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _nuevo.requestFocus(),
      );
    }
  }

  @override
  Widget build(BuildContext context) => TarjetaConCabecera(
    titulo: 'Partidas',
    cabecera: switch (widget.cotizacion.sinPrecio) {
      0 => null,
      final faltan => Etiqueta(productosSinPrecio(faltan), colores: enAmbar),
    },
    child: Column(
      children: [
        _fila(
          alto: 40,
          estilo: Theme.of(context).textTheme.bodySmall,
          producto: const Text('Producto'),
          cantidad: const Padding(
            padding: EdgeInsets.only(right: 12),
            child: Text('Cantidad'),
          ),
          precio: const Padding(
            padding: EdgeInsets.only(right: 12),
            child: Text('Precio'),
          ),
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
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
          child: CampoVivo(
            key: ObjectKey(_reciente), // Vacío y sin opciones viejas.
            'Agregar producto',
            valor: widget.cotizacion.porAgregar,
            alCambiar: (texto) => widget.cotizacion.cambiar(
              () => widget.cotizacion.porAgregar = texto,
            ),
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
    padding: const EdgeInsets.fromLTRB(20, 8, 12, 8),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: linea)),
    ),
    child: Row(
      spacing: 10,
      children: [
        Expanded(child: producto),
        columna(88, cantidad),
        columna(112, precio),
        columna(112, importe),
        SizedBox(width: 36, child: quitar),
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
      alto: 56,
      producto: renglon.esNota
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(renglon.nombre),
                Text('Nota', style: Theme.of(context).textTheme.bodySmall),
              ],
            )
          : Text(renglon.nombre),
      cantidad: renglon.esNota
          ? null
          : CampoNumero(
              'Cantidad',
              valor: renglon.cantidad,
              foco: _cantidad,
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
              decoracion: const InputDecoration(hintText: 'Precio'),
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
        Dato('Subtotal', pesos(totales.subtotal)),
        if (totales.descuento > 0)
          Dato(
            porcentaje
                ? 'Descuento ${escribirNumero(cotizacion.valorDescuento)}%'
                : 'Descuento',
            '−${pesos(totales.descuento)}',
          ),
        if (totales.iva case final iva?) Dato('IVA 16%', pesos(iva)),
        const Divider(),
        Total(pesos(totales.total)),
      ],
    );
  }
}

String productosSinPrecio(int cuantos) =>
    cuantos == 1 ? '1 producto sin precio' : '$cuantos productos sin precio';

/// Sin descuento, en porcentaje o en pesos, y cuánto.
class _Descuento extends StatelessWidget {
  const _Descuento(this.cotizacion);

  final Cotizacion cotizacion;

  @override
  Widget build(BuildContext context) {
    final c = cotizacion;
    final porcentaje = c.tipoDescuento == TipoDescuento.porcentaje;
    return Column(
      spacing: 12,
      children: [
        Segmentos<TipoDescuento?>(
          const {
            null: 'Sin descuento',
            TipoDescuento.porcentaje: '%',
            TipoDescuento.monto: r'$',
          },
          elegida: c.tipoDescuento,
          // El número no se conserva: 10% no es lo mismo que $10.
          alElegir: (elegido) => c.cambiar(() {
            c.tipoDescuento = elegido;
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
      ],
    );
  }
}

class _Iva extends StatelessWidget {
  const _Iva(this.cotizacion);

  final Cotizacion cotizacion;

  @override
  Widget build(BuildContext context) => SwitchListTile(
    contentPadding: EdgeInsets.zero,
    title: Text(
      'IVA',
      style: enEscritorio(context)
          ? null
          : Theme.of(context).textTheme.titleMedium,
    ),
    subtitle: Text(
      cotizacion.conIva ? 'Se suma 16%' : 'El PDF dirá “No incluye IVA”',
      style: Theme.of(context).textTheme.bodySmall,
    ),
    value: cotizacion.conIva,
    onChanged: cotizacion.cambiarIva,
  );
}

/// En escritorio: lo que se puede cambiar a la izquierda y las sumas a la derecha.
class _Totales extends StatelessWidget {
  const _Totales(this.cotizacion);

  final Cotizacion cotizacion;

  @override
  Widget build(BuildContext context) => TarjetaConCabecera(
    titulo: 'Totales',
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        spacing: 24,
        children: [
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Descuento',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  _Descuento(cotizacion),
                  const SizedBox(height: 8),
                  _Iva(cotizacion),
                ],
              ),
            ),
          ),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: _Sumas(cotizacion),
            ),
          ),
        ],
      ),
    ),
  );
}

/// El paso Total del celular.
class _Total extends StatelessWidget {
  const _Total(this.cotizacion);

  final Cotizacion cotizacion;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 16,
    children: [
      Tarjeta([const Titulo('Descuento'), _Descuento(cotizacion)]),
      Tarjeta([_Iva(cotizacion)]),
      Tarjeta([_Sumas(cotizacion)]),
      if (cotizacion.sinPrecio > 0)
        Row(
          spacing: 10,
          children: [
            const Icon(Icons.warning_amber, size: 18, color: ambar),
            Expanded(
              child: Text(
                productosSinPrecio(cotizacion.sinPrecio),
                style: const TextStyle(color: ambar),
              ),
            ),
          ],
        ),
    ],
  );
}

/// Todo lo capturado, para revisarlo.
class Resumen extends StatelessWidget {
  const Resumen(this.cotizacion, {super.key, this.alEditar});

  final Cotizacion cotizacion;

  /// Sin él, solo se consulta.
  final ValueChanged<int>? alEditar;

  @override
  Widget build(BuildContext context) {
    final c = cotizacion;
    return Column(
      spacing: 16,
      children: [
        Tarjeta([
          Titulo(
            _pasos[0],
            accion: alEditar == null ? null : 'Editar',
            alTocar: () => alEditar!(0),
          ),
          Text(c.empresa, style: negrita),
          if (c.obra.isNotEmpty) Dato('Obra', c.obra),
          Dato('Contacto', c.contacto),
          Dato('Teléfono', c.telefono),
          if (c.correo.isNotEmpty) Dato('Correo', c.correo),
        ]),
        Tarjeta([
          Titulo(
            _pasos[1],
            accion: alEditar == null ? null : 'Editar',
            alTocar: () => alEditar!(1),
          ),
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
        Tarjeta([_Sumas(c)]),
      ],
    );
  }
}
