import 'editing_helpers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/trash_highlight.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);

  RoomBuilderController fixture({RoomItem item = RoomItem.chair}) {
    final w = RoomBuilderController(paperGame: true);
    addTearDown(w.dispose);
    w.place(w.preview(RoomItem.floor, const Offset(.75, .75)));
    w.paper!.personal.inventory.add(CraftItem(item.name, ['sage']), 2);
    for (final x in [.4, 1.05]) {
      expect(
        w.place(
          w.preview(
            item,
            Offset(x, .95),
            support: w.surface(w.rooms.single.id, 'floor'),
            snap: false,
          ),
        ),
        isNull,
      );
    }
    w.showGraph.value = false;
    return w;
  }

  Future<void> aim(
    WidgetTester tester,
    RoomBuilderController w,
    Offset at,
  ) async {
    final camera = tester
        .widget<SceneView>(find.byType(SceneView))
        .scene
        .camera!;
    camera.setTarget(Vector3(at.dx, 0, -at.dy));
    camera.setPosition(Vector3(at.dx, 5, -at.dy));
    camera.setUp(Vector3(0, 0, -1));
    camera.orthographicScale = 1.5;
    w.showRoomColors.value = !w.showRoomColors.value;
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, RoomBuilderController w) async {
    await tester.pumpWidget(app(w));
    await tester.pumpAndSettle();
    selectRoomEditTool(tester, RoomEditTool.scissors);
    await tester.pumpAndSettle();
    selectRoomEditTool(tester, RoomEditTool.trash);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('edit-target-filters')), findsNothing);
  }

  String? target(WidgetTester tester) {
    final finder = find.byKey(const Key('trash-highlight'));
    return finder.evaluate().isEmpty
        ? null
        : (tester.widget<CustomPaint>(finder).painter!
                  as RoomTrashHighlightPainter)
              .owner;
  }

  testWidgets(
    'mouse hover glows red, exit clears it, and one click deletes the hovered craft',
    (tester) async {
      final w = fixture();
      await open(tester, w);
      await aim(tester, w, const Offset(.75, .75));
      final view = find.byKey(const Key('room-world'));
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final chair = w.entities.values.firstWhere(
        (e) => e.item == RoomItem.chair,
      );
      final origin = tester.getTopLeft(view);
      final at =
          origin +
          scene.camera!.projectToScreen(
            Vector3(.4, .25, -.95),
            tester.getSize(view),
          )!;
      final before = w.encode();
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(1, 1));
      await mouse.moveTo(at);
      await tester.pump();
      expect(target(tester), chair.id);
      expect(
        scene.meshes
            .where((m) => m.id.startsWith('${chair.id}/'))
            .every(
              (m) =>
                  m.material.color == roomTrashColor && m.material.opacity == 1,
            ),
        true,
      );
      expect(w.encode(), before);
      await screenshot(tester, 'trash-mouse');
      await mouse.moveTo(const Offset(1, 1));
      await tester.pump();
      expect(target(tester), isNull);
      expect(
        scene.meshes
            .where((m) => m.id.startsWith('${chair.id}/'))
            .any((m) => m.material.color == roomTrashColor),
        false,
      );
      await mouse.moveTo(at);
      await tester.pump();
      await mouse.down(at);
      await mouse.up();
      await tester.pump();
      expect(w.entities.containsKey(chair.id), false);
      expect(
        w.entities.values.where((e) => e.item == RoomItem.chair),
        hasLength(1),
      );
      expect(
        w.paper!.personal.inventory.count(CraftItem('chair', ['sage'])),
        1,
      );
      await mouse.removePointer();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'touch deletes the reticle target rather than the touched background',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final w = fixture();
      await open(tester, w);
      final chairs = w.entities.values
          .where((e) => e.item == RoomItem.chair)
          .toList();
      await aim(tester, w, const Offset(.4, .95));
      expect(target(tester), chairs.first.id);
      await aim(tester, w, const Offset(1.05, .95));
      expect(target(tester), chairs.last.id);
      await screenshot(tester, 'trash-touch');
      await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('room-world'))) +
            const Offset(12, 300),
      );
      await tester.pump();
      expect(w.entities.containsKey(chairs.last.id), false);
      expect(w.entities.containsKey(chairs.first.id), true);
      expect(w.rooms, hasLength(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'blocked work-area removal reports its reason and switching tools clears the red highlight',
    (tester) async {
      final w = fixture(item: RoomItem.desk);
      final desk = w.entities.values.firstWhere((e) => e.item == RoomItem.desk);
      w.paper!.spaces[desk.id]!.paper['white'] = 1;
      await open(tester, w);
      await aim(tester, w, const Offset(.4, .95));
      expect(target(tester), desk.id);
      final before = w.encode();
      await tester.tapAt(
        tester.getTopLeft(find.byKey(const Key('room-world'))) +
            const Offset(12, 300),
      );
      await tester.pumpAndSettle();
      expect(w.encode(), before);
      expect(find.text('Empty the work area first'), findsOneWidget);
      selectRoomEditTool(tester, RoomEditTool.move);
      await tester.pumpAndSettle();
      expect(target(tester), isNull);
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      expect(
        scene.meshes.any((m) => m.material.color == roomTrashColor),
        false,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );
}
