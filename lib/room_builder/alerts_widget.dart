import 'dart:async';
import 'package:flutter/material.dart';
import 'controller.dart';
import 'friends.dart';

/// Urgent notices pulse gently; reduced motion keeps the icon fully visible.
class AlertPulse extends StatefulWidget {
  const AlertPulse({super.key, required this.severity, required this.child});
  final RoomAlertSeverity severity;
  final Widget child;
  @override
  State<AlertPulse> createState() => _AlertPulseState();
}

class _AlertPulseState extends State<AlertPulse> {
  Timer? timer;
  bool dim = false;
  void configure() {
    timer?.cancel();
    dim = false;
    if (widget.severity == RoomAlertSeverity.urgent &&
        !MediaQuery.disableAnimationsOf(context)) {
      timer = Timer.periodic(const Duration(milliseconds: 900), (_) {
        if (mounted) setState(() => dim = !dim);
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    configure();
  }

  @override
  void didUpdateWidget(AlertPulse oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.severity != widget.severity) configure();
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
    opacity: dim ? .4 : 1,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180),
    child: widget.child,
  );
}

class RoomAlertsButton extends StatelessWidget {
  const RoomAlertsButton({
    super.key,
    required this.world,
    required this.controller,
    required this.onAlert,
  });
  final RoomBuilderController world;
  final MenuController controller;
  final ValueChanged<RoomFriend> onAlert;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: world,
    builder: (context, _) {
      final alerts = world.alerts;
      if (alerts.isEmpty) return const SizedBox.shrink();
      return MenuAnchor(
        controller: controller,
        alignmentOffset: const Offset(0, 6),
        style: MenuStyle(
          backgroundColor: const WidgetStatePropertyAll(Color(0xff27343e)),
          shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          maximumSize: const WidgetStatePropertyAll(Size(280, 260)),
        ),
        menuChildren: [
          for (final alert in alerts)
            MenuItemButton(
              key: ValueKey('residency-alert-${alert.friendId}'),
              onPressed: () => onAlert(world.friends[alert.friendId]!),
              leadingIcon: const Icon(
                Icons.home_outlined,
                color: Color(0xffffb3a0),
                size: 20,
              ),
              child: SizedBox(
                width: 184,
                child: Text(
                  alert.description.toUpperCase(),
                  maxLines: 3,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    letterSpacing: .7,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ),
        ],
        builder: (context, menu, _) => IconButton(
          key: const Key('room-alerts'),
          onPressed: () => menu.isOpen ? menu.close() : menu.open(),
          icon: AlertPulse(
            severity: RoomAlertSeverity.urgent,
            child: Badge.count(
              count: alerts.length,
              backgroundColor: const Color(0xffbf655c),
              child: Icon(
                Icons.notification_important_outlined,
                color: const Color(0xffffb3a0),
                semanticLabel: '${alerts.length} urgent residency alerts',
              ),
            ),
          ),
        ),
      );
    },
  );
}
