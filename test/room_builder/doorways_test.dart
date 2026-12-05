import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app, screenshot;
import '../pipeline_mobile_test.dart' show loadScreenshotFonts;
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

  test('doorway requires continuous floor-level width and headroom', () {
    for (final (width, height, bottom, valid) in [
      (.3, .7, 0.0, true),
      (.299, .7, 0.0, false),
      (.3, .699, 0.0, false),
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
            const Offset(.6, .8),
          ]),
        ]),
      ),
      isEmpty,
    );
    // A broad upper opening joined to the floor by a thin neck is not a door.
    expect(
      wallDoorwaySpans(
        cutWall([
          rectangle(.6, .6, origin: const Offset(.3, .2)),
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
    'friends can walk to activities through the cut and cannot cross after undo',
    () {
      final w = pair();
      cut(w, .45, .6, .8);
      final f = w.friends['friend-1']!;
      final right = w.roomGraph.roomOfVolume[w.volumes.last.id]!;
      final nav = w.navigationFor(w.friendRoom(f)!);
      final target = FriendNavigation.at(nav.nearest(const Offset(2.25, .75))!);
      f.activity = FriendActivity(
        RoomActivity.enjoyRoom,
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
      final right = w.roomGraph.roomOfVolume[w.volumes.last.id]!;
      final f = w.friends['friend-1']!;
      f.position = const Offset(2.25, .75);
      expect(w.assignFriend(f.id, left), isNull);
      expect(w.volumes.first.object.region.contains(f.position), true);
      var choseOther = false;
      for (var i = 0; i < 20; i++) {
        w.encourageNode(right);
        w.advancePhase();
        if (f.activity?.nodeId == right) {
          choseOther = true;
          expect(
            w.volumes.last.object.region.contains(f.activity!.target!),
            true,
          );
        }
      }
      expect(choseOther, true);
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
      expect(loaded.toJson()['version'], 4);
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
  testWidgets('scissors cut a floor-connected doorway through a visible wall', (
    tester,
  ) async {
    final w = RoomBuilderController();
    addTearDown(w.dispose);
    expect(w.place(w.preview(RoomItem.square, const Offset(.75, .75))), isNull);
    await tester.pumpWidget(app(w));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Edit controls'));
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
    await tester.tap(find.byTooltip('scissors'));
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
    final gesture = await tester.startGesture(at(const Offset(.375, .5)));
    for (final p in [
      const Offset(.375, .75),
      const Offset(.875, .75),
      const Offset(.875, 0),
      const Offset(.375, 0),
      const Offset(.375, .5),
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
    await tester.tap(find.byTooltip('Undo'));
    await tester.pumpAndSettle();
    expect(w.doorwayGraph.openings, isEmpty);
    await tester.tap(find.byTooltip('Redo'));
    await tester.pumpAndSettle();
    expect(w.doorwayGraph.openings, hasLength(1));
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
