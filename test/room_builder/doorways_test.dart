import 'editing_helpers.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friend_navigation.dart';
import 'package:flatmates/room_builder/friend_simulation.dart';
import 'package:flatmates/room_builder/store.dart';

RoomSurface cutWall(List<Region> cuts) {
  final face = rectangle(1.5, 1);
  var material = [face];
  for (final cut in cuts) {
    material = [for (final part in material) ...part.subtract(cut)];
  }
  return RoomSurface(
    'partition',
    'wall-0',
    CraftPlane(
      id: 'wall',
      origin: Vector3.zero(),
      u: Vector3(1, 0, 0),
      v: Vector3(0, 1, 0),
      region: face,
      grids: [],
    ),
    material,
  );
}

void main() {
  setUpAll(loadScreenshotFonts);
  RoomBuilderController pair({bool diagonal = false}) {
    final w = RoomBuilderController();
    addTearDown(w.dispose);
    expect(
      w.place(
        w.preview(
          diagonal ? RoomItem.triangle : RoomItem.square,
          const Offset(.75, .75),
        ),
      ),
      isNull,
    );
    final next = diagonal
        ? attachedFootprints(
            w.volumes.first.object.region,
            RoomItem.square,
          )[1].bounds.center
        : const Offset(2.25, .75);
    expect(w.place(w.preview(RoomItem.square, next)), isNull);
    final first = w.volumes.first;
    final wall = w.baseSurface(first.id, w.sharedWalls(first).single)!;
    final point = wall.frame.point(
      Offset(wall.frame.region.bounds.width / 2, 0),
    );
    expect(
      w.place(w.preview(RoomItem.partition, Offset(point.x, -point.z))),
      isNull,
    );
    return w;
  }

  String partition(RoomBuilderController w) =>
      w.entities.values.singleWhere((e) => e.item == RoomItem.partition).id;
  void cut(
    RoomBuilderController w,
    double left,
    double width,
    double height, {
    double bottom = 0,
  }) {
    final points = rectangle(width, height, origin: Offset(left, bottom)).outer;
    expect(
      w.draw(partition(w), 'wall-0', [...points, points.first], cut: true),
      isNull,
    );
  }

  bool canCross(RoomBuilderController w) {
    final a = w.volumes.first.object.region.bounds.center;
    final b = w.volumes.last.object.region.bounds.center;
    final nav = w.navigationFor(w.roomGraph.roomOfVolume[w.volumes.first.id]!);
    // Avoid nearest() silently choosing a point in the starting room.
    final from = nav.nearest(a);
    final to = nav.nearest(
      b,
      available: (p) => w.volumes.last.object.region.contains(p),
    );
    return from != null && to != null && nav.route(from, to).isNotEmpty;
  }

  for (final placedWindow in [false, true]) {
    test(
      'window-to-door conversion refreshes connectivity and routes (placed window $placedWindow)',
      () {
        final w = pair();
        final wallId = partition(w);
        final roomIds = w.roomGraph.rooms.keys.toSet();
        late Rect windowBounds;
        if (placedWindow) {
          expect(
            w.place(
              w.preview(
                RoomItem.window,
                const Offset(.75, .6),
                support: w.surface(wallId, 'wall-0'),
              ),
            ),
            isNull,
          );
          windowBounds = w.entities.values
              .singleWhere((e) => e.item == RoomItem.window)
              .object
              .region
              .bounds;
        } else {
          cut(w, .5, .5, .5, bottom: .3);
          windowBounds = const Rect.fromLTWH(.5, .3, .5, .5);
        }
        final windowGraph = w.doorwayGraph;
        final windowNavigation = w.navigationFor(roomIds.first);
        expect(windowGraph.connectedRooms(roomIds.first), {roomIds.first});
        expect(canCross(w), false);
        expect(
          w.draw(wallId, 'wall-0', [
            windowBounds.topLeft,
            Offset(windowBounds.left, 0),
            Offset(windowBounds.right, 0),
            windowBounds.topRight,
          ], cut: true),
          isNull,
        );
        final doorGraph = w.doorwayGraph;
        final doorNavigation = w.navigationFor(roomIds.first);
        expect(doorGraph, isNot(same(windowGraph)));
        expect(doorNavigation, isNot(same(windowNavigation)));
        expect(doorGraph.connectedRooms(roomIds.first), roomIds);
        expect(w.navigationFor(roomIds.last), same(doorNavigation));
        expect(canCross(w), true);

        // Undo closes the passage without changing either room's identity.
        w.history(false);
        expect(w.roomGraph.rooms.keys.toSet(), roomIds);
        expect(w.doorwayGraph.connectedRooms(roomIds.first), {roomIds.first});
        expect(w.navigationFor(roomIds.first), isNot(same(doorNavigation)));
        expect(canCross(w), false);
        w.history(true);
        expect(w.doorwayGraph.connectedRooms(roomIds.first), roomIds);
        expect(canCross(w), true);

        // Removing the dividing wall merges open floor; restoring it recovers
        // the actual opening instead of keeping the open-room walking cache.
        final beforeRemoval = w.navigationFor(roomIds.first);
        expect(w.delete(wallId), isNull);
        expect(w.roomGraph.rooms, hasLength(1));
        expect(w.doorwayGraph.openings, isEmpty);
        final openNavigation = w.navigationFor(w.roomGraph.rooms.keys.single);
        expect(openNavigation, isNot(same(beforeRemoval)));
        expect(canCross(w), true);
        w.history(false);
        expect(w.roomGraph.rooms.keys.toSet(), roomIds);
        expect(w.doorwayGraph.connections.values.single, hasLength(1));
        expect(w.navigationFor(roomIds.first), isNot(same(openNavigation)));
        expect(canCross(w), true);

        final loaded = RoomBuilderController.fromJson(w.toJson());
        addTearDown(loaded.dispose);
        expect(loaded.doorwayGraph.connectedRooms(roomIds.first), roomIds);
        expect(canCross(loaded), true);
      },
    );
  }

  test('exterior walls block routes away from the doorway', () {
    final w = RoomBuilderController();
    addTearDown(w.dispose);
    expect(w.place(w.preview(RoomItem.square, const Offset(.75, .75))), isNull);
    final enclosed = w.volumes.single;
    expect(w.place(w.preview(RoomItem.floor, const Offset(2.25, .75))), isNull);
    final floor = w.entities.values.singleWhere(
      (e) => e.item == RoomItem.floor,
    );
    final room = w.roomGraph.roomOfVolume[enclosed.id]!;
    final outsideRoom = w.roomGraph.roomOfVolume[floor.id]!;
    expect(w.doorwayGraph.connectedRooms(room), {room});
    final wall = w.surfaces.firstWhere(
      (s) =>
          s.owner == enclosed.id &&
          s.wall &&
          (s.frame.point(s.frame.region.bounds.center).x - 1.5).abs() < .1,
    );
    expect(
      w.draw(enclosed.id, wall.key, const [
        Offset(.5, 0),
        Offset(.5, .8),
        Offset(1, .8),
        Offset(1, 0),
      ], cut: true),
      isNull,
    );
    final nav = w.navigationFor(room);
    expect(w.navigationFor(outsideRoom), same(nav));
    expect(
      w.doorwayGraph.connectedRooms(outsideRoom),
      same(w.doorwayGraph.connectedRooms(room)),
    );
    final builds = w.navigationBuilds;
    for (var i = 0; i < 20; i++) {
      expect(w.navigationFor(i.isEven ? room : outsideRoom), same(nav));
    }
    expect(w.navigationBuilds, builds);
    expect(
      nav.clearSegment(const Offset(1.2, .75), const Offset(1.8, .75)),
      true,
    );
    expect(
      nav.clearSegment(const Offset(1.2, .25), const Offset(1.8, .25)),
      false,
    );
    final path = nav.route(
      nav.nearest(const Offset(.75, .25))!,
      nav.nearest(const Offset(2.25, .25))!,
    );
    expect(path, isNotEmpty);
    final crossings = [
      for (var i = 1; i < path.length; i++)
        if ((FriendNavigation.at(path[i - 1]).dx < 1.49) !=
            (FriendNavigation.at(path[i]).dx < 1.49))
          (FriendNavigation.at(path[i - 1]), FriendNavigation.at(path[i])),
    ];
    expect(crossings, hasLength(1));
    expect(crossings.single.$1.dy, inInclusiveRange(.5, 1));
    expect(crossings.single.$2.dy, inInclusiveRange(.5, 1));
  });

  test('multiple doorways retain separate crossings and routes use either', () {
    final w = pair();
    cut(w, .15, .35, .8);
    cut(w, 1, .35, .8);
    expect(w.doorwayGraph.connections.values.single, hasLength(2));
    final rooms = w.roomGraph.rooms.keys.toList();
    final nav = w.navigationFor(rooms.first);
    expect(w.navigationFor(rooms.last), same(nav));
    final doors = w.doorwayGraph.openings;
    for (final door in doors) {
      final center = door.wall.frame.point(
        Offset((door.start + door.end) / 2, 0),
      );
      final n = door.wall.frame.normal * .3;
      final a = center + n, b = center - n;
      final from = nav.nearest(Offset(a.x, -a.z))!,
          to = nav.nearest(Offset(b.x, -b.z))!;
      final path = nav.route(from, to);
      expect(path, isNotEmpty);
      expect(
        path.every(
          (c) =>
              (FriendNavigation.at(c) - Offset(center.x, -center.z)).distance <
              .5,
        ),
        true,
      );
    }
    w.history(false);
    expect(w.doorwayGraph.connections.values.single, hasLength(1));
    expect(w.navigationFor(rooms.first), isNot(same(nav)));
    expect(canCross(w), true);
  });

  test('doorway requires continuous floor-level width and headroom', () {
    for (final (width, height, bottom, valid) in [
      (doorwayWidth, doorwayHeight, 0.0, true),
      (doorwayWidth - .001, doorwayHeight, 0.0, false),
      (doorwayWidth, doorwayHeight - .001, 0.0, false),
      (.25, .25, 0.0, true),
      (.5, .7, .05, false),
      (.5, .8, 0.0, true),
    ]) {
      final spans = wallDoorwaySpans(
        cutWall([rectangle(width, height, origin: Offset(.3, bottom))]),
      );
      expect(spans.isNotEmpty, valid, reason: '$width × $height at $bottom');
    }
    // A tall/wide bounding box is insufficient: the arch narrows too much.
    expect(
      wallDoorwaySpans(
        cutWall([
          Region([
            const Offset(.3, 0),
            const Offset(.9, 0),
            const Offset(.6, .35),
          ]),
        ]),
      ),
      isEmpty,
    );
    // A broad upper opening joined to the floor by a thin neck is not a door.
    expect(
      wallDoorwaySpans(
        cutWall([
          rectangle(.6, .6, origin: const Offset(.3, .1)),
          rectangle(.1, .3, origin: const Offset(.55, 0)),
        ]),
      ),
      isEmpty,
    );
    expect(
      wallDoorwaySpans(
        cutWall([
          rectangle(.2, .8, origin: const Offset(.2, 0)),
          rectangle(.2, .8, origin: const Offset(.6, 0)),
        ]),
      ),
      isEmpty,
    );
  });

  test('overlapping cuts combine into a doorway using remaining material', () {
    final spans = wallDoorwaySpans(
      cutWall([
        rectangle(.2, .8, origin: const Offset(.3, 0)),
        rectangle(.2, .8, origin: const Offset(.45, 0)),
      ]),
    );
    expect(spans, hasLength(1));
    expect(spans.single.$1, closeTo(.3, 1e-7));
    expect(spans.single.$2, closeTo(.65, 1e-7));
    // The floor cut can also join a previously floating window.
    expect(
      wallDoorwaySpans(
        cutWall([
          rectangle(.4, .5, origin: const Offset(.3, .3)),
          rectangle(.4, .4, origin: const Offset(.3, 0)),
        ]),
      ),
      hasLength(1),
    );
  });

  for (final diagonal in [false, true]) {
    test(
      'cut doorway connects navigation, keeps rooms, survives history (diagonal $diagonal)',
      () {
        final w = pair(diagonal: diagonal);
        final roomIds = w.roomGraph.rooms.keys.toSet();
        final topology = w.volumeGraph;
        expect(roomIds, hasLength(2));
        expect(canCross(w), false);
        final before = w.navigationFor(roomIds.first);
        final stock = Map.of(w.stock);
        cut(w, .45, .6, .8);
        expect(w.doorwayGraph.openings, hasLength(1));
        expect(w.doorwayGraph.connectedRooms(roomIds.first), roomIds);
        expect(w.roomGraph.rooms.keys.toSet(), roomIds);
        expect(w.volumeGraph, same(topology));
        expect(w.stock, stock);
        expect(
          w.entities.values.where((e) => e.item == RoomItem.door),
          isEmpty,
        );
        expect(canCross(w), true);
        final after = w.navigationFor(roomIds.first);
        expect(after, isNot(same(before)));
        expect(
          w.draw(partition(w), 'wall-0', [
            const Offset(.1, .9),
            const Offset(.3, .9),
          ], cut: false),
          isNull,
        );
        expect(w.navigationFor(roomIds.first), same(after));
        w.history(false); // Pencil.
        w.history(false); // Cut.
        expect(canCross(w), false);
        w.history(true);
        expect(canCross(w), true);
        final loaded = RoomBuilderController.fromJson(jsonDecode(w.encode()));
        addTearDown(loaded.dispose);
        expect(canCross(loaded), true);
        expect(loaded.encode(), w.encode());
      },
    );
  }

  test(
    'minimum-width doorways remain walkable between navigation grid lines',
    () {
      for (final diagonal in [false, true]) {
        for (final left in [.4375, .4875, .5375]) {
          final w = pair(diagonal: diagonal);
          cut(w, left, doorwayWidth, doorwayHeight);
          expect(w.doorwayGraph.openings, hasLength(1));
          expect(canCross(w), true, reason: 'diagonal $diagonal, offset $left');
        }
      }
    },
  );

  test(
    'two .125-grid-wide doorways fit standard friends at varied offsets',
    () {
      for (final diagonal in [false, true]) {
        for (final left in [.4, .4375, .4875, .5375, .625]) {
          final w = pair(diagonal: diagonal);
          cut(w, left, .25, .25);
          expect(w.doorwayGraph.openings, hasLength(1));
          expect(canCross(w), true, reason: 'diagonal $diagonal, offset $left');
        }
      }
    },
  );

  test('floor cuts close connections and undo restores them', () {
    final w = pair();
    cut(w, .45, .6, .8);
    expect(canCross(w), true);
    final right = w.volumes.last;
    final points = rectangle(.4, 1.2, origin: const Offset(1.5, .15)).outer;
    expect(
      w.draw(right.id, 'floor', [...points, points.first], cut: true),
      isNull,
    );
    expect(w.doorwayGraph.openings, isEmpty);
    expect(canCross(w), false);
    w.history(false);
    expect(canCross(w), true);
  });

  test('furniture can obstruct a doorway without changing room identities', () {
    final w = pair();
    cut(w, .55, .4, .8);
    expect(canCross(w), true);
    final p = w.entities[partition(w)]!;
    final center = p.frame.point(const Offset(.75, 0));
    final right = w.volumes.last;
    expect(
      w.place(
        w.preview(
          RoomItem.chair,
          Offset(center.x + .15, -center.z),
          support: w.surface(right.id, 'floor'),
          snap: false,
        ),
      ),
      isNull,
    );
    expect(w.doorwayGraph.openings, hasLength(1));
    expect(canCross(w), false);
    w.history(false);
    expect(canCross(w), true);
  });

  test(
    'friends walk through a two-cell doorway and cannot cross after undo',
    () {
      final w = pair();
      cut(w, .4875, .25, .25);
      final f = w.friends['friend-1']!;
      final right = w.roomGraph.roomOfVolume[w.volumes.last.id]!;
      final nav = w.navigationFor(w.friendRoom(f)!);
      final target = FriendNavigation.at(nav.nearest(const Offset(2.25, .75))!);
      f.activity = FriendActivity(
        RoomActivity.play,
        nodeId: right,
        target: target,
      );
      final sim = RoomFriendSimulation();
      addTearDown(sim.dispose);
      sim.sync(w);
      var crossed = false;
      for (var i = 0; i < 900; i++) {
        final before = f.position;
        sim.tick(w, 1 / 30, inView: (_) => false);
        expect(nav.clearSegment(before, f.position), true);
        crossed |= f.position.dx > 1.5;
      }
      expect(crossed, true);
      expect((f.position - target).distance, lessThan(1e-6));
      w.history(false);
      sim.sync(w);
      expect(canCross(w), false);
      expect(w.doorwayGraph.openings, isEmpty);
    },
  );

  test(
    'activity choice can use the adjacent room and assignment stays in requested room',
    () {
      final w = pair();
      cut(w, .45, .6, .8);
      final left = w.roomGraph.roomOfVolume[w.volumes.first.id]!;
      final f = w.friends['friend-1']!;
      f.position = const Offset(2.25, .75);
      expect(w.assignFriend(f.id, left), isNull);
      expect(w.volumes.first.object.region.contains(f.position), true);
      final floor = w.surface(w.volumes.last.id, 'floor')!;
      final point = floor.frame.local(Vector3(2.25, 0, -.75));
      expect(
        w.setActivityLocation(
          f.id,
          w.phase,
          ActivityLocation(floor.owner, point),
        ),
        isNull,
      );
      expect(f.activity!.nodeId, floor.owner);
      expect(w.volumes.last.object.region.contains(f.activity!.target!), true);
    },
  );

  test(
    'legacy doors become permanent cuts, save once, and retain a backup',
    () async {
      final w = pair();
      final wall = w.surface(partition(w), 'wall-0')!;
      expect(
        w.place(
          w.preview(RoomItem.door, const Offset(.75, .35), support: wall),
        ),
        isNull,
      );
      final door = w.entities.values.last;
      final saved = w.toJson()..['version'] = 3;
      final original = jsonEncode(saved);
      final directory = await Directory.systemTemp.createTemp(
        'room-door-migration',
      );
      addTearDown(() => directory.delete(recursive: true));
      await File('${directory.path}/world.json').writeAsString(original);
      final store = RoomBuilderStore(directory);
      final loaded = await store.load();
      addTearDown(loaded.dispose);
      expect(loaded.entities.containsKey(door.id), false);
      expect(loaded.stock[RoomItem.door], loaded.preset[RoomItem.door]);
      expect(loaded.marks.where((m) => m.cut), hasLength(1));
      expect(canCross(loaded), true);
      expect(loaded.toJson()['version'], 10);
      expect(
        await File('${directory.path}/world.v3.json').readAsString(),
        original,
      );
      await store.save(loaded);
      final again = await store.load();
      addTearDown(again.dispose);
      expect(again.encode(), loaded.encode());
      expect(again.marks.where((m) => m.cut), hasLength(1));
      expect(RoomItem.buildable, isNot(contains(RoomItem.door)));
    },
  );
  testWidgets('scissors make and widen a doorway with open strokes', (
    tester,
  ) async {
    final w = RoomBuilderController();
    addTearDown(w.dispose);
    expect(w.place(w.preview(RoomItem.square, const Offset(.75, .75))), isNull);
    await tester.pumpWidget(app(w));
    await tester.pumpAndSettle();
    await selectCutTool(tester);
    await tester.pumpAndSettle();
    final view = find.byKey(const Key('room-world'));
    final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
    final wall = w.surface(w.volumes.single.id, 'wall-0-0')!;
    final camera = scene.camera!;
    final center = wall.frame.point(const Offset(.75, .4));
    camera.setPosition(center + wall.frame.normal * 2 + Vector3(0, 1, 0));
    camera.setTarget(center);
    camera.orthographicScale = 1;
    Offset at(Offset point) =>
        tester.getTopLeft(view) +
        camera.projectToScreen(wall.frame.point(point), tester.getSize(view))!;
    final point = at(const Offset(.75, .5));
    await tester.tapAt(point);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(point);
    await tester.pumpAndSettle();
    await selectCutTool(tester);
    await tester.pumpAndSettle();
    expect(
      scene.meshes
          .where((m) => m.id.startsWith('${wall.owner}/${wall.key}/'))
          .every((m) => m.material.opacity == 1),
      true,
    );
    final errors = <String?>[];
    final subscription = w.operationEvents.listen(
      (event) => errors.add(event.reason),
    );
    addTearDown(subscription.cancel);
    final stock = Map.of(w.stock);
    camera.orthographicScale = 1.6;
    await tester.pumpAndSettle();
    await screenshot(tester, 'open-door-before-cut');
    final gesture = await tester.startGesture(at(const Offset(.25, 0)));
    for (final p in [
      const Offset(.25, .75),
      const Offset(.75, .75),
      const Offset(.75, 0),
    ]) {
      await gesture.moveTo(at(p));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await gesture.up();
    await tester.pumpAndSettle();
    expect(w.marks, hasLength(1), reason: errors.toString());
    expect(w.marks.single.face, wall.key);
    expect(w.marks.single.cut, true);
    expect(
      w.doorwayGraph.openings,
      hasLength(1),
      reason: w.marks.single.points.toString(),
    );
    expect(w.doorwayGraph.openings.single.rooms, hasLength(1));
    expect(w.stock, stock);
    await screenshot(tester, 'cut-wall-doorway');
    final widening = await tester.startGesture(at(const Offset(1, 0)));
    for (final point in [const Offset(1, .75), const Offset(.75, .75)]) {
      await widening.moveTo(at(point));
      await tester.pump(const Duration(milliseconds: 40));
    }
    await widening.up();
    await tester.pumpAndSettle();
    expect(w.marks, hasLength(2), reason: errors.toString());
    expect(w.doorwayGraph.openings.single.width, closeTo(.75, 1e-7));
    await screenshot(tester, 'widened-wall-doorway');
    w.history(false);
    await tester.pumpAndSettle();
    expect(w.doorwayGraph.openings.single.width, closeTo(.5, 1e-7));
    w.history(false);
    await tester.pumpAndSettle();
    expect(w.doorwayGraph.openings, isEmpty);
    w.history(true);
    await tester.pumpAndSettle();
    expect(w.doorwayGraph.openings, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
