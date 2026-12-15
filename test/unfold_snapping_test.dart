import 'dart:math' as math;
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/unfold_crafting/model.dart';
import 'package:flatmates/unfold_crafting/snapping.dart';

PaperPiece rectangle(int id, double width, double height, Offset position) =>
    PaperPiece(
      id: id,
      position: position,
      layers: [
        UnfoldPattern([
          FlatFace('$id', [
            Offset.zero,
            Offset(width, 0),
            Offset(width, height),
            Offset(0, height),
          ]),
        ], []),
      ],
    );

void main() {
  test(
    'two-edge interlocks outrank a closer single edge at arbitrary rotation',
    () {
      for (final turns in [0, 2, 5]) {
        final angle = turns * math.pi / 12;
        Offset rotate(Offset p) => Offset(
          p.dx * math.cos(angle) - p.dy * math.sin(angle),
          p.dx * math.sin(angle) + p.dy * math.cos(angle),
        );
        PaperPiece rotated(PaperPiece p) =>
            p.copyWith(position: rotate(p.position), turns: turns);
        final moving = rotated(rectangle(1, 2, 2, Offset.zero));
        final targets = [
          rotated(rectangle(2, 2, 6, const Offset(-2, -2))),
          rotated(rectangle(3, 6, 2, const Offset(-2, 2))),
        ];
        final snap = snapPaper(
          moving,
          targets,
          rotate(const Offset(.05, -.5)),
          .7,
        )!;
        expect(snap.edges, 2);
        expect(snap.position.distance, lessThan(1e-6));
        final held = snapPaper(
          moving,
          targets,
          rotate(const Offset(.8, -.65)),
          .7,
          lock: snap,
        )!;
        expect(held.position.distance, lessThan(1e-6));
        final released = snapPaper(
          moving,
          targets,
          rotate(const Offset(1.5, -1.5)),
          .7,
          lock: held,
        );
        expect(released?.position, isNot(Offset.zero));
      }
    },
  );
  test('one edge can slide without losing its perpendicular lock', () {
    final moving = rectangle(1, 2, 2, Offset.zero);
    final targets = [rectangle(2, 2, 20, const Offset(-2, -10))];
    final snap = snapPaper(moving, targets, const Offset(.2, -.4), .7)!;
    expect(snap.edges, 1);
    expect(snap.tangent, isNotNull);
    final slide = snapPaper(
      moving,
      targets,
      const Offset(.9, 3),
      .7,
      lock: snap,
    )!;
    expect(slide.position.dx, closeTo(0, 1e-6));
    expect(slide.position.dy, closeTo(3, 1e-6));
  });
  test('vertex contact remains available without an edge overlap', () {
    final moving = rectangle(1, 2, 2, Offset.zero);
    final target = rectangle(2, 2, 2, const Offset(-2, -2));
    final snap = snapPaper(moving, [target], const Offset(.2, .3), .6)!;
    expect(snap.position.distance, lessThan(1e-6));
  });
}
