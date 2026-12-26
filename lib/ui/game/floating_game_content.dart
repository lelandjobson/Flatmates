import 'package:flutter/material.dart';

/// A tight dark halo keeps small HUD labels readable over light geometry.
/// The soft downward shadow adds separation without a panel-sized scrim.
const floatingGameShadows = <Shadow>[
  Shadow(color: Color(0xff10121a), offset: Offset(-1, 0)),
  Shadow(color: Color(0xff10121a), offset: Offset(1, 0)),
  Shadow(color: Color(0xff10121a), offset: Offset(0, -1)),
  Shadow(color: Color(0xff10121a), offset: Offset(0, 1)),
  Shadow(color: Color(0xff10121a), offset: Offset(-.7, -.7)),
  Shadow(color: Color(0xff10121a), offset: Offset(.7, -.7)),
  Shadow(color: Color(0xff10121a), offset: Offset(-.7, .7)),
  Shadow(color: Color(0xff10121a), offset: Offset(.7, .7)),
  Shadow(color: Color(0xcc000000), offset: Offset(0, 2), blurRadius: 3),
];

class FloatingGameContent extends StatelessWidget {
  const FloatingGameContent({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context), text = theme.textTheme;
    TextStyle label(TextStyle? style) => (style ?? const TextStyle()).copyWith(
      color: Colors.white,
      shadows: floatingGameShadows,
    );
    // Material controls introduce their own DefaultTextStyle. Give them the
    // same halo as plain Text, while preserving explicit accent/disabled colors.
    return Theme(
      data: theme.copyWith(
        textTheme: text.copyWith(
          bodyLarge: label(text.bodyLarge),
          bodyMedium: label(text.bodyMedium),
          bodySmall: label(text.bodySmall),
          labelLarge: label(text.labelLarge),
          labelMedium: label(text.labelMedium),
          labelSmall: label(text.labelSmall),
          titleLarge: label(text.titleLarge),
          titleMedium: label(text.titleMedium),
          titleSmall: label(text.titleSmall),
        ),
      ),
      child: DefaultTextStyle.merge(
        style: const TextStyle(
          color: Colors.white,
          shadows: floatingGameShadows,
        ),
        child: IconTheme.merge(
          data: const IconThemeData(shadows: floatingGameShadows),
          child: child,
        ),
      ),
    );
  }
}
