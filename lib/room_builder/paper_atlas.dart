import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import '../landscape/color_texture_catalog.dart';
import '../rendering/scene/planar_texture.dart';
import 'model.dart';

/// Four neutral paper swatches share one GPU image (520×520, about 1 MiB).
/// Only initialization rasterizes; geometry, camera, color and cuts reuse it.
class RoomPaperAtlas {
  static const tileSize = 256, gutter = 2, stride = tileSize + gutter * 2;
  final atlas = PlanarTextureAtlas();
  bool _disposed = false;
  Future<void>? _loading;
  int bakeCount = 0;
  Future<void> load() => _loading ??= _load();
  Future<void> _load() async {
    final bytes = await rootBundle.load(ColorTextureCatalog.whiteAsset);
    if (_disposed) return;
    final codec = await ui.instantiateImageCodec(bytes.buffer.asUint8List());
    final source = (await codec.getNextFrame()).image;
    codec.dispose();
    if (_disposed) {
      source.dispose();
      return;
    }
    final recorder = ui.PictureRecorder();
    // Keep all swatches neutral; the renderer multiplies the material shade.
    final output = ui.Canvas(recorder);
    const strength = .48, lift = 255 * (1 - strength);
    final paint = ui.Paint()
      ..filterQuality = ui.FilterQuality.low
      ..colorFilter = const ui.ColorFilter.matrix([
        strength,
        0,
        0,
        0,
        lift,
        0,
        strength,
        0,
        0,
        lift,
        0,
        0,
        strength,
        0,
        lift,
        0,
        0,
        0,
        1,
        0,
      ]);
    final crop = source.height / 2;
    for (var i = 0; i < 4; i++) {
      final src = ui.Rect.fromLTWH((i % 2) * crop, (i ~/ 2) * crop, crop, crop);
      final dst = sourceRect(i);
      output.drawImageRect(source, src, dst, paint);
      // Duplicate edge texels into gutters; bilinear sampling never reaches a
      // neighboring swatch, including at triangular corners and cut edges.
      final texel = crop / tileSize;
      for (var y = -1; y <= 1; y++) {
        for (var x = -1; x <= 1; x++) {
          if (x == 0 && y == 0) continue;
          output.drawImageRect(
            source,
            ui.Rect.fromLTWH(
              x < 0
                  ? src.left
                  : x > 0
                  ? src.right - texel
                  : src.left,
              y < 0
                  ? src.top
                  : y > 0
                  ? src.bottom - texel
                  : src.top,
              x == 0 ? crop : texel,
              y == 0 ? crop : texel,
            ),
            ui.Rect.fromLTWH(
              x < 0
                  ? dst.left - gutter
                  : x > 0
                  ? dst.right
                  : dst.left,
              y < 0
                  ? dst.top - gutter
                  : y > 0
                  ? dst.bottom
                  : dst.top,
              x == 0 ? tileSize.toDouble() : gutter.toDouble(),
              y == 0 ? tileSize.toDouble() : gutter.toDouble(),
            ),
            paint,
          );
        }
      }
    }
    final picture = recorder.endRecording();
    atlas.replace(picture.toImageSync(stride * 2, stride * 2));
    bakeCount++;
    picture.dispose();
    source.dispose();
  }

  ui.Rect sourceRect(int index) => ui.Rect.fromLTWH(
    (index % 2) * stride + gutter.toDouble(),
    (index ~/ 2) * stride + gutter.toDouble(),
    tileSize.toDouble(),
    tileSize.toDouble(),
  );
  PlanarTexture? forSurface(RoomSurface surface) {
    if (atlas.image == null) return null;
    var hash = 0;
    for (final code in '${surface.owner}/${surface.key}'.codeUnits) {
      hash = (hash * 31 + code) & 0x7fffffff;
    }
    return PlanarTexture(
      origin: surface.frame.origin,
      u: surface.frame.u,
      v: surface.frame.v,
      bounds: surface.frame.region.bounds,
      source: sourceRect(hash % 4),
      atlas: atlas,
      onFaces: true,
    );
  }

  void dispose() {
    _disposed = true;
    atlas.dispose();
  }
}
