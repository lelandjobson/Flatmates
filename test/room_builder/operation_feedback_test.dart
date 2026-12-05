import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/gameplay/operation_event.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/focus_reticle.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/screens/pipeline_node_editor.dart';
import 'package:flatmates/pipeline/examples.dart';
import 'package:flatmates/pipeline/painter.dart';
import 'package:flatmates/ui/game/operation_cursor.dart';
import 'package:flatmates/ui/game/view_crosshair.dart';

void main() {
  test(
    'rejections emit typed opcodes without changing world state or history',
    () {
      final world = RoomBuilderController(roomSide: 1);
      addTearDown(world.dispose);
      final events = <OperationEvent>[];
      final subscription = world.operationEvents.listen(events.add);
      addTearDown(subscription.cancel);
      // Merely hovering an invalid preview is silent.
      final invalid = world.preview(RoomItem.door, Offset.zero);
      expect(events, isEmpty);
      final before = world.encode();
      world.place(invalid);
      expect(events.single.opcode, OperationOpcode.placementRejected);
      expect(world.encode(), before);
      expect(world.canUndo, isFalse);
      world.place(world.preview(RoomItem.square, const Offset(.5, .5)));
      final first = world.rooms.first.id;
      world.place(world.preview(RoomItem.square, const Offset(1.5, .5)));
      final middle = world.rooms.last.id;
      world.place(world.preview(RoomItem.square, const Offset(2.5, .5)));
      final populated = world.encode();
      world.delete(middle);
      world.draw(first, 'roof', [const Offset(.2, .2)], cut: false);
      world.draw(first, 'roof', [
        const Offset(.2, .2),
        const Offset(.5, .2),
        const Offset(.5, .5),
      ], cut: true);
      expect(
        events
            .where(
              (e) =>
                  e.opcode != OperationOpcode.volumeCreated &&
                  e.opcode != OperationOpcode.friendCollected,
            )
            .map((e) => e.opcode),
        [
          OperationOpcode.placementRejected,
          OperationOpcode.deletionRejected,
          OperationOpcode.drawingRejected,
          OperationOpcode.cuttingRejected,
        ],
      );
      expect(world.encode(), populated);
      world.history(false);
      expect(world.rooms.length, 2); // Rejections did not add history.
    },
  );

  testWidgets('invalid world tap pulses red without a bottom alert', (
    tester,
  ) async {
    final world = RoomBuilderController(roomSide: 1);
    addTearDown(world.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: RoomBuilderView(controller: world, animateFriends: false),
      ),
    );
    await tester.pumpAndSettle();
    await tester.drag(
      find.byKey(const Key('catalog-rows')),
      const Offset(0, -64),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('catalog-window')));
    await tester.pumpAndSettle();
    final before = world.encode();
    Color color() =>
        (tester
                    .widget<CustomPaint>(
                      find.byWidgetPredicate(
                        (w) =>
                            w is CustomPaint &&
                            w.painter is RoomFocusReticlePainter,
                      ),
                    )
                    .painter!
                as RoomFocusReticlePainter)
            .color;
    final normal = color();
    await tester.tap(find.byKey(const Key('room-world')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    final active = color();
    expect(active, isNot(normal));
    expect(active.r, greaterThan(active.g));
    expect(find.byType(SnackBar), findsNothing);
    expect(world.encode(), before);
    await tester.pumpAndSettle();
    expect(color(), normal);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'listener restarts repeated feedback, swaps streams and disposes cleanly',
    (tester) async {
      final a = StreamController<OperationEvent>.broadcast(sync: true);
      final b = StreamController<OperationEvent>.broadcast(sync: true);
      addTearDown(a.close);
      addTearDown(b.close);
      Widget app(Stream<OperationEvent> events) =>
          MaterialApp(home: OperationCursor(events: events, visible: false));
      const rejected = OperationEvent(
        OperationOpcode.cuttingRejected,
        reason: 'Invalid cut',
      );
      await tester.pumpWidget(app(a.stream));
      a.add(rejected);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      a.add(rejected);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        tester.widget<ViewCrosshair>(find.byType(ViewCrosshair)).visible,
        isTrue,
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<ViewCrosshair>(find.byType(ViewCrosshair)).visible,
        isFalse,
      );
      await tester.pumpWidget(app(b.stream));
      a.add(rejected);
      await tester.pump();
      expect(
        tester.widget<ViewCrosshair>(find.byType(ViewCrosshair)).visible,
        isFalse,
      );
      b.add(rejected);
      await tester.pump();
      expect(
        tester.widget<ViewCrosshair>(find.byType(ViewCrosshair)).visible,
        isTrue,
      );
      await tester.pumpWidget(const SizedBox());
      b.add(rejected);
      await tester.pump();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reduced motion uses a brief static red cursor', (tester) async {
    final events = StreamController<OperationEvent>.broadcast(sync: true);
    addTearDown(events.close);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: OperationCursor(events: events.stream, visible: false),
        ),
      ),
    );
    events.add(
      const OperationEvent(
        OperationOpcode.deletionRejected,
        reason: 'Keep rooms connected',
      ),
    );
    await tester.pump();
    final cursor = tester.widget<ViewCrosshair>(find.byType(ViewCrosshair));
    expect(cursor.color, const Color(0xffff554f));
    expect(cursor.diameter, kReticleDiameter);
    await tester.pumpAndSettle();
    expect(
      tester.widget<ViewCrosshair>(find.byType(ViewCrosshair)).visible,
      isFalse,
    );
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'embedded editor rejection uses opcode cursor feedback, never a snackbar',
    (tester) async {
      final definition = deskExample();
      definition.node('cut')!.commands.clear();
      definition.node('cut')!.outputs.clear();
      await tester.pumpWidget(
        MaterialApp(
          home: PipelineNodeEditor(
            definition: definition,
            nodeId: 'cut',
            embedded: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Scissors'));
      await tester.pumpAndSettle();
      final canvas = find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is PipelinePaperPainter,
      );
      final rect = tester.getRect(canvas);
      final gesture = await tester.startGesture(
        rect.topLeft + const Offset(12, 12),
      );
      await gesture.moveBy(const Offset(80, 0));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      final cursor = tester.widget<ViewCrosshair>(find.byType(ViewCrosshair));
      expect(cursor.visible, isTrue);
      expect(cursor.color.r, greaterThan(cursor.color.g));
      expect(find.byType(SnackBar), findsNothing);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );
}
