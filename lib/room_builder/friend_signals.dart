import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../paper_crafting/craft_icon.dart';
import '../paper_crafting/catalog.dart';
import 'friend_desires.dart';

/// Emotes are free particles, never content inside a thought cloud.
class FriendEmotes extends StatelessWidget {
  const FriendEmotes({
    super.key,
    required this.sequence,
    required this.seconds,
    this.reducedMotion = false,
  });
  final FriendEmoteSequence sequence;
  final double seconds;
  final bool reducedMotion;
  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Stack(
      clipBehavior: Clip.none,
      children: [
        for (final particle in sequence.particles(seconds))
          Positioned(
            left: 6 + (particle.index % 3 - 1) * 9,
            bottom: reducedMotion
                ? 12
                : 100 * Curves.easeOut.transform(particle.progress),
            child: Opacity(
              opacity: (1 - ((particle.progress - .65) / .35).clamp(0, 1)),
              child: Transform.scale(
                scale: reducedMotion
                    ? 1
                    : Curves.easeOutBack.transform(
                        (particle.progress / .12).clamp(0, 1),
                      ),
                child: Text(
                  particle.icon,
                  style: const TextStyle(fontSize: 25),
                ),
              ),
            ),
          ),
      ],
    ),
  );
}

/// Explicit auto playback loops only while this player is mounted. Ambient
/// screen-entry sequences use batch, so they always settle and disappear.
class FriendEmotePlayer extends StatefulWidget {
  const FriendEmotePlayer({super.key, required this.sequence});
  final FriendEmoteSequence sequence;
  @override
  State<FriendEmotePlayer> createState() => _FriendEmotePlayerState();
}

class _FriendEmotePlayerState extends State<FriendEmotePlayer>
    with SingleTickerProviderStateMixin {
  late final AnimationController clock = AnimationController(vsync: this);
  bool initialized = false;
  double seconds = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!initialized) {
      initialized = true;
      start();
    }
  }

  void start() {
    seconds = math.max(.01, widget.sequence.duration);
    clock.duration = Duration(milliseconds: (seconds * 1000).ceil());
    if (widget.sequence.style == FriendEmoteStyle.auto &&
        !MediaQuery.disableAnimationsOf(context)) {
      clock.repeat();
    } else {
      clock.forward(from: 0);
    }
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: clock,
    builder: (context, _) => FriendEmotes(
      sequence: widget.sequence,
      seconds: clock.isCompleted
          ? double.infinity
          : widget.sequence.style == FriendEmoteStyle.auto
          ? (clock.lastElapsedDuration?.inMicroseconds ?? 0) / 1000000
          : clock.value * seconds,
      reducedMotion: MediaQuery.disableAnimationsOf(context),
    ),
  );
}

