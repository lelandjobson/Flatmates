import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/pipeline/model.dart';
import 'package:flatmates/pipeline/limits.dart';
import 'package:flatmates/screens/pipeline_node_editor.dart';
import 'package:flatmates/screens/friend_pipeline_view.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'pipeline_gestures_test.dart' show draw;

void main() {
  for (final size in [const Size(320, 568), const Size(844, 390)]) {
    testWidgets('skill four board has sixteen reachable squares at $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.friends['friend-1'] = RoomFriend(
        id: 'friend-1',
        kind: 0,
        level: 1,
        discovery: Offset.zero,
        collected: true,
        skillLevel: 4,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: FriendPipelineView(world: world, friendId: 'friend-1'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('0/48 actions'), findsOneWidget);
      for (final cell in friendPipelineCells(4)) {
        expect(
          find
              .byKey(ValueKey('friend-module-${cell.x}-${cell.y}'))
              .hitTestable(),
          findsOneWidget,
        );
      }
      await tester.tap(find.byKey(const ValueKey('friend-module-3-3')));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('Move'),
        100,
        scrollable: find.descendant(
          of: find.byType(BottomSheet),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(find.text('Move'));
      await tester.pumpAndSettle();
      expect(find.byType(PipelineNodeEditor), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
  testWidgets(
    'recorded actions enforce a shared budget; undo and redo restore the count',
    (tester) async {
      var saved = PipelineDefinition(
        cells: friendPipelineCells(1),
        nodes: [
          PipelineNode(
            id: 'paper',
            cell: (x: 0, y: 0),
            kind: ModuleKind.paper,
            width: 4,
            height: 2,
            outputs: {'paper:paper': Port.e},
          ),
          PipelineNode(
            id: 'move',
            cell: (x: 1, y: 0),
            kind: ModuleKind.move,
            commands: [
              for (var i = 0; i < 7; i++)
                PipelineCommand(
                  id: 'm$i',
                  kind: CommandKind.move,
                  targets: ['paper:paper'],
                  points: [Offset.zero],
                ),
            ],
          ),
        ],
        links: [const PipelineLink('paper', Port.e, 'move')],
      );
      await tester.pumpWidget(
        MaterialApp(
          home: PipelineNodeEditor(
            definition: saved,
            nodeId: 'move',
            friendSkill: 1,
            onChanged: (d) => saved = d,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('8/9 actions'), findsOneWidget);
      await draw(tester, const Offset(2, 1), const Offset(3, 1));
      expect(pipelineActions(saved), 9);
      expect(find.byTooltip('Rotate'), findsNothing);
      expect(find.byTooltip('Scissors'), findsNothing);
      await draw(tester, const Offset(3, 1), const Offset(4, 1));
      expect(pipelineActions(saved), 9);
      expect(find.textContaining('across all modules'), findsOneWidget);
      await tester.tap(find.byTooltip('Undo'));
      await tester.pumpAndSettle();
      expect(pipelineActions(saved), 8);
      await tester.tap(find.byTooltip('More tools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Redo'));
      await tester.pumpAndSettle();
      expect(pipelineActions(saved), 9);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
