import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/ui/game/side_workspace.dart';

void main() {
  for (final fromLeft in [true, false]) {
    testWidgets(
      'panel stays inset on every edge and blurs while sliding ($fromLeft)',
      (tester) async {
        final controller = AnimationController(
          vsync: const TestVSync(),
          duration: SideWorkspace.entranceDuration,
          reverseDuration: SideWorkspace.exitDuration,
        );
        addTearDown(controller.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SideWorkspace(
                animation: controller,
                insets: const EdgeInsets.all(20),
                fromLeft: fromLeft,
                onDismiss: () {},
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
        final surface = find.byKey(const Key('workspace-panel-surface'));
        final hiddenBounds = tester.getRect(surface);
        double dimming() => tester
            .widget<ColoredBox>(
              find.descendant(
                of: find.byKey(const Key('workspace-panel-blur')),
                matching: find.byType(ColoredBox),
              ),
            )
            .color
            .a;
        controller.forward();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 70));
        expect(tester.getRect(surface), isNot(hiddenBounds));
        expect(dimming(), greaterThan(0));
        expect(dimming(), lessThan(.18));
        await tester.pump(const Duration(milliseconds: 70));
        expect(tester.getRect(surface), isNot(hiddenBounds));
        expect(dimming(), lessThan(.18));
        await tester.pump(const Duration(milliseconds: 210));
        expect(tester.getRect(surface), isNot(hiddenBounds));
        expect(dimming(), lessThan(.18));
        await tester.pumpAndSettle();
        final rect = tester.getRect(surface);
        expect(rect.left, 20);
        expect(rect.right, 780);
        expect(rect.top, 20);
        expect(rect.bottom, 580);
        final decoration =
            tester.widget<DecoratedBox>(surface).decoration as BoxDecoration;
        expect(decoration.gradient, isA<LinearGradient>());
        final radius = decoration.borderRadius! as BorderRadius;
        expect(radius, BorderRadius.circular(22));
        controller.reverse();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 330));
        expect(tester.getRect(surface), isNot(hiddenBounds));
        expect(dimming(), greaterThan(0));
        expect(dimming(), lessThan(.18));
        await tester.pump(const Duration(milliseconds: 55));
        expect(dimming(), lessThan(.18));
        await tester.pumpAndSettle();
        expect(dimming(), 0);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
