import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../paper_crafting/catalog.dart';
import '../paper_crafting/craft_icon.dart';
import 'friend_desires.dart';
import 'thought_cloud.dart';

/// A separate, read-only cloud revealed by a circle from the thought bubble.
class ThoughtSpace extends StatefulWidget {
  const ThoughtSpace({
    super.key,
    required this.origin,
    required this.desires,
    required this.name,
    required this.onClose,
  });
  final Rect origin;
  final List<CraftDesire> desires;
  final String name;
  final VoidCallback onClose;
  @override
  State<ThoughtSpace> createState() => ThoughtSpaceState();
}

class ThoughtSpaceState extends State<ThoughtSpace>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final AnimationController entrance = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 420),
    reverseDuration: const Duration(milliseconds: 300),
  );
  late ThoughtCloud cloud;
  late final Ticker drift;
  final camera = TransformationController();
  Duration? _previousTick;
  Size? viewport;
  bool closing = false;
  bool _motionAllowed = false;
  bool _resumed = true;

  @override
  void initState() {
    super.initState();
    cloud = ThoughtCloud(widget.desires);
    drift = createTicker((elapsed) {
      final previous = _previousTick;
      _previousTick = elapsed;
      if (previous != null) {
        cloud.advance((elapsed - previous).inMicroseconds / 1000000);
      }
    });
    WidgetsBinding.instance.addObserver(this);
    _resumed =
        WidgetsBinding.instance.lifecycleState == null ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
  }

  void _syncDrift() {
    final run =
        _motionAllowed && _resumed && !closing && cloud.nodes.isNotEmpty;
    if (run && !drift.isActive) {
      _previousTick = null;
      drift.start();
    } else if (!run && drift.isActive) {
      drift.stop();
      _previousTick = null;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _resumed = state == AppLifecycleState.resumed;
    _syncDrift();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    _motionAllowed = !reduced && TickerMode.valuesOf(context).enabled;
    _syncDrift();
    if (reduced) {
      entrance.value = closing ? 0 : 1;
    } else if (entrance.status == AnimationStatus.dismissed && !closing) {
      entrance.forward();
    }
  }

  @override
  void didUpdateWidget(ThoughtSpace oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!cloud.matches(widget.desires)) {
      final old = cloud;
      cloud = ThoughtCloud(widget.desires);
      old.dispose();
      viewport = null;
      _syncDrift();
    }
  }

  Future<void> close() async {
    if (closing) return;
    closing = true;
    _syncDrift();
    if (!MediaQuery.disableAnimationsOf(context)) {
      try {
        await entrance.reverse().orCancel;
      } on TickerCanceled {
        return;
      }
    }
    if (mounted) widget.onClose();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    drift.dispose();
    cloud.dispose();
    entrance.dispose();
    camera.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: (_, event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        close();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    },
    child: LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        if (viewport != size) {
          viewport = size;
          final bounds = cloud.framingBounds;
          final scale = math
              .min(
                1.0,
                math.min(
                  math.max(1, size.width - 40) / bounds.width,
                  math.max(1, size.height - 140) / bounds.height,
                ),
              )
              .clamp(.3, 1.0);
          camera.value = Matrix4.identity()
            ..translateByDouble(
              size.width / 2 - bounds.center.dx * scale,
              size.height / 2 - bounds.center.dy * scale,
              0,
              1,
            )
            ..scaleByDouble(scale, scale, 1, 1);
        }
        final scene = Material(
          color: const Color(0xfff6f2ea),
          child: Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  transformationController: camera,
                  constrained: false,
                  minScale: .3,
                  maxScale: 2.5,
                  boundaryMargin: const EdgeInsets.all(400),
                  child: SizedBox(
                    width: 1200,
                    height: 1000,
                    child: Stack(
                      children: [
                        for (final (index, node) in cloud.nodes.indexed)
                          AnimatedBuilder(
                            animation: cloud,
                            child: AnimatedBuilder(
                              animation: entrance,
                              child: RepaintBoundary(
                                child: Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: CraftIcon(
                                    kind: node.desire.kind,
                                    style: CraftIconStyle.wireframe,
                                  ),
                                ),
                              ),
                              builder: (context, child) => Transform.scale(
                                scale: Curves.easeOutBack.transform(
                                  ((entrance.value -
                                              .25 -
                                              math.min(index, 4) * .06) /
                                          .45)
                                      .clamp(0.0, 1.0),
                                ),
                                child: child,
                              ),
                            ),
                            builder: (context, child) => Positioned(
                              left: 0,
                              top: 0,
                              width: node.diameter,
                              height: node.diameter,
                              child: Transform.translate(
                                offset:
                                    node.position -
                                    Offset(node.radius, node.radius),
                                child: Semantics(
                                  label:
                                      craftDefinitions[node.desire.kind]
                                          ?.label ??
                                      node.desire.kind,
                                  image: true,
                                  child: IgnorePointer(
                                    child: SizedBox(
                                      key: ValueKey(
                                        'thought-craft-${node.desire.kind}',
                                      ),
                                      width: node.diameter,
                                      height: node.diameter,
                                      child: child,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          widget.name,
                          style: const TextStyle(
                            color: Color(0xff4b3b57),
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const Key('close-thought-space'),
                        onPressed: close,
                        icon: const Icon(Icons.close),
                        color: const Color(0xff4b3b57),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
        return AnimatedBuilder(
          animation: entrance,
          child: scene,
          builder: (context, child) => AbsorbPointer(
            absorbing: entrance.isAnimating,
            child: ClipPath(
              clipper: _ThoughtReveal(
                widget.origin.center,
                widget.origin.width / 2,
                Curves.easeInOutCubic.transform(entrance.value),
              ),
              child: child,
            ),
          ),
        );
      },
    ),
  );
}

class _ThoughtReveal extends CustomClipper<Path> {
  const _ThoughtReveal(this.origin, this.startRadius, this.progress);
  final Offset origin;
  final double startRadius, progress;
  @override
  Path getClip(Size size) {
    final radius =
        [
          Offset.zero,
          Offset(size.width, 0),
          Offset(0, size.height),
          size.bottomRight(Offset.zero),
        ].map((p) => (p - origin).distance).reduce(math.max) +
        2;
    return Path()..addOval(
      Rect.fromCircle(
        center: origin,
        radius: startRadius + (radius - startRadius) * progress,
      ),
    );
  }

  @override
  bool shouldReclip(_ThoughtReveal old) =>
      old.progress != progress || old.origin != origin;
}
