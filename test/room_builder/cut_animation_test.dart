import 'editing_helpers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/cut_animation.dart';
import 'package:flatmates/room_builder/cut_effect.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'view_test.dart' show app, screenshot;
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;

RoomBuilderController makeWorld() {
  final world = RoomBuilderController();
  addTearDown(world.dispose);
  expect(
    world.place(world.preview(RoomItem.square, const Offset(.75, .75))),
    isNull,
  );
  return world;
}

RoomCut cut(
  RoomBuilderController world, {
  Rect rect = const Rect.fromLTWH(.25, .25, .5, .5),
}) {
  final events = <RoomCut>[];
  final subscription = world.cutEvents.listen(events.add);
  final points = rectangle(rect.width, rect.height, origin: rect.topLeft).outer;
  expect(
    world.draw(world.volumes.single.id, 'wall-0-0', [
      ...points,
      points.first,
    ], cut: true),
    isNull,
  );
  subscription.cancel();
  return events.single;
}

void main() {
  setUpAll(loadScreenshotFonts);
  test('cut snapshot excludes holes and history never replays it', () {
    final world = makeWorld();
    final first = cut(world, rect: const Rect.fromLTWH(.375, .375, .25, .25));
    final second = cut(world);
    expect(
      first.regions.fold(0.0, (sum, r) => sum + r.area),
      closeTo(.0625, 1e-7),
    );
    expect(
      second.regions.fold(0.0, (sum, r) => sum + r.area),
      closeTo(.25 - .0625, 1e-7),
    );
    expect(second.regions.any((r) => r.contains(const Offset(.5, .5))), false);
    final events = <RoomCut>[];
    final sub = world.cutEvents.listen(events.add);
    addTearDown(sub.cancel);
    world.history(false);
    world.history(true);
    final points = rectangle(.25, .25, origin: const Offset(.375, .375)).outer;
    expect(
      world.draw(world.volumes.single.id, 'wall-0-0', [
        ...points,
        points.first,
      ], cut: true),
      isNotNull,
    );
    expect(events, isEmpty);
  });

  for (final style in CutEffectStyle.values) {
    testWidgets('${style.label} fades on time with immutable geometry', (
      tester,
    ) async {
      final world = makeWorld();
      final event = cut(world);
      final settings = CutEffectSettings()..style = style;
      addTearDown(settings.dispose);
      final animations = RoomCutAnimations(vsync: tester, onChanged: () {});
      addTearDown(animations.dispose);
      animations.play(
        event,
        settings: settings,
        eye: event.surface.frame.origin + event.surface.frame.normal * 3,
        color: Colors.white,
        texture: null,
        reducedMotion: false,
      );
      final piece = animations.meshes.single;
      final geometry = piece.geometry;
      final start = piece.transformMatrix.transformed3(piece.pivot);
      expect(piece.material.opacity, 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 125));
      expect(piece.geometry, same(geometry));
      expect(piece.material.opacity, inExclusiveRange(0, 1));
      final displacement =
          piece.transformMatrix.transformed3(piece.pivot) - start;
      switch (style) {
        case CutEffectStyle.fadeStatic:
          expect(displacement.length, closeTo(0, 1e-9));
          expect(piece.twist, 0);
        case CutEffectStyle.fadeFall:
          expect(displacement.y, lessThan(0));
          expect(displacement.x, closeTo(0, 1e-9));
          expect(piece.twist, 0);
        case CutEffectStyle.pop:
          expect(displacement.dot(piece.normal), greaterThan(0));
          expect(displacement.cross(piece.normal).length, closeTo(0, 1e-9));
          expect(piece.twist, greaterThan(0));
      }
      await tester.pump(const Duration(milliseconds: 126));
      expect(animations.meshes, isEmpty);
    });
  }

  testWidgets('pop faces either wall side and snapshots its own duration', (
    tester,
  ) async {
    final world = makeWorld();
    final a = cut(world, rect: const Rect.fromLTWH(.125, .25, .25, .5));
    final b = cut(world, rect: const Rect.fromLTWH(.875, .25, .25, .5));
    final settings = CutEffectSettings()
      ..setDurationMs(CutEffectStyle.pop, 500);
    addTearDown(settings.dispose);
    final animations = RoomCutAnimations(vsync: tester, onChanged: () {});
    addTearDown(animations.dispose);
    for (final (event, side) in [(a, 1), (b, -1)]) {
      animations.play(
        event,
        settings: settings,
        eye:
            event.surface.frame.origin +
            event.surface.frame.normal * (side * 3.0),
        color: Colors.white,
        texture: null,
        reducedMotion: false,
      );
    }
    settings.setDurationMs(CutEffectStyle.pop, 50);
    settings.style = CutEffectStyle.fadeStatic;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(animations.meshes, hasLength(2));
    final pieces = animations.meshes.toList();
    expect(pieces[0].position.dot(pieces[0].normal), greaterThan(0));
    expect(pieces[1].position.dot(pieces[1].normal), lessThan(0));
    animations.retain({b.markId});
    expect(animations.meshes, hasLength(1));
    await tester.pump(const Duration(milliseconds: 251));
    expect(animations.meshes, isEmpty);
    for (final reduced in [true, false]) {
      settings.setDurationMs(CutEffectStyle.fadeStatic, reduced ? 250 : 0);
      animations.play(
        a,
        settings: settings,
        eye: Vector3(3, 3, 3),
        color: Colors.white,
        texture: null,
        reducedMotion: reduced,
      );
      expect(animations.meshes, isEmpty);
    }
  });

  testWidgets(
    'successful cuts tap once; undo cancels scraps and redo stays quiet',
    (tester) async {
      final world = makeWorld();
      final haptics = <String>[];
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'HapticFeedback.vibrate') {
            haptics.add(call.arguments as String);
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      world.draw(world.volumes.single.id, 'wall-0-0', [
        const Offset(.1, .1),
      ], cut: true);
      expect(haptics, isEmpty);
      cut(world);
      await tester.pump();
      expect(haptics, ['HapticFeedbackType.lightImpact']);
      expect(scene.meshes.whereType<CutPieceMesh>(), isNotEmpty);
      world.history(false);
      await tester.pump();
      expect(scene.meshes.whereType<CutPieceMesh>(), isEmpty);
      world.history(true);
      await tester.pumpAndSettle();
      expect(haptics, hasLength(1));
      expect(scene.meshes.whereType<CutPieceMesh>(), isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'cut controls keep separate durations and do not change the save',
    (tester) async {
      final world = makeWorld();
      final before = world.encode();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 320,
              height: 500,
              child: RoomBuilderDevTools(
                world: world,
                onClear: () {},
                onClose: () {},
              ),
            ),
          ),
        ),
      );
      final finder = find.byKey(const Key('cut-animation-style'));
      await tester.scrollUntilVisible(
        finder,
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      expect(world.cutEffects.style, CutEffectStyle.pop);
      await tester.tap(finder);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Fade fall').last);
      await tester.pumpAndSettle();
      expect(world.cutEffects.style, CutEffectStyle.fadeFall);
      for (final (i, style) in CutEffectStyle.values.indexed) {
        final slider = find.byKey(Key('cut-duration-${style.name}'));
        await tester.scrollUntilVisible(
          slider,
          100,
          scrollable: find.byType(Scrollable).last,
        );
        await tester.pumpAndSettle();
        expect(tester.widget<Slider>(slider).value, 250);
        tester.widget<Slider>(slider).onChanged!(100.0 + i * 100);
        await tester.pump();
      }
      expect(world.cutEffects.durationMs(CutEffectStyle.fadeStatic), 100);
      expect(world.cutEffects.durationMs(CutEffectStyle.fadeFall), 200);
      expect(world.cutEffects.durationMs(CutEffectStyle.pop), 300);
      expect(world.encode(), before);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final style in CutEffectStyle.values) {
    testWidgets('${style.label} rendered mid-animation', (tester) async {
      final world = makeWorld();
      world.cutEffects.style = style;
      await tester.pumpWidget(app(world));
      await tester.pumpAndSettle();
      await selectCutTool(tester);
      await tester.pumpAndSettle();
      final scene = tester.widget<SceneView>(find.byType(SceneView)).scene;
      final wall = world.surface(world.volumes.single.id, 'wall-0-0')!;
      final center = wall.frame.point(const Offset(.75, .5));
      scene.camera!.setTarget(center);
      scene.camera!.setPosition(
        center + wall.frame.normal * 2 + Vector3(.25, .1, 0),
      );
      scene.camera!.orthographicScale = .85;
      await screenshot(tester, 'cut-${style.name}-before');
      cut(world);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(scene.meshes.whereType<CutPieceMesh>(), isNotEmpty);
      await screenshot(tester, 'cut-${style.name}');
      await tester.pumpAndSettle();
      expect(scene.meshes.whereType<CutPieceMesh>(), isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }
}
