import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/craft_content/authoring_preview.dart';

void main() {
  for (final size in [
    const Size(240, 420),
    const Size(390, 500),
    const Size(844, 390),
  ]) {
    testWidgets('authoring preview and certified report fit $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: ContentAuthoringPreview())),
      );
      await tester.pumpAndSettle();
      expect(find.text('Flat'), findsOneWidget);
      tester
          .widget<DropdownButton<String>>(find.byType(DropdownButton<String>))
          .onChanged!('desk@2');
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        final dynamic state = tester.state(
          find.byType(ContentAuthoringPreview),
        );
        await state.loadReport();
      });
      await tester.tap(find.text('Packing'));
      await tester.pumpAndSettle();
      expect(find.text('1 sheets'), findsOneWidget);
      expect(find.text('67.5%'), findsOneWidget);
      expect(find.text('white · Minimum · grid'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
