import 'friend_crafting.dart' show ScheduledActivity;
import 'model.dart' show RoomItem;

/// Initial assignment meanings. Region-specific behavior and additional
/// furniture roles can extend this policy without changing saved schedules.
ScheduledActivity activityForAssignmentItem(RoomItem? item) => switch (item) {
  RoomItem.desk => ScheduledActivity.work,
  RoomItem.bed ||
  RoomItem.twinBed ||
  RoomItem.bedBase ||
  RoomItem.pillow => ScheduledActivity.rest,
  RoomItem.chair => ScheduledActivity.play,
  _ => ScheduledActivity.play,
};
