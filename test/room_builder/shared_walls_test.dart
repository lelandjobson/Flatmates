import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/render_cache.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final first in [RoomItem.square, RoomItem.triangle]) {
    for (final second in [RoomItem.square, RoomItem.triangle]) {
      test(
        '${first.name}/${second.name} opens every shared edge, including diagonals',
        () {
          for (
            var edge = 0;
            edge < (first == RoomItem.square ? 4 : 3);
            edge++
          ) {
            final world = RoomBuilderController();
            addTearDown(world.dispose);
            expect(world.place(world.preview(first, Offset.zero)), isNull);
            final a = world.rooms.single;
            final before = world.surfaces;
            final candidate = attachedFootprints(a.object.region, second)[edge];
            expect(
              world.place(world.preview(second, candidate.bounds.center)),
              isNull,
            );
            final b = world.rooms.last;
            expect(world.sharedWalls(a), {'wall-0-$edge'});
            expect(world.sharedWalls(b).length, 1);
            final cache = RoomRenderCache();
            for (final room in [a, b]) {
              final shared = world.sharedWalls(room);
              for (final s in world.surfaces.where((s) => s.owner == room.id)) {
                if (shared.contains(s.key)) {
                  expect(s.regions, isEmpty);
                  expect(cache.surfaceGeometry(s), isEmpty);
                  expect(
                    world
                        .preview(
                          RoomItem.window,
                          const Offset(.5, .5),
                          support: s,
                        )
                        .valid,
                    isFalse,
                  );
                } else {
                  expect(
                    s.regions.fold<double>(0, (n, r) => n + r.area),
                    closeTo(s.frame.region.area, 1e-8),
                  );
                }
              }
            }
            expect(world.surfaces, isNot(same(before)));
            world.history(false);
            expect(world.sharedWalls(a), isEmpty);
            expect(world.surface(a.id, 'wall-0-$edge')!.regions, isNotEmpty);
            world.history(true);
            expect(world.surface(a.id, 'wall-0-$edge')!.regions, isEmpty);
          }
        },
      );
    }
  }

  test(
    'a room joining two neighbors removes both walls and keeps exterior corners',
    () {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      for (final p in [
        const Offset(.75, .75),
        const Offset(2.25, .75),
        const Offset(.75, 2.25),
      ]) {
        expect(world.place(world.preview(RoomItem.square, p)), isNull);
      }
      final first = world.rooms.first;
      expect(
        world.place(world.preview(RoomItem.square, const Offset(2.25, 2.25))),
        isNull,
      );
      final last = world.rooms.last;
      expect(world.sharedWalls(last).length, 2);
      expect(world.adjacency, isNot(contains((first.id, last.id))));
      expect(
        world.surfaces.where((s) => s.wall && s.regions.isNotEmpty).length,
        8,
      );
      expect(world.delete(last.id), isNull);
      expect(
        world.surfaces.where((s) => s.wall && s.regions.isNotEmpty).length,
        8,
      );
      world.history(false);
      expect(world.sharedWalls(world.rooms.last).length, 2);
    },
  );

  testWidgets(
    'mobile scene drops shared wall meshes immediately after placement',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, Offset.zero));
      final first = world.rooms.single;
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      world.place(world.preview(RoomItem.square, const Offset(2.25, .75)));
      final second = world.rooms.last;
      await tester.pump();
      void expectNoSharedMeshes() {
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        for (final room in [first, second]) {
          for (final key in world.sharedWalls(room)) {
            expect(
              scene.meshes.where((m) => m.id.startsWith('${room.id}/$key/')),
              isEmpty,
            );
          }
        }
      }

      expectNoSharedMeshes();
      await tester.pumpAndSettle();
      expectNoSharedMeshes();
      await screenshot(tester, 'open-connected-rooms');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
