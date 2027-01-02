import 'friend_crafting.dart' show ScheduledActivity;
import 'model.dart' show RoomItem;

/// Initial assignment meanings. Region-specific behavior and additional
/// furniture roles can extend this policy without changing saved schedules.
ScheduledActivity activityForAssignmentItem(RoomItem? item) =>
    ScheduledActivity.values.firstWhere(
      (a) => a.name == item?.assignmentActivity,
      orElse: () => ScheduledActivity.play,
    );
