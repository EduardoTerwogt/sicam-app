import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../campo.dart';

const _espera = Duration(seconds: 15);

/// Se entra con un usuario, no con un correo: Supabase lo guarda con esta terminación.
const _terminacion = '@sicam.internal';

Future<void> _conectar() async {
  const url = String.fromEnvironment('API_URL');
  if (url.isEmpty) throw StateError('Falta API_URL al compilar');
  await Supabase.initialize(
    url: url,
    publishableKey: const String.fromEnvironment('PUBLISHABLE_KEY'),
  );
}

String _motivo(Object error) => switch (error) {
  AuthRetryableFetchException() => 'Sin conexión',
  AuthException(code: 'invalid_credentials') =>
    'Usuario o contraseña incorrectos',
  AuthException(code: 'user_banned') => 'Usuario desactivado',
  AuthException(statusCode: '429') => 'Demasiados intentos. Espera un momento.',
  AuthException() || PostgrestException() => 'Algo falló. Intenta de nuevo.',
  _ => 'Sin conexión',
};

/// Pide entrar y abre la app con el permiso que da la base: `total` u `operador`.
class Acceso extends StatefulWidget {
  const Acceso({super.key, required this.abrir});

  final Widget Function(String permiso) abrir;

  @override
  State<Acceso> createState() => _AccesoState();
}

class _AccesoState extends State<Acceso> {
  final _formulario = GlobalKey<FormState>();
  final _usuario = TextEditingController();
  final _contrasena = TextEditingController();
  StreamSubscription<AuthState>? _cambios;
  bool _cargando = false;
  String? _permiso;
  String? _aviso;

  GoTrueClient get _sesion => Supabase.instance.client.auth;

  @override
  void initState() {
    super.initState();
    _reanudar();
  }

  @override
  void dispose() {
    _cambios?.cancel();
    _usuario.dispose();
    _contrasena.dispose();
    super.dispose();
  }

  // ponytail: sin señal no abre; guardar el permiso en el celular llega con #18.
  Future<void> _reanudar() => _intentar(() async {
    await _conectar();
    _cambios ??= _sesion.onAuthStateChange.listen(
      _alCambiar,
      onError: (_) {}, // Sin señal, la sesión se renueva después.
    );
  });

  Future<void> _entrar() async {
    if (_cargando || !_formulario.currentState!.validate()) return;
    await _intentar(
      () => _sesion.signInWithPassword(
        email: '${_usuario.text.trim().toLowerCase()}$_terminacion',
        password: _contrasena.text,
      ),
    );
  }

  Future<void> _intentar(Future<void> Function() paso) async {
    setState(() {
      _cargando = true;
      _aviso = null;
    });
    String? permiso, aviso;
    try {
      await paso().timeout(_espera);
      if (_sesion.currentSession != null) {
        permiso = await Supabase.instance.client
            .rpc<String?>('permiso')
            .timeout(_espera);
        if (permiso == null) {
          aviso = 'Usuario desactivado';
          await _sesion.signOut();
        }
      }
    } catch (error, pila) {
      debugPrint('$error\n$pila');
      aviso ??= _motivo(error);
    }
    if (!mounted) return;
    if (permiso != null) _contrasena.clear();
    setState(() {
      _cargando = false;
      _permiso = permiso;
      _aviso = aviso ?? _aviso;
    });
  }

  void _alCambiar(AuthState cambio) {
    if (cambio.event != AuthChangeEvent.signedOut || !mounted) return;
    setState(() {
      _permiso = null;
      if (cambio.signOutReason != SignOutReason.userInitiated) {
        _aviso = 'Tu sesión terminó. Entra de nuevo.';
      }
    });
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
                  Image.asset(
                    'assets/logo_sicam.png',
                    width: 112,
                    height: 112,
                    semanticLabel: 'SICAM',
                  ),
                  if (pideEntrar)
                    _pedirEntrar(context)
                  else if (_cargando)
                    const CircularProgressIndicator()
                  else ...[
                    _textoAviso(context),
                    TextButton(
                      onPressed: _reanudar,
                      child: const Text('Reintentar'),
                    ),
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
                accion: TextInputAction.done,
                alTerminar: _entrar,
              ),
              if (_aviso != null) _textoAviso(context),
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

  Widget _textoAviso(BuildContext context) => Semantics(
    liveRegion: true,
    child: Text(
      _aviso ?? '',
      style: TextStyle(color: Theme.of(context).colorScheme.error),
    ),
  );
}
