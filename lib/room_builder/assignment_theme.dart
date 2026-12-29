import 'package:flutter/material.dart';
import '../protoplane/housing.dart' show DayPhase;

enum AssignmentSlot {
  residency,
  morning,
  afternoon,
  evening;

  DayPhase? get phase => switch (this) {
    residency => null,
    morning => DayPhase.morning,
    afternoon => DayPhase.afternoon,
    evening => DayPhase.evening,
  };
  static AssignmentSlot forPhase(DayPhase phase) => values[phase.index + 1];
  String labelFor(int divisions) => this == residency
      ? 'Residence'
      : divisions == 1
      ? 'Daytime'
      : '$index/$divisions';
  String get label => switch (this) {
    residency => 'Residence',
    morning => 'Morning',
    afternoon => 'Afternoon',
    evening => 'Evening',
  };
  IconData get icon => switch (this) {
    residency => Icons.home_outlined,
    morning => Icons.wb_twilight,
    afternoon => Icons.light_mode_outlined,
    evening => Icons.wb_twilight,
  };
}

/// One palette for schedule controls, summaries, and spatial assignments.
class FriendAssignmentTheme {
  const FriendAssignmentTheme();
  static const sequence = [
    AssignmentSlot.residency,
    AssignmentSlot.morning,
    AssignmentSlot.afternoon,
    AssignmentSlot.evening,
    AssignmentSlot.residency,
  ];
  static List<AssignmentSlot> sequenceFor(int divisions) => [
    AssignmentSlot.residency,
    ...AssignmentSlot.values.skip(1).take(divisions),
    AssignmentSlot.residency,
  ];
  Color color(AssignmentSlot slot, {int divisions = 3}) {
    if (slot == AssignmentSlot.residency) return const Color(0xffed8fb4);
    final t = divisions == 1
        ? .5
        : ((slot.index - 1) / (divisions - 1)).clamp(0.0, 1.0);
    return Color.lerp(const Color(0xfff3d65b), const Color(0xffed765f), t)!;
  }

  static const wallOpacity = .5;
  static const occupationOpacity = .25;
}

const friendAssignmentTheme = FriendAssignmentTheme();
