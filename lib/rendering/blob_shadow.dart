import 'dart:ui';

/// A soft ellipse evaluated on existing receiver geometry, never a blur pass.
class BlobShadow {
  const BlobShadow({
    required this.center,
    required this.radius,
    this.blur = .7,
  });
  final Offset center;
  final Size radius;
  final double blur;
}

/// Session-only controls, independent of the directional light.
class BlobShadowSettings {
  const BlobShadowSettings({
    this.enabled = true,
    this.blur = .7,
    this.direction = 45,
    this.offset = .06,
    this.size = 1.3,
  });
  final bool enabled;
  final double blur, direction, offset, size;
  BlobShadowSettings copyWith({
    bool? enabled,
    double? blur,
    double? direction,
    double? offset,
    double? size,
  }) => BlobShadowSettings(
    enabled: enabled ?? this.enabled,
    blur: blur?.isFinite == true ? blur!.clamp(0, 1) : this.blur,
    direction: direction?.isFinite == true
        ? direction!.clamp(-180, 180)
        : this.direction,
    offset: offset?.isFinite == true ? offset!.clamp(0, 1) : this.offset,
    size: size?.isFinite == true ? size!.clamp(.5, 3) : this.size,
  );
}
