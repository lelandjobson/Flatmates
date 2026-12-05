import 'dart:ui';
import '../gameplay/friends/friend_instance.dart';
import '../user/friend_provider.dart';

/// Persistent identity and housing; animation state is deliberately separate.
class RoomFriend {
  RoomFriend({
    required this.id,
    required this.kind,
    required this.level,
    required this.discovery,
    this.collected = false,
    this.homeVolume,
    Offset? position,
  }) : position = position ?? discovery;
  final String id;
  final int kind, level;
  final Offset discovery;
  bool collected;
  String? homeVolume;
  Offset position;
  Friend get template => kBedroomFriendTemplates[kind];
  String get emoji => switch (kind) {
    1 => '🐸',
    2 => '🔺',
    _ => '🟩',
  };
  Map<String, dynamic> toJson() => {
    'id': id,
    'kind': kind,
    'level': level,
    'discovery': [discovery.dx, discovery.dy],
    'collected': collected,
    'homeVolume': homeVolume,
    'position': [position.dx, position.dy],
  };
  factory RoomFriend.fromJson(Map<String, dynamic> j) {
    Offset point(String key) {
      final a = j[key] as List;
      final p = Offset((a[0] as num).toDouble(), (a[1] as num).toDouble());
      if (!p.dx.isFinite || !p.dy.isFinite) {
        throw const FormatException('Invalid friend position');
      }
      return p;
    }

    final kind = j['kind'] as int, level = j['level'] as int;
    if (kind < 0 ||
        kind >= kBedroomFriendTemplates.length ||
        level < 1 ||
        j['id'] != 'friend-$level') {
      throw const FormatException('Invalid friend');
    }
    return RoomFriend(
      id: j['id'],
      kind: kind,
      level: level,
      discovery: point('discovery'),
      position: point('position'),
      collected: j['collected'] as bool,
      homeVolume: j['homeVolume'],
    );
  }
}
