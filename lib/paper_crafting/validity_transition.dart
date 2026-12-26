import 'package:flutter/material.dart';

const invalidCraftColor = Color(0xffde776c);

/// Validity changes independently of drag/reveal animations and never gates input.
class ValidityTransition extends StatelessWidget {
  const ValidityTransition({
    super.key,
    required this.valid,
    required this.builder,
  });
  final bool valid;
  final Widget Function(double invalidAmount) builder;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(begin: 0, end: valid ? 0 : 1),
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 200),
    curve: Curves.easeInOut,
    builder: (_, amount, _) => builder(amount),
  );
}
