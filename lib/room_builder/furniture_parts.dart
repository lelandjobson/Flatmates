import 'dart:ui';
import 'model.dart';

/// Semantic parts are shared by rendering and work-area surface topology.
class FurniturePart {
  const FurniturePart(this.id, this.region, this.base, this.height);
  final String id;
  final Region region;
  final double base, height;
}

List<FurniturePart> furnitureParts(RoomEntity e) {
  final result = <FurniturePart>[];
  void box(String suffix, Rect rect, double base, double height) {
    result.add(
      FurniturePart(
        suffix,
        Region(
          rectangle(rect.width, rect.height, origin: rect.topLeft).outer
              .map(
                (p) => rotatePlacementPoint(
                  p,
                  e.object.region.bounds.center,
                  e.quarterTurns,
                  e.alignment,
                ),
              )
              .toList(),
        ),
        base,
        height,
      ),
    );
  }

  final footprint = e.object.region.bounds;
  final b = !e.item.isWallStructure && !e.item.isOpening
      ? Rect.fromCenter(
          center: footprint.center,
          width: e.item.size.width,
          height: e.item.size.height,
        )
      : footprint;
  final h = e.item.height;
  final content = e.item.content;
  if (content != null) {
    for (final m in content.presentation.where((m) => m['region'] != null)) {
      final r = Region.fromJson(m['region']);
      Offset place(Offset p) => rotatePlacementPoint(
        p + b.topLeft,
        footprint.center,
        e.quarterTurns,
        e.alignment,
      );
      result.add(
        FurniturePart(
          m['id'],
          Region(
            r.outer.map(place).toList(),
            r.holes.map((h) => h.map(place).toList()).toList(),
          ),
          (m['base'] as num).toDouble(),
          (m['height'] as num).toDouble(),
        ),
      );
    }
    return result;
  }
  switch (e.item) {
    case RoomItem.window:
      const w = .025;
      box('left', Rect.fromLTWH(b.left, b.top, w, b.height), 0, h);
      box('right', Rect.fromLTWH(b.right - w, b.top, w, b.height), 0, h);
      box('top', Rect.fromLTWH(b.left, b.top, b.width, w), 0, h);
      box('bottom', Rect.fromLTWH(b.left, b.bottom - w, b.width, w), 0, h);
      box(
        'middle',
        Rect.fromLTWH(b.center.dx - w / 2, b.top, w, b.height),
        0,
        h,
      );
    case RoomItem.door:
      box('left', Rect.fromLTWH(b.left, b.top, .025, b.height), 0, h);
      box('right', Rect.fromLTWH(b.right - .025, b.top, .025, b.height), 0, h);
      box(
        'lintel',
        Rect.fromLTWH(b.left, b.bottom - .025, b.width, .025),
        0,
        h,
      );
    default:
      box('body', b, 0, h);
  }
  return result;
}
