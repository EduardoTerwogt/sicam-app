import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../administracion/acceso.dart';
import '../entregas/copia.dart';
import '../entregas/envio.dart';
import '../recientes.dart';
import 'buscador.dart';
import 'cotizacion.dart';
import 'guardar.dart';

/// Productos, clientes y precios para cotizar sin señal. Solo en el celular y con acceso total.
CatalogoLocal? catalogoLocal;

/// Lo que mandó `catalogo_sin_senal`. Busca igual que `buscar_productos` y `buscar_empresas`.
class CatalogoLocal {
  CatalogoLocal(Map<String, dynamic> datos)
    : huella = datos['huella'] as String,
      hasta = datos['hasta'] as String,
      _productos = _preparar(datos['productos'] as List),
      _empresas = _preparar(datos['empresas'] as List);

  final String huella;

  /// Hasta cuándo conoce los precios.
  final String hasta;
  final List<_Fila> _productos;
  final List<_Fila> _empresas;

  static List<_Fila> _preparar(List filas) => [
    for (final Map<String, dynamic> f in filas)
      // También con el nombre de los que se unieron a él.
      for (final Map uno in [f, ...f['otros'] as List])
        (
          id: uno['id'] as String,
          datos: f,
          palabras: palabras(uno['nombre'] as String),
          simple: nombreSimple(uno['nombre'] as String),
        ),
  ];

  /// Como lo que regresa la base: los 20 más parecidos.
  List<Map<String, dynamic>> buscar(Catalogo catalogo, String texto) =>
      switch (catalogo) {
        .productos => _parecidos(
          _productos,
          texto,
          (a, b) => (b['veces'] as num).compareTo(a['veces'] as num),
        ),
        .empresas => [
          for (final e in _parecidos(
            _empresas,
            texto,
            // Las fechas de la base se ordenan como texto. Sin usar, al final.
            (a, b) => (b['usada_en'] as String? ?? '').compareTo(
              a['usada_en'] as String? ?? '',
            ),
          ))
            {
              ...e,
              'obra': _nombreDe(e, 'obras', 'obra'),
              'contacto': _nombreDe(e, 'contactos', 'contacto'),
            },
        ],
      };

  static String? _nombreDe(Map empresa, String lista, String cual) =>
      (empresa[lista] as List)
              .cast<Map>()
              .where((x) => x['id'] == (empresa['ultima'] as Map)[cual])
              .firstOrNull?['nombre']
          as String?;

  /// Nulo si no está. De una ya unida a otra, la que quedó.
  Cliente? cliente(String empresaId) =>
      switch (_empresas.where((e) => e.id == empresaId).firstOrNull) {
        final fila? => clienteDe(fila.datos),
        null => null,
      };
}

typedef _Fila = ({
  String id,
  Map<String, dynamic> datos,
  List<String> palabras,
  String simple,
});

Cliente clienteDe(Map<String, dynamic> fila) {
  final ultima = fila['ultima'] as Map?;
  final obras = [
    for (final Map o in fila['obras'] as List)
      (
        id: o['id'] as String,
        nombre: o['nombre'] as String,
        contactos: {...(o['contactos'] as List).cast<String>()},
      ),
  ];
  final contactos = [
    for (final Map c in fila['contactos'] as List)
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
    ultimaObra: obras.where((o) => o.id == ultima?['obra']).firstOrNull?.nombre,
    ultimoContacto: contactos
        .where((c) => c.id == ultima?['contacto'])
        .firstOrNull
        ?.nombre,
  );
}

// Lo mismo que hace la base al buscar -----------------------------------------

// ponytail: solo los acentos del español y vecinos; "unaccent" conoce más.
const _sinAcento = {
  'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a', //
  'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e',
  'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i',
  'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o', 'ø': 'o',
  'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u',
  'ñ': 'n', 'ç': 'c', '¼': ' 1/4', '½': ' 1/2', '¾': ' 3/4',
};
String _simple(String texto) => texto.toLowerCase().replaceAllMapped(
  RegExp('[${_sinAcento.keys.join()}]'),
  (m) => _sinAcento[m[0]]!,
);

@visibleForTesting
String nombreSimple(String nombre) =>
    _simple(nombre.trim().replaceAll(RegExp(r'\s+'), ' '));

/// "Varílla 3/8 50KG" son cuatro: varilla, 3/8, 50 y kg.
@visibleForTesting
List<String> palabras(String texto) => [
  for (final p in RegExp(
    r'[0-9]+(?:[./][0-9]+)*|[a-z]+',
  ).allMatches(_simple(texto)))
    p[0]!,
];

