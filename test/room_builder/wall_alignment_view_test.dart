import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/presentation.dart'
    show faceSurfaceOffset;
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/room_builder/friend_navigation.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'move_test.dart' show world, furniture;
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final friend in [false, true]) {
    testWidgets(
      'reticle wall alignment previews and commits ${friend ? 'friends' : 'furniture'}; disabled uses floor ray',
      (tester) async {
        const size = Size(390, 844);
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final w = world();
        final desk = friend
            ? null
            : furniture(w, RoomItem.desk, const Offset(.75, .75));
        await tester.pumpWidget(app(w));
        await tester.pumpAndSettle();
        final dynamic state = tester.state(find.byType(RoomBuilderView));
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        final selection = state.selection as RoomSelection;
        final target = (
          kind: friend ? SelectionKind.friend : SelectionKind.object,
          id: friend ? 'friend-1' : desk!.id,
        );
        await tester.tap(find.byTooltip('Properties'));
        await tester.pumpAndSettle();
        state.navigation.animateLookAt(
          selection.center(target, w, scene)!,
          preserveHeight: true,
        );
        await tester.pumpAndSettle();
        selection.select(target);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('selection-move')));
        await tester.pumpAndSettle();
        final walls =
            w.surfaces
                .where(
                  (s) =>
                      s.wall &&
                      s.regions.isNotEmpty &&
                      s.owner == w.rooms.first.id &&
                      (state.visible as Set).contains('${s.owner}/${s.key}'),
                )
                .toList()
              ..sort(
                (a, b) =>
                    (b.frame.origin - scene.camera!.position).length.compareTo(
                      (a.frame.origin - scene.camera!.position).length,
                    ),
              );
        final wall = walls.first;
        final aim = wall.frame.point(
          Offset(wall.frame.region.bounds.center.dx, .4),
          faceSurfaceOffset(scene.camera!, wall.frame),
        );
        state.navigation.animateLookAt(aim, preserveHeight: true);
        await tester.pumpAndSettle();
        final anchor = w.wallFloorTarget(
          wall,
          wall.frame.region.bounds.center.dx,
          scene.camera!.position,
          halfAlong: friend
              ? friendWallClearance
              : RoomItem.desk.size.width / 2,
          halfDepth: friend
              ? friendWallClearance
              : RoomItem.desk.size.height / 2,
        )!;
        final expected = anchor.floor.frame.point(anchor.point);
        Vector3 heldPosition() {
          if (friend) {
            return scene.meshes
                .singleWhere((m) => m.id == '@move/@friend/friend-1/body')
                .position;
          }
          final mesh = scene.meshes.firstWhere(
            (m) => m.id.startsWith('@move/${desk!.id}/'),
          );
          return mesh.position;
        }

        final snapped = heldPosition().clone();
        final before = w.encode();
        w.wallAlignment.value = false;
        await tester.pumpAndSettle();
        expect((heldPosition() - snapped).length, greaterThan(.05));
        w.wallAlignment.value = true;
        await tester.pumpAndSettle();
        expect((heldPosition() - snapped).length, lessThan(.001));
        expect(w.encode(), before);
        await screenshot(
          tester,
          friend ? 'wall-aligned-friend' : 'wall-aligned-furniture',
        );
        await tester.tapAt(const Offset(60, 180));
        await tester.pumpAndSettle();
        final actual = friend
            ? w.friends['friend-1']!.position
            : w.entities[desk!.id]!.object.region.bounds.center;
        expect(
          (actual - Offset(expected.x, -expected.z)).distance,
          lessThan(.002),
        );
        expect(scene.meshes.any((m) => m.id.startsWith('@move/')), false);
        w.history(false);
        expect(w.encode(), before);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'new furniture targets a wall base and the Devtools toggle changes its preview immediately',
    (tester) async {
      final w = world();
      await tester.pumpWidget(app(w));
      await tester.pumpAndSettle();
      final dynamic state = tester.state(find.byType(RoomBuilderView));
      final wall = w.surfaces.firstWhere(
        (s) =>
            s.wall &&
            s.regions.isNotEmpty &&
            (state.visible as Set).contains('${s.owner}/${s.key}'),
      );
      state.selected = RoomItem.desk;
      state.navigation.animateLookAt(
        wall.frame.point(Offset(wall.frame.region.bounds.center.dx, .4)),
        preserveHeight: true,
      );
      await tester.pumpAndSettle();
      final aligned = (state.preview as RoomPlacement).entity!;
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      final toggle = find.byKey(const Key('wall-alignment'));
      await tester.scrollUntilVisible(
        toggle,
        150,
        scrollable: find.descendant(
          of: find.byType(ListView).first,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.widget<SwitchListTile>(toggle).value, true);
      await screenshot(tester, 'wall-alignment-devtools');
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(w.wallAlignment.value, false);
      final loose = (state.preview as RoomPlacement).entity;
      expect(
        loose?.object.region.bounds.center,
        isNot(aligned.object.region.bounds.center),
      );
      await tester.tap(find.byTooltip('Close devtools'));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
