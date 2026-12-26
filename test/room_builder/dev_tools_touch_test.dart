import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/ui/game/dev_tools_button.dart';
import 'view_test.dart' show app;

void main() {
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets(
      'devtools padding is tappable immediately without operating the world at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final world = RoomBuilderController(roomSide: 1);
        addTearDown(world.dispose);
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        final button = tester.getRect(find.byType(DevToolsButton));
        final label = tester.getRect(find.text('devtools'));
        final rotation = tester.getRect(find.byTooltip('Rotate left'));
        final viewport = tester.getRect(find.byKey(const Key('room-world')));
        expect(button.topLeft, const Offset(8, 8));
        expect(button.width, greaterThanOrEqualTo(80));
        expect(button.height, greaterThanOrEqualTo(48));
        expect(button.bottom, lessThanOrEqualTo(rotation.top));
        expect(viewport, Offset.zero & size);
        expect(viewport.contains(button.bottomRight), isTrue);
        final before = world.encode();
        for (final at in [
          Offset(button.center.dx, button.top + 3),
          Offset(button.center.dx, button.bottom - 3),
          Offset(button.right - 3, button.center.dy),
        ]) {
          expect(label.contains(at), isFalse);
          await tester.tapAt(at);
          await tester.pump(); // No double-tap wait.
          expect(find.byType(RoomBuilderDevTools), findsOneWidget);
          final panel = tester.getRect(find.byType(RoomBuilderDevTools));
          expect(panel.top, greaterThan(button.bottom));
          expect(panel.bottom, lessThanOrEqualTo(size.height));
          expect(world.encode(), before);
          await tester.tapAt(at); // The same target dismisses via the backdrop.
          await tester.pump();
          expect(find.byType(RoomBuilderDevTools), findsNothing);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
    testWidgets('devtools dropdown opens above its overlay at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await tester.tap(find.text('devtools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Renderer'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('auto'));
      await tester.pumpAndSettle();
      final option = find.widgetWithText(MenuItemButton, 'canvas');
      expect(option.hitTestable(), findsOneWidget);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(
        tester.widget<SceneView>(find.byType(SceneView)).renderer!.requested,
        SceneBackend.canvas,
      );
      expect(find.byType(RoomBuilderDevTools), findsOneWidget);
      expect(world.rooms, isEmpty);
      await tester.tap(find.byTooltip('Close devtools'));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    });
  }
}
