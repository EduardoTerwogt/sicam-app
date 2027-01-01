import 'dart:async';

import 'package:flutter/foundation.dart';

import 'cotizador/guardar.dart' show NoGuardado;

/// Cómo regresar algo a como estaba. Al hacerlo contesta cómo volver a dejarlo como ahora.
class Paso {
  const Paso(this.hacer, {this.dueno, this.nombre});

  /// Si no se puede, lanza [NoGuardado] con lo que hay que avisar.
  final FutureOr<Paso> Function() hacer;

  /// La pantalla donde se captura; al cerrarse, el paso se olvida. Nulo si ya está guardado.
  final Object? dueno;

  /// Qué se guardó, porque puede deshacerse desde otra pantalla.
  final String? nombre;
}

/// Lo que se puede deshacer y rehacer en toda la app, en orden.
final cambios = Cambios();

class Cambios {
  static const _tope = 100;

  /// Lo que se escribe seguido en un mismo campo cuenta como un solo paso.
  static const _seguido = Duration(milliseconds: 700);

  final List<Paso> _pasado = [];
  final List<Paso> _futuro = [];
  Object? _campo;
  DateTime _cuando = DateTime(0);
  Future<String?>? _enCurso;

  /// Cuántos se han anotado.
  int _anotados = 0;

  void anotar(Paso paso, {Object? campo}) {
    final ahora = DateTime.now();
    final sigue =
        campo != null &&
        campo == _campo &&
        ahora.difference(_cuando) < _seguido;
    _campo = campo;
    _cuando = ahora;
    _anotados++;
    if (sigue) return;
    _pasado.add(paso);
    if (_pasado.length > _tope) _pasado.removeAt(0);
    _futuro.clear();
  }

  /// Algo que se captura y aún no se guarda: valía [antes].
  void anotarValor<T>(
    Object dueno,
    T antes, {
    required T Function() leer,
    required FutureOr<void> Function(T) poner,
    String? campo,
  }) {
    Paso volverA(T valor) => Paso(dueno: dueno, () async {
      final ahora = leer();
      await poner(valor);
      return volverA(ahora);
    });
    anotar(volverA(antes), campo: campo == null ? null : (dueno, campo));
  }

  void olvidar(Object dueno) {
    for (final pasos in [_pasado, _futuro]) {
      pasos.removeWhere((paso) => paso.dueno == dueno);
    }
    _campo = null;
  }

  void vaciar() {
    _pasado.clear();
    _futuro.clear();
    _campo = null;
  }

  /// Uno a la vez: si se pide mientras hace otro, espera su turno. Contesta lo que hay que avisar.
  /// Con la tecla sostenida no pasa a lo ya guardado: contesta nulo. [este], aunque no sea el último.
  Future<String?> deshacer({
    Paso? este,
    bool rehacer = false,
    bool sostenida = false,
  }) async {
    while (_enCurso != null) {
      await _enCurso;
    }
    try {
      return await (_enCurso = _hacer(rehacer, sostenida, este));
    } finally {
      _enCurso = null;
    }
  }

  Future<String?> _hacer(bool rehacer, bool sostenida, Paso? este) async {
    final (de, a) = rehacer ? (_futuro, _pasado) : (_pasado, _futuro);
    if (sostenida && de.lastOrNull?.dueno == null) return null;
    if (de.isEmpty) return rehacer ? 'Nada por rehacer' : 'Nada por deshacer';
    if (este != null && !de.contains(este)) return 'Ya no se puede deshacer';
    final paso = este ?? de.last;
    final anotados = _anotados;
    _campo = null;
    try {
      final contrario = await paso.hacer();
      // Si mientras tanto salió de la pantalla o de la app, ya se olvidó; si cambió algo más, ya no se
      // rehace.
      if (de.remove(paso) && (rehacer || anotados == _anotados)) {
        a.add(contrario);
      }
      return [
        rehacer ? 'Cambio rehecho' : 'Cambio deshecho',
        ?paso.nombre,
      ].join(' · ');
    } on NoGuardado catch (error) {
      if (!error.sinRed) de.remove(paso); // No se podrá: que no estorbe.
      return error.mensaje;
    } catch (error, pila) {
      debugPrint('Deshacer: $error\n$pila');
      return 'No se pudo ${rehacer ? 'rehacer' : 'deshacer'}. Intenta de nuevo.';
    }
  }
}
