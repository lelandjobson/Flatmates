import 'dart:ui';
import 'dart:math' as math;
import '../gameplay/friends/friend_instance.dart';
import '../user/friend_provider.dart';
import 'activities.dart';

/// Independent, bounded eye proportions derived from persistent identity.
/// Keep randomness separate from animation and movement random streams.
class FriendEyeVariation {
  const FriendEyeVariation(this.size, this.spacing);
  factory FriendEyeVariation.forId(String id) {
    var seed = 0;
    for (final code in id.codeUnits) {
      seed = (seed * 31 + code) & 0x7fffffff;
    }
    final random = math.Random(seed);
    return FriendEyeVariation(
      .75 + random.nextDouble() * .4,
      .8 + random.nextDouble() * .4,
    );
  }
  final double size, spacing;

  Offset point(Offset p, Offset center) => Offset(
    center.dx * spacing + (p.dx - center.dx) * size,
    center.dy + (p.dy - center.dy) * size,
  );
}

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
    this.experience = 0,
    this.happiness = 50,
    this.activity,
    Map<String, int>? visits,
  }) : position = position ?? discovery,
       visits = visits ?? {};
  final String id;
  late final eyeVariation = FriendEyeVariation.forId(id);
  final int kind, level;
  final Offset discovery;
  bool collected;
  String? homeVolume;
  Offset position;
  // `level` is the encounter unlock level, part of the persistent identity.
  int experience, happiness;
  int get growthLevel => 1 + experience ~/ ActivityProfile.experiencePerLevel;
  FriendActivity? activity;
  final Map<String, int> visits;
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
    'experience': experience,
    'happiness': happiness,
    'activity': activity?.toJson(),
    'visits': Map<String, int>.of(visits),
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
    final experience = (j['experience'] ?? 0) as int;
    final happiness = (j['happiness'] ?? 50) as int;
    final visits = Map<String, int>.from(j['visits'] ?? {});
    if (kind < 0 ||
        kind >= kBedroomFriendTemplates.length ||
        level < 1 ||
        j['id'] != 'friend-$level' ||
        experience < 0 ||
        happiness < 0 ||
        happiness > 100 ||
        visits.values.any((n) => n < 0)) {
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
      experience: experience,
      happiness: happiness,
      visits: visits,
      activity: j['activity'] == null
          ? null
          : FriendActivity.fromJson(Map<String, dynamic>.from(j['activity'])),
    );
  }
}
