import 'dart:math';

import 'package:flutter/foundation.dart';

import 'calculos.dart';

typedef Contacto = ({
  String id,
  String nombre,
  String? correo,
  String? telefono,
});

/// `contactos` son los id de quienes están en esa obra.
typedef Obra = ({String id, String nombre, Set<String> contactos});

/// Lo que la base sabe de una empresa: con esto se llenan y se filtran los datos.
typedef Cliente = ({
  bool? ivaUsual,
  List<Obra> obras,
  List<Contacto> contactos,
  String? ultimaObra,
  String? ultimoContacto,
});

const Cliente _sinDatos = (
  ivaUsual: null,
  obras: [],
  contactos: [],
  ultimaObra: null,
  ultimoContacto: null,
);

/// Un producto, o una nota sin cantidad ni precio.
class Renglon {
  Renglon({
    this.productoId,
    required this.nombre,
    this.esNota = false,
    this.cantidad,
    this.precio,
    this.costo,
    this.id,
    this.conEntrega = false,
    this.entregado,
    this.precioFijo = false,
    this.soloEntregado = false,
  });

  /// El que manda la base, o el de un borrador.
  factory Renglon.deJson(Map<dynamic, dynamic> json) {
    final cantidad = (json['cantidad'] as num?)?.toDouble();
    final precio = (json['unitario'] as num?)?.toDouble();
    final conEntrega = json['con_entrega'] as bool? ?? false;
    final soloEntregado =
        json['solo_entregado'] as bool? ?? conEntrega && (cantidad ?? 0) <= 0;
    return Renglon(
      id: json['partida'] as String?,
      productoId: json['producto_id'] as String?,
      nombre: (json['nota'] ?? json['nombre']) as String,
      esNota: json['nota'] != null,
      cantidad: soloEntregado ? 0 : cantidad,
      precio: precio,
      costo: (json['costo'] as num?)?.toDouble(),
      conEntrega: conEntrega,
      entregado: (json['entregado'] as num?)?.toDouble(),
      precioFijo: json['precio_fijo'] as bool? ?? conEntrega && precio != null,
      soloEntregado: soloEntregado,
    );
  }

  /// Al modificar un folio, el de su partida: sigue siendo la misma en todas sus versiones.
  final String? id;

  /// Vacío en las notas y en los productos nuevos.
  String? productoId;
  String nombre;
  final bool esNota;

  /// Sin contar lo ya entregado.
  double? cantidad;
  double? precio;

  /// Ya se entregó algo: eso no se cambia ni se quita. [entregado], cuánto; vacío si se pidió sin
  /// cantidad.
  final bool conEntrega;
  final double? entregado;

  /// Lo entregado ya tenía precio.
  final bool precioFijo;

  /// No falta entregar nada, o se quitó lo que faltaba.
  bool soloEntregado;

  /// Piezas canceladas de un folio ya guardado: no se cobran.
  double cancelado = 0;

  double? get total => !conEntrega
      ? cantidad
      : entregado == null
      ? null
      // Sin el error de los decimales binarios: 1.1 + 2.2 es 3.3.
      : double.parse((entregado! + (cantidad ?? 0)).toStringAsFixed(6));

  /// Unitario sin IVA. Solo al consultar un folio que ya lo tiene.
  final double? costo;

  bool get faltaPrecio => !esNota && precio == null;
  Partida get partida => Partida(
    cantidad: total,
    cancelado: cancelado,
    precio: precio,
    costoSinIva: costo,
  );

  double? get importePorEntregar =>
      Partida(cantidad: cantidad, precio: precio).importe;
  double? get importeEntregado =>
      Partida(cantidad: entregado, precio: precio).importe;

  Map<String, dynamic> _aJson(double? cantidad) => {
    'partida': ?id,
    if (esNota)
      'nota': nombre
    else ...{
      'producto_id': productoId,
      'nombre': nombre,
      'cantidad': cantidad,
      'unitario': precio,
    },
  };