class DesireBubble extends StatelessWidget {
  const DesireBubble({
    super.key,
    required this.kind,
    this.large = false,
    this.progress = 1,
    this.onTap,
  });
  final String kind;
  final bool large;
  final double progress;
  final ValueChanged<Rect>? onTap;
  @override
  Widget build(BuildContext context) {
    final scale = large ? 2.0 : 1.0;
    final body = ((progress - .3) / .7).clamp(0.0, 1.0);
    final icon = applyBoxFit(
      BoxFit.contain,
      CraftIconPainter.projectedSize(kind),
      const Size(42, 28),
    ).destination;
    final bodySize = Size(
      (icon.width + 16) * scale,
      (icon.height + 16) * scale,
    );
    return Builder(
      builder: (context) => Semantics(
        label: '${craftDefinitions[kind]?.label ?? kind} desire',
        button: onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap == null
              ? null
              : () {
                  final box = context.findRenderObject()! as RenderBox;
                  final origin = box.localToGlobal(Offset.zero);
                  onTap!(
                    Rect.fromLTWH(
                      origin.dx,
                      origin.dy,
                      box.size.width,
                      bodySize.height,
                    ),
                  );
                },
          child: SizedBox(
            width: bodySize.width,
            height: bodySize.height + 20 * scale,
            child: CustomPaint(
              painter: DesireCloudPainter(progress, tailHeight: 20 * scale),
              child: Align(
                alignment: Alignment.topCenter,
                child: Transform.scale(
                  scale: Curves.easeOutBack.transform(body),
                  child: SizedBox(
                    width: bodySize.width,
                    height: bodySize.height,
                    child: Padding(
                      padding: EdgeInsets.all(6 * scale),
                      child: CraftIcon(
                        kind: kind,
                        style: CraftIconStyle.silhouette,
                        detail: large
                            ? CraftIconSize.large
                            : CraftIconSize.small,
                        colors: const ['sage', 'ochre', 'white'],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DesireCloudPainter extends CustomPainter {
  const DesireCloudPainter(this.progress, {this.tailHeight = 20});
  final double progress, tailHeight;
  @override
  void paint(Canvas canvas, Size size) {
    double pop(double start, double duration) => Curves.easeOutBack.transform(
      ((progress - start) / duration).clamp(0.0, 1.0),
    );
    final paint = Paint()..color = Colors.white;
    canvas.drawCircle(
      Offset(size.width * .18, size.height - tailHeight * .18),
      tailHeight * .13 * pop(0, .25),
      paint,
    );
    canvas.drawCircle(
      Offset(size.width * .28, size.height - tailHeight * .62),
      tailHeight * .215 * pop(.15, .3),
      paint,
    );
    final body = Rect.fromLTWH(0, 0, size.width, size.height - tailHeight);
    canvas.save();
    canvas.translate(body.center.dx, body.center.dy);
    canvas.scale(pop(.3, .7));
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        body.shift(-body.center),
        Radius.circular(tailHeight * .6),
      ),
      paint,
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(DesireCloudPainter old) =>
      old.progress != progress || old.tailHeight != tailHeight;
}

/// One finite on-screen cycle. Selection is deliberate and retains its bubble;
/// passive appearances never restart until re-entry and the session cooldown.
class FriendSignals extends StatefulWidget {
  const FriendSignals({
    super.key,
    required this.id,
    required this.desires,
    required this.sessions,
    this.selected = false,
    required this.emotes,
    this.onThought,
    this.showBubble = true,
  });
  final String id;
  final List<CraftDesire> desires;
  final FriendSignalSessions sessions;
  final bool selected, showBubble;
  final FriendEmoteSequence emotes;
  final ValueChanged<Rect>? onThought;
  @override
  State<FriendSignals> createState() => _FriendSignalsState();
}

class _FriendSignalsState extends State<FriendSignals>
    with SingleTickerProviderStateMixin {
  late final AnimationController clock = AnimationController(vsync: this);
  bool allowed = false;
  bool initialized = false;
  double duration = 0;
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!initialized) {
      initialized = true;
      start();
    }
  }

  @override
  void didUpdateWidget(FriendSignals old) {
    super.didUpdateWidget(old);
    if (widget.selected != old.selected) start();
  }

  void start() {
    allowed = widget.sessions.enter(widget.id, force: widget.selected);
    duration = math.max(
      widget.emotes.duration,
      1 + widget.desires.length * 2.6,
    );
    clock.duration = Duration(milliseconds: (duration * 1000).ceil());
    if (allowed) {
      clock.forward(from: 0);
    } else {
      clock.value = 1;
    }
  }

  @override
  void dispose() {
    clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: clock,
    builder: (context, _) {
      final time = clock.value * duration;
      final reduced = MediaQuery.disableAnimationsOf(context);
      final show = widget.selected || (allowed && clock.value < 1);
      final index = widget.selected && clock.isCompleted
          ? 0
          : ((math.max(0, time - 1)) / 2.6)
                .floor()
                .clamp(0, math.max(0, widget.desires.length - 1))
                .toInt();
      return Stack(
        clipBehavior: Clip.none,
        children: [
          if (allowed)
            Positioned(
              left: 4,
              bottom: 0,
              width: 42,
              height: 110,
              child: FriendEmotePlayer(
                key: ValueKey(widget.selected),
                sequence: widget.emotes,
              ),
            ),
          if (show &&
              widget.showBubble &&
              widget.desires.isNotEmpty &&
              (time >= 1 || widget.selected))
            Positioned(
              right: 0,
              bottom: 0,
              child: AnimatedSwitcher(
                duration: reduced
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                child: DesireBubble(
                  key: ValueKey(widget.desires[index].kind),
                  kind: widget.desires[index].kind,
                  large: widget.selected,
                  progress: reduced
                      ? 1
                      : ((time - (widget.selected ? 0 : 1)) / .42).clamp(0, 1),
                  onTap: widget.onThought,
                ),
              ),
            ),
        ],
      );
    },
  );
}