/// Cero es idéntica; más alto, menos parecida; nulo, no se parece. Los números no admiten errores.
double? _parecido(String buscada, String palabra) {
  if (palabra == buscada) return 0;
  if (palabra.startsWith(buscada)) return 0.5;
  final largo = buscada.length;
  if (largo < 3 || buscada.startsWith(RegExp('[0-9]'))) return null;
  if (palabra.contains(buscada)) return 0.7;
  final completa = _errores(buscada, palabra);
  final int errores;
  if (largo == palabra.length &&
      buscada.split('').every(palabra.contains) &&
      palabra.split('').every(buscada.contains)) {
    errores = min(completa, 3) - 1; // Dos letras volteadas son un solo error.
  } else if (largo == 3 || palabra.length <= largo) {
    errores = completa;
  } else {
    // También contra el principio, porque se busca mientras se escribe.
    errores = min(completa, _errores(buscada, palabra.substring(0, largo)));
  }
  return errores <= (largo < 5 ? 1 : 2) ? errores.toDouble() : null;
}

/// Cuántas letras hay que cambiar, poner o quitar.
int _errores(String a, String b) {
  if ((a.length - b.length).abs() > 2) return 3; // Más de 2 ya no se parecen.
  var antes = [for (var j = 0; j <= b.length; j++) j];
  for (var i = 1; i <= a.length; i++) {
    final ahora = [i];
    for (var j = 1; j <= b.length; j++) {
      ahora.add(
        min(
          min(ahora[j - 1], antes[j]) + 1,
          antes[j - 1] + (a[i - 1] == b[j - 1] ? 0 : 1),
        ),
      );
    }
    antes = ahora;
  }
  return antes.last;
}

List<Map<String, dynamic>> _parecidos(
  List<_Fila> filas,
  String texto,
  Comparator<Map<String, dynamic>> antes,
) {
  final buscadas = palabras(texto);
  if (buscadas.isEmpty && texto.trim().isNotEmpty) return const [];
  final simple = nombreSimple(texto);
  // Cada palabra distinta se compara una vez, no en cada renglón.
  final vistas = [for (final _ in buscadas) <String, double?>{}];
  final hallados = <({_Fila fila, bool igual, double valor})>[];
  for (final fila in filas) {
    var suma = 0.0;
    var cuantas = 0;
    for (final (i, buscada) in buscadas.indexed) {
      double? mejor;
      for (final palabra in fila.palabras) {
        final valor = vistas[i].putIfAbsent(
          palabra,
          () => _parecido(buscada, palabra),
        );
        if (valor != null && (mejor == null || valor < mejor)) mejor = valor;
      }
      if (mejor == null) continue;
      suma += mejor;
      cuantas++;
    }
    // Basta la mitad de las buscadas o de las del nombre.
    if (buscadas.isNotEmpty &&
        (cuantas == 0 ||
            cuantas * 2 < min(buscadas.length, fila.palabras.length))) {
      continue;
    }
    hallados.add((
      fila: fila,
      igual: cuantas > 0 && suma == 0 && fila.simple == simple,
      valor: suma + 10 * (buscadas.length - cuantas),
    ));
  }
  hallados.sort((a, b) {
    if (a.igual != b.igual) return a.igual ? -1 : 1;
    final valor = a.valor.compareTo(b.valor);
    if (valor != 0) return valor;
    final otro = antes(a.fila.datos, b.fila.datos);
    return otro != 0 ? otro : a.fila.simple.compareTo(b.fila.simple);
  });
  // De los unidos queda el más parecido.
  final vistos = <Object?>{};
  return [
    for (final h
        in hallados.where((h) => vistos.add(h.fila.datos['id'])).take(20))
      {...h.fila.datos, 'igual': h.igual},
  ];
}

// Tenerlo al día --------------------------------------------------------------

/// Cuántas pantallas están capturando una cotización nueva: ahí el borrador es suyo.
final capturando = ValueNotifier(0);

SharedPreferencesGotrueAsyncStorage get _equipo =>
    SharedPreferencesGotrueAsyncStorage();

/// Cada quien tiene el suyo, aunque compartan equipo.
String claveDeBorrador() => 'cotizacion-$quienPide';

/// Del celular. Al salir y al cambiar el permiso: quien entre después no lo encuentra.
void olvidarCatalogo() {
  catalogoLocal = null;
  if (!esCelular) return;
  baseLocal.borrarCatalogo().catchError(
    (Object error) => debugPrint('Borrar el catálogo: $error'),
  );
}

/// Mientras alguien con acceso total esté dentro del celular: baja el catálogo si cambió y deja
/// apartado el folio de la siguiente cotización.
class CatalogoAlDia {
  CatalogoAlDia(this._usuario, {BaseLocal? base}) : _base = base ?? baseLocal {
    huboCambios.addListener(_revisar);
    capturando.addListener(_revisar);
    _abrir();
  }

  final String _usuario;
  final BaseLocal _base;
  bool _cerrado = false;
  bool _enCurso = false;
  bool _otraVez = false;
  Timer? _siguiente;

  void cerrar() {
    _cerrado = true;
    _siguiente?.cancel();
    huboCambios.removeListener(_revisar);
    capturando.removeListener(_revisar);
    catalogoLocal = null;
  }