  /// Para guardarlo: la cantidad cuenta lo ya entregado.
  Map<String, dynamic> aJson() => _aJson(total);

  Map<String, dynamic> borrador() => {
    ..._aJson(cantidad),
    if (conEntrega) ...{
      'con_entrega': true,
      'entregado': entregado,
      'precio_fijo': precioFijo,
      'solo_entregado': soloEntregado,
    },
  };
}

/// Una clave única, creada en el equipo y escrita como las de la base.
String nuevaClave() => [
  for (var i = 0; i < 16; i++)
    '${const [4, 6, 8, 10].contains(i) ? '-' : ''}'
        '${Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0')}',
].join();

/// Lo capturado de una cotización. Avisa a la pantalla con cada cambio.
class Cotizacion extends ChangeNotifier {
  Cotizacion();

  /// Un [borrador] de regreso, o una versión de consultar_folio.
  Cotizacion.deBorrador(Map<String, dynamic> json) {
    clave = json['clave'] as String;
    folio = json['folio'] as String?;
    preciosAl = json['precios_al'] as String?;
    enviada =
        json['enviada'] as bool? ??
        true; // Los borradores de antes no lo dicen.
    _leer(json);
  }

  /// Una por enviar que la base no aceptó, para corregirla.
  factory Cotizacion.porCorregir(String clave, Map<String, dynamic> datos) =>
      Cotizacion.deBorrador({
        ...datos,
        'clave': clave,
        'enviada': false, // Si ya tiene folio, al abrirla toma otra clave.
        'local': _yaConfirmado(datos),
      });

  /// Lo de un cliente que ya no falta confirmar.
  static Map<String, dynamic> _yaConfirmado(Map<String, dynamic> json) => {
    'elegida': json['empresa'],
    'confirmado': (json['contacto'] as Map)['nombre'],
    'conocido': true,
    'por_proponer': false,
    'iva_a_mano': true,
    'por_agregar': '',
  };

  /// Un folio para guardarlo como otra versión, de folio_por_modificar.
  Cotizacion.porModificar(Map<String, dynamic> json) {
    folio = json['folio'] as String;
    marca = json['marca'] as String;
    version = json['version'] as int;
    _leer({...json, 'local': _yaConfirmado(json)});
    alAbrir = borrador();
  }

  /// Cómo estaba el folio al empezar a modificarlo. Vacía si es una cotización nueva.
  String? marca;

  /// El número que llevará.
  int version = 1;

  /// Para saber si cambió algo.
  Map<String, dynamic> alAbrir = const {};

  bool get modifica => marca != null;
  List<Renglon> get entregados => [
    for (final r in renglones)
      if (r.conEntrega) r,
  ];
  List<Renglon> get porEntregar => [
    for (final r in renglones)
      if (!r.soloEntregado) r,
  ];

  void _leer(Map<String, dynamic> json) {
    final {'empresa': Map empresa, 'contacto': Map contacto} = json;
    _empresa = empresa['nombre'] as String;
    _obra = _obraConfirmada =
        (json['obra'] as Map?)?['nombre'] as String? ?? '';
    _contacto = contacto['nombre'] as String;
    telefono = contacto['telefono'] as String;
    correo = contacto['correo'] as String;
    _conIva = json['con_iva'] as bool;
    tipoDescuento = switch (json['descuento_tipo']) {
      final String tipo => TipoDescuento.values.byName(tipo),
      _ => null,
    };
    valorDescuento = (json['descuento'] as num?)?.toDouble();
    // Al regresar a como estaba, un renglón que sigue es el mismo: no pierde el cursor.
    final anteriores = [...renglones];
    renglones.clear();
    for (final Map partida in json['partidas'] as List) {
      final nuevo = Renglon.deJson(partida);
      final suyo = anteriores
          .where(
            (r) =>
                r.id == nuevo.id &&
                r.productoId == nuevo.productoId &&
                r.nombre == nuevo.nombre &&
                r.esNota == nuevo.esNota,
          )
          .firstOrNull;
      anteriores.remove(suyo);
      renglones.add(
        suyo == null
            ? nuevo
            : (suyo
                ..cantidad = nuevo.cantidad
                ..precio = nuevo.precio
                ..soloEntregado = nuevo.soloEntregado),
      );
    }
    // Lo que falta confirmar de una captura; un folio guardado no lo trae.
    if (json['local'] case final Map local) {
      _elegida = switch (local['elegida']) {
        final Map elegida => (
          id: elegida['id'] as String?,
          nombre: elegida['nombre'] as String,
        ),
        _ => null,
      };
      _obraConfirmada = local['obra_confirmada'] as String? ?? _obra;
      _confirmado = local['confirmado'] as String;
      _conocido = local['conocido'] as bool;
      _porProponer = local['por_proponer'] as bool;
      _ivaAMano = local['iva_a_mano'] as bool;
      porAgregar = local['por_agregar'] as String;
    }
  }

