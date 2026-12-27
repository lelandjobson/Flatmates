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
    evening => Icons.dark_mode_outlined,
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
  Color color(AssignmentSlot slot) => switch (slot) {
    AssignmentSlot.residency => const Color(0xffed8fb4),
    AssignmentSlot.morning => const Color(0xfff3d65b),
    AssignmentSlot.afternoon => const Color(0xfff0a25f),
    AssignmentSlot.evening => const Color(0xff82b5ef),
  };
  static const wallOpacity = .5;
}

const friendAssignmentTheme = FriendAssignmentTheme();
