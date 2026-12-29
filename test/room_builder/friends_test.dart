import 'package:flatmates/room_builder/friend_card.dart';
import 'residency_helpers.dart';
import 'dart:convert';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'package:flatmates/room_builder/friend_navigation.dart';
import 'package:flatmates/room_builder/friend_simulation.dart';
import 'package:flatmates/room_builder/friend_widgets.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app, screenshot;

void main() {
  test('standard friend geometry fits the shared walking envelope', () {
    final world = RoomBuilderController();
    final simulation = RoomFriendSimulation();
    addTearDown(world.dispose);
    addTearDown(simulation.dispose);
    world.friends.clear();
    for (var kind = 0; kind < 3; kind++) {
      final friend = RoomFriend(
        id: 'size-$kind',
        kind: kind,
        level: 1,
        discovery: Offset.zero,
      );
      world.friends[friend.id] = friend;
    }
    simulation.sync(world);
    for (final actor in simulation.actors.values) {
      final vertices = actor.body.geometry.vertices;
      for (final v in vertices) {
        expect(
          v.x * v.x + v.z * v.z,
          lessThanOrEqualTo(friendRadius * friendRadius + 1e-9),
        );
        // World height at the maximum walking hop, excluding reveal jumps.
        expect(v.y + actor.lift + .0255, lessThanOrEqualTo(friendHeadroom));
      }
      final ys = vertices.map((v) => v.y).toList()..sort();
      expect(ys.last - ys.first, lessThanOrEqualTo(friendHeight + 1e-9));
    }
    expect(doorwayWidth, closeTo(friendClearance * 2, 1e-9));
  });

  test(
    'eye size and spacing vary independently by friend and survive recreation',
    () {
      final source = RoomBuilderController(),
          restored = RoomBuilderController();
      final simulation = RoomFriendSimulation(),
          recreated = RoomFriendSimulation();
      addTearDown(source.dispose);
      addTearDown(restored.dispose);
      addTearDown(simulation.dispose);
      addTearDown(recreated.dispose);
      source.friends.clear();
      restored.friends.clear();
      for (var i = 1; i <= 12; i++) {
        final friend = RoomFriend(
          id: 'friend-$i',
          kind: 0,
          level: i,
          discovery: Offset(i.toDouble(), 0),
        );
        source.friends[friend.id] = friend;
        restored.friends[friend.id] = RoomFriend.fromJson(friend.toJson());
        final variation = friend.eyeVariation;
        expect(variation.size, inInclusiveRange(.75, 1.15));
        expect(variation.spacing, inInclusiveRange(.8, 1.2));
        expect(restored.friends[friend.id]!.eyeVariation.size, variation.size);
        expect(
          restored.friends[friend.id]!.eyeVariation.spacing,
          variation.spacing,
        );
      }
      simulation.sync(source);
      recreated.sync(restored);
      final widths = <double>{}, separations = <double>{};
      for (final actor in simulation.actors.values) {
        final geometry = actor.eyes.geometry;
        final left = [
          for (final i in geometry.faces.first) geometry.vertices[i],
        ];
        final right = [
          for (final i in geometry.faces.last) geometry.vertices[i],
        ];
        final xs = left.map((p) => p.x).toList()..sort();
        widths.add(xs.last - xs.first);
        double center(List<Vector3> eye) =>
            eye.fold(0.0, (sum, p) => sum + p.x) / eye.length;
        separations.add(center(right) - center(left));
        expect(
          recreated.actors[actor.id]!.eyes.geometry.vertices,
          orderedEquals(geometry.vertices),
        );
        simulation.sync(source);
        expect(actor.eyes.geometry, same(geometry));
      }
      expect(widths.length, 12);
      expect(separations.length, 12);
    },
  );

  RoomBuilderController world() {
    final w = RoomBuilderController();
    addTearDown(w.dispose);
    return w;
  }

  void place(
    RoomBuilderController w,
    Offset p, [
    RoomItem item = RoomItem.square,
  ]) => expect(w.place(w.preview(item, p)), isNull);
  for (final kind in [RoomItem.square, RoomItem.triangle]) {
    test('discovery, capture, undo and save with $kind', () {
      final w = world();
      expect(w.friends.length, 1);
      expect(w.friends.values.single.collected, false);
      final ghost = w.preview(kind, const Offset(.75, .5));
      expect(w.friends.values.single.collected, false);
      expect(w.place(ghost), isNull);
      expect(w.friends.values.single.collected, true);
      final first = w.friends.values.single;
      expect(w.navigationFor(w.friendRoom(first)!).safe(first.position), true);
      final loaded = RoomBuilderController.fromJson(jsonDecode(w.encode()));
      addTearDown(loaded.dispose);
      expect(loaded.friends[first.id]!.toJson(), first.toJson());
      w.history(false);
      expect(w.friends['friend-1']!.collected, false);
      w.history(true);
      expect(w.friends['friend-1']!.collected, true);
      w.clear();
      expect(w.friends.length, 1);
      expect(w.friends.values.single.collected, false);
    });
  }
  test(
    'one encounter per earned level, and room anchors survive partitions',
    () {
      final w = world();
      place(w, const Offset(.75, .75));
      place(w, const Offset(2.25, .75));
      expect(w.level, 2);
      expect(w.friends.length, 2);
      final discovery = w.friends['friend-2']!;
      expect(
        w.volumes.any((v) => v.object.region.contains(discovery.position)),
        false,
      );
      w.history(false);
      w.history(true);
      expect(w.friends.length, 2);
      place(w, const Offset(1.5, .75), RoomItem.partition);
      expect(w.roomGraph.rooms.length, 2);
      final right = w.volumes.last.id;
      expect(
        w.assignFriend('friend-1', w.roomGraph.roomOfVolume[right]!),
        isNull,
      );
      final f = w.friends['friend-1']!;
      expect(f.homeVolume, right);
      expect(w.delete(w.entities.values.last.id), isNull);
      expect(w.roomGraph.rooms.length, 1);
      expect(w.friendRoom(f), w.roomGraph.rooms.keys.single);
      expect(w.delete(right), isNull);
      expect(f.collected, true);
      expect(f.homeVolume, isNull);
      expect(w.assignFriend(f.id, w.roomGraph.rooms.keys.single), isNull);
    },
  );
  test(
    'pencil and assignment reuse navigation; edits invalidate only affected rooms',
    () {
      final w = world();
      place(w, const Offset(.75, .75));
      place(w, const Offset(2.25, .75));
      place(w, const Offset(1.5, .75), RoomItem.partition);
      final left = w.volumes.first.id, right = w.volumes.last.id;
      final leftRoom = w.roomGraph.roomOfVolume[left]!,
          rightRoom = w.roomGraph.roomOfVolume[right]!;
      final a = w.navigationFor(leftRoom), b = w.navigationFor(rightRoom);
      expect(
        w.draw(left, 'floor', [
          const Offset(.3, .3),
          const Offset(.5, .3),
        ], cut: false),
        isNull,
      );
      expect(w.navigationFor(leftRoom), same(a));
      expect(w.assignFriend('friend-1', rightRoom), isNull);
      expect(w.navigationFor(rightRoom), same(b));
      expect(
        w.place(
          w.preview(
            RoomItem.desk,
            const Offset(.75, .75),
            support: w.surface(left, 'floor'),
          ),
        ),
        isNull,
      );
      expect(w.navigationFor(leftRoom), isNot(same(a)));
      expect(w.navigationFor(rightRoom), same(b));
    },
  );
  test(
    'clearance handles seams, holes, rotated obstacles and diagonal corners',
    () {
      final floors = [
        rectangle(1.5, 1.5),
        rectangle(1.5, 1.5, origin: const Offset(1.5, 0)),
      ];
      final nav = FriendNavigation(floors, []);
      expect(nav.safe(const Offset(1.5, .75)), true);
      expect(
        nav.clearSegment(const Offset(1.4, .75), const Offset(1.6, .75)),
        true,
      );
      final hole = Region(rectangle(1.5, 1.5).outer, [
        rectangle(.3, .3, origin: const Offset(.6, .6)).outer,
      ]);
      final cut = FriendNavigation([hole], []);
      expect(cut.safe(const Offset(.75, .75)), false);
      expect(cut.safe(const Offset(.55, .75)), false);
      expect(
        cut.clearSegment(const Offset(.3, .75), const Offset(1.2, .75)),
        false,
      );
      final obstacle = Region([
        const Offset(.75, .3),
        const Offset(1.1, .65),
        const Offset(.75, 1),
        const Offset(.4, .65),
      ]);
      final n = FriendNavigation([rectangle(1.5, 1.5)], [obstacle]);
      for (final entry in n.neighbors.entries) {
        for (final to in entry.value) {
          final a = FriendNavigation.at(entry.key), b = FriendNavigation.at(to);
          for (var i = 0; i <= 10; i++) {
            expect(n.safe(Offset.lerp(a, b, i / 10)!), true);
          }
        }
      }
      final triangle = FriendNavigation([
        Region([Offset.zero, const Offset(1.5, 0), const Offset(.75, 1.299)]),
      ], []);
      expect(triangle.safe(const Offset(.75, .4)), true);
      expect(triangle.safe(const Offset(.1, .8)), false);
    },
  );
  test(
    'agents remain clear of furniture and each other without graph rebuilds',
    () {
      final w = world();
      place(w, const Offset(.75, .75));
      final home = w.volumes.single.id;
      expect(
        w.place(
          w.preview(
            RoomItem.bed,
            const Offset(1, .85),
            support: w.surface(home, 'floor'),
          ),
        ),
        isNull,
      );
      w.friends['friend-2'] = RoomFriend(
        id: 'friend-2',
        kind: 1,
        level: 2,
        discovery: const Offset(.3, .9),
        collected: true,
      );
      expect(
        w.assignFriend('friend-2', w.roomGraph.roomOfVolume[home]!),
        isNull,
      );
      // Explicit schedules supply the destination; simulation still owns motion.
      assignFixtureResidencies(w);
      w.advancePhase();
      w.advancePhase();
      expect(
        w.setActivityLocation(
          'friend-1',
          w.activeDaytimeSlot(w.friends['friend-1']!),
          ActivityLocation(home, const Offset(.3, 1.1)),
        ),
        isNull,
      );
      final sim = RoomFriendSimulation();
      addTearDown(sim.dispose);
      sim.sync(w);
      final graph = w.objectGraph,
          builds = w.navigationBuilds,
          body = sim.actors['friend-1']!.body.geometry;
      final start = w.friends['friend-1']!.position;
      for (var i = 0; i < 1200; i++) {
        sim.tick(w, 1 / 60);
        for (final f in w.friends.values) {
          final flight = w.traversal[f.id]?.segment;
          if (f.supportLocation != null) {
            expect(w.occupancy.valid(f.supportLocation!), true);
          } else if (flight?.kind != TraversalKind.hop) {
            expect(
              w.navigationFor(w.roomGraph.roomOfVolume[home]!).safe(f.position),
              true,
            );
          }
        }
        final people = w.friends.values.toList();
        expect(
          (people[0].position - people[1].position).distance,
          greaterThanOrEqualTo(friendClearance * 2 - 1e-6),
        );
      }
      expect(w.friends['friend-1']!.position, isNot(start));
      expect(w.navigationBuilds, builds);
      expect(w.objectGraph, same(graph));
      expect(sim.actors['friend-1']!.body.geometry, same(body));
    },
  );
  test('legacy world gains occupants without losing its inventory', () {
    final w = world();
    place(w, const Offset(.75, .75));
    place(w, const Offset(2.25, .75));
    final old = w.toJson()
      ..['version'] = 2
      ..remove('friends');
    final restored = RoomBuilderController.fromJson(old);
    addTearDown(restored.dispose);
    expect(restored.stock, w.stock);
    expect(restored.friends.length, 2);
    expect(restored.friends['friend-1']!.collected, true);
    expect(restored.toJson()['version'], 10);
  });
  test('collected friends remain assignable when there is no free floor', () {
    final w = RoomBuilderController(roomSide: .2);
    addTearDown(w.dispose);
    expect(w.place(w.preview(RoomItem.square, const Offset(.1, .1))), isNull);
    final f = w.friends.values.single;
    expect(f.collected, true);
    expect(f.homeVolume, isNull);
    final before = w.encode();
    expect(
      w.assignFriend(f.id, w.roomGraph.rooms.keys.single),
      'No free floor space',
    );
    expect(w.encode(), before);
  });

  testWidgets(
    'offscreen friend waypoints are optional and open pinned properties when enabled',
    (tester) async {
      final w = world();
      place(w, const Offset(.75, .75));
      place(w, const Offset(2.25, .75));
      await tester.pumpWidget(app(w));
      await tester.pumpAndSettle();
      final zoom = await tester.createGesture(kind: PointerDeviceKind.trackpad);
      final center = tester.getCenter(find.byKey(const Key('room-world')));
      await zoom.panZoomStart(center);
      await zoom.panZoomUpdate(center, scale: 3);
      await zoom.panZoomEnd();
      await tester.pumpAndSettle();
      await tester.drag(
        find.byKey(const Key('room-world')),
        const Offset(-2000, 0),
      );
      await tester.pumpAndSettle();
      final markers = find.byWidgetPredicate(
        (widget) =>
            widget is InkWell &&
            widget.key.toString().contains('friend-waypoint'),
      );
      expect(w.showFriendWaypoints.value, false);
      expect(markers, findsNothing);
      w.showFriendWaypoints.value = true;
      await tester.pumpAndSettle();
      expect(markers, findsWidgets);
      w.showFriendWaypoints.value = false;
      await tester.pumpAndSettle();
      expect(markers, findsNothing);
      w.showFriendWaypoints.value = true;
      await tester.pumpAndSettle();
      final old = tester.widget<RoomFriendOverlay>(
        find.byType(RoomFriendOverlay),
      );
      final scale = old.camera.orthographicScale;
      await tester.tap(markers.first);
      await tester.pumpAndSettle();
      expect(old.selection.selected?.kind, SelectionKind.friend);
      expect(old.camera.orthographicScale, lessThan(scale));
      expect(find.byType(RoomFriendCard), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('moving occupants leave walls opaque and preserve meshes', (
    tester,
  ) async {
    final w = world();
    place(w, const Offset(.75, .75));
    await tester.pumpWidget(MaterialApp(home: RoomBuilderView(controller: w)));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
    final sim = tester
        .widget<RoomFriendOverlay>(find.byType(RoomFriendOverlay))
        .simulation;
    final friend = w.friends['friend-1']!;
    friend.position = const Offset(.75, .3);
    sim.sync(w);
    scene.camera!.setTarget(Vector3(.75, 0, .6));
    scene.camera!.setPosition(Vector3(.75, 1.5, 2.1));
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final wall = scene.meshes.firstWhere(
      (m) => m.id.startsWith('object-0/wall-0-0/'),
    );
    final geometry = wall.geometry, graph = w.objectGraph;
    expect(wall.material.opacity, 1);
    friend.position = const Offset(.75, 1.2);
    sim.sync(w);
    for (var i = 0; i < 4; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    expect(wall.material.opacity, 1);
    expect(scene.meshes.firstWhere((m) => m.id == wall.id), same(wall));
    expect(wall.geometry, same(geometry));
    expect(w.objectGraph, same(graph));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('background lifecycle pauses agents without catch-up', (
    tester,
  ) async {
    final w = world();
    place(w, const Offset(.75, .75));
    await tester.pumpWidget(MaterialApp(home: RoomBuilderView(controller: w)));
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
    final sim = tester
        .widget<RoomFriendOverlay>(find.byType(RoomFriendOverlay))
        .simulation;
    final observer =
        tester.state(find.byType(RoomBuilderView)) as WidgetsBindingObserver;
    expect(sim.simulationSteps, greaterThan(0));
    observer.didChangeAppLifecycleState(AppLifecycleState.paused);
    final steps = sim.simulationSteps;
    await tester.pump(const Duration(seconds: 10));
    expect(sim.simulationSteps, steps);
    observer.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(sim.simulationSteps, greaterThan(steps));
    expect(sim.simulationSteps - steps, lessThanOrEqualTo(3));
    await tester.pumpWidget(const SizedBox());
  });

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('properties, assignment and tracking fit $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final w = world();
      place(w, const Offset(.75, .75));
      place(w, const Offset(2.25, .75));
      place(w, const Offset(1.5, .75), RoomItem.partition);
      await tester.pumpWidget(app(w));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Properties'));
      await tester.pumpAndSettle();
      final panel = tester.widget<RoomProperties>(find.byType(RoomProperties));
      tester
          .widget<RoomFriendOverlay>(find.byType(RoomFriendOverlay))
          .onFriend(w.friends['friend-1']!);
      await tester.pumpAndSettle();
      expect(find.byType(RoomFriendCard), findsOneWidget);
      final residence = find.byKey(const Key('friend-card-residence'));
      await tester.ensureVisible(residence);
      await tester.tap(residence);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('picker-confirm')), findsOneWidget);
      await tester.tap(find.byKey(const Key('picker-cancel')));
      await tester.pumpAndSettle();
      expect(panel.selection.selected, (
        kind: SelectionKind.friend,
        id: 'friend-1',
      ));
      final overlay = tester.widget<RoomFriendOverlay>(
        find.byType(RoomFriendOverlay),
      );
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final target = (kind: SelectionKind.friend, id: 'friend-1');
      final before = projectedBounds(
        target,
        w,
        scene,
        overlay.camera,
        overlay.viewport,
      )!;
      final actor = overlay.simulation.actors['friend-1']!;
      actor.body.setPosition(actor.body.position.clone()..x += .1);
      final after = projectedBounds(
        target,
        w,
        scene,
        overlay.camera,
        overlay.viewport,
      )!;
      expect(after, isNot(before));
      await screenshot(tester, 'friends-properties-${size.width.toInt()}');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
