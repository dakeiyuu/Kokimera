import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Paleta 2000-2010: plastico plateado, azul acero, acentos chicle y lima.
class OsdColors {
  OsdColors._();

  // Carcasa / botones
  static const Color plastic = Color(0xFFD4D0C8);
  static const Color steelBlue = Color(0xFF3A6EA5);
  static const Color bubblegum = Color(0xFFFF69B4);
  static const Color lime = Color(0xFFA4C639);

  // Biseles estilo Windows XP / Win9x
  static const Color bevelLight = Color(0xFFFFFFFF);
  static const Color bevelMid = Color(0xFF808080);
  static const Color bevelDark = Color(0xFF404040);

  // OSD
  static const Color osdWhite = Color(0xFFFFFFFF);
  static const Color osdBlack = Color(0xFF000000);
  static const Color recRed = Color(0xFFFF1A1A);

  // Colores para texto personalizado (Fase 5)
  static const Color camcorderYellow = Color(0xFFFFE600);
  static const Color pastelPink = Color(0xFFFFB6D9);
  static const Color cyan = Color(0xFF00FFFF);
  static const Color neonGreen = Color(0xFF39FF14);

  static const List<Color> titlePalette = [
    osdWhite,
    camcorderYellow,
    pastelPink,
    bubblegum,
    cyan,
    neonGreen,
  ];
}

/// Fuentes bitmap/OSD disponibles.
enum OsdFont { vt323, pressStart2P, silkscreen, courierPrime }

class OsdText {
  OsdText._();

  /// Estilo OSD con sombra dura (offset 1.5, blur 0) para leerse sobre
  /// cualquier fondo. Con [outline] = true agrega contorno de 4 lados.
  static TextStyle style({
    OsdFont font = OsdFont.vt323,
    double size = 22,
    Color color = OsdColors.osdWhite,
    Color shadowColor = OsdColors.osdBlack,
    bool outline = false,
    double letterSpacing = 1.0,
  }) {
    final shadows = <Shadow>[
      Shadow(color: shadowColor, offset: const Offset(1.5, 1.5), blurRadius: 0),
      if (outline) ...[
        Shadow(color: shadowColor, offset: const Offset(-1, -1), blurRadius: 0),
        Shadow(color: shadowColor, offset: const Offset(1, -1), blurRadius: 0),
        Shadow(color: shadowColor, offset: const Offset(-1, 1), blurRadius: 0),
      ],
    ];

    final base = TextStyle(
      fontSize: size,
      color: color,
      height: 1.0,
      letterSpacing: letterSpacing,
      shadows: shadows,
    );

    switch (font) {
      case OsdFont.vt323:
        return GoogleFonts.vt323(textStyle: base);
      case OsdFont.pressStart2P:
        return GoogleFonts.pressStart2p(textStyle: base);
      case OsdFont.silkscreen:
        return GoogleFonts.silkscreen(textStyle: base);
      case OsdFont.courierPrime:
        return GoogleFonts.courierPrime(textStyle: base);
    }
  }

  /// Texto para botones fisicos (sin sombra blanca, oscuro sobre plastico).
  static TextStyle button({double size = 18, Color color = OsdColors.osdBlack}) {
    return GoogleFonts.vt323(
      fontSize: size,
      color: color,
      height: 1.0,
      letterSpacing: 1,
    );
  }
}

/// Decoraciones de boton fisico: bisel de 2px + sombra dura, sin redondeo.
class OsdBevel {
  OsdBevel._();

  static BoxDecoration raised({Color face = OsdColors.plastic}) {
    return BoxDecoration(
      color: face,
      border: const Border(
        top: BorderSide(color: OsdColors.bevelLight, width: 2),
        left: BorderSide(color: OsdColors.bevelLight, width: 2),
        right: BorderSide(color: OsdColors.bevelDark, width: 2),
        bottom: BorderSide(color: OsdColors.bevelDark, width: 2),
      ),
      boxShadow: const [
        BoxShadow(color: Colors.black, offset: Offset(2, 2), blurRadius: 0),
      ],
    );
  }

  static BoxDecoration pressed({Color face = OsdColors.plastic}) {
    return BoxDecoration(
      color: face,
      border: const Border(
        top: BorderSide(color: OsdColors.bevelDark, width: 2),
        left: BorderSide(color: OsdColors.bevelDark, width: 2),
        right: BorderSide(color: OsdColors.bevelLight, width: 2),
        bottom: BorderSide(color: OsdColors.bevelLight, width: 2),
      ),
    );
  }

  /// Pantallita tipo LCD / panel hundido.
  static BoxDecoration inset({Color face = const Color(0xFF1B1B1B)}) {
    return pressed(face: face);
  }
}

/// Thumb cuadrado biselado para sliders (dial de linterna, texto, etc.).
class _SquareBevelThumb extends SliderComponentShape {
  const _SquareBevelThumb();

  static const double _size = 16;

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) =>
      const Size(_size, _size);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final rect = Rect.fromCenter(center: center, width: _size, height: _size);

    canvas.drawRect(rect.shift(const Offset(2, 2)), Paint()..color = Colors.black);
    canvas.drawRect(rect, Paint()..color = OsdColors.plastic);

    final light = Paint()
      ..color = OsdColors.bevelLight
      ..strokeWidth = 2;
    final dark = Paint()
      ..color = OsdColors.bevelDark
      ..strokeWidth = 2;

    canvas.drawLine(rect.topLeft, rect.topRight, light);
    canvas.drawLine(rect.topLeft, rect.bottomLeft, light);
    canvas.drawLine(rect.topRight, rect.bottomRight, dark);
    canvas.drawLine(rect.bottomLeft, rect.bottomRight, dark);
  }
}

class OsdTheme {
  OsdTheme._();

  static ThemeData get theme {
    final textTheme = GoogleFonts.vt323TextTheme(
      ThemeData.dark().textTheme,
    ).apply(bodyColor: OsdColors.osdWhite, displayColor: OsdColors.osdWhite);

    return ThemeData(
      useMaterial3: false,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: Colors.black,
      colorScheme: const ColorScheme.dark(
        primary: OsdColors.steelBlue,
        secondary: OsdColors.bubblegum,
        surface: OsdColors.plastic,
        onPrimary: Colors.white,
        onSurface: Colors.black,
      ),
      textTheme: textTheme,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      splashColor: Colors.transparent,
      sliderTheme: const SliderThemeData(
        trackHeight: 6,
        activeTrackColor: OsdColors.steelBlue,
        inactiveTrackColor: OsdColors.bevelMid,
        thumbShape: _SquareBevelThumb(),
        overlayShape: RoundSliderOverlayShape(overlayRadius: 0),
        trackShape: RectangularSliderTrackShape(),
      ),
      dialogTheme: const DialogThemeData(
        backgroundColor: OsdColors.plastic,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.zero),
      ),
    );
  }
}