import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Lo último que contestó el servidor, para no esperarlo ni bajarlo otra vez. Vive solo en memoria,
/// salvo la primera lista de folios.
class Recientes {
  Recientes(this._tope);

  final int _tope;
  final Map<Object, (Object, DateTime)> _datos = {};
  int _veces = 0;

  /// Con [hasta], solo si llegó hace menos.
  T? leer<T extends Object>(Object? clave, {Duration? hasta}) {
    if (_datos[clave] case (final T dato, final cuando)?
        when hasta == null || DateTime.now().difference(cuando) < hasta) {
      return dato;
    }
    return null;
  }

  /// Lo pide y lo guarda, salvo que mientras tanto se haya vaciado.
  Future<T> traer<T extends Object>(
    Object clave,
    Future<T> Function() pedir,
  ) async {
    final veces = _veces;
    final dato = await pedir();
    if (veces == _veces) {
      _datos.remove(clave); // Pasa al final: se quita primero lo más viejo.
      _poner(clave, dato);
      if (_datos.length > _tope) _datos.remove(_datos.keys.first);
    }
    return dato;
  }

  /// Lo que ya se tiene; solo si falta, lo pide.
  Future<T> leerOTraer<T extends Object>(
    Object clave,
    Future<T> Function() pedir, {
    Duration? hasta,
  }) async => leer<T>(clave, hasta: hasta) ?? await traer(clave, pedir);

  void _poner(Object clave, Object dato) =>
      _datos[clave] = (dato, DateTime.now());

  void vaciar() {
    _veces++;
    _datos.clear();
  }
}

/// Folios y listas: se muestran al momento y se cambian por lo nuevo en cuanto llega.
final foliosRecientes = Recientes(200);

/// Lo que se busca al cotizar.
final busquedasRecientes = Recientes(200);

/// Avisa que se guardó algo desde aquí: las entregas se piden otra vez, sin esperar.
final seGuardo = ValueNotifier(0);

/// Llegó algo nuevo de la base, hecho aquí o en otro equipo: lo que está a la vista se pide otra vez.
final huboCambios = ValueNotifier(0);

/// Los PDF ya guardados, que no cambian: no se bajan dos veces.
final archivosRecientes = Recientes(20);

/// Los folios más nuevos, sin buscar nada: lo primero que ve el vendedor.
const ultimosFolios = 'ultimos';

SharedPreferencesGotrueAsyncStorage get _equipo =>
    SharedPreferencesGotrueAsyncStorage();
String? get quienPide => Supabase.instance.client.auth.currentUser?.id;

/// Se queda en el equipo, para que la app abra con algo que ver, como las listas de entregas.
/// [quien] los pidió; si ya no está, no se guardan.
Future<void> recordarUltimos(
  List<Map<String, dynamic>> folios,
  String? quien,
) async {
  if (quien == null || quien != quienPide) return;
  try {
    await _equipo.setItem(
      key: ultimosFolios,
      value: jsonEncode({'de': quien, 'folios': folios}),
    );
    // Salió mientras se guardaban.
    if (quienPide != quien) await _equipo.removeItem(key: ultimosFolios);
  } catch (error) {
    debugPrint('Recordar folios: $error'); // La próxima vez se esperan.
  }
}

Future<void> reanudarUltimos() async {
  try {
    final guardado = await _equipo.getItem(key: ultimosFolios);
    if (guardado == null) return;
    final datos = jsonDecode(guardado) as Map<String, dynamic>;
    if (datos['de'] != quienPide) {
      await _equipo.removeItem(key: ultimosFolios);
      return;
    }
    foliosRecientes._poner(
      ultimosFolios,
      (datos['folios'] as List).cast<Map<String, dynamic>>(),
    );
  } catch (error) {
    debugPrint('Reanudar folios: $error');
  }
}

/// Al salir, para que quien entre después no reciba nada de quien estaba.
void olvidarRecientes() {
  for (final recientes in [
    foliosRecientes,
    busquedasRecientes,
    archivosRecientes,
  ]) {
    recientes.vaciar();
  }
  _equipo.removeItem(key: ultimosFolios).ignore();
}
