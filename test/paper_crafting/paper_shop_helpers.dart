import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> tapPaper(WidgetTester tester) async {
  final sheet = find.byKey(const Key('paper-buy-pack'));
  await tester.tap(sheet);
  await tester.pump();
}
