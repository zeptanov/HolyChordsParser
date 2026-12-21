import 'package:flutter/material.dart';

/// Монохромная палитра: чёрный, серый, белый. Ничего лишнего.
class StrofyColors {
  const StrofyColors({
    required this.brightness,
    required this.canvas,
    required this.surface,
    required this.line,
    required this.ink,
    required this.inkSoft,
    required this.inkFaint,
    required this.onInk,
    required this.hover,
  });

  final Brightness brightness;
  final Color canvas;
  final Color surface;
  final Color line;
  final Color ink;
  final Color inkSoft;
  final Color inkFaint;
  final Color onInk;
  final Color hover;

  bool get isDark => brightness == Brightness.dark;

  static const light = StrofyColors(
    brightness: Brightness.light,
    canvas: Color(0xFFFFFFFF),
    surface: Color(0xFFF5F5F5),
    line: Color(0xFFE2E2E2),
    ink: Color(0xFF111111),
    inkSoft: Color(0xFF5A5A5A),
    inkFaint: Color(0xFF9A9A9A),
    onInk: Color(0xFFFFFFFF),
    hover: Color(0xFFEFEFEF),
  );

  static const dark = StrofyColors(
    brightness: Brightness.dark,
    canvas: Color(0xFF0D0D0D),
    surface: Color(0xFF171717),
    line: Color(0xFF2A2A2A),
    ink: Color(0xFFF2F2F2),
    inkSoft: Color(0xFFA8A8A8),
    inkFaint: Color(0xFF6E6E6E),
    onInk: Color(0xFF0D0D0D),
    hover: Color(0xFF1F1F1F),
  );
}

/// Типографика: один гротеск и один моно для технических деталей.
class StrofyType {
  StrofyType._();

  static const _sans = 'GolosText';
  static const _mono = 'JetBrainsMono';

  static TextStyle sans({
    double size = 14,
    int weight = 400,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: _sans,
      fontVariations: [FontVariation('wght', weight.toDouble())],
      fontWeight: _fw(weight),
      fontSize: size,
      height: height,
      letterSpacing: letterSpacing,
      color: color,
    );
  }

  static TextStyle mono({
    double size = 12,
    int weight = 400,
    Color? color,
    double? height,
    double? letterSpacing,
  }) {
    return TextStyle(
      fontFamily: _mono,
      fontVariations: [FontVariation('wght', weight.toDouble())],
      fontWeight: _fw(weight),
      fontSize: size,
      height: height,
      letterSpacing: letterSpacing,
      color: color,
    );
  }

  static FontWeight _fw(int w) {
    final idx = (w ~/ 100).clamp(1, 9);
    return FontWeight.values[idx - 1];
  }
}

class StrofyShapes {
  StrofyShapes._();
  static const radius = 10.0;
  static const radiusSmall = 8.0;
}
