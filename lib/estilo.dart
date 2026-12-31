import 'package:material_ui/material_ui.dart';

/// Colores y medidas de la guía de pantallas.
const verde = Color(0xFF054755);
const texto = Color(0xFF14212B);
const textoSuave = Color(0xFF566372);
const acento = Color(0xFF0A7488);
const fondo = Color(0xFFF6F8FA);
const linea = Color(0xFFE2E7EC);
const rojo = Color(0xFFC4231B);
const rojoClaro = Color(0xFFFFE3E1);
const grisClaro = Color(0xFFEFF3F7);
const riel = Color(0xFFE4EAF0);
const elegido = Color(0xFFE3F4F7);

/// Los renglones pares: de los productos y, más claro, de las listas de folios.
const renglonPar = Color(0xFFEDF6F9);
const folioPar = Color(0xFFF6FAFC);
const alPasar = Color(0xFFDFF0F4);
const abierto = Color(0xFFCBE8EE);
const morado = Color(0xFF5B3BD1);
const verdeListo = Color(0xFF0B7038);
const ambar = Color(0xFF7D4A00);
const ambarClaro = Color(0xFFFFEBB5);
const listo = Color(0xFF1E9E54);

const _verdeClaro = Color(0xFFDCF1F5);

/// Desde este ancho de ventana se ve la versión de escritorio.
const anchoDeEscritorio = 1000.0;

bool enEscritorio(BuildContext context) =>
    MediaQuery.sizeOf(context).width >= anchoDeEscritorio;

/// Envuelve la app: la letra y los controles son los de escritorio o los del celular según
/// el espacio que haya, también si la ventana cambia de tamaño.
Widget conMedidas(BuildContext context, Widget? app) => LayoutBuilder(
  builder: (context, espacio) {
    final medidas = MediaQuery.of(context).copyWith(size: espacio.biggest);
    return MediaQuery(
      data: medidas,
      child: Theme(
        data: medidas.size.width >= anchoDeEscritorio
            ? estiloDeEscritorio
            : estiloDeCelular,
        child: app!,
      ),
    );
  },
);

/// Solo hay dos grosores: este y el normal.
const negrita = TextStyle(fontWeight: FontWeight.w600);

const numeros = TextStyle(fontFeatures: [FontFeature.tabularFigures()]);

/// El importe más importante de una pantalla.
TextStyle estiloTotal(BuildContext context) =>
    Theme.of(context).textTheme.headlineSmall!
        .merge(numeros)
        .copyWith(color: verde);

/// La de sus tarjetas.
const curvaDeEscritorio = 14.0;

final estiloDeEscritorio = _estilo(
  letra: (chica: 12, normal: 13, media: 15, grande: 20),
  renglon: (chico: 16, normal: 18, medio: 20, grande: 28),
  alto: 32,
  boton: 36,
  lista: 36,
  curva: 9,
  curvaDeTarjeta: curvaDeEscritorio,
  barra: 52,
  tituloGrande: true,
  margen: 16,
);

final estiloDeCelular = _estilo(
  letra: (chica: 13, normal: 16, media: 18, grande: 24),
  renglon: (chico: 18, normal: 22, medio: 24, grande: 32),
  alto: 48,
  boton: 48,
  lista: 52,
  curva: 12,
  curvaDeTarjeta: 14,
  barra: 60,
  tituloGrande: false,
  margen: 16,
);