  /// Regresa a un [borrador] de esta misma captura.
  void volverA(Map<String, dynamic> anterior) => _completar(() {
    final de = idElegida;
    _leer(anterior);
    if (idElegida != de) _cliente = _sinDatos;
  });

  /// El cambio que se avisa no lo hizo quien captura: se completó solo.
  bool get completando => _completando;
  bool _completando = false;
  void _completar(VoidCallback cambio) {
    cambio();
    _completando = true;
    notifyListeners();
    _completando = false;
  }

  /// No ha llegado lo que la base sabe de la empresa.
  bool get faltaCliente =>
      idElegida != null && (_porProponer || _cliente == _sinDatos);

  /// Identifica el envío: repetirlo con la misma clave no crea otro folio.
  String clave = nuevaClave();

  /// El apartado para esta [clave]. Vacío mientras llega.
  String? folio;

  /// Hasta cuándo conocía precios y clientes la copia del celular al elegir el primero. Así, lo
  /// tomado de ahí no reemplaza en el catálogo lo que ya cambió.
  String? preciosAl;

  /// Ya se intentó generar: si la base dice que la [clave] tiene folio, es el de esta.
  bool enviada = false;

  /// La anterior ya generó su folio: esta necesita otro.
  void otraClave() {
    clave = nuevaClave();
    folio = null;
    enviada = false;
  }

  String _empresa = '';

  /// La última que se eligió de la lista o se confirmó como nueva. Lo que solo se ha
  /// escrito no cuenta.
  ({String? id, String nombre})? _elegida;
  String _obra = '';
  String _contacto = '';
  Cliente _cliente = _sinDatos;

  /// Falta que llegue lo usual del cliente.
  bool _porProponer = false;
  bool _ivaAMano = false;

  // Lo ya confirmado: los demás datos cambian al terminar de escribir, no con cada letra.
  // Al escribir "BODEGA 10" se pasa por "BODEGA 1", que es otra obra.
  String _obraConfirmada = '';
  String _confirmado = '';

  /// El contacto confirmado ya existe: su teléfono y su correo son de él.
  bool _conocido = false;

  String telefono = '';
  String correo = '';
  bool _conIva = true;
  TipoDescuento? tipoDescuento;
  double? valorDescuento;
  final List<Renglon> renglones = [];

  /// Lo que se escribe en la tabla y aún no es un producto ni una nota.
  String porAgregar = '';

  String get empresa => _empresa;
  String get obra => _obra;
  String get contacto => _contacto;
  bool get conIva => _conIva;

  bool get _hayEmpresa =>
      _elegida != null && _igual(_empresa, _elegida!.nombre);

  /// Vacío si es nueva o si falta elegirla.
  String? get empresaId => _hayEmpresa ? _elegida!.id : null;

  /// De quién se piden los datos, aunque en este momento se esté corrigiendo el nombre.
  String? get idElegida => _elegida?.id;