  Future<void> _abrir() async {
    _enCurso = true;
    try {
      final guardado = await _base.leerCatalogo(_usuario);
      if (guardado != null && !_cerrado) {
        catalogoLocal = CatalogoLocal(guardado);
      }
    } catch (error, pila) {
      // Se pide completo.
      debugPrint('Leer el catálogo: $error\n$pila');
    }
    _enCurso = false;
    await _revisar();
  }

  Future<void> _revisar() async {
    if (_cerrado) return;
    if (_enCurso) {
      _otraVez = true;
      return;
    }
    _enCurso = true;
    _otraVez = false;
    _siguiente?.cancel();
    try {
      final datos = await Supabase.instance.client
          .rpc<Map<String, dynamic>?>(
            'catalogo_sin_senal',
            params: {'conocida': catalogoLocal?.huella},
          )
          .timeout(const Duration(seconds: 30));
      // Si ya salió, no se guarda nada.
      if (_cerrado || quienPide != _usuario) return;
      if (datos != null) {
        final guardado = _base.guardarCatalogo(_usuario, datos);
        catalogoLocal = CatalogoLocal(datos);
        busquedasRecientes.vaciar();
        await guardado;
      }
      await _apartarSiguiente();
    } catch (error, pila) {
      debugPrint('Catálogo: $error\n$pila');
      if (_cerrado) return;
      if (error case PostgrestException(code: '42501')) cambioElPermiso.value++;
      _siguiente = Timer(const Duration(seconds: 30), _revisar);
    } finally {
      _enCurso = false;
      if (_otraVez) unawaited(_revisar());
    }
  }

  /// Así, la primera cotización sin señal ya tiene folio.
  Future<void> _apartarSiguiente() async {
    final clave = claveDeBorrador();
    bool libre() => !_cerrado && quienPide == _usuario && capturando.value == 0;
    final texto = await _equipo.getItem(key: clave);
    if (!libre()) return;
    final cotizacion = texto == null
        ? Cotizacion()
        : Cotizacion.deBorrador(jsonDecode(texto) as Map<String, dynamic>);
    if (cotizacion.folio != null || cotizacion.enviada) return;
    final antes = texto ?? jsonEncode(cotizacion.borrador());
    // La clave se guarda antes: cerrar la app no gasta otro.
    if (texto == null) await _equipo.setItem(key: clave, value: antes);
    final folio = await apartarFolio(cotizacion.clave);
    // Mientras llegaba, quizá se capturó o se generó algo: ya es otro borrador.
    if (folio == null || await _equipo.getItem(key: clave) != antes) return;
    if (!libre()) return;
    cotizacion.folio = folio;
    await _equipo.setItem(key: clave, value: jsonEncode(cotizacion.borrador()));
  }
}

/// Al salir, lo que estaba a medias también lleva cliente y precios: pregunta y lo borra, pero
/// conserva el folio apartado. Falso si prefirió quedarse.
Future<bool> olvidarBorrador(BuildContext context) async {
  final clave = claveDeBorrador();
  final texto = await _equipo.getItem(key: clave);
  if (texto == null) return true;
  final vacia = Cotizacion();
  try {
    final anterior = Cotizacion.deBorrador(
      jsonDecode(texto) as Map<String, dynamic>,
    );
    if (anterior.vacia) return true;
    vacia
      ..clave = anterior.clave
      ..folio = anterior.folio;
  } catch (error, pila) {
    debugPrint(
      'Borrador: $error\n$pila',
    ); // No se puede leer: también se borra.
  }
  if (!context.mounted) return false;
  final si = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Cotización sin terminar'),
      content: const Text('Si sales, se borra de este celular.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Salir'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Quedarme'),
        ),
      ],
    ),
  );
  if (si != true) return false;
  await _equipo.setItem(key: clave, value: jsonEncode(vacia.borrador()));
  return true;
}

/// La que la base no aceptó vuelve a la captura. Regresa por qué no se puede, o nulo si ya está ahí.
Future<String?> corregirEnvio(Copia copia, Envio envio) async {
  final clave = claveDeBorrador();
  final texto = await _equipo.getItem(key: clave);
  if (texto != null) {
    try {
      final actual = Cotizacion.deBorrador(
        jsonDecode(texto) as Map<String, dynamic>,
      );
      if (!actual.vacia && actual.clave != envio.clave) {
        return 'Termina primero la cotización que tienes a medias.';
      }
    } catch (error) {
      debugPrint('Borrador: $error'); // No se puede leer: se reemplaza.
    }
  }
  final porCorregir = Cotizacion.porCorregir(envio.clave, envio.datos);
  await _equipo.setItem(key: clave, value: jsonEncode(porCorregir.borrador()));
  return await copia.retirar(envio)
      ? null
      : 'Se está enviando. Espera un momento.';
}
