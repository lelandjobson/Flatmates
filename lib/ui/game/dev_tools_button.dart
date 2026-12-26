import 'package:flutter/material.dart';

/// Small faded text toggle for the GameView DevTools panel.
class DevToolsButton extends StatelessWidget {
  const DevToolsButton({
    super.key,
    required this.active,
    required this.onPressed,
    this.minimumSize = Size.zero,
    this.textStyle,
  });

  final bool active;
  final VoidCallback onPressed;
  final Size minimumSize;
  final TextStyle? textStyle;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onPressed,
      behavior: HitTestBehavior.opaque,
      child: Semantics(
        button: true,
        toggled: active,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: minimumSize.width,
            minHeight: minimumSize.height,
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Align(
              alignment: Alignment.centerLeft,
              widthFactor: 1,
              heightFactor: 1,
              child: Text(
                'devtools',
                style: TextStyle(
                  fontSize: 11,
                  letterSpacing: 0.5,
                  color: Colors.white.withValues(alpha: active ? 0.85 : 0.5),
                  fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                ).merge(textStyle),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
