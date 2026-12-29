import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import '../room_builder/controller.dart';
import '../ui/book/book_pages.dart';
import 'catalog.dart';
import 'craft_icon.dart';

enum _ScanPhase { idle, resuming, scanning, rewinding, wiping }

class ReadableCraft extends StatefulWidget {
  const ReadableCraft({
    super.key,
    required this.world,
    required this.book,
    required this.craft,
    required this.stop,
    required this.onReading,
  });
  final RoomBuilderController world;
  final String book, craft;
  final ValueNotifier<int> stop;
  final ValueChanged<bool> onReading;
  @override
  State<ReadableCraft> createState() => _ReadableCraftState();
}

class _ReadableCraftState extends State<ReadableCraft>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker = createTicker(_tick);
  _ScanPhase _phase = _ScanPhase.idle;
  Duration _last = Duration.zero;
  double _phaseTime = 0, _pending = 0, _line = 0, _returnFrom = 0, _age = 0;
  String? _error;
  bool get _active =>
      _phase == _ScanPhase.scanning || _phase == _ScanPhase.resuming;
  double get _saved => widget.world.paper!.readProgress(widget.craft);
  bool get _known => widget.world.paper!.unlocked.contains(widget.craft);
  bool get _reduced => MediaQuery.disableAnimationsOf(context);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.stop.addListener(_pause);
  }

  @override
  void dispose() {
    widget.stop.removeListener(_pause);
    WidgetsBinding.instance.removeObserver(this);
    _flush();
    if (widget.world.isReading(widget.book, widget.craft)) {
      widget.world.endReading();
    }
    _ticker.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _pause();
  }

  void _run(_ScanPhase phase) {
    _phase = phase;
    _phaseTime = 0;
    if (!_ticker.isActive) {
      _last = Duration.zero;
      _ticker.start();
    }
  }

  void _start() {
    if (_known || _active || _phase == _ScanPhase.wiping) return;
    final issue = widget.world.beginReading(widget.book, widget.craft);
    setState(() => _error = issue);
    if (issue != null) return;
    _pending = 0;
    _age = 0;
    _line = 0;
    widget.onReading(true);
    _run(_saved > 0 && !_reduced ? _ScanPhase.resuming : _ScanPhase.scanning);
  }

  void _flush() {
    if (_pending > 0 && widget.world.isReading(widget.book, widget.craft)) {
      widget.world.advanceReading(_pending);
    }
    _pending = 0;
  }

  void _pause() {
    if (!_active) return;
    _flush();
    if (widget.world.isReading(widget.book, widget.craft)) {
      widget.world.endReading();
    }
    widget.onReading(false);
    _returnFrom = _line;
    if (_known) {
      _run(_ScanPhase.wiping);
    } else if (_reduced) {
      _phase = _ScanPhase.idle;
      _line = 0;
      _ticker.stop();
    } else {
      _run(_ScanPhase.rewinding);
    }
    if (mounted) setState(() {});
  }

  void _tick(Duration elapsed) {
    final dt = (elapsed - _last).inMicroseconds / 1000000;
    _last = elapsed;
    _phaseTime += dt;
    _age += dt;
    if (_active && !widget.world.isReading(widget.book, widget.craft)) {
      _pending = 0;
      widget.onReading(false);
      _returnFrom = _line;
      _run(_known ? _ScanPhase.wiping : _ScanPhase.rewinding);
    }
    switch (_phase) {
      case _ScanPhase.resuming:
        _line = _saved * (_phaseTime / .2).clamp(0, 1);
        if (_phaseTime >= .2) _run(_ScanPhase.scanning);
      case _ScanPhase.scanning:
        _pending += dt;
        final cost = craftDefinitions[widget.craft]!.readingEnergyCost;
        _line =
            (_saved +
                    math.min(
                      _pending / 5,
                      cost > 0 ? widget.world.paper!.readingEnergy / cost : 1.0,
                    ))
                .clamp(0, 1);
        if (_pending >= .25 ||
            _line >= 1 ||
            widget.world.paper!.readingEnergy <= _pending / 5 * cost) {
          _flush();
          if (!widget.world.isReading(widget.book, widget.craft)) {
            widget.onReading(false);
            if (_known) {
              _run(_ScanPhase.wiping);
              HapticFeedback.lightImpact();
            } else {
              _error = 'No reading energy';
              _returnFrom = _line;
              _run(_ScanPhase.rewinding);
            }
          }
        }
      case _ScanPhase.rewinding:
        _line = _returnFrom * (1 - (_phaseTime / .2).clamp(0, 1));
        if (_phaseTime >= .2) {
          _phase = _ScanPhase.idle;
          _ticker.stop();
        }
      case _ScanPhase.wiping:
        _line = _reduced ? 1 : (_phaseTime / .2).clamp(0, 1);
        if (_line >= 1) {
          _phase = _ScanPhase.idle;
          _ticker.stop();
        }
      case _ScanPhase.idle:
        _ticker.stop();
    }
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final craft = craftDefinitions[widget.craft]!;
    return Semantics(
      label:
          '${craft.label}, ${_known ? 'Read' : '${craft.readingEnergyCost.round()} energy'}',
      child: Column(
        children: [
          Text(
            craft.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              color: kInkColor,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) => RawGestureDetector(
                behavior: HitTestBehavior.opaque,
                gestures: {
                  LongPressGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        LongPressGestureRecognizer
                      >(
                        () => LongPressGestureRecognizer(
                          duration: const Duration(milliseconds: 200),
                        ),
                        (recognizer) {
                          recognizer.onLongPressStart = (_) => _start();
                          recognizer.onLongPressMoveUpdate = (details) {
                            if (!(Offset.zero & box.biggest).contains(
                              details.localPosition,
                            )) {
                              _pause();
                            }
                          };
                          recognizer.onLongPressEnd = (_) => _pause();
                          recognizer.onLongPressCancel = _pause;
                        },
                      ),
                },
                child: RepaintBoundary(
                  child: CustomPaint(
                    foregroundPainter: _ScanPainter(
                      progress: _phase == _ScanPhase.scanning ? _line : _saved,
                      line: _line,
                      phase: _phase,
                      known: _known,
                      age: _age,
                      noiseFrame: _active && !_reduced
                          ? (_age * 12).floor()
                          : 0,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.all(8),
                      child: CraftIcon(
                        kind: widget.craft,
                        blueprint: true,
                        style: CraftIconStyle.colored,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            height: 18,
            child: _error != null
                ? FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: Color(0xff9c3030),
                        fontSize: 10,
                      ),
                    ),
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        _known ? Icons.check : Icons.bolt,
                        size: 12,
                        color: _known ? const Color(0xff268a51) : kInkMuted,
                      ),
                      if (!_known)
                        Text(
                          '${craft.readingEnergyCost.round()}',
                          style: const TextStyle(
                            fontSize: 10,
                            color: kInkMuted,
                          ),
                        ),
                    ],
                  ),
          ),
          const SizedBox(
            height: 18,
            width: double.infinity,
            child: CustomPaint(painter: _FuzzyPrint()),
          ),
        ],
      ),
    );
  }
}

