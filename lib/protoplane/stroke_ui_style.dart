import 'dart:ui';

class StrokeUiStyle {
  Color pencilColor = const Color(0xffff9b32);
  double pencilThickness = 6, pencilGlow = .5, pencilGlowRadius = 4;

  double reticleSize = 18, reticleStroke = 3.5, reticleOpacity = 1;
  double shadowOpacity = .8, shadowBlur = 3, shadowOffset = 2;
  Color reticleColor = const Color(0xffffffff);
  double pipRadius = 5, pipBorder = 2.5, pipOpacity = 1;
  Color pipColor = const Color(0xff333333),
      pipOutline = const Color(0xffece8dd);

  Map<String, dynamic> toJson() => {
    'pencilColor': pencilColor.toARGB32(),
    'pencilThickness': pencilThickness,
    'pencilGlow': pencilGlow,
    'pencilGlowRadius': pencilGlowRadius,
    'reticleSize': reticleSize,
    'reticleStroke': reticleStroke,
    'reticleOpacity': reticleOpacity,
    'reticleColor': reticleColor.toARGB32(),
    'shadowOpacity': shadowOpacity,
    'shadowBlur': shadowBlur,
    'shadowOffset': shadowOffset,
    'pipRadius': pipRadius,
    'pipBorder': pipBorder,
    'pipOpacity': pipOpacity,
    'pipColor': pipColor.toARGB32(),
    'pipOutline': pipOutline.toARGB32(),
  };

  void load(dynamic value) {
    if (value != null && value is! Map) {
      throw const FormatException('Invalid stroke UI style');
    }
    final json = value as Map? ?? const {};
    double number(String key, double fallback, double min, double max) {
      final v = json[key] ?? fallback;
      if (v is! num || !v.isFinite || v < min || v > max) {
        throw FormatException('Invalid $key');
      }
      return v.toDouble();
    }

    Color color(String key, Color fallback) {
      final v = json[key] ?? fallback.toARGB32();
      if (v is! int || v < 0xff000000 || v > 0xffffffff) {
        throw FormatException('Invalid $key');
      }
      return Color(v);
    }

    pencilColor = color('pencilColor', const Color(0xffff9b32));
    pencilThickness = number('pencilThickness', 6, 1, 20);
    pencilGlow = number('pencilGlow', .5, 0, 1);
    pencilGlowRadius = number('pencilGlowRadius', 4, 0, 20);
    reticleSize = number('reticleSize', 18, 8, 48);
    reticleStroke = number('reticleStroke', 3.5, 1, 8);
    reticleOpacity = number('reticleOpacity', 1, .1, 1);
    reticleColor = color('reticleColor', const Color(0xffffffff));
    shadowOpacity = number('shadowOpacity', .8, 0, 1);
    shadowBlur = number('shadowBlur', 3, 0, 12);
    shadowOffset = number('shadowOffset', 2, 0, 8);
    pipRadius = number('pipRadius', 5, 2, 12);
    pipBorder = number('pipBorder', 2.5, 0, 5);
    pipOpacity = number('pipOpacity', 1, 0, 1);
    pipColor = color('pipColor', const Color(0xff333333));
    pipOutline = color('pipOutline', const Color(0xffece8dd));
  }

  void paintPencilLine(Canvas canvas, Offset a, Offset b, {Color? color}) {
    final ink = color ?? pencilColor;
    if (pencilGlow > 0 && pencilGlowRadius > 0) {
      canvas.drawLine(
        a,
        b,
        Paint()
          ..color = ink.withValues(alpha: pencilGlow)
          ..strokeWidth = pencilThickness + pencilGlowRadius * 1.75
          ..strokeCap = StrokeCap.round
          ..maskFilter = MaskFilter.blur(BlurStyle.normal, pencilGlowRadius),
      );
    }
    canvas.drawLine(
      a,
      b,
      Paint()
        ..color = ink
        ..strokeWidth = pencilThickness
        ..strokeCap = StrokeCap.round,
    );
  }

  void paintPip(
    Canvas canvas,
    Offset at, {
    double opacity = 1,
    Color? selectedColor,
  }) {
    final radius = pipRadius * (selectedColor == null ? 1 : 1.3);
    final alpha = opacity * pipOpacity;
    canvas.drawCircle(
      at,
      radius,
      Paint()..color = pipOutline.withValues(alpha: alpha),
    );
    canvas.drawCircle(
      at,
      (radius - pipBorder).clamp(.5, radius),
      Paint()..color = (selectedColor ?? pipColor).withValues(alpha: alpha),
    );
  }
}
