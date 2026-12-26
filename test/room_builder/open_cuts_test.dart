import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/dot_stroke.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

void main() {
  final face = rectangle(1.5, 1);
  Region? cut(List<Offset> points, List<Region> material) =>
      contourCut(points, face, .125, material: material);

  test(
    'open floor notch and straight edge-to-edge cut remove smaller piece',
    () {
      final notch = cut(
        const [Offset(.5, 0), Offset(.5, .8), Offset(1, .8), Offset(1, 0)],
        [face],
      );
      expect(notch?.area, closeTo(.4, 1e-7));
      final straight = cut(const [Offset(.2, 0), Offset(.2, 1)], [face]);
      expect(straight?.area, closeTo(.2, 1e-7));
    },
  );

  test('open cut widens doorway from floor to its existing edge', () {
    final material = face.subtract(
      rectangle(.4, .8, origin: const Offset(.5, 0)),
    );
    final wider = cut(const [
      Offset(1.1, 0),
      Offset(1.1, .8),
      Offset(.9, .8),
    ], material);
    expect(wider, isNotNull);
    expect(
      wider!.clipTo(material).fold(0.0, (sum, r) => sum + r.area),
      closeTo(.16, 1e-7),
    );
    final finalWall = [for (final part in material) ...part.subtract(wider)];
    expect(finalWall.any((r) => r.contains(const Offset(1, .4))), false);
    expect(finalWall.any((r) => r.contains(const Offset(1.3, .4))), true);
  });

  test('open cuts can widen a window and connect it down to the floor', () {
    var material = face.subtract(
      rectangle(.4, .4, origin: const Offset(.5, .3)),
    );
    final wider = cut(const [
      Offset(.9, .3),
      Offset(1.1, .3),
      Offset(1.1, .7),
      Offset(.9, .7),
    ], material);
    expect(wider, isNotNull);
    expect(
      wider!.clipTo(material).fold(0.0, (sum, r) => sum + r.area),
      closeTo(.08, 1e-7),
    );
    material = [for (final part in material) ...part.subtract(wider)];
    final down = cut(const [
      Offset(.5, .3),
      Offset(.5, 0),
      Offset(1.1, 0),
      Offset(1.1, .3),
    ], material);
    expect(down, isNotNull);
    expect(
      down!.clipTo(material).fold(0.0, (sum, r) => sum + r.area),
      closeTo(.18, 1e-7),
    );
  });

  test(
    'unfinished, boundary-only, void-only and self-crossing strokes do not detach material',
    () {
      final material = face.subtract(
        rectangle(.4, .8, origin: const Offset(.5, 0)),
      );
      for (final stroke in <List<Offset>>[
        const [Offset(.2, 0), Offset(.2, .5)],
        const [Offset(.5, .4), Offset(.9, .4)],
        const [Offset(0, 0), Offset(.4, 0)],
        const [Offset(.1, 0), Offset(.4, .6), Offset(.1, .6), Offset(.4, 0)],
      ]) {
        expect(cut(stroke, material), isNull, reason: '$stroke');
      }
    },
  );

  test('cut preview leaves unrelated intact islands alone', () {
    final ring = face
        .subtract(rectangle(.8, .6, origin: const Offset(.3, .2)))
        .single;
    final island = rectangle(.2, .2, origin: const Offset(.5, .4));
    final result = cut(const [Offset(.1, 0), Offset(.1, 1)], [ring, island]);
    expect(result, isNotNull);
    expect(result!.overlaps(island), false);
  });

  test(
    'snapping exposes off-grid existing hole corners and edge intersections',
    () {
      final hole = rectangle(.31, .46, origin: const Offset(.47, .23));
      final frame = CraftPlane(
        id: 'wall',
        origin: Vector3.zero(),
        u: Vector3(1, 0, 0),
        v: Vector3(0, 1, 0),
        region: face,
        grids: [],
      );
      final dots = faceDots(
        RoomSurface('r', 'wall-0', frame, face.subtract(hole)),
        .125,
      );
      for (final point in [
        ...hole.outer,
        const Offset(.47, .375),
        const Offset(.625, .23),
      ]) {
        expect(dots.any((dot) => near(dot, point)), true, reason: '$point');
      }
      expect(dots.any((dot) => hole.contains(dot, boundary: false)), false);
    },
  );

  test(
    'open doorway widening persists, undoes, and never turns a window into a door early',
    () {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      expect(
        world.place(world.preview(RoomItem.square, const Offset(.75, .75))),
        isNull,
      );
      final room = world.volumes.single.id;
      final window = rectangle(.4, .5, origin: const Offset(.5, .3)).outer;
      expect(
        world.draw(room, 'wall-0-0', [...window, window.first], cut: true),
        isNull,
      );
      expect(world.doorwayGraph.openings, isEmpty);
      expect(
        world.draw(room, 'wall-0-0', const [
          Offset(.9, .3),
          Offset(1.1, .3),
          Offset(1.1, .8),
          Offset(.9, .8),
        ], cut: true),
        isNull,
      );
      expect(world.doorwayGraph.openings, isEmpty);
      final before = world.encode();
      expect(
        world.draw(room, 'wall-0-0', const [
          Offset(.5, .3),
          Offset(.5, 0),
          Offset(1.1, 0),
          Offset(1.1, .3),
        ], cut: true),
        isNull,
      );
      expect(world.doorwayGraph.openings.single.width, closeTo(.6, 1e-7));
      final restored = RoomBuilderController.fromJson(world.toJson());
      addTearDown(restored.dispose);
      expect(restored.doorwayGraph.openings.single.width, closeTo(.6, 1e-7));
      world.history(false);
      expect(world.doorwayGraph.openings, isEmpty);
      expect(world.encode(), before);
      world.history(true);
      expect(world.doorwayGraph.openings.single.width, closeTo(.6, 1e-7));
    },
  );
}
