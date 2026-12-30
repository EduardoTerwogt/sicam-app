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
  });

  /// Vacío en las notas y en los productos nuevos.
  String? productoId;
  String nombre;
  final bool esNota;
  double? cantidad;
  double? precio;

  /// Unitario sin IVA. Solo al consultar un folio que ya lo tiene.
  final double? costo;

  bool get faltaPrecio => !esNota && precio == null;
  Partida get partida =>
      Partida(cantidad: cantidad, precio: precio, costoSinIva: costo);
}

/// Lo capturado de una cotización. Avisa a la pantalla con cada cambio.
class Cotizacion extends ChangeNotifier {
  Cotizacion();

  /// Un [borrador] de regreso, o una versión de consultar_folio.
  Cotizacion.deBorrador(Map<String, dynamic> json) {
    clave = json['clave'] as String;
    final {'empresa': Map empresa, 'contacto': Map contacto} = json;
    _empresa = empresa['nombre'] as String;
    _empresaId = empresa['id'] as String?;
    _elegida = empresa['elegida'] as bool ? _empresa : null;
    _obra = (json['obra'] as Map?)?['nombre'] as String? ?? '';
    _contacto = contacto['nombre'] as String;
    telefono = contacto['telefono'] as String;
    correo = contacto['correo'] as String;
    conIva = json['con_iva'] as bool;
    tipoDescuento = switch (json['descuento_tipo']) {
      final String tipo => TipoDescuento.values.byName(tipo),
      _ => null,
    };
    valorDescuento = (json['descuento'] as num?)?.toDouble();
    for (final Map partida in json['partidas'] as List) {
      renglones.add(
        Renglon(
          productoId: partida['producto_id'] as String?,
          nombre: (partida['nota'] ?? partida['nombre']) as String,
          esNota: partida['nota'] != null,
          cantidad: (partida['cantidad'] as num?)?.toDouble(),
          precio: (partida['unitario'] as num?)?.toDouble(),
          costo: (partida['costo'] as num?)?.toDouble(),
        ),
      );
    }
  }

  /// Identifica el envío: repetirlo con la misma clave no crea otro folio.
  String clave = [
    for (var i = 0; i < 16; i++)
      Random.secure().nextInt(256).toRadixString(16).padLeft(2, '0'),
  ].join();

  String _empresa = '';
  String? _empresaId;

  /// La última que se eligió de la lista o se confirmó como nueva; lo que solo se
  /// ha escrito no cuenta.
  String? _elegida;
  String _obra = '';
  String _contacto = '';
  Cliente _cliente = _sinDatos;

  String telefono = '';
  String correo = '';
  bool conIva = true;
  TipoDescuento? tipoDescuento;
  double? valorDescuento;
  final List<Renglon> renglones = [];

  String get empresa => _empresa;
  String? get empresaId => _empresaId;
  String get obra => _obra;
  String get contacto => _contacto;

  bool get vacia =>
      '$_empresa$_obra$_contacto$telefono$correo'.isEmpty && renglones.isEmpty;

  /// Cambia lo que no tiene reglas propias.
  void cambiar(VoidCallback cambio) {
    cambio();
    notifyListeners();
  }

  // Cliente ------------------------------------------------------------------

  /// Mientras solo se escribe, no hay empresa elegida.
  void escribirEmpresa(String nombre) {
    if (nombre == _empresa) return;
    _empresa = nombre;
    _empresaId = null;
    _cliente = _sinDatos;
    notifyListeners();
  }

  /// Sin [id], es nueva. Al cambiar de empresa se quitan los datos de la anterior.
  void elegirEmpresa(String? id, String nombre) {
    if (_elegida != null && _elegida != nombre) {
      _obra = _contacto = telefono = correo = '';
    }
    _empresa = _elegida = nombre;
    _empresaId = id;
    _cliente = _sinDatos;
    conIva = true;
    notifyListeners();
  }

