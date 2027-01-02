import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/ui_theme.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'package:flatmates/room_builder/selection_glow.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/presentation.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'view_test.dart' show screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

void main() {
  setUpAll(loadScreenshotFonts);
  test(
    'highlight tint changes without replacing object materials or geometry',
    () {
      final w = RoomBuilderController();
      addTearDown(w.dispose);
      w.place(w.preview(RoomItem.floor, Offset.zero));
      final item = w.entities.values.single;
      final meshes = itemMeshes(item);
      final original = meshes.first.material, geometry = meshes.first.geometry;
      final glow = RoomSelectionGlow()
        ..hovered = (kind: SelectionKind.object, id: item.id);
      glow.apply(w, meshes);
      expect(meshes.first.selectionColor, RoomUiTheme.defaultHighlightColor);
      expect(meshes.first.selectionGlow, .42);
      w.uiTheme.highlightColor = Colors.lime;
      expect(glow.apply(w, meshes), contains(meshes.first));
      expect(meshes.first.selectionColor.toARGB32(), Colors.lime.toARGB32());
      expect(meshes.first.geometry, same(geometry));
      expect(meshes.first.material, same(original));
      glow.hovered = null;
      glow.apply(w, meshes);
      expect(meshes.first.selectionGlow, 0);
    },
  );

  testWidgets('Devtools exposes a saved selection highlight color', (
    tester,
  ) async {
    final w = RoomBuilderController();
    addTearDown(w.dispose);
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('capture'),
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: Scaffold(
            body: RoomBuilderDevTools(world: w, onClose: () {}, onClear: () {}),
          ),
        ),
      ),
    );
    await tester.tap(find.text('UI theme'));
    await tester.pumpAndSettle();
    final control = find.byKey(const Key('selection-highlight-color'));
    await tester.ensureVisible(control);
    await tester.tap(control);
    await tester.pumpAndSettle();
    expect(find.text('Selection highlight'), findsWidgets);
    final hex = find.byType(TextField);
    await tester.enterText(hex, 'D9E83B');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(w.uiTheme.highlightColor, const Color(0xffd9e83b));
    final loaded = RoomBuilderController.fromJson(w.toJson());
    addTearDown(loaded.dispose);
    expect(loaded.uiTheme.highlightColor, w.uiTheme.highlightColor);
    await screenshot(tester, 'selection-highlight-color');
    await tester.pumpWidget(const SizedBox());
  });
}
