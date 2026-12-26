import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/screens/room_builder_view.dart';
import 'package:flatmates/room_builder/selection.dart';
import 'dart:math' as math;

export 'package:flatmates/screens/room_builder_view.dart' show RoomEditTool;

/// Exercise retained editing interactions independently of the retired toolbar.
/// Selection-isolation tests cover the public double-tap entry point.
void selectRoomEditTool(
  WidgetTester tester, [
  RoomEditTool tool = RoomEditTool.scissors,
]) {
  final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
  state.selectEditTool(tool);
}

/// Enter selection, or select Cut when already editing an isolated object.
Future<void> selectCutTool(WidgetTester tester) async {
  final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
  if (state.globalFocus as bool) {
    state.tool = RoomEditTool.scissors;
  } else if (state.mode.toString() != '_Mode.properties') {
    await tester.tap(find.byTooltip('Properties'));
  }
  await tester.pumpAndSettle();
}

Future<void> isolateFriend(
  WidgetTester tester, {
  String id = 'friend-1',
}) async {
  final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
  state.navigation.configureView(orthographic: true, pitch: math.pi / 2);
  state.selection.select((kind: SelectionKind.friend, id: id));
  await tester.pumpAndSettle();
  final center = state.selection.center(
    (kind: SelectionKind.friend, id: id),
    state.world,
    state.scene,
  );
  final at = state.camera.projectToScreen(center, state.viewport);
  await tester.tapAt(at);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tapAt(at);
  await tester.pumpAndSettle();
  expect(state.globalFocus, true);
}
