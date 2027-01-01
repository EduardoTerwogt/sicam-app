import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../barra.dart';
import '../cotizador/campos.dart' show CampoVivo;
import '../cotizador/catalogo.dart';
import '../cotizador/cotizacion.dart' show nuevaClave;
import '../cotizador/folios.dart' show Fila, Traer;
import '../cotizador/guardar.dart';
import '../entregas/entrega.dart' show fechaYHora;
import '../entregas/envio.dart' show nombreDeEnvio;
import '../estilo.dart';
import '../etiqueta.dart';
import '../tabla.dart';
import '../teclado.dart';

Future<Fila> _pedir() => Supabase.instance.client
    .rpc<Fila>('administracion')
    .timeout(const Duration(seconds: 10));

String _cuando(String fecha) => fechaYHora(DateTime.parse(fecha).toLocal());

extension type _Usuario(Fila datos) {
  String get id => datos['id'] as String;
  String get nombre => datos['usuario'] as String;
  String get permiso => datos['permiso'] as String;
  bool get activo => datos['activo'] as bool;
  String get equipo => datos['equipo'] as String? ?? '';
  String get acceso => switch (datos['acceso']) {
    final String fecha => _cuando(fecha),
    _ => 'Aún no entra',
  };
}

const _permisos = {'operador': 'Operador', 'total': 'Total'};

extension type _ConError(Fila datos) {
  String get id => datos['id'] as String;
  String get nombre => [
    datos['folio'] as String? ?? 'Sin folio',
    nombreDeEnvio(datos['funcion'] as String),
  ].join(' · ');
  String get usuario => datos['usuario'] as String;
  String get motivo => datos['motivo'] as String;
  String get desde => _cuando(datos['desde'] as String);
  String get equipo => datos['equipo'] as String? ?? '';
  int get intentos => datos['intentos'] as int;

  /// Ya se pidió reintentar y el equipo todavía no contesta.
  bool get pedido => datos['pedido'] as bool;
}

/// Usuarios y envíos con error. En escritorio se ve uno de los dos; en el celular, ambos.
class Administracion extends StatefulWidget {
  const Administracion({super.key, this.deErrores = false});

  final bool deErrores;

  @override
  State<Administracion> createState() => _AdministracionState();
}

class _AdministracionState extends State<Administracion> {
  /// En [_elegido], el que se está dando de alta.
  static const _nuevo = 'nuevo';

  String? _elegido;

  void _elegir(String? id) => setState(() => _elegido = id);
  void _alternar(String id) => _elegir(id == _elegido ? null : id);

