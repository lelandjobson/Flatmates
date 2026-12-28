import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/ui/game/world_picker.dart';

void main() {
  testWidgets(
    'Picker supports arbitrary typed targets and confirms explicitly',
    (tester) async {
      String? selected, candidate;
      var canceled = 0, taps = 0;
      Widget app() => MaterialApp(
        home: Scaffold(
          body: WorldPicker<String>(
            active: true,
            label: 'Selecting craft',
            candidate: candidate,
            onConfirm: (value) => selected = value,
            onCancel: () => canceled++,
            child: GestureDetector(
              onTap: () => taps++,
              behavior: HitTestBehavior.opaque,
              child: const SizedBox.expand(),
            ),
          ),
        ),
      );
      await tester.pumpWidget(app());
      expect(
        tester
            .widget<IconButton>(find.byKey(const Key('picker-confirm')))
            .onPressed,
        isNull,
      );
      candidate = 'craft-12';
      await tester.pumpWidget(app());
      await tester.tapAt(const Offset(300, 200));
      await tester.pump(const Duration(milliseconds: 350));
      expect(taps, 1);
      expect(selected, isNull);
      final confirm = find.byKey(const Key('picker-confirm'));
      expect(tester.getTopRight(confirm).dx, greaterThan(700));
      await tester.tap(confirm);
      expect(selected, 'craft-12');
      await tester.tap(find.byKey(const Key('picker-cancel')));
      expect(canceled, 1);
      expect(find.text('Selecting craft'), findsOneWidget);
    },
  );
  for (final kind in [PointerDeviceKind.touch, PointerDeviceKind.mouse]) {
    testWidgets(
      'Picker double-tap confirms only valid active reticle candidates with $kind',
      (tester) async {
        String? candidate;
        var active = true, confirmations = 0, cancellations = 0, pans = 0;
        String? selected;
        Widget app() => MaterialApp(
          home: Scaffold(
            body: WorldPicker<String>(
              active: active,
              label: 'Assigning residence',
              candidate: candidate,
              onConfirm: (value) {
                selected = value;
                confirmations++;
              },
              onCancel: () => cancellations++,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => pans++,
                onPanUpdate: (_) => pans++,
                child: const SizedBox.expand(),
              ),
            ),
          ),
        );
        Future<void> doubleTap() async {
          await tester.tapAt(const Offset(90, 220), kind: kind);
          await tester.pump(const Duration(milliseconds: 60));
          await tester.tapAt(const Offset(90, 220), kind: kind);
          await tester.pump(const Duration(milliseconds: 350));
        }

        await tester.pumpWidget(app());
        await doubleTap();
        expect(confirmations, 0);
        expect(pans, 0);
        candidate = 'reticle-target';
        await tester.pumpWidget(app());
        await doubleTap();
        expect(selected, 'reticle-target');
        expect(confirmations, 1);
        expect(pans, 0);
        await tester.dragFrom(const Offset(100, 220), const Offset(80, 30));
        await tester.pumpAndSettle();
        expect(pans, greaterThan(0));
        expect(confirmations, 1);
        await tester.tap(find.byKey(const Key('picker-cancel')));
        expect(cancellations, 1);
        expect(confirmations, 1);
        active = false;
        await tester.pumpWidget(app());
        await doubleTap();
        expect(confirmations, 1);
      },
    );
  }

  testWidgets(
    'Picker header aligns and wraps between controls with safe areas and large text',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              padding: EdgeInsets.only(top: 30, left: 12, right: 12),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: WorldPicker<String>(
                active: true,
                label: 'Assigning residence',
                candidate: 'room',
                onConfirm: (_) {},
                onCancel: () {},
                child: const SizedBox.expand(),
              ),
            ),
          ),
        ),
      );
      final status = tester.getRect(find.byKey(const Key('picker-status')));
      final cancel = tester.getRect(find.byKey(const Key('picker-cancel')));
      final confirm = tester.getRect(find.byKey(const Key('picker-confirm')));
      expect(status.center.dy, closeTo(cancel.center.dy, .01));
      expect(status.center.dy, closeTo(confirm.center.dy, .01));
      expect(status.left, greaterThan(cancel.right));
      expect(status.right, lessThan(confirm.left));
      expect(status.top, greaterThanOrEqualTo(38));
      expect(status.bottom, lessThan(230));
      expect(tester.takeException(), isNull);
    },
  );
}
