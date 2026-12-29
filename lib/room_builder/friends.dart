import 'dart:ui';
import 'dart:math' as math;
import 'occupancy.dart';
import '../gameplay/friends/friend_instance.dart';
import '../user/friend_provider.dart';
import '../user/friend_names.dart';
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
    String? name,
    this.collected = false,
    this.discoveryOrder,
    this.homeVolume,
    this.residency,
    Offset? position,
    this.supportLocation,
    this.posture = OccupancyPosture.stand,
    this.experience = 0,
    this.happiness = 50,
    this.activity,
    this.skillLevel = 1,
    this.progressionLevel = 1,
    this.daytimeDivisions = 1,
    int? initializedDaytimeSlots,
    Map<String, int>? timeRemainders,
    this.badNights = 0,
    this.departedDay,
    Map<DayPhase, FriendSlot>? schedule,
    PipelineDefinition? pipeline,
    Map<String, int>? visits,
  }) : name = name == null || name.trim().isEmpty
           ? friendNameForId(id)
           : name.trim(),
       position = position ?? discovery,
       visits = visits ?? {},
       _initializedDaytimeSlots =
           initializedDaytimeSlots ?? (schedule == null ? 1 : 3),
       timeRemainders = timeRemainders ?? {},
       schedule =
           schedule ??
           {
             DayPhase.morning: FriendSlot(),
             DayPhase.afternoon: FriendSlot(),
             DayPhase.evening: FriendSlot(),
           },
       pipeline =
           pipeline ??
           PipelineDefinition(cells: friendPipelineCells(skillLevel)) {
    // Older saves may have left unlocked slots collapsed. Expose them on load,
    // copying only fresh slots and preserving previously initialized plans.
    prepareDaytimeSlots(maxDaytimeDivisions);
    daytimeDivisions = maxDaytimeDivisions;
  }
  final String id;
  String name;
  late final eyeVariation = FriendEyeVariation.forId(id);
  final int kind, level;
  final Offset discovery;
  bool collected;
  int? discoveryOrder;
  String? homeVolume;
  FriendResidency? residency;
  Offset position;
  SurfaceLocation? supportLocation;
  OccupancyPosture posture;
  // `level` is the encounter unlock level, part of the persistent identity.
  int experience, happiness;
  FriendActivity? activity;
  final int skillLevel;
  int progressionLevel, badNights;
  int get levelStartXp => 25 * progressionLevel * (progressionLevel - 1);
  int get levelEndXp => levelStartXp + 50 * progressionLevel;
  int get totalXp => levelStartXp + experience;
  int daytimeDivisions;
  int get maxDaytimeDivisions => progressionLevel.clamp(1, 3);
  int get daytimeCount => daytimeDivisions.clamp(1, maxDaytimeDivisions);
  List<DayPhase> get daytimeSlots =>
      DayPhase.values.take(daytimeCount).toList();
  int _initializedDaytimeSlots;

  /// Fresh slots inherit the last plan. Previously edited/expanded slots keep
  /// their own settings when a schedule is collapsed and opened again.
  void prepareDaytimeSlots(int count, {bool remember = true}) {
    for (var i = _initializedDaytimeSlots; i < count; i++) {
      schedule[DayPhase.values[i]] = FriendSlot.fromJson(
        schedule[DayPhase.values[i - 1]]!.toJson(),
      );
    }
    if (remember) {
      _initializedDaytimeSlots = math.max(_initializedDaytimeSlots, count);
    }
  }

  final Map<String, int> timeRemainders;

  /// Integer rewards retain their fractional sixths across slots and saves.
  int timedAmount(String key, int amount, int sixths) {
    final total = (timeRemainders[key] ?? 0) + amount * sixths;
    timeRemainders[key] = total % 6;
    return total ~/ 6;
  }

  int? departedDay;
  int get spendingLimit =>
      ((3 + 2 * (progressionLevel - 1)) * (.5 + happiness / 100)).floor();
  void gainXp([int amount = 10]) {
    final previousCapacity = maxDaytimeDivisions;
    experience += amount;
    while (experience >= 50 * progressionLevel) {
      experience -= 50 * progressionLevel;
      progressionLevel++;
    }
    if (maxDaytimeDivisions > previousCapacity) {
      prepareDaytimeSlots(maxDaytimeDivisions);
      daytimeDivisions = maxDaytimeDivisions;
    }
  }

  final Map<DayPhase, FriendSlot> schedule;
  PipelineDefinition pipeline;
  int get moduleCapacity => friendPipelineCells(skillLevel).length;
  int get actionBudget => moduleCapacity * 3;
  final Map<String, int> visits;
  Friend get template => kBedroomFriendTemplates[kind];
  String get typeId => template.typeId;
  String get displayName => collected ? name : 'Mystery friend';
  String get displayIcon => collected ? emoji : '?';
  String get emoji => switch (kind) {
    1 => '⬡',
    2 => '🔺',
    _ => '🟩',
  };
  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'kind': kind,
    'level': level,
    'discovery': [discovery.dx, discovery.dy],
    'collected': collected,
    if (discoveryOrder != null) 'discoveryOrder': discoveryOrder,
    'homeVolume': homeVolume,
    'residency': residency?.toJson(),
    'position': [position.dx, position.dy],
    if (supportLocation != null) 'supportLocation': supportLocation!.toJson(),
    if (posture != OccupancyPosture.stand) 'posture': posture.name,
    'experience': experience,
    'happiness': happiness,
    'activity': activity?.toJson(),
    'skillLevel': skillLevel,
    'progressionLevel': progressionLevel,
    'daytimeDivisions': daytimeDivisions,
    'initializedDaytimeSlots': math.max(_initializedDaytimeSlots, daytimeCount),
    'timeRemainders': Map<String, int>.of(timeRemainders),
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
    final discoveryOrder = j['discoveryOrder'];
    if (discoveryOrder != null &&
        (discoveryOrder is! int || discoveryOrder < 0)) {
      throw const FormatException('Invalid friend discovery order');
    }
    final divisions = (j['daytimeDivisions'] ?? 1) as int;
    final initialized =
        (j['initializedDaytimeSlots'] ?? (j['schedule'] == null ? 1 : 3))
            as int;
    final remainders = Map<String, int>.from(j['timeRemainders'] ?? {});
    if (initialized < 1 ||
        initialized > 3 ||
        divisions < 1 ||
        divisions > 3 ||
        remainders.values.any((n) => n < 0 || n >= 6)) {
      throw const FormatException('Invalid friend schedule time');
    }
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
      name: j['name'] as String?,
      kind: kind,
      level: level,
      discovery: point('discovery'),
      position: point('position'),
      supportLocation: j['supportLocation'] == null
          ? null
          : SurfaceLocation.fromJson(j['supportLocation']),
      posture: OccupancyPosture.values.byName(j['posture'] ?? 'stand'),
      collected: j['collected'] as bool,
      discoveryOrder: discoveryOrder as int?,
      homeVolume: j['homeVolume'],
      residency: j['residency'] == null
          ? null
          : FriendResidency.fromJson(Map<String, dynamic>.from(j['residency'])),
      experience: experience,
      skillLevel: skill,
      progressionLevel: j['progressionLevel'] ?? 1,
      daytimeDivisions: divisions.clamp(
        1,
        ((j['progressionLevel'] ?? 1) as int).clamp(1, 3),
      ),
      initializedDaytimeSlots: math.max(initialized, divisions),
      timeRemainders: remainders,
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