  Widget _traer(
    Widget Function(List<_Usuario> usuarios, List<_ConError> errores) mostrar,
  ) => Traer(
    clave: 'administracion',
    pedir: _pedir,
    mostrar: (datos) => mostrar(
      [for (final Fila u in datos['usuarios'] as List) _Usuario(u)],
      [for (final Fila e in datos['errores'] as List) _ConError(e)],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final escritorio = enEscritorio(context);
    return Scaffold(
      appBar: barra(
        context,
        !escritorio
            ? 'Administración'
            : widget.deErrores
            ? 'Envíos con error'
            : 'Usuarios',
        acciones: [
          if (escritorio && !widget.deErrores)
            FilledButton.icon(
              onPressed: () => _elegir(_nuevo),
              icon: const Icon(Icons.add, size: 20),
              label: const Text('Nuevo usuario'),
            ),
        ],
      ),
      body: _traer(
        (usuarios, errores) => ConDetalle(
          tabla: !escritorio
              ? _enCelular(usuarios, errores)
              : Align(
                  alignment: Alignment.topCenter,
                  child: TarjetaConCabecera(
                    child: widget.deErrores
                        ? _tablaDeErrores(errores)
                        : _tablaDeUsuarios(usuarios),
                  ),
                ),
          detalle: _detalle(usuarios, errores),
          alCerrar: () => _elegir(null),
        ),
      ),
    );
  }

  Widget? _detalle(List<_Usuario> usuarios, List<_ConError> errores) {
    final key = ValueKey(_elegido);
    if (widget.deErrores) {
      final error = errores.where((e) => e.id == _elegido).firstOrNull;
      return error == null ? null : _DetalleDeError(error, key: key);
    }
    final usuario = usuarios.where((u) => u.id == _elegido).firstOrNull;
    return usuario == null && _elegido != _nuevo
        ? null
        : _DetalleDeUsuario(usuario, alDarDeAlta: _elegir, key: key);
  }

  Widget _tablaDeUsuarios(List<_Usuario> usuarios) => Tabla(
    columnas: [
      columna('Usuario', 4, alReducir: true),
      columna('Permiso', 3),
      columna('Último acceso', 4),
      columna('', 3, alReducir: true),
    ],
    elegida: _elegido,
    alTocar: _alternar,
    filas: [
      for (final u in usuarios)
        (
          clave: u.id,
          celdas: [
            Text(u.nombre, style: negrita),
            Text(_permisos[u.permiso]!),
            Text(u.acceso, style: const TextStyle(color: textoSuave)),
            Align(alignment: Alignment.centerLeft, child: _estado(u)),
          ],
          reducida: [
            Text(u.nombre, style: negrita),
            _estado(u),
          ],
        ),
    ],
  );

  Widget _tablaDeErrores(List<_ConError> errores) => Tabla(
    columnas: [
      columna('Envío', 4, alReducir: true),
      columna('Usuario', 2),
      columna('Desde', 3),
      columna('Motivo', 6),
    ],
    vacio: const Vacio('Sin envíos con error'),
    elegida: _elegido,
    alTocar: _alternar,
    filas: [
      for (final e in errores)
        (
          clave: e.id,
          celdas: [
            Text(e.nombre, style: negrita),
            Text(e.usuario),
            Text(e.desde, style: const TextStyle(color: textoSuave)),
            Text(e.motivo),
          ],
          reducida: [Text(e.nombre, style: negrita)],
        ),
    ],
  );

  Widget _enCelular(List<_Usuario> usuarios, List<_ConError> errores) =>
      ListaDeDetalle([
        if (errores.isNotEmpty)
          SeccionDeDetalle('Envíos con error', [
            for (final e in errores)
              ListTile(
                contentPadding: margenConBoton,
                title: Text(e.nombre),
                subtitle: Text('${e.motivo}\n${e.usuario} · ${e.desde}'),
                trailing: _Reintentar(e),
              ),
          ]),
        SeccionDeDetalle('Usuarios', [
          for (final u in usuarios)
            ListTile(
              title: Text(u.nombre),
              subtitle: Text('${_permisos[u.permiso]} · ${u.acceso}'),
              trailing: AlFinal([if (!u.activo) _estado(u)]),
              onTap: () => _abrir(u.id),
            ),
        ]),
        TextButton.icon(
          onPressed: () => _abrir(_nuevo),
          icon: const Icon(Icons.add, size: 20),
          label: const Text('Nuevo usuario'),
        ),
      ]);

  static Widget _estado(_Usuario u) => u.activo
      ? const Etiqueta('Activo', colores: enVerde)
      : const Etiqueta('Inactivo');

  void _abrir(String id) => Navigator.push(
    context,
    MaterialPageRoute<void>(
      builder: (context) => _traer((usuarios, _) {
        final usuario = usuarios.where((u) => u.id == id).firstOrNull;
        return Scaffold(
          appBar: barra(context, usuario?.nombre ?? 'Nuevo usuario'),
          body: _DetalleDeUsuario(
            usuario,
            alTerminar: () {
              // Si justo estaba saliendo, no cierra también la lista.
              if (context.mounted && ModalRoute.of(context)!.isCurrent) {
                Navigator.pop(context);
              }
            },
          ),
        );
      }),
    ),
  );
}

/// Manda algo a la base y dice cómo salió. Mientras, no se puede repetir ni salir.
mixin _Manda<T extends StatefulWidget> on State<T> {
  bool _mandando = false;

  /// Regresa si se pudo.
  Future<bool> mandar(Future<Guardado> Function() que) async {
    if (_mandando) return false;
    final avisos = ScaffoldMessenger.of(context);
    setState(() => _mandando = true);
    try {
      avisarGuardado(avisos, await que());
      return true;
    } on NoGuardado catch (error) {
      avisos
        ..clearSnackBars()
        ..showSnackBar(SnackBar(content: Text(error.mensaje)));
      return false;
    } finally {
      if (mounted) setState(() => _mandando = false);
    }
  }
}

class _Reintentar extends StatefulWidget {
  const _Reintentar(this.envio);

