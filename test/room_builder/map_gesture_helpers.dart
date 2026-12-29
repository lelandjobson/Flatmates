import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> twistMap(WidgetTester tester, {double angle = .7}) async {
  final center = tester.getCenter(find.byKey(const Key('room-world')));
  final left = await tester.startGesture(
    center - const Offset(70, 0),
    pointer: 21,
  );
  final right = await tester.startGesture(
    center + const Offset(70, 0),
    pointer: 22,
  );
  for (var step = 1; step <= 12; step++) {
    final theta = angle * step / 12;
    final arm = Offset(math.cos(theta), math.sin(theta)) * 70;
    await left.moveTo(center - arm);
    await right.moveTo(center + arm);
    await tester.pump(const Duration(milliseconds: 16));
  }
  await left.up();
  await right.up();
  await tester.pumpAndSettle();
}
