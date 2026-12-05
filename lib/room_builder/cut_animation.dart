import 'package:flutter/animation.dart';
import 'package:vector_math/vector_math_64.dart';
import '../geometry/geometry.dart' show MaterialModel;
import '../protoplane/meshes.dart' show regionGeometry;
import '../rendering/mesh.dart';
import '../rendering/scene/planar_texture.dart';
import 'cut_effect.dart';
import 'presentation.dart' show roomSurfaceDepth;

/// World-space source geometry stays immutable throughout the effect. Both
/// renderers apply the same pivot transform; GPU uploads happen only once.
class CutPieceMesh extends Mesh {
  CutPieceMesh({
    required super.id,
    required super.geometry,
    required super.material,
    required this.pivot,
    required this.normal,
    required this.direction,
    required this.style,
    super.planarTexture,
    super.textureUp,
  }) : super(name: 'Cut piece', castsShadow: false, shadeEdges: true);

  final Vector3 pivot, normal, direction;
  final CutEffectStyle style;
  double twist = 0;

  void update(double progress) {
    final t = progress.clamp(0.0, 1.0);
    final burst = Curves.easeOutCubic.transform(t);
    setPosition(switch (style) {
      CutEffectStyle.fadeStatic => Vector3.zero(),
      CutEffectStyle.fadeFall => Vector3(0, -.4 * t * t, 0),
      CutEffectStyle.pop => direction * (.24 * burst),
    });
    twist = style == CutEffectStyle.pop ? .18 * burst : 0;
    material = MaterialModel(
      color: material.color,
      opacity: 1 - Curves.easeIn.transform(t),
      doubleSided: true,
      strokeEdges: false,
    );
  }

  @override
  Matrix4 get transformMatrix => Matrix4.identity()
    ..translateByVector3(position + pivot)
    ..rotate(normal, twist)
    ..translateByVector3(-pivot);
}

class RoomCutAnimations {
  RoomCutAnimations({required this.vsync, required this.onChanged});
  final TickerProvider vsync;
  final VoidCallback onChanged;
  final _entries = <String, (AnimationController, List<CutPieceMesh>)>{};
  Iterable<CutPieceMesh> get meshes => _entries.values.expand((e) => e.$2);

  void play(
    RoomCut cut, {
    required CutEffectSettings settings,
    required Vector3 eye,
    required Color color,
    required PlanarTexture? texture,
    required bool reducedMotion,
  }) {
    final duration = settings.durationMs(settings.style);
    if (reducedMotion || duration == 0 || cut.regions.isEmpty) return;
    _entries.remove(cut.markId)?.$1.dispose();
    final bounds = cut.regions
        .map((r) => r.bounds)
        .reduce((a, b) => a.expandToInclude(b));
    final frame = cut.surface.frame;
    final pivot = frame.point(bounds.center, roomSurfaceDepth / 2);
    final normal = frame.normal.normalized();
    final direction = normal * ((eye - pivot).dot(normal) >= 0 ? 1 : -1);
    final pieces = [
      for (final (index, region) in cut.regions.indexed)
        CutPieceMesh(
          id: '@cut/${cut.markId}/$index',
          geometry: regionGeometry(
            '@cut/${cut.markId}/$index',
            frame,
            region,
            roomSurfaceDepth,
          ),
          material: MaterialModel(
            color: color,
            doubleSided: true,
            strokeEdges: false,
          ),
          pivot: pivot,
          normal: normal,
          direction: direction,
          style: settings.style,
          planarTexture: texture,
          textureUp: frame.u,
        ),
    ];
    final animation = AnimationController(
      vsync: vsync,
      duration: Duration(milliseconds: duration),
    );
    _entries[cut.markId] = (animation, pieces);
    animation.addListener(() {
      for (final piece in pieces) {
        piece.update(animation.value);
      }
      onChanged();
    });
    animation.addStatusListener((status) {
      if (status != AnimationStatus.completed) return;
      _entries.remove(cut.markId);
      animation.dispose();
      onChanged();
    });
    animation.forward();
    onChanged();
  }

  /// Undo/clear/deletion must not leave scraps floating over restored geometry.
  void retain(Set<String> markIds) {
    for (final id in _entries.keys.toList()) {
      if (!markIds.contains(id)) _entries.remove(id)!.$1.dispose();
    }
  }

  void dispose() {
    for (final entry in _entries.values) {
      entry.$1.dispose();
    }
    _entries.clear();
  }
}
