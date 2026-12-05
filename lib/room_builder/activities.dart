import 'dart:ui';
import '../protoplane/housing.dart' show DayPhase;
import 'model.dart' show RoomItem;
export '../protoplane/housing.dart' show DayPhase;

extension RoomDayPhase on DayPhase {
  String get label => switch (this) {
    DayPhase.morning => 'Morning',
    DayPhase.afternoon => 'Afternoon',
    DayPhase.evening => 'Evening',
  };
}

enum RoomActivity {
  idle('Doing nothing'),
  enjoyRoom('Enjoying the room'),
  study('Studying'),
  relax('Relaxing'),
  rest('Resting');

  const RoomActivity(this.label);
  final String label;
}

/// Provisional balance, isolated from choosing, navigation, and rendering.
class ActivityProfile {
  const ActivityProfile(
    this.activity,
    this.experience,
    this.happiness,
    this.weights,
  );
  final RoomActivity activity;
  final int experience, happiness;
  final List<double> weights;

  static const room = ActivityProfile(RoomActivity.enjoyRoom, 1, 1, [3, 3, 2]);
  static const furniture = {
    RoomItem.desk: ActivityProfile(RoomActivity.study, 3, 0, [5, 6, 1]),
    RoomItem.chair: ActivityProfile(RoomActivity.relax, 1, 2, [2, 3, 5]),
    RoomItem.bed: ActivityProfile(RoomActivity.rest, 1, 3, [2, 1, 7]),
    RoomItem.pillow: ActivityProfile(RoomActivity.rest, 1, 2, [1, 1, 4]),
  };
  static const experiencePerLevel = 10;
}

/// An activity node is a logical room or an interactable placed object.
class ActivityNode {
  const ActivityNode({
    required this.id,
    required this.label,
    required this.rooms,
    required this.profile,
    this.objectId,
  });
  final String id, label;
  final Set<String> rooms;
  final ActivityProfile profile;
  final String? objectId;
  bool get exclusive => objectId != null;
}

/// One commitment for the current phase. Null node/target means doing nothing.
class FriendActivity {
  const FriendActivity(this.kind, {this.nodeId, this.target});
  static const idle = FriendActivity(RoomActivity.idle);
  final RoomActivity kind;
  final String? nodeId;
  final Offset? target;

  Map<String, dynamic> toJson() => {
    'kind': kind.name,
    'node': nodeId,
    'target': target == null ? null : [target!.dx, target!.dy],
  };

  factory FriendActivity.fromJson(Map<String, dynamic> j) {
    final kind = RoomActivity.values
        .where((k) => k.name == j['kind'])
        .firstOrNull;
    final raw = j['target'] as List?;
    final target = raw == null
        ? null
        : Offset((raw[0] as num).toDouble(), (raw[1] as num).toDouble());
    if (kind == null ||
        (kind == RoomActivity.idle
            ? j['node'] != null || target != null
            : j['node'] is! String || target == null) ||
        (target != null && (!target.dx.isFinite || !target.dy.isFinite))) {
      throw const FormatException('Invalid friend activity');
    }
    return FriendActivity(kind, nodeId: j['node'], target: target);
  }
}

/// Stable across processes and save/load (unlike Object.hash).
int activitySeed(String value) {
  var result = 1729;
  for (final c in value.codeUnits) {
    result = (result * 31 + c) % 0x7fffffff;
  }
  return result;
}
