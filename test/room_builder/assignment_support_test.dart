import 'dart:ui' as ui;
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/rendering/scene/camera.dart';
import 'package:flatmates/room_builder/assignment_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/assignment_support.dart';
import 'package:flatmates/room_builder/assignment_widgets.dart';
import 'package:flatmates/room_builder/assignment_links.dart';
import 'package:flatmates/room_builder/assignment_theme.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';

RoomBuilderController tiles() {
  final w = RoomBuilderController();
  addTearDown(w.dispose);
  for (final p in [
    const Offset(.75, .75),
    const Offset(2.25, .75),
    const Offset(.75, 2.25),
    const Offset(2.25, 2.25),
  ]) {
    expect(w.place(w.preview(RoomItem.square, p)), isNull);
  }
  return w;
}

bool covers(RoomSurface surface, Offset p) {
  final local = surface.frame.local(groundFrame('test').point(p));
  return surface.regions.any((r) => r.contains(local));
}

void main() {
  testWidgets('the filled circle paints continuously over tile seams', (
    tester,
  ) async {
    final w = tiles(), friend = w.friends['friend-1']!;
    final location = w.locationAtGround(const Offset(1.45, 1.45));
    w.assignResidency(
      friend.id,
      location.entityId,
      location.local,
      floorOnly: true,
    );
    final patch = assignmentPatch(w, location, AssignmentSlot.residency)!;
    final camera = Camera(
      name: 'top',
      position: Vector3(1.45, 5, -1.45),
      target: Vector3(1.45, 0, -1.45),
      up: Vector3(0, 0, -1),
      projection: ProjectionType.orthographic,
      orthographicScale: 1,
    );
    const size = ui.Size(400, 400);
    final recorder = ui.PictureRecorder();
    FriendAssignmentPainter(
      camera: camera,
      patches: [patch],
      map: FriendAssignmentMap.build(w, friend),
      selected: null,
      showConnections: false,
    ).paint(ui.Canvas(recorder), size);
    final picture = recorder.endRecording();
    final bytes = await tester.runAsync(() async {
      final image = await picture.toImage(400, 400);
      final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
      image.dispose();
      return data!;
    });
    picture.dispose();
    int alpha(Offset p) {
      final at = camera.projectToScreen(
        groundFrame('test').point(p, .018),
        size,
      )!;
      return bytes!.getUint8((at.dy.floor() * 400 + at.dx.floor()) * 4 + 3);
    }

    final reference = alpha(const Offset(1.35, 1.35));
    expect(reference, inInclusiveRange(63, 64));
    for (final p in [
      const Offset(1.6, 1.35),
      const Offset(1.35, 1.6),
      const Offset(1.6, 1.6),
      const Offset(1.5, 1.4),
      const Offset(1.5, 1.5),
    ]) {
      expect(alpha(p), closeTo(reference, 2));
    }
    expect(alpha(const Offset(1.85, 1.85)), 0);
  });

  test(
    'residence, assignment and occupancy clips cross a four-tile junction',
    () {
      final w = tiles(), friend = w.friends['friend-1']!;
      const at = Offset(1.45, 1.45);
      final location = w.locationAtGround(at);
      expect(
        w.assignResidency(
          friend.id,
          location.entityId,
          location.local,
          floorOnly: true,
        ),
        isNull,
      );
      expect(
        w.setActivityLocation(friend.id, DayPhase.morning, location),
        isNull,
      );
      final before = w.encode();
      final patch = assignmentPatch(w, location, AssignmentSlot.residency)!;
      final destination = FriendAssignmentLinks.build(
        w,
        friend,
      ).destinations.single;
      for (final p in [
        const Offset(1.35, 1.35),
        const Offset(1.6, 1.35),
        const Offset(1.35, 1.6),
        const Offset(1.6, 1.6),
      ]) {
        expect(covers(patch.surface, p), true);
        expect(covers(destination.floor!, p), true);
      }
      expect(patch.bounds.width, closeTo(.6, 1e-9));
      expect(patch.zoneCenter, location.local);
      expect(w.encode(), before);
    },
  );
  test(
    'neighbor floor holes and exterior edges remain cut out, then edits refresh support',
    () {
      final w = tiles();
      final location = w.locationAtGround(const Offset(1.45, .75));
      final east = w.volumes.elementAt(1);
      var support = assignmentZoneSupport(w, location)!;
      expect(covers(support, const Offset(1.65, .75)), true);
      final floor = w.surface(east.id, 'floor')!;
      final ring = [
        const Offset(1.58, .68),
        const Offset(1.73, .68),
        const Offset(1.73, .83),
        const Offset(1.58, .83),
      ].map((p) => floor.frame.local(groundFrame('test').point(p))).toList();
      expect(
        w.draw(east.id, 'floor', [...ring, ring.first], cut: true),
        isNull,
      );
      support = assignmentZoneSupport(w, location)!;
      expect(covers(support, const Offset(1.65, .75)), false);
      expect(covers(support, const Offset(1.55, .75)), true);
      expect(covers(support, const Offset(-.1, .75)), false);
      w.history(false);
      support = assignmentZoneSupport(w, location)!;
      expect(covers(support, const Offset(1.65, .75)), true);
    },
  );
  test(
    'a local wall blocks the clip even when a remote route joins the room',
    () {
      final w = tiles();
      final location = w.locationAtGround(const Offset(1.45, .75));
      expect(
        w.place(w.preview(RoomItem.partition, const Offset(1.5, .75))),
        isNull,
      );
      expect(w.roomGraph.rooms.length, 1);
      final support = assignmentZoneSupport(w, location)!;
      expect(covers(support, const Offset(1.4, .75)), true);
      expect(covers(support, const Offset(1.65, .75)), false);
      final wall = w.entities.values.last;
      expect(w.delete(wall.id), isNull);
      expect(
        covers(assignmentZoneSupport(w, location)!, const Offset(1.65, .75)),
        true,
      );
    },
  );
}
