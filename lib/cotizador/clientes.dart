import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../campo.dart' show nombreLimpio;
import '../entregas/copia.dart' show Copia;
import '../entregas/lista.dart' show coincide;
import '../estilo.dart';
import '../tabla.dart';
import 'campos.dart';
import 'catalogo.dart';
import 'folios.dart' show Fila, Traer;
import 'guardar.dart';
import 'unir.dart';

Future<List<Fila>> _buscar(String texto) async =>
    (await Supabase.instance.client
            .rpc<List<dynamic>>('catalogo_clientes', params: {'texto': texto})
            .timeout(const Duration(seconds: 10)))
        .cast();

Future<Fila> _traer(String id) => Supabase.instance.client
    .rpc<Fila>('consultar_cliente', params: {'cual': id})
    .timeout(const Duration(seconds: 10));

/// El catálogo de clientes: empresas con sus obras y contactos, que se pueden corregir.
class Clientes extends StatelessWidget {
  const Clientes(Copia _, {super.key});

  static String _cuantos(Object? n, String cual) =>
      '$n $cual${n == 1 ? '' : 's'}';

  @override
  Widget build(BuildContext context) => Catalogo(
    titulo: 'Clientes',
    deUno: 'Cliente',
    sugerencia: 'Empresa, obra o contacto',
    buscar: _buscar,
    columnas: [
      columna('Empresa', 5, alReducir: true),
      columna('Obras', 1, alCentro: true),
      columna('Contactos', 1, alCentro: true),
      columna('Última cotización', 3),
    ],
    enTabla: (c) {
      final nombre = Text(c['nombre'] as String);
      return (
        clave: c['id'] as String,
        celdas: [
          nombre,
          Text('${c['obras']}', textAlign: TextAlign.center, style: numeros),
          Text(
            '${c['contactos']}',
            textAlign: TextAlign.center,
            style: numeros,
          ),
          Text(deFolio(c['folio'], c['cotizacion'])),
        ],
        reducida: [nombre],
      );
    },
    enCelular: (c, alTocar) => ListTile(
      title: Text(c['nombre'] as String),
      subtitle: Text(
        '${_cuantos(c['obras'], 'obra')} · ${_cuantos(c['contactos'], 'contacto')}',
      ),
      trailing: const Icon(Icons.chevron_right, color: acento),
      onTap: alTocar,
    ),
    detalle: (id) => Traer(
      clave: id,
      pedir: () => _traer(id),
      mostrar: DetalleDeCliente.new,
    ),
  );
}

class DetalleDeCliente extends StatelessWidget {
  const DetalleDeCliente(this.datos, {super.key});

  final Fila datos;

  @override
  Widget build(BuildContext context) {
    final obras = (datos['obras'] as List).cast<Fila>();
    final contactos = (datos['contactos'] as List).cast<Fila>();
    final id = datos['id'] as String;
    return DetalleDeCatalogo(
      titulo: datos['nombre'] as String,
      datos: [
        (
          'Última cotización',
          switch (datos['cotizacion']) {
            {'folio': final folio, 'fecha': final fecha} => deFolio(
              folio,
              fecha,
            ),
            _ => 'Ninguna',
          },
        ),
      ],
      editar: _editar(.empresas, datos),
      unir: formularioDeUnir(
        que: 'empresa',
        tabla: 'empresas',
        id: id,
        queda: datos['nombre'] as String,
        buscar: _buscar,
      ),
      unidos: (datos['unidos'] as List).cast(),
      tablas: [
        (
          nombre: 'Obras',
          vacia: 'Sin obras',
          columnas: [columnaDeCatalogo('Nombre')],
          renglones: [
            for (final o in obras)
              (
                celdas: [Text(o['nombre'] as String)],
                titulo: o['nombre'] as String,
                lineas: const [],
                corregir: _editar(.obras, o, obras),
              ),
          ],
        ),
        (
          nombre: 'Contactos',
          vacia: 'Sin contactos',
          columnas: [
            columnaDeCatalogo('Nombre', ancho: 4),
            columnaDeCatalogo('Teléfono', ancho: 4),
            columnaDeCatalogo('Correo', ancho: 5),
            columnaDeCatalogo('Obra', ancho: 4),
          ],
          renglones: [for (final c in contactos) _contacto(c, contactos)],
        ),
      ],
    );
  }

  static RenglonDeCatalogo _contacto(Fila c, List<Fila> todos) {
    final {
      'nombre': String nombre,
      'telefono': String? telefono,
      'correo': String? correo,
      'obras': String? obras,
    } = c;
    return (
      celdas: [
        for (final dato in [nombre, telefono, correo, obras]) Text(dato ?? ''),
      ],
      titulo: nombre,
      lineas: [
        if (telefono != null || correo != null)
          [?telefono, ?correo].join(' · '),
        ?obras,
      ],
      corregir: _editar(.contactos, c, todos),
    );
  }