  /// Llegó lo que la base sabe de la empresa. Con [proponer] se llena lo usual, sin
  /// tocar lo que ya se haya escrito.
  void recibirCliente(Cliente cliente, {required bool proponer}) {
    _cliente = cliente;
    if (proponer) {
      conIva = cliente.ivaUsual ?? true;
      if ('$_obra$_contacto$telefono$correo'.isEmpty) {
        _obra = cliente.ultimaObra ?? '';
        _ponerContacto(cliente.ultimoContacto ?? '');
      }
    }
    notifyListeners();
  }

  static bool _igual(String a, String b) =>
      a.trim().toUpperCase() == b.trim().toUpperCase();

  Obra? get _obraElegida =>
      _cliente.obras.where((o) => _igual(o.nombre, _obra)).firstOrNull;
  Contacto? get _contactoElegido =>
      _cliente.contactos.where((c) => _igual(c.nombre, _contacto)).firstOrNull;

  List<Obra> get obras => _cliente.obras;

  /// Los de la obra; sin obra, o si es nueva, todos los de la empresa.
  List<Contacto> get contactos => switch (_obraElegida) {
    null => _cliente.contactos,
    final obra =>
      _cliente.contactos.where((c) => obra.contactos.contains(c.id)).toList(),
  };

  void escribirObra(String nombre) {
    _obra = nombre;
    // Un contacto de otra obra no se queda; si esta solo tiene uno, es ese.
    final elegido = _contactoElegido;
    if (_obraElegida != null &&
        (elegido == null ? _contacto.isEmpty : !contactos.contains(elegido))) {
      _ponerContacto(contactos.length == 1 ? contactos.single.nombre : '');
    }
    notifyListeners();
  }

  void escribirContacto(String nombre) {
    _ponerContacto(nombre);
    notifyListeners();
  }

  /// El correo y el teléfono siguen al contacto, salvo los escritos a mano.
  void _ponerContacto(String nombre) {
    final antes = _contactoElegido;
    _contacto = nombre;
    final ahora = _contactoElegido;
    if (antes == ahora) return;
    if (telefono == antes?.telefono) telefono = '';
    if (correo == antes?.correo) correo = '';
    telefono = ahora?.telefono ?? telefono;
    correo = ahora?.correo ?? correo;
  }

  // Productos y total --------------------------------------------------------

  void agregar(Renglon renglon, [int? lugar]) =>
      cambiar(() => renglones.insert(lugar ?? renglones.length, renglon));

  void quitar(Renglon renglon) => cambiar(() => renglones.remove(renglon));

  int get sinPrecio => renglones.where((r) => r.faltaPrecio).length;

  Totales get totales => calcularTotales(
    renglones.map((r) => r.partida),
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

  String? get faltaEmpresa =>
      _empresa.isEmpty || _empresa != _elegida ? 'Elige una empresa' : null;
  String? get faltaContacto =>
      _contacto.trim().isEmpty ? 'Escribe el contacto' : null;
  String? get faltaTelefono =>
      telefono.trim().isEmpty ? 'Escribe el teléfono' : null;
  String? get faltaDatos => faltaEmpresa ?? faltaContacto ?? faltaTelefono;

  String? get faltaProductos {
    if (renglones.every((r) => r.esNota)) return 'Agrega al menos un producto';
    if (renglones.any((r) => r.cantidad == 0)) {
      return 'La cantidad no puede ser cero';
    }
    return null;
  }

  /// Lo que se guarda en el equipo mientras se captura.
  Map<String, dynamic> borrador() => {'clave': clave, ...aJson()};

  /// Lo que se guarda en la base. Sin `id`, puede ser nuevo.
  Map<String, dynamic> aJson() => {
    'empresa': {
      'id': _empresaId,
      'nombre': _empresa,
      'elegida': faltaEmpresa == null,
    },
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
    'partidas': [
      for (final r in renglones)
        r.esNota
            ? {'nota': r.nombre}
            : {
                'producto_id': r.productoId,
                'nombre': r.nombre,
                'cantidad': r.cantidad,
                'unitario': r.precio,
              },
    ],
  };
}
