import 'dart:convert';
import 'dart:io';
import 'package:flatmates/room_builder/store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  test(
    'larger square has 2.25x area and fits three unchanged desks across',
    () {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      expect(
        world.place(world.preview(RoomItem.square, const Offset(.75, .75))),
        isNull,
      );
      final room = world.rooms.single;
      expect(room.object.region.bounds.size, const Size(1.5, 1.5));
      expect(room.object.region.area, closeTo(2.25, 1e-9));
      expect(room.object.depth, 1);
      expect(world.level, 1);
      expect(world.roomSnapTolerance.value, .85);
      for (final x in [.25, .75, 1.25]) {
        expect(
          world.place(
            world.preview(
              RoomItem.desk,
              Offset(x, .5),
              support: world.surface(room.id, 'floor'),
            ),
          ),
          isNull,
        );
      }
      final desks = world.entities.values.where((e) => e.item == RoomItem.desk);
      expect(desks.length, 3);
      for (final desk in desks) {
        expect(desk.object.region.bounds.width, closeTo(.48, 1e-9));
        expect(desk.object.region.bounds.height, closeTo(.25, 1e-9));
        expect(desk.object.depth, .35);
      }
    },
  );

  test(
    'all square/triangle attachments share 1.5-unit edges and keep levels in tiles',
    () {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      for (final first in [RoomItem.square, RoomItem.triangle]) {
        for (final next in [RoomItem.square, RoomItem.triangle]) {
          world.clear();
          world.place(world.preview(first, const Offset(.75, .75)));
          final anchor = world.rooms.single.object.region;
          for (final candidate in attachedFootprints(anchor, next)) {
            expect(sharesFace(anchor, candidate), isTrue);
            expect(anchor.overlaps(candidate), isFalse);
            for (final (a, b) in edges(candidate.outer)) {
              expect((a - b).distance, closeTo(1.5, 1e-8));
            }
            expect(world.preview(next, candidate.bounds.center).valid, isTrue);
          }
          expect(
            world.place(
              world.preview(
                next,
                attachedFootprints(anchor, next).first.bounds.center,
              ),
            ),
            isNull,
          );
          expect(world.adjacency.length, 1);
          expect(world.level, 2);
        }
      }
    },
  );

  test(
    'legacy saves expand once, preserve attachments and fixed-size items, and restore history',
    () {
      final old = RoomBuilderController(roomSide: 1);
      addTearDown(old.dispose);
      old.place(old.preview(RoomItem.square, const Offset(.5, .5)));
      final first = old.rooms.single.id;
      old.place(old.preview(RoomItem.square, const Offset(1.5, .5)));
      final second = old.rooms.last.id;
      old.place(old.preview(RoomItem.triangle, const Offset(.5, -.5)));
      expect(
        old.place(
          old.preview(
            RoomItem.bed,
            const Offset(.5, .5),
            support: old.surface(first, 'floor'),
          ),
        ),
        isNull,
      );
      final bed = old.entities.values.last;
      expect(
        old.place(
          old.preview(
            RoomItem.pillow,
            const Offset(.5, .5),
            support: old.surface(bed.id, 'top'),
          ),
        ),
        isNull,
      );
      final pillow = old.entities.values.last;
      expect(
        old.place(
          old.preview(
            RoomItem.door,
            const Offset(.5, .35),
            support: old.surface(first, 'wall-0-2'),
          ),
        ),
        isNull,
      );
      final door = old.entities.values.last;
      expect(
        old.draw(first, 'wall-0-3', [
          const Offset(.2, .2),
          const Offset(.4, .2),
          const Offset(.4, .4),
          const Offset(.2, .4),
          const Offset(.2, .2),
        ], cut: true),
        isNull,
      );
      expect(
        old.draw(first, 'floor', [
          const Offset(.1, .1),
          const Offset(.2, .1),
        ], cut: false),
        isNull,
      );
      final legacy = old.toJson()..['version'] = 1;
      legacy.remove('roomSide');
      final world = RoomBuilderController.fromJson(legacy);
      addTearDown(world.dispose);
      expect(world.adjacency, old.adjacency);
      expect(world.stock, {
        ...old.stock,
        RoomItem.door: old.stock[RoomItem.door]! + 1,
      });
      expect(world.level, old.level);
      for (final room in world.rooms) {
        expect(
          room.object.region.area,
          closeTo(old.entities[room.id]!.object.region.area * 2.25, 1e-8),
        );
        expect(room.object.depth, 1);
      }
      for (final original in [bed, pillow]) {
        final moved = world.entities[original.id]!;
        expect(
          moved.object.region.bounds.width,
          closeTo(original.object.region.bounds.width, 1e-8),
        );
        expect(
          moved.object.region.bounds.height,
          closeTo(original.object.region.bounds.height, 1e-8),
        );
        expect(moved.support, original.support);
        expect(moved.object.depth, original.object.depth);
      }
      expect(
        world.entities[bed.id]!.object.region.bounds.center,
        const Offset(.75, .75),
      );
      expect(
        world.entities[pillow.id]!.object.region.bounds.center,
        const Offset(.75, .75),
      );
      double area(String id, String face) =>
          world.surface(id, face)!.regions.fold(0, (sum, r) => sum + r.area);
      expect(area(first, 'wall-0-2'), closeTo(1.5 - .3 * .7, 1e-8));
      expect(area(first, 'wall-0-1'), 0);
      expect(area(second, 'wall-0-0'), closeTo(area(first, 'wall-0-1'), 1e-8));
      expect(area(first, 'wall-0-3'), closeTo(1.5 - .04 * 1.5, 1e-8));
      expect(
        world.marks.where((m) => !m.cut).last.points.first.dx,
        closeTo(.15, 1e-8),
      );
      final saved = world.encode();
      final reloaded = RoomBuilderController.fromJson(jsonDecode(saved));
      addTearDown(reloaded.dispose);
      expect(reloaded.encode(), saved); // No second resize on reload.
      expect(world.entities.containsKey(door.id), false);
      expect(world.delete(pillow.id), isNull);
      world.history(false);
      expect(world.encode(), saved);
    },
  );

  test(
    'legacy file is backed up before an upgraded save and only expands once',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'room-size-migration-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final old = RoomBuilderController(roomSide: 1);
      addTearDown(old.dispose);
      old.place(old.preview(RoomItem.square, const Offset(.5, .5)));
      final data = old.toJson()..['version'] = 1;
      data.remove('roomSide');
      final original = jsonEncode(data);
      await File('${directory.path}/world.json').writeAsString(original);
      final store = RoomBuilderStore(directory);
      final loaded = await store.load();
      addTearDown(loaded.dispose);
      expect(loaded.rooms.single.object.region.area, closeTo(2.25, 1e-8));
      expect(
        await File('${directory.path}/world.v1.json').readAsString(),
        original,
      );
      await store.save(loaded);
      final reloaded = await store.load();
      addTearDown(reloaded.dispose);
      expect(reloaded.encode(), loaded.encode());
      expect(
        await File('${directory.path}/world.v1.json').readAsString(),
        original,
      );
    },
  );

  testWidgets(
    'default larger rooms remain centered and expose the additional floor',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final camera = tester
          .widget<SceneView>(find.byType(SceneView))
          .scene
          .camera!;
      expect(camera.target.x, .75);
      expect(camera.target.z, -.75);
      await tester.tap(find.byKey(const Key('room-world')));
      await tester.pumpAndSettle();
      expect(world.rooms.single.object.region.area, closeTo(2.25, 1e-8));
      final floor = world.surface(world.rooms.single.id, 'floor')!;
      for (final x in [.25, .75, 1.25]) {
        world.place(
          world.preview(RoomItem.desk, Offset(x, .5), support: floor),
        );
      }
      await tester.pumpAndSettle();
      await screenshot(tester, 'larger-room');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
