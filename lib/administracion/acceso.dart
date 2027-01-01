import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' show ClientException;
import 'package:http/io_client.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../campo.dart';
import '../cotizador/sin_senal.dart' show olvidarCatalogo;
import '../estilo.dart';
import '../recientes.dart';

const _espera = Duration(seconds: 15);

/// Se entra con un usuario, no con un correo: Supabase lo guarda con esta terminación.
const _terminacion = '@sicam.internal';

Future<void> _conectarALaBase() async {
  const url = String.fromEnvironment('API_URL');
  if (url.isEmpty) throw StateError('Falta API_URL al compilar');
  await Supabase.initialize(
    url: url,
    publishableKey: const String.fromEnvironment('PUBLISHABLE_KEY'),
    // Abrir una conexión toma varios viajes al servidor: se conserva entre una pantalla y otra.
    httpClient: IOClient(
      HttpClient()..idleTimeout = const Duration(minutes: 1),
    ),
  );
}

bool sinConexion(Object error) =>
    error is AuthRetryableFetchException ||
    error is TimeoutException ||
    error is ClientException ||
    error is IOException ||
    // Al subir un archivo, la falla de red viene envuelta, sin un número de error.
    error is StorageException && int.tryParse(error.statusCode ?? '') == null;

@visibleForTesting
String motivo(Object error) => switch (error) {
  _ when sinConexion(error) => 'Sin conexión',
  AuthException(code: 'invalid_credentials') =>
    'Usuario o contraseña incorrectos',
  AuthException(code: 'user_banned') => 'Usuario desactivado',
  AuthException(statusCode: '429') => 'Demasiados intentos. Espera un momento.',
  _ => 'Algo falló. Intenta de nuevo.',
};

/// Como lo ve quien administra.
final nombreDelEquipo = switch (Platform.operatingSystem) {
  'android' => 'Android',
  'ios' => 'iPhone',
  'macos' => 'Mac',
  'windows' => 'Windows',
  _ => 'Linux',
};

/// Solo ahí se guarda el catálogo y se cotiza sin señal. Las pruebas lo cambian.
bool esCelular = Platform.isAndroid || Platform.isIOS;

/// La base contestó con otro permiso, o sin él: hay que revisarlo.
final cambioElPermiso = ValueNotifier(0);

/// El id de quien está dentro.
String quienEntro() => Supabase.instance.client.auth.currentUser!.id;

Future<void> salir() async {
  try {
    await Supabase.instance.client.auth.signOut();
  } on AuthRetryableFetchException {
    // Sin señal también sale: la sesión ya se quitó de este equipo.
  }
}

/// Pide entrar y abre la app con el permiso que da la base: `total` u `operador`.
class Acceso extends StatefulWidget {
  const Acceso({
    super.key,
    required this.abrir,
    this.conectar = _conectarALaBase,
  });

  final Widget Function(String permiso) abrir;
  final Future<void> Function() conectar;

  @override
  State<Acceso> createState() => _AccesoState();
}

class _AccesoState extends State<Acceso> {
  final _equipo = SharedPreferencesGotrueAsyncStorage();
  final _formulario = GlobalKey<FormState>();
  final _usuario = TextEditingController();
  final _contrasena = TextEditingController();
  StreamSubscription<AuthState>? _cambios;
  Timer? _otraVez;
  bool _cargando = false;
  String? _permiso;
  String? _aviso;

  GoTrueClient get _sesion => Supabase.instance.client.auth;

  @override
  void initState() {
    super.initState();
    cambioElPermiso.addListener(_confirmar);
    _reanudar();
  }

  @override
  void dispose() {
    cambioElPermiso.removeListener(_confirmar);
    _cambios?.cancel();
    _otraVez?.cancel();
    _usuario.dispose();
    _contrasena.dispose();
    super.dispose();
  }

  Future<void> _reanudar() => _intentar(() async {
    await widget.conectar();
    _cambios ??= _sesion.onAuthStateChange.listen(
      _alCambiar,
      onError: (_) {}, // Sin señal, la sesión se renueva después.
    );
  }, conLoGuardado: true);

  Future<void> _entrar() async {
    if (_cargando || !_formulario.currentState!.validate()) return;
    final usuario = _usuario.text.trim().toLowerCase();
    await _intentar(() async {
      try {
        await _sesion.signInWithPassword(
          email: usuario.endsWith(_terminacion)
              ? usuario
              : '$usuario$_terminacion',
          password: _contrasena.text,
        );
      } on AuthException {
        // Que no quede abierta la de un intento anterior que llegó tarde.
        if (_sesion.currentSession != null) await salir();
        rethrow;
      }
    });
  }

  String get _clavePermiso => 'permiso-${_sesion.currentUser?.id}';

  /// Lo que dice la base; se guarda en el equipo para abrir sin señal.
  Future<String?> _pedirPermiso() async {
    final clave = _clavePermiso;
    final permiso = await Supabase.instance.client
        .rpc<String?>('entrar', params: {'equipo': nombreDelEquipo})
        .timeout(_espera);
    if (permiso != null) await _equipo.setItem(key: clave, value: permiso);
    return permiso;
  }

