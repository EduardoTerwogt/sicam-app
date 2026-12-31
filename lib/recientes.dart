/// Lo último que contestó el servidor, para no esperarlo ni bajarlo otra vez. Vive solo en memoria.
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
      _datos[clave] = (dato, DateTime.now());
      if (_datos.length > _tope) _datos.remove(_datos.keys.first);
    }
    return dato;
  }

  void vaciar() {
    _veces++;
    _datos.clear();
  }
}

/// Folios y listas: se muestran al momento y se cambian por lo nuevo en cuanto llega.
final foliosRecientes = Recientes(200);

/// Lo que se busca al cotizar.
final busquedasRecientes = Recientes(200);

/// Los PDF ya guardados, que no cambian: no se bajan dos veces.
final archivosRecientes = Recientes(20);

/// Al salir, para que quien entre después no reciba nada de quien estaba.
void olvidarRecientes() {
  for (final recientes in [
    foliosRecientes,
    busquedasRecientes,
    archivosRecientes,
  ]) {
    recientes.vaciar();
  }
}
