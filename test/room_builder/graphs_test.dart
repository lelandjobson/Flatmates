import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/room_builder/graph_display.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/presentation.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app, screenshot;

void main() {
  RoomBuilderController pair() {
    final w = RoomBuilderController();
    addTearDown(w.dispose);
    for (final p in [const Offset(.75, .75), const Offset(2.25, .75)]) {
      expect(w.place(w.preview(RoomItem.square, p)), isNull);
    }
    return w;
  }

  String partition(RoomBuilderController w, Offset p) {
    expect(w.place(w.preview(RoomItem.partition, p)), isNull);
    return w.entities.values.last.id;
  }

  test(
    'volume topology and logical rooms split, merge and restore independently',
    () {
      final w = pair();
      final topology = w.volumeGraph, rooms = w.roomGraph;
      expect(topology.connections.length, 1);
      expect(rooms.rooms.length, 1);
      final barrier = partition(w, const Offset(1.5, .75));
      expect(w.volumeGraph, same(topology));
      expect(w.roomGraph.rooms.length, 2);
      expect(w.roomGraph.boundaries.values.single, {barrier});
      expect(
        roomDisplayColor(w.roomGraph, w.volumes.first.id),
        isNot(roomDisplayColor(w.roomGraph, w.volumes.last.id)),
      );
      expect(
        w.place(
          w.preview(
            RoomItem.door,
            const Offset(.75, .35),
            support: w.surface(barrier, 'wall-0'),
          ),
        ),
        isNull,
      );
      expect(
        w.roomGraph.rooms.length,
        2,
      ); // A doorway is a room connection, not a merge.
      final saved = RoomBuilderController.fromJson(jsonDecode(w.encode()));
      addTearDown(saved.dispose);
      expect(saved.roomGraph.roomOfVolume, w.roomGraph.roomOfVolume);
      expect(w.delete(barrier), isNull);
      expect(w.roomGraph.rooms.length, 1);
      w.history(false);
      expect(w.roomGraph.rooms.length, 2);
      w.history(true);
      expect(w.roomGraph.rooms.length, 1);
      w.clear();
      expect(w.volumeGraph.volumes, isEmpty);
      expect(w.objectGraph.nodes, isEmpty);
      expect(w.roomGraph.rooms, isEmpty);
    },
  );

  test(
    'alternate paths preserve a room until partitions close the separation',
    () {
      final w = pair();
      for (final p in [const Offset(.75, 2.25), const Offset(2.25, 2.25)]) {
        expect(w.place(w.preview(RoomItem.square, p)), isNull);
      }
      partition(w, const Offset(1.5, .75));
      expect(w.roomGraph.rooms.length, 1);
      expect(w.roomGraph.boundaries, isEmpty);
      partition(w, const Offset(1.5, 2.25));
      expect(w.roomGraph.rooms.length, 2);
      expect(w.roomGraph.boundaries.values.single.length, 2);
    },
  );

  test(
    'proximity uses footprints across volume seams and rejects partition shortcuts',
    () {
      final w = pair();
      final first = w.volumes.first.id, second = w.volumes.last.id;
      final topology = w.volumeGraph, rooms = w.roomGraph;
      expect(
        w.place(
          w.preview(
            RoomItem.desk,
            const Offset(1.1875, .75),
            support: w.surface(first, 'floor'),
          ),
        ),
        isNull,
      );
      final desk = w.entities.values.last.id;
      expect(w.volumeGraph, same(topology));
      expect(w.roomGraph, same(rooms));
      expect(
        w.place(
          w.preview(
            RoomItem.chair,
            const Offset(1.6875, .75),
            support: w.surface(second, 'floor'),
          ),
        ),
        isNull,
      );
      final chair = w.entities.values.last.id;
      expect(w.objectGraph.proximity, contains(orderedEdge(chair, desk)));
      expect(
        w.objectGraph.supports,
        containsAll([(desk, first), (chair, second)]),
      );
      final cached = w.objectGraph;
      w.showGraph.value = false;
      w.showRoomColors.value = false;
      expect(w.objectGraph, same(cached));
      final barrier = partition(w, const Offset(1.5, .75));
      expect(
        w.objectGraph.proximity,
        isNot(contains(orderedEdge(chair, desk))),
      );
      expect(
        w.place(
          w.preview(
            RoomItem.door,
            const Offset(.75, .35),
            support: w.surface(barrier, 'wall-0'),
          ),
        ),
        isNull,
      );
      final door = w.entities.values.last.id;
      expect(w.objectGraph.nodes[door]!.rooms.length, 2);
      expect(w.objectGraph.proximity, contains(orderedEdge(door, chair)));

      for (final p in [const Offset(.75, 2.25), const Offset(2.25, 2.25)]) {
        expect(w.place(w.preview(RoomItem.square, p)), isNull);
      }
      expect(w.roomGraph.rooms.length, 1);
      expect(
        w.objectGraph.proximity,
        isNot(contains(orderedEdge(chair, desk))),
      );
      expect(w.delete(barrier), isNull);
      expect(w.objectGraph.proximity, contains(orderedEdge(chair, desk)));
      expect(w.delete(chair), isNull);
      expect(
        w.objectGraph.proximity.any((e) => e.$1 == chair || e.$2 == chair),
        false,
      );
    },
  );

  test(
    'spanning items and supported children have all floor and room relationships',
    () {
      final w = pair();
      expect(
        w.place(
          w.preview(
            RoomItem.bed,
            const Offset(1.5, .75),
            support: w.surface(w.volumes.first.id, 'floor'),
          ),
        ),
        isNull,
      );
      final bed = w.entities.values.last.id;
      expect(
        w.place(
          w.preview(
            RoomItem.pillow,
            const Offset(1.5, .75),
            support: w.surface(bed, 'top'),
          ),
        ),
        isNull,
      );
      final pillow = w.entities.values.last.id;
      expect(
        w.objectGraph.supports,
        containsAll([for (final v in w.volumes) (bed, v.id), (pillow, bed)]),
      );
      expect(
        w.objectGraph.nodes[pillow]!.rooms,
        w.objectGraph.nodes[bed]!.rooms,
      );
      expect(w.objectGraph.proximity, contains(orderedEdge(bed, pillow)));
    },
  );

  test('diagonal shared edges and partitions are represented exactly', () {
    final w = RoomBuilderController();
    addTearDown(w.dispose);
    w.place(w.preview(RoomItem.triangle, Offset.zero));
    final a = w.volumes.single;
    final next = attachedFootprints(a.object.region, RoomItem.square)[1];
    expect(w.place(w.preview(RoomItem.square, next.bounds.center)), isNull);
    final edge = w.volumeGraph.links.single;
    expect(edge.faceA, 'wall-0-1');
    partition(w, (edge.start + edge.end) / 2);
    expect(w.roomGraph.rooms.length, 2);
  });

  test(
    'exact distance rejects overlapping AABBs of separated diagonal footprints',
    () {
      final a = Region([
        Offset.zero,
        const Offset(2, 2),
        const Offset(2.1, 1.9),
        const Offset(.1, -.1),
      ]);
      final b = Region(a.outer.map((p) => p + const Offset(0, .8)).toList());
      expect(a.bounds.overlaps(b.bounds), true);
      expect(footprintDistance(a, b), closeTo(.6 / math.sqrt(2), 1e-8));
      expect(
        footprintDistance(
          rectangle(1, 1),
          rectangle(1, 1, origin: const Offset(1, 0)),
        ),
        0,
      );
    },
  );

  test(
    'spatial graph rebuild work scales with local neighbors, not all pairs',
    () {
      final report = <Map<String, Object>>[];
      for (final count in [16, 64, 256]) {
        final entities = <String, RoomEntity>{}, objects = <RoomEntity>[];
        for (var i = 0; i < count; i++) {
          final origin = Offset((i % 16) * 1.5, (i ~/ 16) * 1.5);
          final frame = groundFrame('floor-$i'), id = 'volume-$i';
          final volume = RoomEntity(
            RoomItem.square,
            CraftObject(
              id: id,
              planeId: frame.id,
              kind: CraftKind.room,
              region: rectangle(1.5, 1.5, origin: origin),
              depth: 1,
            ),
            frame,
          );
          entities[id] = volume;
          for (final item in [RoomItem.desk, RoomItem.chair]) {
            final center =
                origin + Offset(item == RoomItem.desk ? .4 : .85, .75);
            final objectId = '$id-${item.name}', size = item.size;
            final e = RoomEntity(
              item,
              CraftObject(
                id: objectId,
                planeId: frame.id,
                kind: CraftKind.solidVolume,
                region: rectangle(
                  size.width,
                  size.height,
                  origin: center - Offset(size.width / 2, size.height / 2),
                ),
                depth: item.height,
              ),
              frame,
              support: id,
              face: 'floor',
            );
            objects.add(e);
            entities[objectId] = e;
          }
        }
        final watch = Stopwatch()..start();
        final volumes = VolumeGraph.build(
          entities.values.where((e) => e.item.isRoom),
          side: 1.5,
        );
        final rooms = RoomGraph.build(volumes, []);
        final graph = ObjectGraph.build(
          entities: entities,
          objects: objects,
          volumes: volumes,
          rooms: rooms,
        );
        watch.stop();
        expect(graph.proximity.length, count);
        expect(graph.candidateChecks, lessThan(objects.length * 12));
        expect(volumes.edgeChecks, lessThan(count * 32));
        report.add({
          'volumes': count,
          'objects': objects.length,
          'candidateChecks': graph.candidateChecks,
          'edgeChecks': volumes.edgeChecks,
          'rebuildMs': watch.elapsedMicroseconds / 1000,
        });
      }
      debugPrint('ROOM GRAPH BENCHMARK ${jsonEncode(report)}');
      const path = String.fromEnvironment('ROOM_GRAPH_BENCHMARK');
      if (path.isNotEmpty) {
        File(
          path,
        ).writeAsStringSync(const JsonEncoder.withIndent('  ').convert(report));
      }
    },
  );

  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets('room display and graph toggles default on and fit $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final w = pair();
      partition(w, const Offset(1.5, .75));
      await tester.pumpWidget(app(w));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-graph-overlay')), findsOneWidget);
      final geometry = tester
          .widget<SceneView>(find.byType(SceneView))
          .scene
          .meshes
          .first
          .geometry;
      final graph = w.objectGraph;
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      final colors = find.byKey(const Key('room-colors'));
      final worldList = find
          .descendant(
            of: find.byType(RoomBuilderDevTools),
            matching: find.byType(ListView),
          )
          .first;
      final scrollable = find.descendant(
        of: worldList,
        matching: find.byType(Scrollable),
      );
      await tester.scrollUntilVisible(colors, 100, scrollable: scrollable);
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(colors).value, true);
      await tester.tap(colors);
      await tester.pumpAndSettle();
      expect(w.showRoomColors.value, false);
      expect(
        tester
            .widget<SceneView>(find.byType(SceneView))
            .scene
            .meshes
            .where((m) => m.blobShadow == null && m.id.contains('/floor/'))
            .every((m) => m.material.color == roomFloorColor),
        true,
      );
      final display = find.byKey(const Key('room-graph-display'));
      await tester.scrollUntilVisible(display, 80, scrollable: scrollable);
      await tester.pumpAndSettle();
      await tester.tap(display);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('room-graph-overlay')), findsNothing);
      expect(w.objectGraph, same(graph));
      expect(
        tester
            .widget<SceneView>(find.byType(SceneView))
            .scene
            .meshes
            .first
            .geometry,
        same(geometry),
      );
      await tester.tap(display);
      await tester.pumpAndSettle();
      await screenshot(tester, 'room-graphs-devtools-${size.width.toInt()}');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
