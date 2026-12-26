import 'dart:ui';
import '../pipeline/model.dart';
import '../pipeline/engine.dart';
import 'activities.dart' show DayPhase;

enum ScheduledActivity { play, work, rest }

/// Indoor points use floor-local coordinates; outdoor points use world ground XY.
class ActivityLocation {
  const ActivityLocation(this.entityId, this.local);
  const ActivityLocation.ground(this.local) : entityId = '@ground';
  bool get isGround => entityId == '@ground';
  final String entityId;
  final Offset local;
  Map<String, dynamic> toJson() => {
    'entity': entityId,
    'point': pointJson(local),
  };
  factory ActivityLocation.fromJson(dynamic j) =>
      ActivityLocation(j['entity'], readPoint(j['point']));
}

class FriendSlot {
  FriendSlot(this.activity, {this.location});
  ScheduledActivity activity;
  ActivityLocation? location;
  Map<String, dynamic> toJson() => {
    'activity': activity.name,
    'location': location?.toJson(),
  };
  factory FriendSlot.fromJson(dynamic j) => FriendSlot(
    ScheduledActivity.values.byName(j['activity']),
    location: j['location'] == null
        ? null
        : ActivityLocation.fromJson(j['location']),
  );
}

class WorkRecord {
  WorkRecord({
    required this.day,
    required this.phase,
    required this.friend,
    required this.location,
    required this.quality,
    required this.products,
    this.issue,
  });
  final int day;
  final DayPhase phase;
  final String friend;
  final ActivityLocation? location;
  final double quality;
  final Map<String, int> products;
  final String? issue;
  Map<String, dynamic> toJson() => {
    'day': day,
    'phase': phase.name,
    'friend': friend,
    'location': location?.toJson(),
    'quality': quality,
    'products': products,
    'issue': issue,
  };
  factory WorkRecord.fromJson(dynamic j) => WorkRecord(
    day: j['day'],
    phase: DayPhase.values.byName(j['phase']),
    friend: j['friend'],
    location: j['location'] == null
        ? null
        : ActivityLocation.fromJson(j['location']),
    quality: (j['quality'] as num).toDouble(),
    products: Map<String, int>.from(j['products']),
    issue: j['issue'],
  );
}

/// Shared material account and completed batches. No surface graph or rendering.
class CraftLedger {
  PipelineAccount account = PipelineAccount();
  final Map<String, int> craftedStock = {};
  final List<WorkRecord> records = [];
  Map<String, dynamic> toJson() => {
    'account': account.toJson(),
    'craftedStock': Map<String, int>.of(craftedStock),
    'records': records.map((r) => r.toJson()).toList(),
  };
  static CraftLedger fromJson(dynamic j) {
    final result = CraftLedger();
    if (j == null) return result;
    if (j['account'] != null) {
      result.account = PipelineAccount.fromJson(
        Map<String, dynamic>.from(j['account']),
      );
    }
    result.craftedStock.addAll(Map<String, int>.from(j['craftedStock'] ?? {}));
    if (result.craftedStock.values.any((n) => n < 0)) {
      throw const FormatException('Invalid crafted inventory');
    }
    result.records.addAll(
      (j['records'] as List? ?? []).map(WorkRecord.fromJson),
    );
    return result;
  }
}