  final _ConError envio;

  @override
  State<_Reintentar> createState() => _ReintentarState();
}

class _ReintentarState extends State<_Reintentar> with _Manda {
  @override
  Widget build(BuildContext context) => widget.envio.pedido
      // No se quita: si el equipo no vuelve a tener señal, sigue sin llegar.
      ? const Padding(
          padding: EdgeInsets.only(right: 12),
          child: Etiqueta('Reintento pedido'),
        )
      : NoSalir(
          mientras: _mandando,
          child: TextButton(
            onPressed: _mandando
                ? null
                : () => mandar(() async {
                    await reintentarEnvio(widget.envio.id);
                    return (
                      aviso:
                          '${widget.envio.nombre}: se reintentará en cuanto el equipo tenga señal',
                      paso: null,
                    );
                  }),
            child: const Text('Reintentar'),
          ),
        );
}

class _DetalleDeError extends StatelessWidget {
  const _DetalleDeError(this.envio, {super.key});

  final _ConError envio;

  @override
  Widget build(BuildContext context) {
    final datos = [
      ('Motivo', envio.motivo),
      ('Usuario', envio.usuario),
      ('Desde', envio.desde),
      ('Equipo', envio.equipo),
      ('Intentos', '${envio.intentos}'),
    ];
    return ListaDeDetalle([
      if (enEscritorio(context)) ...[
        CabezaDeDetalle(envio.nombre, acciones: [_Reintentar(envio)]),
        FranjaDeDatos([datos]),
      ] else ...[
        FichaCompacta(titulo: envio.nombre, datos: datos),
        _Reintentar(envio),
      ],
    ]);
  }
}

/// Sin usuario, uno nuevo.
class _DetalleDeUsuario extends StatefulWidget {
  const _DetalleDeUsuario(
    this.usuario, {
    super.key,
    this.alDarDeAlta,
    this.alTerminar,
  });

  final _Usuario? usuario;
  final ValueChanged<String>? alDarDeAlta;
  final VoidCallback? alTerminar;

  @override
  State<_DetalleDeUsuario> createState() => _DetalleDeUsuarioState();
}

class _DetalleDeUsuarioState extends State<_DetalleDeUsuario> with _Manda {
  /// Otra cuando lo escrito ya se guardó. Al cambiar el ancho de la ventana es la misma.
  GlobalKey _formulario = GlobalKey();

  @override
  void didUpdateWidget(_DetalleDeUsuario anterior) {
    super.didUpdateWidget(anterior);
    if (widget.usuario?.permiso != anterior.usuario?.permiso) {
      _formulario = GlobalKey();
    }
  }

  Future<void> _activar(_Usuario u) async {
    Future<void> poner(bool hay, bool queda) =>
        cambiarUsuario(u.id, activo: queda, vigente: {'activo': hay});
    final queda = !u.activo;
    final listo = await mandar(() async {
      await cambiarUsuario(u.id, activo: queda);
      final paso = pasoDeCambio(u.nombre, !queda, queda, poner);
      return (
        aviso: queda
            ? '${u.nombre} activado'
            : '${u.nombre} desactivado: ya no puede entrar',
        paso: paso,
      );
    });
    if (listo) widget.alTerminar?.call();
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.usuario;
    final formulario = _Editar(
      u,
      key: _formulario,
      alGuardar: (nuevo) {
        if (nuevo != null) widget.alDarDeAlta?.call(nuevo);
        widget.alTerminar?.call();
        if (mounted) setState(() => _formulario = GlobalKey());
      },
    );
    final boton = u == null
        ? null
        : TextButton(
            style: u.activo ? botonDeCancelar : null,
            onPressed: _mandando ? null : () => _activar(u),
            child: Text(u.activo ? 'Desactivar' : 'Activar'),
          );
    return NoSalir(
      mientras: _mandando,
      child: ListaDeDetalle([
        if (enEscritorio(context)) ...[
          CabezaDeDetalle(u?.nombre ?? 'Nuevo usuario', acciones: [?boton]),
          if (u != null)
            FranjaDeDatos([
              [
                ('Permiso', _permisos[u.permiso]!),
                ('Último acceso', u.acceso),
                if (u.equipo.isNotEmpty) ('Equipo', u.equipo),
              ],
            ]),
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 320, child: formulario),
          ),
        ] else ...[
          formulario,
          ?boton,
        ],
      ]),
    );
  }
}

