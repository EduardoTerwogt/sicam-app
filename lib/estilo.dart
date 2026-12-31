import 'package:material_ui/material_ui.dart';

/// Colores y medidas de la guía de pantallas.
const verde = Color(0xFF054755);
const texto = Color(0xFF1B2529);
const textoSuave = Color(0xFF5C6870);
const fondo = Color(0xFFF7F9F9);
const linea = Color(0xFFEDF0F2);
const rojo = Color(0xFFA3271F);
const rojoClaro = Color(0xFFFCF0EF);
const grisClaro = Color(0xFFF1F5F6);
const ambar = Color(0xFF7F4C00);
const ambarClaro = Color(0xFFFDF5E6);

/// Desde este ancho hay lugar para tablas y para el detalle junto a la lista.
const anchoDeEscritorio = 1000.0;

final _esquinas = RoundedRectangleBorder(
  borderRadius: BorderRadius.circular(12),
);

OutlineInputBorder _borde(Color color) => OutlineInputBorder(
  borderRadius: BorderRadius.circular(12),
  borderSide: BorderSide(color: color),
);

// Un botón no hereda la letra del tema.
const _textoBoton = TextStyle(
  fontFamily: 'Roboto',
  fontSize: 15,
  fontWeight: FontWeight.w500,
);

final estilo = ThemeData(
  fontFamily: 'Roboto',
  // En escritorio los botones también miden 48.
  visualDensity: VisualDensity.standard,
  scaffoldBackgroundColor: fondo,
  colorScheme: ColorScheme.fromSeed(
    seedColor: verde,
    primary: verde,
    onSurface: texto,
    onSurfaceVariant: textoSuave,
    surface: Colors.white,
    error: rojo,
  ),
  textTheme: const TextTheme(
    titleLarge: TextStyle(fontSize: 18, fontWeight: FontWeight.w500),
    bodyLarge: TextStyle(fontSize: 15),
    bodyMedium: TextStyle(fontSize: 15),
    bodySmall: TextStyle(fontSize: 13, color: textoSuave),
  ),
  appBarTheme: const AppBarTheme(
    toolbarHeight: 60,
    centerTitle: false,
    backgroundColor: Colors.white,
    surfaceTintColor: Colors.transparent,
    shape: Border(bottom: BorderSide(color: linea)),
  ),
  cardTheme: CardThemeData(
    color: Colors.white,
    elevation: 0,
    margin: EdgeInsets.zero,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
      side: const BorderSide(color: linea),
    ),
  ),
  navigationBarTheme: NavigationBarThemeData(
    height: 64,
    backgroundColor: Colors.white,
    indicatorColor: const Color(0xFFDCEBEE),
    labelTextStyle: WidgetStateProperty.resolveWith(
      (estados) => estados.contains(WidgetState.selected)
          ? const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w500,
              color: verde,
            )
          : const TextStyle(fontSize: 12, color: textoSuave),
    ),
  ),
  // Verde para avanzar.
  filledButtonTheme: FilledButtonThemeData(
    style: FilledButton.styleFrom(
      minimumSize: const Size(0, 48),
      shape: _esquinas,
      textStyle: _textoBoton,
    ),
  ),
  // Gris claro para lo secundario.
  textButtonTheme: TextButtonThemeData(
    style: TextButton.styleFrom(
      minimumSize: const Size(0, 48),
      backgroundColor: grisClaro,
      shape: _esquinas,
      textStyle: _textoBoton,
    ),
  ),
  inputDecorationTheme: InputDecorationTheme(
    filled: true,
    fillColor: Colors.white,
    constraints: const BoxConstraints(minHeight: 48),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
    enabledBorder: _borde(const Color(0xFFD9E0E3)),
    focusedBorder: _borde(verde),
    errorBorder: _borde(rojo),
    focusedErrorBorder: _borde(rojo),
  ),
);

/// Para acciones discretas, como "Editar".
final botonSinFondo = TextButton.styleFrom(backgroundColor: Colors.transparent);

/// Rojo claro para cancelar.
final botonDeCancelar = TextButton.styleFrom(
  backgroundColor: rojoClaro,
  foregroundColor: rojo,
);

class Logo extends StatelessWidget {
  const Logo(this.lado, {super.key});

  final double lado;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/logo_sicam.png',
    width: lado,
    height: lado,
    cacheWidth: 448, // El original mide 5235 y ocuparía 52 MB de memoria.
    semanticLabel: 'SICAM',
  );
}
