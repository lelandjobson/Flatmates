import 'package:flutter/material.dart';

/// Reusable world-space picking chrome. The caller owns hit testing, validation,
/// and the return destination. Checkmark and world double-tap share confirmation;
/// cancel discards the preview without committing it.
/// This wraps the existing 3D viewport without changing its camera or projection.
class WorldPicker<T extends Object> extends StatelessWidget {
  const WorldPicker({
    super.key,
    required this.child,
    required this.active,
    required this.label,
    required this.candidate,
    required this.onConfirm,
    required this.onCancel,
    this.recognizeWorldDoubleTap = true,
  });

  /// Hosts with immediate tap selection can recognize the second tap themselves.
  final bool recognizeWorldDoubleTap;
  final Widget child;
  final bool active;
  final String label;

  /// Null means there is no valid selection to accept.
  final T? candidate;
  final ValueChanged<T> onConfirm;

  /// Restore the originating UI without applying the preview.
  final VoidCallback onCancel;

  void _confirm() {
    if (active && candidate != null) onConfirm(candidate!);
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      // Keep this wrapper mounted outside picking too, preserving the world.
      // The recognizer consumes both taps so they cannot pan before confirming.
      GestureDetector(
        behavior: HitTestBehavior.translucent,
        onDoubleTap: active && recognizeWorldDoubleTap ? _confirm : null,
        child: child,
      ),
      if (active)
        Positioned(
          top: 8,
          left: 8,
          right: 8,
          child: SafeArea(
            bottom: false,
            child: Row(
              children: [
                IconButton.filled(
                  key: const Key('picker-cancel'),
                  tooltip: 'Cancel selection',
                  onPressed: onCancel,
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xee202b36),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.close),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Material(
                    color: const Color(0xf2202b36),
                    borderRadius: BorderRadius.circular(14),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      child: Text(
                        label,
                        key: const Key('picker-status'),
                        textAlign: TextAlign.center,
                        style: Theme.of(
                          context,
                        ).textTheme.titleSmall?.copyWith(color: Colors.white),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                IconButton.filled(
                  key: const Key('picker-confirm'),
                  tooltip: 'Confirm selection',
                  onPressed: candidate == null ? null : _confirm,
                  style: IconButton.styleFrom(
                    backgroundColor: const Color(0xff348c52),
                    foregroundColor: Colors.white,
                    disabledBackgroundColor: const Color(0x66348c52),
                    disabledForegroundColor: Colors.white38,
                    minimumSize: const Size(48, 48),
                  ),
                  icon: const Icon(Icons.check),
                ),
              ],
            ),
          ),
        ),
    ],
  );
}