typedef _Escrito = ({String usuario, String permiso, String contrasena});

class _Editar extends StatefulWidget {
  const _Editar(this.usuario, {super.key, required this.alGuardar});

  final _Usuario? usuario;

  /// Recibe el id, si es nuevo.
  final ValueChanged<String?> alGuardar;

  @override
  State<_Editar> createState() => _EditarState();
}

class _EditarState extends State<_Editar> with Escrito<_Escrito, _Editar> {
  bool _revisado = false;
  late final _idNuevo = nuevaClave();

  bool get _esNuevo => widget.usuario == null;

  @override
  _Escrito get inicial => (
    usuario: widget.usuario?.nombre ?? '',
    permiso: widget.usuario?.permiso ?? 'operador',
    contrasena: '',
  );

  bool get _faltaUsuario => ahora.usuario.trim().isEmpty;
  String? get _errorDeContrasena {
    if (ahora.contrasena.isEmpty) {
      return _esNuevo ? 'Escribe la contraseña' : null;
    }
    return ahora.contrasena.length < 8
        ? 'La contraseña lleva 8 caracteres o más'
        : null;
  }

  Future<Guardado?> _guardar() async {
    final (:usuario, :permiso, :contrasena) = ahora;
    if (_esNuevo) {
      final id = _idNuevo;
      await darDeAlta(id, usuario, permiso, contrasena);
      final nombre = usuario.trim().toLowerCase();
      return (
        aviso: 'Usuario guardado',
        // Nada se borra: deshacer el alta lo desactiva.
        paso: pasoDeCambio(
          'Alta de $nombre',
          false,
          true,
          (hay, queda) =>
              cambiarUsuario(id, activo: queda, vigente: {'activo': hay}),
        ),
      );
    }
    final id = widget.usuario!.id;
    final cambia = permiso != antes.permiso;
    if (!cambia && contrasena.isEmpty) return null;
    await cambiarUsuario(
      id,
      permiso: cambia ? permiso : null,
      contrasena: contrasena.isEmpty ? null : contrasena,
    );
    return (
      aviso: cambia ? 'Usuario guardado' : 'Contraseña guardada',
      // La contraseña anterior no se conoce: esa no se puede regresar.
      paso: !cambia
          ? null
          : pasoDeCambio(
              'Permiso de ${antes.usuario}',
              antes.permiso,
              permiso,
              (hay, queda) =>
                  cambiarUsuario(id, permiso: queda, vigente: {'permiso': hay}),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (:usuario, :permiso, :contrasena) = ahora;
    return CamposDeCatalogo(
      revisar: () {
        setState(() => _revisado = true);
        return !(_esNuevo && _faltaUsuario) && _errorDeContrasena == null;
      },
      guardar: _guardar,
      alGuardar: () => widget.alGuardar(_esNuevo ? _idNuevo : null),
      campos: [
        if (_esNuevo)
          CampoVivo(
            'Usuario',
            valor: usuario,
            obligatorio: true,
            teclado: TextInputType.visiblePassword, // Sin corregir ni sugerir.
            error: _revisado && _faltaUsuario ? 'Escribe el usuario' : null,
            alCambiar: (valor) => escribir((
              usuario: valor,
              permiso: permiso,
              contrasena: contrasena,
            ), 'usuario'),
          ),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 4,
          children: [
            Text('Permiso', style: Theme.of(context).textTheme.bodySmall),
            Segmentos(
              _permisos,
              elegida: permiso,
              alElegir: (valor) {
                if (valor == permiso) return;
                escribir((
                  usuario: usuario,
                  permiso: valor,
                  contrasena: contrasena,
                ), 'permiso');
              },
            ),
          ],
        ),
        CampoVivo(
          _esNuevo ? 'Contraseña' : 'Contraseña nueva',
          valor: contrasena,
          obligatorio: _esNuevo,
          teclado: TextInputType.visiblePassword,
          error: _revisado ? _errorDeContrasena : null,
          alCambiar: (valor) => escribir((
            usuario: usuario,
            permiso: permiso,
            contrasena: valor,
          ), 'contrasena'),
        ),
      ],
    );
  }
}
