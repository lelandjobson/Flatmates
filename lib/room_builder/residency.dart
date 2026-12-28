import 'dart:ui';

/// A permanent sleeping assignment, independent of all daytime schedule slots.
class FriendResidency {
  const FriendResidency({
    required this.tileId,
    required this.point,
    this.bedId,
    this.floorOnly = false,
  });
  final String tileId;
  final Offset point;
  final String? bedId;

  /// An explicitly picked occupation zone must not claim nearby beds.
  final bool floorOnly;
  bool get sleepsOnFloor => bedId == null;

  Map<String, dynamic> toJson() => {
    'tile': tileId,
    'point': [point.dx, point.dy],
    'bed': bedId,
    if (floorOnly) 'floorOnly': true,
  };
  factory FriendResidency.fromJson(Map<String, dynamic> json) {
    final xy = json['point'] as List;
    final point = Offset((xy[0] as num).toDouble(), (xy[1] as num).toDouble());
    if (!point.dx.isFinite || !point.dy.isFinite || json['tile'] is! String) {
      throw const FormatException('Invalid residency');
    }
    return FriendResidency(
      tileId: json['tile'],
      point: point,
      bedId: json['bed'],
      floorOnly: json['floorOnly'] == true,
    );
  }
}

enum RoomAlertSeverity { info, warning, urgent }

enum RoomAlertKind { residency }

class RoomAlert {
  const RoomAlert({
    required this.friendId,
    required this.description,
    this.kind = RoomAlertKind.residency,
    this.severity = RoomAlertSeverity.urgent,
  });
  final String friendId, description;
  final RoomAlertKind kind;
  final RoomAlertSeverity severity;
}
