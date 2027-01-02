import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/catalog.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/ui/game/control_set_switcher.dart';
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;
import 'view_test.dart' show app, screenshot;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final size in [
    const Size(320, 568),
    const Size(390, 844),
    const Size(844, 390),
  ]) {
    testWidgets(
      'Build contains materials and selection owns isolation at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final world = RoomBuilderController(paperGame: true);
        addTearDown(world.dispose);
        world.place(world.preview(RoomItem.floor, const Offset(.75, .75)));
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Edit controls'), findsNothing);
        final controls = tester.widget<ControlSetSwitcher>(
          find.byType(ControlSetSwitcher),
        );
        expect(controls.sets.first.icon, Icons.handyman_outlined);
        expect(controls.sets.where((s) => s.label == 'Crafting'), isEmpty);
        final stock = world.encode();
        final scissors = find.byKey(const Key('catalog-scissors'));
        await screenshot(tester, 'build-before-${size.width.toInt()}');
        expect(scissors, findsNothing);
        await tester.tap(find.byKey(const ValueKey('catalog-floor')));
        await tester.pumpAndSettle();
        expect(world.encode(), stock);
        await tester.tap(find.byTooltip('Properties'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Build controls'));
        await tester.pumpAndSettle();
        expect(find.byType(RoomCatalog), findsOneWidget);
        expect(scissors, findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
