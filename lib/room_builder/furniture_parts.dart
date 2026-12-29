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
  void legs(double height) {
    for (var x in [b.left, b.right - .035]) {
      for (var y in [b.top, b.bottom - .035]) {
        box(
          'leg-${x == b.left ? 0 : 1}-${y == b.top ? 0 : 1}',
          Rect.fromLTWH(x, y, .035, .035),
          0,
          height,
        );
      }
    }
  }

  switch (e.item) {
    case RoomItem.desk:
      legs(h - .035);
      box('top', b, h - .035, .035);
    case RoomItem.chair:
      legs(.19);
      box('seat', b, .19, .035);
      box('back', Rect.fromLTWH(b.left, b.top, b.width, .025), .225, h - .225);
    case RoomItem.bedBase:
      legs(.08);
      box('platform', b, .08, .02);
    case RoomItem.bed:
    case RoomItem.twinBed:
      legs(.1);
      box('mattress', b, .1, .12);
      box('head', Rect.fromLTWH(b.left, b.top, b.width, .025), .05, .3);
    case RoomItem.lamp:
      box('base', b.deflate(.025), 0, .025);
      box(
        'stem',
        Rect.fromCenter(center: b.center, width: .025, height: .025),
        .025,
        .29,
      );
      box('shade', b, .315, .135);
    case RoomItem.rug:
      box('body', b, 0, h);
      box('weave', b.deflate(.035), h, .001);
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