  bool get vacia =>
      '$_empresa$_obra$_contacto$telefono$correo$porAgregar'.isEmpty &&
      renglones.isEmpty;

  /// Cambia lo que no tiene reglas propias.
  void cambiar(VoidCallback cambio) {
    cambio();
    notifyListeners();
  }

  void cambiarIva(bool conIva) => cambiar(() {
    _conIva = conIva;
    _ivaAMano = true;
  });

  // Cliente ------------------------------------------------------------------

  void escribirEmpresa(String nombre) => cambiar(() => _empresa = nombre);

  /// Sin [id], es nueva. Al cambiar de empresa se quitan los datos de la anterior.
  void elegirEmpresa(String? id, String nombre) {
    final anterior = _elegida;
    _empresa = nombre;
    _elegida = (id: id, nombre: nombre);
    if (anterior == null || !_igual(anterior.nombre, nombre)) {
      if (anterior != null) {
        _obra = _contacto = telefono = correo = '';
        _obraConfirmada = _confirmado = '';
        _conocido = false;
      }
      _cliente = _sinDatos;
      _conIva = true;
      _ivaAMano = false;
      _porProponer = id != null;
    }
    notifyListeners();
  }

  /// Llegó lo que la base sabe de la empresa. La primera vez propone lo usual, sin tocar
  /// lo que ya se haya escrito.
  void recibirCliente(Cliente cliente) => _completar(() {
    _cliente = cliente;
    if (_porProponer) {
      _porProponer = false;
      if (!_ivaAMano) _conIva = cliente.ivaUsual ?? true;
      if ('$_obra$_contacto$telefono$correo'.isEmpty) {
        _obra = _obraConfirmada = cliente.ultimaObra ?? '';
        _contacto = cliente.ultimoContacto ?? '';
        _confirmarContacto();
      }
    }
    // Lo que se confirmó sin conocer al cliente, ahora sí se puede completar.
    if (_igual(_contacto, _confirmado)) _confirmarContacto();
  });

  static bool _igual(String a, String b) =>
      a.trim().toUpperCase() == b.trim().toUpperCase();

  Obra? get _obraElegida =>
      obras.where((o) => _igual(o.nombre, _obra)).firstOrNull;
  Contacto? get _contactoElegido => !_hayEmpresa
      ? null
      : _cliente.contactos
            .where((c) => _igual(c.nombre, _contacto))
            .firstOrNull;

  List<Obra> get obras => _hayEmpresa ? _cliente.obras : const [];

  /// Los de la obra; sin obra, o si es nueva, todos los de la empresa.
  List<Contacto> get contactos => !_hayEmpresa
      ? const []
      : switch (_obraElegida) {
          null => _cliente.contactos,
          final obra =>
            _cliente.contactos
                .where((c) => obra.contactos.contains(c.id))
                .toList(),
        };

  /// Después de escribir una obra o un contacto falta [confirmar].
  void escribirObra(String nombre) => cambiar(() => _obra = nombre);
  void escribirContacto(String nombre) => cambiar(() => _contacto = nombre);

  /// Se terminó de escribir o se eligió de la lista: los demás datos se ponen al día.
  void confirmar() => _completar(() {
    if (!_igual(_obra, _obraConfirmada)) {
      _obraConfirmada = _obra;
      // Un contacto de otra obra no se queda; si esta solo tiene uno, es ese.
      final elegido = _contactoElegido;
      if (_obraElegida != null &&
          (elegido == null
              ? _contacto.trim().isEmpty
              : !contactos.contains(elegido))) {
        _contacto = contactos.length == 1 ? contactos.single.nombre : '';
      }
    }
    _confirmarContacto();
  });

