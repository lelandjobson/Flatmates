import 'dart:ui';
import '../protoplane/housing.dart' show DayPhase;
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
  play('Playing'),
  work('Working'),
  rest('Resting');

  const RoomActivity(this.label);
  final String label;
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
    final name = switch (j['kind']) {
      'enjoyRoom' || 'relax' => 'play',
      'study' => 'work',
      final value => value,
    };
    final kind = RoomActivity.values.where((k) => k.name == name).firstOrNull;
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
