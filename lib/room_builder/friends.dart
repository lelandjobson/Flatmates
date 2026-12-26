import 'dart:ui';
import 'dart:math' as math;
import '../gameplay/friends/friend_instance.dart';
import '../user/friend_provider.dart';
import 'activities.dart';
import 'residency.dart';
export 'residency.dart';
import 'friend_crafting.dart';
import '../pipeline/model.dart';
import '../pipeline/limits.dart';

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
    this.residency,
    Offset? position,
    this.experience = 0,
    this.happiness = 50,
    this.activity,
    this.skillLevel = 1,
    this.progressionLevel = 1,
    this.badNights = 0,
    this.departedDay,
    Map<DayPhase, FriendSlot>? schedule,
    PipelineDefinition? pipeline,
    Map<String, int>? visits,
  }) : position = position ?? discovery,
       visits = visits ?? {},
       schedule =
           schedule ??
           {
             DayPhase.morning: FriendSlot(ScheduledActivity.play),
             DayPhase.afternoon: FriendSlot(ScheduledActivity.work),
             DayPhase.evening: FriendSlot(ScheduledActivity.rest),
           },
       pipeline =
           pipeline ??
           PipelineDefinition(cells: friendPipelineCells(skillLevel));
  final String id;
  late final eyeVariation = FriendEyeVariation.forId(id);
  final int kind, level;
  final Offset discovery;
  bool collected;
  String? homeVolume;
  FriendResidency? residency;
  Offset position;
  // `level` is the encounter unlock level, part of the persistent identity.
  int experience, happiness;
  FriendActivity? activity;
  final int skillLevel;
  int progressionLevel, badNights;
  int? departedDay;
  int get spendingLimit =>
      ((3 + 2 * (progressionLevel - 1)) * (.5 + happiness / 100)).floor();
  void gainXp() {
    experience += 10;
    while (experience >= 50 * progressionLevel) {
      experience -= 50 * progressionLevel;
      progressionLevel++;
    }
  }

  final Map<DayPhase, FriendSlot> schedule;
  PipelineDefinition pipeline;
  int get moduleCapacity => friendPipelineCells(skillLevel).length;
  int get actionBudget => moduleCapacity * 3;
  final Map<String, int> visits;
  Friend get template => kBedroomFriendTemplates[kind];
  String get displayName => collected ? template.name : 'Mystery friend';
  String get displayIcon => collected ? emoji : '?';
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
    'residency': residency?.toJson(),
    'position': [position.dx, position.dy],
    'experience': experience,
    'happiness': happiness,
    'activity': activity?.toJson(),
    'skillLevel': skillLevel,
    'progressionLevel': progressionLevel,
    'badNights': badNights,
    'departedDay': departedDay,
    'schedule': schedule.map((k, v) => MapEntry(k.name, v.toJson())),
    'pipeline': pipeline.toJson(),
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
    final skill = (j['skillLevel'] ?? 1) as int;
    if (skill < 1 || skill > 4) {
      throw const FormatException('Invalid friend skill');
    }
    final experience = (j['experience'] ?? 0) as int;
    final happiness = (j['happiness'] ?? 50) as int;
    final visits = Map<String, int>.from(j['visits'] ?? {});
    if ((j['progressionLevel'] ?? 1) < 1 ||
        (j['badNights'] ?? 0) < 0 ||
        (j['departedDay'] != null && j['departedDay'] < 1) ||
        kind < 0 ||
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
      residency: j['residency'] == null
          ? null
          : FriendResidency.fromJson(Map<String, dynamic>.from(j['residency'])),
      experience: experience,
      skillLevel: skill,
      progressionLevel: j['progressionLevel'] ?? 1,
      badNights: j['badNights'] ?? 0,
      departedDay: j['departedDay'],
      schedule: j['schedule'] == null
          ? null
          : {
              for (final phase in DayPhase.values)
                phase: FriendSlot.fromJson(j['schedule'][phase.name]),
            },
      pipeline: j['pipeline'] == null
          ? null
          : PipelineDefinition.fromJson(
              Map<String, dynamic>.from(j['pipeline']),
            ),
      happiness: happiness,
      visits: visits,
      activity: j['activity'] == null
          ? null
          : FriendActivity.fromJson(Map<String, dynamic>.from(j['activity'])),
    );
  }
}
