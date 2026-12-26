import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/context_control.dart';

void main() {
  testWidgets(
    'thoughts shrink before actions grow, reverse smoothly, and ignore outgoing input',
    (tester) async {
      var actions = false;
      late StateSetter update;
      var thoughtsTapped = 0, actionsTapped = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return Center(
                child: SizedBox(
                  width: 44,
                  height: 44,
                  child: RoomContextControl(
                    showActions: actions,
                    thought: GestureDetector(
                      onTap: () => thoughtsTapped++,
                      child: const SizedBox.expand(
                        child: ColoredBox(color: Colors.white),
                      ),
                    ),
                    actions: GestureDetector(
                      onTap: () => actionsTapped++,
                      child: const SizedBox.expand(
                        child: ColoredBox(color: Colors.yellow),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
      );
      double scale(bool actions) => tester
          .widget<Transform>(
            find.byKey(
              ValueKey(
                actions ? 'context-action-scale' : 'context-thought-scale',
              ),
              skipOffstage: false,
            ),
          )
          .transform
          .entry(0, 0);
      final at = tester.getCenter(find.byType(RoomContextControl));
      expect(scale(false), 1);
      expect(scale(true), 0);
      update(() => actions = true);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 65));
      expect(scale(false), inExclusiveRange(0, 1));
      expect(scale(true), 0);
      await tester.tapAt(at);
      expect(thoughtsTapped, 0);
      expect(actionsTapped, 0);
      await tester.pump(const Duration(milliseconds: 65));
      expect(scale(false), 0);
      expect(scale(true), 0);
      await tester.pump(const Duration(milliseconds: 65));
      expect(scale(true), inExclusiveRange(0, 1));
      expect(scale(false), 0);
      final before = scale(true);
      update(() => actions = false);
      await tester.pump();
      expect(scale(true), before);
      await tester.pump(const Duration(milliseconds: 65));
      expect(scale(true), 0);
      expect(scale(false), 0);
      await tester.pumpAndSettle();
      expect(scale(false), 1);
      expect(scale(true), 0);
      await tester.tapAt(at);
      expect(thoughtsTapped, 1);
      update(() => actions = true);
      await tester.pumpAndSettle();
      await tester.tapAt(at);
      expect(actionsTapped, 1);
      expect(find.byType(RoomContextControl), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('reduced motion swaps the shared control immediately', (
    tester,
  ) async {
    Widget app(bool actions) => MaterialApp(
      home: MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: Center(
          child: SizedBox(
            width: 44,
            height: 44,
            child: RoomContextControl(
              showActions: actions,
              thought: const Text('Thought'),
              actions: const Text('Move'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpWidget(app(false));
    expect(find.text('Thought'), findsOneWidget);
    expect(find.text('Move'), findsNothing);
    await tester.pumpWidget(app(true));
    expect(find.text('Thought'), findsNothing);
    expect(find.text('Move'), findsOneWidget);
    expect(tester.binding.transientCallbackCount, 0);
  });
}
