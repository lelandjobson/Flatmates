import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/gameplay/operation_event.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'view_test.dart' show app;

void main() {
  for (final subject in [
    'square',
    'triangle',
    'floor',
    'partition',
    'upgrade',
    'desk',
  ]) {
    testWidgets(
      '$subject placement flashes white and haptics once, never on preview or history',
      (tester) async {
        final w = RoomBuilderController(paperGame: true);
        addTearDown(w.dispose);
        w.friends.clear();
        if (['partition', 'upgrade', 'desk'].contains(subject)) {
          expect(
            w.place(w.preview(RoomItem.floor, const Offset(.75, .75))),
            isNull,
          );
        }
        if (subject == 'partition') {
          expect(
            w.place(w.preview(RoomItem.floor, const Offset(2.25, .75))),
            isNull,
          );
        }
        if (subject == 'desk') {
          final item = CraftItem('desk', ['sage', 'rose']);
          w.paper!.personal.inventory.add(item);
          w.placementItem = item;
        }
        final haptics = <Object?>[];
        tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          (call) async {
            if (call.method == 'HapticFeedback.vibrate') {
              haptics.add(call.arguments);
            }
            return null;
          },
        );
        addTearDown(
          () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            SystemChannels.platform,
            null,
          ),
        );
        await tester.pumpWidget(app(w));
        await tester.pumpAndSettle();
        final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
        final events = <OperationEvent>[];
        final sub = w.operationEvents.listen(events.add);
        addTearDown(sub.cancel);
        haptics.clear();
        final proposal = w.preview(
          subject == 'upgrade'
              ? RoomItem.square
              : RoomItem.values.byName(subject),
          subject == 'partition'
              ? const Offset(1.5, .75)
              : const Offset(.75, .75),
          support: subject == 'desk'
              ? w.surface(w.volumes.first.id, 'floor')
              : null,
        );
        expect(proposal.valid, true, reason: proposal.issue);
        expect(events, isEmpty);
        expect(haptics, isEmpty);
        expect(w.place(proposal), isNull);
        await tester.pump();
        expect(events.single.opcode, OperationOpcode.entityPlaced);
        final id = events.single.entityId!;
        expect(haptics, ['HapticFeedbackType.lightImpact']);
        final dynamic state = tester.state(find.byType(RoomBuilderView));
        expect(state.creationAnimations.keys, [id]);
        await tester.pump(const Duration(milliseconds: 40));
        final arriving = scene.meshes.where((m) => m.id.startsWith('$id/'));
        expect(arriving, isNotEmpty);
        expect(arriving.every((m) => m.material.color == Colors.white), true);
        expect(
          arriving.any(
            (m) =>
                m.visible && m.material.opacity > 0 && m.material.opacity < 1,
          ),
          true,
        );
        await tester.pump(const Duration(milliseconds: 190));
        final midway = {
          for (final m in scene.meshes.where((m) => m.id.startsWith('$id/')))
            m.id: m.material.color,
        };
        expect(midway.values.every((c) => c != Colors.white), true);
        await tester.pumpAndSettle();
        final settled = {
          for (final m in scene.meshes.where((m) => m.id.startsWith('$id/')))
            m.id: m.material.color,
        };
        expect(settled, isNot(midway));
        expect(state.creationAnimations, isEmpty);
        if (subject == 'desk') expect(settled.values.toSet(), hasLength(2));
        events.clear();
        haptics.clear();
        expect(w.place(proposal), isNotNull);
        await tester.pumpAndSettle();
        expect(
          events.where((e) => e.opcode == OperationOpcode.entityPlaced),
          isEmpty,
        );
        expect(haptics, isEmpty);
        events.clear();
        w.history(false);
        w.history(true);
        await tester.pumpAndSettle();
        expect(
          events.where((e) => e.opcode == OperationOpcode.entityPlaced),
          isEmpty,
        );
        expect(haptics, isEmpty);
        expect(state.creationAnimations, isEmpty);
        expect({
          for (final m in scene.meshes.where((m) => m.id.startsWith('$id/')))
            m.id: m.material.color,
        }, settled);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('reduced motion keeps placement haptics without animating', (
    tester,
  ) async {
    final w = RoomBuilderController()..friends.clear();
    addTearDown(w.dispose);
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: RoomBuilderView(controller: w, animateFriends: false),
        ),
      ),
    );
    await tester.pumpAndSettle();
    haptics.clear();
    expect(w.place(w.preview(RoomItem.square, const Offset(.75, .75))), isNull);
    await tester.pumpAndSettle();
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    final dynamic state = tester.state(find.byType(RoomBuilderView));
    expect(state.creationAnimations, isEmpty);
    await tester.pumpWidget(const SizedBox());
  });
}