  /// La app ya abrió con el permiso guardado: revisa que siga igual, sin hacer esperar.
  Future<void> _confirmar() async {
    final clave = _clavePermiso;
    final String? permiso;
    try {
      permiso = await _pedirPermiso();
    } catch (error, pila) {
      debugPrint('Confirmar permiso: $error\n$pila');
      // Hasta que la base conteste.
      _otraVez?.cancel();
      if (mounted && _permiso != null) {
        _otraVez = Timer(const Duration(seconds: 30), _confirmar);
      }
      return;
    }
    // Quizá ya salió, o entró alguien más.
    if (!mounted || _permiso == null || clave != _clavePermiso) return;
    if (permiso != null) {
      _ponerPermiso(permiso);
    } else {
      _aviso = 'Usuario desactivado';
      await salir();
    }
  }

  Future<void> _intentar(
    Future<void> Function() paso, {
    bool conLoGuardado = false,
  }) async {
    setState(() {
      _cargando = true;
      _aviso = null;
    });
    String? permiso;
    var abrioConLoGuardado = false;
    try {
      await paso().timeout(_espera);
      if (_sesion.currentSession != null) {
        if (conLoGuardado) permiso = await _equipo.getItem(key: _clavePermiso);
        abrioConLoGuardado = permiso != null;
        if (permiso == 'total') await reanudarUltimos();
        permiso ??= await _pedirPermiso();
        if (permiso == null) {
          _aviso = 'Usuario desactivado';
          await salir();
        }
      }
    } catch (error, pila) {
      debugPrint('$error\n$pila');
      _aviso ??= motivo(error);
    }
    if (!mounted) return;
    if (permiso != null) {
      TextInput.finishAutofillContext(); // Ofrece guardar la contraseña antes de limpiarla.
      _contrasena.clear();
    }
    _cargando = false;
    _ponerPermiso(permiso);
    if (abrioConLoGuardado) await _confirmar();
  }

  /// Si cambia, cierra lo que se haya abierto con el anterior.
  void _ponerPermiso(String? permiso) {
    _otraVez?.cancel();
    // También sin nadie dentro: la sesión pudo terminar con la app cerrada.
    if (permiso == null || (_permiso != null && permiso != _permiso)) {
      olvidarRecientes();
      olvidarCatalogo();
    }
    if (permiso != _permiso) {
      Navigator.of(context).popUntil((pantalla) => pantalla.isFirst);
    }
    setState(() => _permiso = permiso);
  }

  void _alCambiar(AuthState cambio) {
    if (!mounted) return;
    // Con mala señal, la entrada puede llegar cuando ya se avisó "Sin conexión".
    if (cambio.event == AuthChangeEvent.signedIn &&
        !_cargando &&
        _permiso == null) {
      _intentar(() async {});
    }
    // Cada hora.
    if (cambio.event == AuthChangeEvent.tokenRefreshed && _permiso != null) {
      _confirmar();
    }
    if (cambio.event != AuthChangeEvent.signedOut) return;
    if (cambio.signOutReason != SignOutReason.userInitiated) {
      _aviso = 'Tu sesión terminó. Entra de nuevo.';
    }
    _ponerPermiso(null);
  }

  @override
  Widget build(BuildContext context) {
    if (_permiso case final permiso?) return widget.abrir(permiso);
    final conectado = _cambios != null;
    final pideEntrar = conectado && _sesion.currentSession == null;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360),
              child: Column(
                spacing: 24,
                children: [
                  const Logo(112),
                  if (pideEntrar)
                    _pedirEntrar(context)
                  else if (_cargando)
                    const CircularProgressIndicator()
                  else ...[
                    if (_aviso case final aviso?) _textoAviso(context, aviso),
                    TextButton(
                      onPressed: _reanudar,
                      child: const Text('Reintentar'),
                    ),
                    if (conectado)
                      const TextButton(onPressed: salir, child: Text('Salir')),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _pedirEntrar(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _formulario,
        child: AutofillGroup(
          onDisposeAction: AutofillContextAction.cancel,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 12,
            children: [
              Campo(
                'Usuario',
                controller: _usuario,
                falta: 'Escribe tu usuario',
                autofillHints: const [AutofillHints.username],
              ),
              Campo(
                'Contraseña',
                controller: _contrasena,
                falta: 'Escribe tu contraseña',
                oculto: true,
                autofillHints: const [AutofillHints.password],
                alTerminar: _entrar,
              ),
              if (_aviso case final aviso?) _textoAviso(context, aviso),
              FilledButton(
                onPressed: _cargando ? null : _entrar,
                child: Text(_cargando ? 'Entrando…' : 'Entrar'),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  Widget _textoAviso(BuildContext context, String aviso) => Semantics(
    liveRegion: true,
    child: Text(
      aviso,
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