class _ScanPainter extends CustomPainter {
  const _ScanPainter({
    required this.progress,
    required this.line,
    required this.phase,
    required this.known,
    required this.age,
    required this.noiseFrame,
  });
  final double progress, line, age;
  final _ScanPhase phase;
  final bool known;
  final int noiseFrame;
  @override
  void paint(Canvas canvas, Size size) {
    final rect = (Offset.zero & size).deflate(2);
    final complete = known && phase != _ScanPhase.wiping;
    if (!complete && progress > 0) {
      canvas.save();
      final top = phase == _ScanPhase.wiping
          ? rect.top + line * rect.height
          : rect.top;
      canvas.clipRect(
        Rect.fromLTRB(
          rect.left,
          top,
          rect.right,
          rect.top + progress * rect.height,
        ),
      );
      final random = math.Random(177 + noiseFrame);
      final paint = Paint();
      for (double y = rect.top; y < rect.bottom; y += 5) {
        for (double x = rect.left; x < rect.right; x += 5) {
          final value = random.nextInt(200) + 25;
          paint.color = Color.fromARGB(
            phase == _ScanPhase.idle || phase == _ScanPhase.rewinding
                ? 70
                : 160,
            value,
            value,
            value,
          );
          canvas.drawRect(Rect.fromLTWH(x, y, 5, 5), paint);
        }
      }
      canvas.restore();
    }
    final active = phase != _ScanPhase.idle;
    if (complete || progress > 0 || active) {
      final color = complete
          ? const Color(0xff268a51)
          : const Color(0xffa17c2c);
      canvas.drawRect(
        rect,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = color.withValues(
            alpha: complete || !active ? 1 : (age / .15).clamp(0, 1),
          ),
      );
    }
    if (active) {
      final y = rect.top + line * rect.height;
      canvas.drawLine(
        Offset(rect.left, y),
        Offset(rect.right, y),
        Paint()
          ..color = const Color(0xffe5ae38)
          ..strokeWidth = 2,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ScanPainter old) =>
      progress != old.progress ||
      line != old.line ||
      phase != old.phase ||
      known != old.known ||
      age != old.age ||
      noiseFrame != old.noiseFrame;
}

class _FuzzyPrint extends CustomPainter {
  const _FuzzyPrint();
  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(41);
    final paint = Paint()..color = kInkMuted.withValues(alpha: .28);
    for (var row = 0; row < 3; row++) {
      for (double x = 1; x < size.width * (row == 2 ? .6 : .9);) {
        final width = 2.0 + random.nextInt(9);
        canvas.drawRect(
          Rect.fromLTWH(x, row * 5.0 + 2, width, random.nextBool() ? 2 : 3),
          paint,
        );
        x += width + 2 + random.nextInt(3);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _FuzzyPrint oldDelegate) => false;
}
