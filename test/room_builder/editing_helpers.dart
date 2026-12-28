import 'package:flutter/material.dart';
import 'package:flatmates/room_builder/friend_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/screens/room_builder_view.dart';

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

Future<void> openFriendCard(
  WidgetTester tester, {
  String id = 'friend-1',
}) async {
  if (find.byKey(const Key('close-friend-card')).evaluate().isEmpty) {
    final state = tester.state(find.byType(RoomBuilderView)) as dynamic;
    tester
        .widget<RoomFriendOverlay>(find.byType(RoomFriendOverlay))
        .onFriend(state.world.friends[id]);
    await tester.pumpAndSettle();
  }
}

Future<void> openFriendResidence(
  WidgetTester tester, {
  String id = 'friend-1',
}) async {
  await openFriendCard(tester, id: id);
  final button = find.byKey(const Key('friend-card-residence'));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pumpAndSettle();
}

Future<void> openFriendAssignments(
  WidgetTester tester, {
  String id = 'friend-1',
}) => openFriendCard(tester, id: id);

Future<void> pickFriendSlot(WidgetTester tester, String slot, int index) async {
  await openFriendAssignments(tester);
  final button = find.byKey(
    ValueKey('friend-card-${slot == 'residency' ? 'residence' : slot}'),
  );
  await tester.ensureVisible(button);
  await tester.tap(button);
  await tester.pump(const Duration(milliseconds: 350));
  await tester.pumpAndSettle();
}