  /// [hermanos] son los de la misma empresa, con los que se puede unir.
  static Formulario _editar(
    DeCliente tipo,
    Fila datos, [
    List<Fila> hermanos = const [],
  ]) => (
    de: datos['id'] as String,
    sola: false,
    titulo: switch (tipo) {
      .empresas => 'Editar empresa',
      .obras => 'Editar obra',
      .contactos => 'Editar contacto',
    },
    campos: (alGuardar) => _Editar(tipo, datos, hermanos, alGuardar: alGuardar),
  );
}

class _Editar extends StatefulWidget {
  const _Editar(
    this.tipo,
    this.datos,
    this.hermanos, {
    required this.alGuardar,
  });

  final DeCliente tipo;
  final Fila datos;
  final List<Fila> hermanos;
  final VoidCallback alGuardar;

  @override
  State<_Editar> createState() => _EditarState();
}

typedef _Datos = ({String nombre, String telefono, String correo});

class _EditarState extends State<_Editar> with Escrito<_Datos, _Editar> {
  late final bool _esContacto = widget.tipo == .contactos;
  bool _revisado = false;

  @override
  _Datos get inicial => (
    nombre: widget.datos['nombre'] as String,
    telefono: widget.datos['telefono'] as String? ?? '',
    correo: widget.datos['correo'] as String? ?? '',
  );

  void _escribir(
    String campo, {
    String? nombre,
    String? telefono,
    String? correo,
  }) => escribir((
    nombre: nombre ?? ahora.nombre,
    telefono: telefono ?? ahora.telefono,
    correo: correo ?? ahora.correo,
  ), campo);

  bool get _faltaNombre => ahora.nombre.trim().isEmpty;
  bool get _faltaTelefono => _esContacto && ahora.telefono.trim().isEmpty;

  Future<Guardado?> _guardar() async {
    final _Editar(:tipo, :datos) = widget;
    final esContacto = _esContacto;
    // Nuevo nunca va vacío; al deshacer, nulo regresa a uno sin teléfono.
    Map<String, String?> enviar(_Datos d) => {
      'nombre': d.nombre,
      if (esContacto) ...{
        'telefono': d.telefono.isEmpty ? null : d.telefono,
        'correo': d.correo,
      },
    };
    Future<void> guardar(_Datos antes, _Datos ahora) => editarCliente(
      tipo,
      datos['id'] as String,
      antes: enviar(antes),
      ahora: enviar(ahora),
    );
    final queda = (
      nombre: nombreLimpio(ahora.nombre),
      telefono: ahora.telefono.trim(),
      correo: ahora.correo.trim(),
    );
    if (queda == antes) return null;
    await guardar(antes, queda);
    return (
      aviso: switch (tipo) {
        .empresas => 'Empresa guardada',
        .obras => 'Obra guardada',
        .contactos => 'Contacto guardado',
      },
      paso: pasoDeCambio(queda.nombre, antes, queda, guardar),
    );
  }

  @override
  Widget build(BuildContext context) => CamposDeCatalogo(
    titulo: DetalleDeCliente._editar(widget.tipo, widget.datos).titulo,
    sub: _esContacto ? widget.datos['obras'] as String? : null,
    revisar: () {
      setState(() => _revisado = true);
      return !_faltaNombre && !_faltaTelefono;
    },
    guardar: _guardar,
    unir: widget.hermanos.length < 2
        ? null
        : formularioDeUnir(
            que: _esContacto ? 'contacto' : 'obra',
            tabla: widget.tipo.name,
            id: widget.datos['id'] as String,
            queda: antes.nombre,
            buscar: (texto) async => [
              for (final otro in widget.hermanos)
                if (coincide(texto, [otro['nombre'] as String])) otro,
            ],
          ),
    alGuardar: widget.alGuardar,
    campos: [
      CampoVivo(
        'Nombre',
        valor: ahora.nombre,
        obligatorio: true,
        enMayusculas: true,
        error: _revisado && _faltaNombre ? 'Escribe el nombre' : null,
        alCambiar: (valor) => _escribir('nombre', nombre: valor),
      ),
      if (_esContacto) ...[
        CampoVivo(
          'Teléfono',
          valor: ahora.telefono,
          obligatorio: true,
          error: _revisado && _faltaTelefono ? 'Escribe el teléfono' : null,
          teclado: TextInputType.phone,
          alCambiar: (valor) => _escribir('teléfono', telefono: valor),
        ),
        CampoVivo(
          'Correo',
          valor: ahora.correo,
          sugerencia: 'Opcional',
          teclado: TextInputType.emailAddress,
          alCambiar: (valor) => _escribir('correo', correo: valor),
        ),
      ],
    ],
  );
}
