import 'dart:math' as math;
import 'dart:ui';

/// Presentation only: never serialized into a world or applied to CPU picking.
class RetroRenderSettings {
  const RetroRenderSettings({
    this.pixelation = false,
    this.pixelSize = 3,
    this.smoothing = true,
    this.coarseTextures = false,
    this.texelStep = 2,
    this.reducedColors = false,
    this.colorBits = 5,
    this.dithering = false,
    this.ditherStrength = .5,
    this.vertexSnapping = false,
    this.snapStrength = .5,
    this.textureWobble = false,
    this.wobbleStrength = .5,
  });

  static const preset = RetroRenderSettings(
    pixelation: true,
    smoothing: false,
    coarseTextures: true,
    reducedColors: true,
    dithering: true,
    vertexSnapping: true,
    textureWobble: true,
  );
  final bool pixelation,
      smoothing,
      coarseTextures,
      reducedColors,
      dithering,
      vertexSnapping,
      textureWobble;
  final int pixelSize, texelStep, colorBits;
  final double ditherStrength, snapStrength, wobbleStrength;
  bool get materialEffects =>
      coarseTextures ||
      reducedColors ||
      dithering ||
      vertexSnapping ||
      textureWobble;

  int pixelBlock(double dpr) => math.max(1, (pixelSize * dpr).round());
  double renderScale(double dpr) => pixelation ? 1 / pixelBlock(dpr) : 1;
  Size renderSize(Size viewport, double dpr) => Size(
    math.max(1, (viewport.width * dpr * renderScale(dpr)).ceil()).toDouble(),
    math.max(1, (viewport.height * dpr * renderScale(dpr)).ceil()).toDouble(),
  );

  RetroRenderSettings copyWith({
    bool? pixelation,
    int? pixelSize,
    bool? smoothing,
    bool? coarseTextures,
    int? texelStep,
    bool? reducedColors,
    int? colorBits,
    bool? dithering,
    double? ditherStrength,
    bool? vertexSnapping,
    double? snapStrength,
    bool? textureWobble,
    double? wobbleStrength,
  }) => RetroRenderSettings(
    pixelation: pixelation ?? this.pixelation,
    pixelSize: [2, 3, 4, 6].contains(pixelSize) ? pixelSize! : this.pixelSize,
    smoothing: smoothing ?? this.smoothing,
    coarseTextures: coarseTextures ?? this.coarseTextures,
    texelStep: [1, 2, 4, 8].contains(texelStep) ? texelStep! : this.texelStep,
    reducedColors: reducedColors ?? this.reducedColors,
    colorBits: [4, 5, 6].contains(colorBits) ? colorBits! : this.colorBits,
    dithering: dithering ?? this.dithering,
    ditherStrength: _bounded(ditherStrength, this.ditherStrength, 1),
    vertexSnapping: vertexSnapping ?? this.vertexSnapping,
    snapStrength: _bounded(snapStrength, this.snapStrength, 1),
    textureWobble: textureWobble ?? this.textureWobble,
    wobbleStrength: _bounded(wobbleStrength, this.wobbleStrength, 2),
  );

  static double _bounded(double? value, double previous, double max) =>
      value != null && value.isFinite ? value.clamp(0, max) : previous;
}