  void _confirmarContacto() {
    final ahora = _contactoElegido;
    if (!_igual(_contacto, _confirmado)) {
      // Era otra persona: sus datos no se quedan. Un nombre nuevo corregido sí los conserva.
      if (_conocido || (ahora != null && _confirmado.trim().isNotEmpty)) {
        telefono = correo = '';
      }
      _confirmado = _contacto;
      _conocido = false;
    }
    if (ahora == null || _conocido) return;
    _conocido = true;
    if (telefono.trim().isEmpty) telefono = ahora.telefono ?? '';
    if (correo.trim().isEmpty) correo = ahora.correo ?? '';
  }

  // Productos y total --------------------------------------------------------

  void agregar(Renglon renglon, [int? lugar]) =>
      cambiar(() => renglones.insert(lugar ?? renglones.length, renglon));

  /// De lo que ya tiene entregas solo se quita lo que falta.
  void quitar(Renglon renglon) => cambiar(() {
    if (!renglon.conEntrega) {
      renglones.remove(renglon);
      return;
    }
    renglon
      ..cantidad = 0
      ..soloEntregado = true;
  });

  int get sinPrecio => renglones.where((r) => r.faltaPrecio).length;

  Totales get totales => totalesSin(const []);

  /// Cómo quedarían al cancelar además esas piezas.
  Totales totalesSin(Iterable<({double cantidad, double precio})> piezas) =>
      calcularTotales(
        [
          for (final r in renglones) r.partida,
          for (final p in piezas)
            Partida(cantidad: p.cantidad, precio: -p.precio),
        ],
        conIva: conIva,
        descuento: _descuento,
      );

  /// Vacía si falta algún costo.
  double? get utilidad =>
      utilidadDelFolio(renglones.map((r) => r.partida), descuento: _descuento);

  Descuento? get _descuento => switch ((tipoDescuento, valorDescuento)) {
    (final tipo?, final valor?) when valor > 0 => (tipo: tipo, valor: valor),
    _ => null,
  };

  // Lo obligatorio: qué avisar, o nada si está completo -----------------------

  String? get faltaEmpresa => _hayEmpresa ? null : 'Elige una empresa';
  String? get faltaContacto =>
      _contacto.trim().isEmpty ? 'Escribe el contacto' : null;
  String? get faltaTelefono =>
      telefono.trim().isEmpty ? 'Escribe el teléfono' : null;
  String? get faltaDatos => faltaEmpresa ?? faltaContacto ?? faltaTelefono;

  String? get faltaProductos {
    if (renglones.every((r) => r.esNota)) return 'Agrega al menos un producto';
    if (porEntregar.any(
      (r) => r.cantidad == 0 || r.conEntrega && r.cantidad == null,
    )) {
      return 'La cantidad no puede ser cero';
    }
    return null;
  }

  /// Lo que se guarda en el equipo mientras se captura.
  Map<String, dynamic> borrador() => {
    'clave': clave,
    'folio': folio,
    'enviada': enviada,
    'precios_al': preciosAl,
    ...aJson(),
    'partidas': [for (final r in renglones) r.borrador()],
    'local': {
      'elegida': _elegida == null
          ? null
          : {'id': _elegida!.id, 'nombre': _elegida!.nombre},
      'obra_confirmada': _obraConfirmada,
      'confirmado': _confirmado,
      'conocido': _conocido,
      'por_proponer': _porProponer,
      'iva_a_mano': _ivaAMano,
      'por_agregar': porAgregar,
    },
  };

  /// Lo que se guarda en la base. Sin `id`, puede ser nuevo.
  Map<String, dynamic> aJson() => {
    'empresa': {'id': empresaId, 'nombre': _empresa.trim()},
    'obra': _obra.trim().isEmpty
        ? null
        : {'id': _obraElegida?.id, 'nombre': _obra.trim()},
    'contacto': {
      'id': _contactoElegido?.id,
      'nombre': _contacto.trim(),
      'telefono': telefono.trim(),
      'correo': correo.trim(),
    },
    'con_iva': conIva,
    'descuento_tipo': _descuento?.tipo.name,
    'descuento': _descuento?.valor,
    'partidas': [for (final r in renglones) r.aJson()],
  };
}