ThemeData _estilo({
  required ({double chica, double normal, double media, double grande}) letra,
  required ({double chico, double normal, double medio, double grande}) renglon,
  required double alto,
  required double boton,
  required double lista,
  required double curva,
  required double curvaDeTarjeta,
  required double barra,
  required bool tituloGrande,
  required double margen,
}) {
  TextStyle de(double tamano, double alto, {bool fuerte = false}) => TextStyle(
    fontFamily: 'Inter',
    fontSize: tamano,
    height: alto / tamano,
    letterSpacing: 0,
    color: texto,
    fontWeight: fuerte ? FontWeight.w600 : FontWeight.w400,
  );
  final chica = de(letra.chica, renglon.chico).copyWith(color: textoSuave);
  final normal = de(letra.normal, renglon.normal);
  final media = de(letra.media, renglon.medio, fuerte: true);
  final grande = de(
    letra.grande,
    renglon.grande,
    fuerte: true,
  ).copyWith(letterSpacing: -0.015 * letra.grande);
  final fuerte = normal.merge(negrita);
  final esquinas = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(curva),
  );
  final minimo = Size(0, boton);
  OutlineInputBorder borde(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(curva),
    borderSide: BorderSide(color: color),
  );
  return ThemeData(
    fontFamily: 'Inter',
    // En escritorio los botones miden lo mismo en todos los sistemas.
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
    textTheme: TextTheme(
      headlineSmall: grande,
      titleLarge: media,
      titleMedium: media,
      bodyLarge: normal,
      bodyMedium: normal,
      bodySmall: chica,
      labelLarge: fuerte,
    ),
    appBarTheme: AppBarTheme(
      toolbarHeight: barra,
      centerTitle: false,
      backgroundColor: Colors.white,
      surfaceTintColor: Colors.transparent,
      titleTextStyle: tituloGrande ? grande : media,
      shape: const Border(bottom: BorderSide(color: linea)),
    ),
    cardTheme: CardThemeData(
      color: Colors.white,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(curvaDeTarjeta),
        side: const BorderSide(color: linea),
      ),
    ),
    dialogTheme: DialogThemeData(titleTextStyle: media),
    dividerTheme: const DividerThemeData(color: linea, thickness: 1, space: 1),
    listTileTheme: ListTileThemeData(
      titleTextStyle: normal,
      subtitleTextStyle: chica,
      leadingAndTrailingTextStyle: chica,
      selectedColor: texto,
      selectedTileColor: elegido,
      minTileHeight: lista,
      contentPadding: EdgeInsets.symmetric(horizontal: margen),
    ),
    // Verde para avanzar.
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        minimumSize: minimo,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        shape: esquinas,
        textStyle: fuerte,
      ),
    ),
    // Verde claro para lo secundario.
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        minimumSize: minimo,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        backgroundColor: _verdeClaro,
        shape: esquinas,
        textStyle: fuerte,
      ),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: texto,
      actionTextColor: const Color(0xFF7FE0F0),
      contentTextStyle: normal.copyWith(color: Colors.white),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll(Colors.white),
      // Con un ícono, aunque no se vea, el círculo mide lo mismo apagado.
      thumbIcon: const WidgetStatePropertyAll(
        Icon(Icons.circle, color: Colors.white),
      ),
      trackOutlineColor: const WidgetStatePropertyAll(Colors.transparent),
      trackColor: WidgetStateProperty.resolveWith(
        (estados) => estados.contains(WidgetState.selected)
            ? listo
            : const Color(0xFFC3CDD6),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: Color(0xFF0E93A8),
      linearTrackColor: riel,
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: WidgetStateColor.resolveWith(
        (estados) => estados.contains(WidgetState.error)
            ? const Color(0xFFFFF3F2)
            : estados.contains(WidgetState.focused)
            ? Colors.white
            : grisClaro,
      ),
      hintStyle: normal.copyWith(color: textoSuave),
      isDense: true,
      constraints: BoxConstraints(minHeight: alto),
      prefixIconConstraints: BoxConstraints(minWidth: 40, minHeight: alto),
      suffixIconConstraints: BoxConstraints(minWidth: 40, minHeight: alto),
      contentPadding: EdgeInsets.symmetric(
        horizontal: 12,
        vertical: (alto - renglon.normal) / 2,
      ),
      enabledBorder: borde(Colors.transparent),
      focusedBorder: borde(acento),
      errorBorder: borde(rojo),
      focusedErrorBorder: borde(rojo),
    ),
  );
}

/// Campos más bajos, donde se ve mucho a la vez en escritorio.
class CamposBajos extends StatelessWidget {
  const CamposBajos({super.key, this.enHoja = false, required this.child});

  /// En una celda: 22 de alto y sin fondo mientras no se escribe.
  final bool enHoja;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final tema = Theme.of(context);
    final alto = enHoja ? 22.0 : 26.0;
    return Theme(
      data: tema.copyWith(
        inputDecorationTheme: tema.inputDecorationTheme.copyWith(
          constraints: BoxConstraints(minHeight: alto),
          prefixIconConstraints: BoxConstraints(minWidth: 32, minHeight: alto),
          contentPadding: EdgeInsets.symmetric(
            horizontal: enHoja ? 6 : 10,
            vertical: (alto - 18) / 2,
          ),
          fillColor: enHoja
              ? WidgetStateColor.resolveWith(
                  (estados) => estados.contains(WidgetState.focused)
                      ? Colors.white
                      : Colors.transparent,
                )
              : null,
        ),
      ),
      child: child,
    );
  }
}

/// De un renglón con botones a la derecha, que ya traen su espacio.
const margenConBoton = EdgeInsets.only(left: 16, right: 4);

/// Para acciones discretas, como "Editar".
final botonSinFondo = TextButton.styleFrom(
  backgroundColor: Colors.transparent,
  foregroundColor: acento,
);

/// Rojo claro para cancelar.
final botonDeCancelar = TextButton.styleFrom(
  backgroundColor: rojoClaro,
  foregroundColor: rojo,
);

class Logo extends StatelessWidget {
  const Logo(this.ancho, {super.key});

  final double ancho;

  @override
  Widget build(BuildContext context) => Image.asset(
    'assets/logo_sicam.png',
    width: ancho,
    cacheWidth: 448, // El original mide 5235 y ocuparía 52 MB de memoria.
    semanticLabel: 'SICAM',
  );
}
