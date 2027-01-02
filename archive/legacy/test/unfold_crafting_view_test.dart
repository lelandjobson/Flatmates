import 'dart:math' as math;
import 'dart:io';
import 'dart:ui' as ui;
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/unfold_crafting/selection_hud.dart';
import 'package:flatmates/unfold_crafting/geometry.dart' show sameCuts;

import 'package:flatmates/screens/unfold_crafting_view.dart';
import 'package:flatmates/unfold_crafting/model.dart';
import 'package:flatmates/unfold_crafting/model_scene.dart';
import 'package:flatmates/unfold_crafting/reticle.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/unfold_crafting/painter.dart';
import 'package:flatmates/unfold_crafting/session.dart';
import 'package:flatmates/unfold_crafting/store.dart';
import 'package:flatmates/unfold_crafting/settings.dart';
import 'package:flatmates/ui/rotation_gizmo.dart';
import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

class _TrackedSettingsStore extends UnfoldStore {
  _TrackedSettingsStore(super.directory);
  int writesPending = 0;
  @override
  Future<void> saveSettings(Map<String, dynamic> settings) {
    writesPending++;
    return super.saveSettings(settings).whenComplete(() => writesPending--);
  }
}

void main() {
  Future<void> open(
    WidgetTester tester,
    UnfoldSession session, {
    Size size = const Size(360, 780),
    bool settle = true,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const fontDirectory = String.fromEnvironment('UNFOLD_FONT_DIR');
    if (fontDirectory.isNotEmpty) {
      await tester.runAsync(() async {
        final bytes = await File(
          '$fontDirectory/Roboto-Regular.ttf',
        ).readAsBytes();
        await (FontLoader(
          'UnfoldPreview',
        )..addFont(Future.value(ByteData.sublistView(bytes)))).load();
        final icons = await File(
          '$fontDirectory/MaterialIcons-Regular.otf',
        ).readAsBytes();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(Future.value(ByteData.sublistView(icons)))).load();
      });
    }
    await tester.pumpWidget(
      RepaintBoundary(
        key: const Key('capture'),
        child: MaterialApp(
          theme: ThemeData.dark().copyWith(
            textTheme: ThemeData.dark().textTheme.apply(
              fontFamily: fontDirectory.isNotEmpty ? 'UnfoldPreview' : null,
            ),
          ),
          home: UnfoldCraftingView(
            persistSettings: false,
            session: session,
            sceneBuilder: (_, _) => const SizedBox.expand(),
          ),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  SheetPainter sheetPainter(WidgetTester tester) => tester
      .widgetList<CustomPaint>(find.byType(CustomPaint))
      .map((p) => p.painter)
      .whereType<SheetPainter>()
      .first;
  Future<void> toggleView(WidgetTester tester) async {
    final switcher = find.byKey(const Key('unfold-switch'));
    if (switcher.evaluate().isEmpty) {
      expect(find.byType(UnfoldModelView), findsNothing);
      expect(sheetPainter(tester).showPlaced, isTrue);
      expect(sheetPainter(tester).session.remainingFaces, 0);
    } else {
      await tap(tester, switcher);
    }
  }

  UnfoldModelView modelView(WidgetTester tester) =>
      tester.widget<UnfoldModelView>(find.byType(UnfoldModelView));
  Future<void> screenshot(WidgetTester tester, String name) async {
    if (!const bool.fromEnvironment('UNFOLD_SCREENSHOTS')) return;
    final boundary = tester.renderObject<RenderRepaintBoundary>(
      find.byKey(const Key('capture')),
    );
    await tester.runAsync(() async {
      final image = await boundary.toImage();
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(
        '/tmp/unfold-$name.png',
      ).writeAsBytes(bytes!.buffer.asUint8List());
      image.dispose();
    });
  }

  UnfoldSession strip({int count = 3, bool islands = false}) =>
      UnfoldSession.fromModel(
        UnfoldModel(UnfoldCraft.pillow, [
          for (var i = 0; i < count; i++)
            SourceFace('$i', islands ? '$i' : 'strip', [
              Vector3(i.toDouble(), 0, 0),
              Vector3(i + 1.0, 0, 0),
              Vector3(i + 1.0, 0, 1),
              Vector3(i.toDouble(), 0, 1),
            ]),
        ]),
      );

  testWidgets('dead ends unload after the count lands and finish in 2D', (
    tester,
  ) async {
    final s = strip(count: 2);
    await open(tester, s);
    s.visitFace('0');
    await tester.pumpAndSettle();
    expect(tester.widget<SelectionHud>(find.byType(SelectionHud)).count, 1);
    s.visitFace('1');
    await tester.pump();
    expect(tester.widget<SelectionHud>(find.byType(SelectionHud)).count, 2);
    await tester.pump(const Duration(milliseconds: 199));
    expect(s.unloaded, isEmpty);
    await tester.pump(const Duration(milliseconds: 1));
    expect(s.unloaded, {'0', '1'});
    expect(s.joinPoints, 40);
    expect(tester.widget<SelectionHud>(find.byType(SelectionHud)).count, 0);
    expect(sheetPainter(tester).previews, isNotEmpty);
    expect(sheetPainter(tester).displayPieces, isEmpty);
    await tester.pumpAndSettle();
    expect(find.byType(UnfoldModelView), findsNothing);
    expect(find.byKey(const Key('unfold-switch')), findsNothing);
    expect(sheetPainter(tester).showPlaced, isTrue);
    expect(sheetPainter(tester).previews, isEmpty);
    expect(sheetPainter(tester).pieceOpacities.values, everyElement(1));
  });

  testWidgets(
    'a pinned branch holds a dead end open until its remaining neighbors are used',
    (tester) async {
      final s = strip();
      await open(tester, s);
      s.visitFace('1');
      await tester.pump();
      await tester.tap(find.byKey(const Key('unfold-pin')));
      s.visitFace('0');
      await tester.pump();
      expect(s.candidateFaces, {'1'});
      expect(s.unselectedAdjacentFaces, isEmpty);
      expect(s.shouldAutoUnload, isFalse);
      await tester.pump(const Duration(milliseconds: 100));
      final parents = Map.of(s.selectionParents);
      final points = s.pendingPoints;
      expect(s.visitFace('1'), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(s.unloaded, isEmpty);
      expect(s.selectedFaces, {'1', '0'});
      expect(s.selectionParents, parents);
      expect(s.pendingPoints, points);
      expect(s.unselectedAdjacentFaces, {'2'});
      expect(tester.widget<SelectionHud>(find.byType(SelectionHud)).count, 2);
      s.visitFace('2');
      await tester.pump();
      expect(s.candidateFaces, {'1'});
      expect(s.shouldAutoUnload, isTrue);
      await tester.pump(const Duration(milliseconds: 200));
      expect(s.unloaded, {'0', '1', '2'});
      await tester.pumpAndSettle();
      expect(find.byType(UnfoldModelView), findsNothing);
    },
  );

  testWidgets(
    'face limit automatically unloads even with connected faces left',
    (tester) async {
      final s = strip()..settings.maxFaces = 2;
      await open(tester, s);
      s.visitFace('0');
      s.visitFace('1');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(s.unloaded, {'0', '1'});
      expect(s.isolatedFaces, ['2']);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 5));
      expect(s.remainingFaces, 1);
    },
  );

  testWidgets(
    'isolated batch frames once, unloads without selecting, honors timings and cancels on exit',
    (tester) async {
      final s = strip(islands: true)
        ..settings.isolatedPauseMs = 600
        ..settings.isolatedDelayMs = 180;
      await open(tester, s, settle: false);
      final c = modelView(tester).camera;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 321));
      await tester.pump();
      final focus = c.focus!.clone(), zoom = c.zoom;
      expect(find.byKey(const Key('unfold-reticle')), findsNothing);
      expect(s.selectedFaces, isEmpty);
      await tester.pump(const Duration(milliseconds: 599));
      expect(s.unloaded, isEmpty);
      await tester.pump(const Duration(milliseconds: 1));
      expect(s.unloaded, {'0'});
      expect(s.selectedFaces, isEmpty);
      expect(tester.widget<SelectionHud>(find.byType(SelectionHud)).count, 0);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 351));
      await tester.pump();
      expect(sheetPainter(tester).previews, isEmpty);
      await tester.pump(const Duration(milliseconds: 179));
      expect(s.unloaded, {'0'});
      await tester.pump(const Duration(milliseconds: 1));
      expect(s.unloaded, {'0', '1'});
      expect(s.selectedFaces, isEmpty);
      expect((c.focus! - focus).length, lessThan(1e-8));
      expect(c.zoom, zoom);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
      expect(s.unloaded, {'0', '1'});
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('combo batch reuses a manually walked layout for all copies', (
    tester,
  ) async {
    final s = UnfoldSession(UnfoldCraft.table)
      ..settings.volumetricCombos = true
      ..settings.animationMs = 0
      ..settings.isolatedPauseMs = 0
      ..settings.isolatedDelayMs = 0;
    await open(tester, s);
    final part = s.model.faces.firstWhere((f) => f.part.startsWith('leg')).part;
    final ids = s.model.faces
        .where((f) => f.part == part)
        .map((f) => f.id)
        .toSet();
    List<String>? walk(List<String> path) {
      if (path.length == ids.length) return path;
      for (final next in s.graph.neighbors[path.last]!.keys) {
        if (!ids.contains(next) || path.contains(next)) continue;
        final result = walk([...path, next]);
        if (result != null) return result;
      }
      return null;
    }

    for (final id in walk([ids.first])!) {
      s.visitFace(id);
    }
    final template = s.preview();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    for (var i = 0; i < 50 && s.unloaded.length < 24; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
    await tester.pumpAndSettle();
    expect(s.unloaded.length, 24);
    expect(s.pieces.length, template.length * 4);
    for (var group = 0; group < 4; group++) {
      for (var i = 0; i < template.length; i++) {
        final pattern = s.pieces[group * template.length + i].layers.single;
        expect(pattern.bounds, template[i].bounds);
        expect(sameCuts(pattern.cuts, template[i].cuts), isTrue);
        expect(pattern.hinges.length, template[i].hinges.length);
      }
    }
  });

  testWidgets('trash returns a piece and restores the disabled 3D view', (
    tester,
  ) async {
    final s = UnfoldSession(UnfoldCraft.pillow);
    s.selectFaces(s.model.faces.map((f) => f.id));
    s.unload();
    await open(tester, s);
    expect(find.byType(UnfoldModelView), findsNothing);
    expect(find.byKey(const Key('unfold-switch')), findsNothing);
    final button = find.byKey(const Key('unfold-return'));
    expect(
      find.descendant(of: button, matching: find.byIcon(Icons.delete_outline)),
      findsOneWidget,
    );
    expect(find.byTooltip('Return to 3D'), findsOneWidget);
    await tap(tester, button);
    expect(s.pieces, isEmpty);
    expect(s.remainingFaces, s.model.faces.length);
    expect(find.byTooltip('3D'), findsOneWidget);
    await toggleView(tester);
    expect(find.byKey(const Key('unfold-reticle')), findsOneWidget);
    expect(modelView(tester).session.unloaded, isEmpty);
  });

  testWidgets('idle selection hides zero and restores dark blue after unload', (
    tester,
  ) async {
    final s = UnfoldSession(UnfoldCraft.chair);
    await open(tester, s);
    Color? background() =>
        (tester
                    .widget<AnimatedContainer>(
                      find.byKey(const Key('unfold-heat')),
                    )
                    .decoration
                as BoxDecoration)
            .color;
    expect(background(), const Color(0xff202638));
    expect(tester.widget(find.byKey(const ValueKey(0))), isA<SizedBox>());
    s.visitFace(s.model.faces.first.id);
    await tester.pumpAndSettle();
    expect(selectionHeat(1, 16), const Color(0xff71c69b));
    expect(
      background(),
      Color.lerp(unfoldBackground, selectionHeat(1, 16), .23),
    );
    expect(find.byKey(const ValueKey(1)), findsOneWidget);
    await tap(tester, find.byKey(const Key('unfold-unload')));
    expect(background(), unfoldBackground);
    expect(find.byKey(const ValueKey(1)), findsNothing);
    expect(tester.widget(find.byKey(const ValueKey(0))), isA<SizedBox>());
  });

  for (final enabled in [true, false]) {
    testWidgets(
      'volumetric combos ($enabled) unload matching legs without selection and restore orbit',
      (tester) async {
        final s = UnfoldSession(UnfoldCraft.table)
          ..settings.volumetricCombos = enabled
          ..settings.isolatedPauseMs = 100
          ..settings.isolatedDelayMs = 80;
        await open(tester, s);
        final c = modelView(tester).camera;
        c.pan = const Offset(10, 14);
        final originalZoom = c.zoom,
            originalPan = c.pan,
            yaw = c.yaw,
            pitch = c.elevation;
        final first = s.model.faces
            .firstWhere((f) => f.part.startsWith('leg'))
            .part;
        s.selectFaces(
          s.model.faces.where((f) => f.part == first).map((f) => f.id),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('unfold-unload')));
        await tester.pump();
        if (enabled) {
          await tester.pump(const Duration(milliseconds: 321));
          await tester.pump();
          final framed = c.focus!.clone(), framedZoom = c.zoom;
          final framedSize = tester.getSize(
            find.byKey(const Key('unfold-workspace')),
          );
          final context = modelView(tester).faceOpacities!;
          for (final f in s.model.faces) {
            expect(context[f.id], f.part.startsWith('leg') ? 1 : 0);
          }
          await tester.pump(const Duration(milliseconds: 100));
          expect(s.unloaded.length, 6);
          expect(s.selectedFaces, isEmpty);
          for (var n = 2; n <= 4; n++) {
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 351));
            await tester.pump();
            await tester.pump(const Duration(milliseconds: 80));
            expect(s.unloaded.length, n * 6);
            expect(s.selectedFaces, isEmpty);
            expect(
              tester.widget<SelectionHud>(find.byType(SelectionHud)).count,
              0,
            );
            expect((c.focus! - framed).length, lessThan(1e-8));
            expect(c.zoom, framedZoom);
            expect(
              tester.getSize(find.byKey(const Key('unfold-workspace'))),
              framedSize,
            );
          }
        }
        await tester.pumpAndSettle();
        expect(s.unloaded.length, enabled ? 24 : 6);
        expect(s.pieces.length, enabled ? 4 : 1);
        expect(c.zoom, closeTo(originalZoom, 1e-8));
        expect((c.pan - originalPan).distance, lessThan(1e-8));
        expect(c.yaw, yaw);
        expect(c.elevation, pitch);
        expect(find.byKey(const Key('unfold-reticle')), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Volumetric combos toggle defaults off and can be re-enabled in Dev Tools',
    (tester) async {
      final s = UnfoldSession(UnfoldCraft.chair);
      await open(tester, s);
      await tap(tester, find.byTooltip('Dev Tools'));
      final finder = find.byKey(const Key('unfold-volumetric-combos'));
      await tester.scrollUntilVisible(finder, 250);
      expect(tester.widget<SwitchListTile>(finder).value, isFalse);
      tester.widget<SwitchListTile>(finder).onChanged!(true);
      await tester.pumpAndSettle();
      expect(s.settings.volumetricCombos, isTrue);
      expect(tester.widget<SwitchListTile>(finder).value, isTrue);
    },
  );

  testWidgets('rapid double tap on a selected face unloads with haptics', (
    tester,
  ) async {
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
    final s = UnfoldSession(UnfoldCraft.pillow);
    await open(tester, s);
    var rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    await tester.tapAt(rect.center);
    await tester.pumpAndSettle();
    final id = s.currentFace!;
    rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    final c = modelView(tester).camera, face = s.model.byId[id]!;
    c
      ..yaw = math.atan2(face.normal.x, face.normal.y)
      ..elevation = math.asin(face.normal.z)
      ..focus = face.center;
    await tester.tapAt(rect.center);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(rect.center);
    await tester.pump();
    expect(s.unloaded, {id});
    expect(
      haptics,
      containsAll([
        'HapticFeedbackType.selectionClick',
        'HapticFeedbackType.mediumImpact',
      ]),
    );
    await tester.pumpAndSettle();
  });

  testWidgets('current-only hides old papers and 2D reveals pieces in order', (
    tester,
  ) async {
    final s = UnfoldSession(UnfoldCraft.chair);
    for (final face in s.model.faces.take(3)) {
      s.selectFace(face.id);
      s.unload();
    }
    await open(tester, s);
    expect(sheetPainter(tester).displayPieces, isEmpty);
    expect(s.pieces.length, 3);
    await tester.tap(find.byKey(const Key('unfold-switch')));
    await tester.pump();
    expect(sheetPainter(tester).pieceOpacities.values, everyElement(0));
    await tester.pump(const Duration(milliseconds: 100));
    final amounts = sheetPainter(tester).pieceOpacities.values.toList();
    expect(amounts[0], greaterThan(amounts[1]));
    expect(amounts[1], greaterThan(amounts[2]));
    expect(amounts[2], 0);
    await tester.pumpAndSettle();
    expect(sheetPainter(tester).pieceOpacities.values, everyElement(1));
    expect(s.pieces.length, 3);
  });

  testWidgets(
    'score numbers approach and recede in 200 ms with bounded growth',
    (tester) async {
      Widget hud(int count) => MaterialApp(
        home: SelectionHud(
          count: count,
          maximum: 16,
          points: 40,
          pending: count * count * 10,
          remaining: 36,
        ),
      );
      await tester.pumpWidget(hud(1));
      await tester.pumpWidget(hud(2));
      await tester.pump(const Duration(milliseconds: 100));
      final scales = tester
          .widgetList<ScaleTransition>(find.byType(ScaleTransition))
          .map((w) => w.scale.value);
      expect(scales.any((v) => v > 1 && v < 1.5), isTrue);
      expect(scales.any((v) => v < 1), isTrue);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1));
      expect(find.byKey(const ValueKey(1)), findsNothing);
      expect(find.byKey(const ValueKey(2)), findsOneWidget);
      expect(selectionHeat(0, 16), const Color(0xff71c69b));
      expect(selectionHeat(16, 16), const Color(0xffef766b));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('paper bounds follow committed edits only when fully visible', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.pillow);
    session.selectFaces(session.model.faces.map((f) => f.id));
    session.unload();
    await open(tester, session);
    await toggleView(tester);
    final camera = sheetPainter(tester).camera;
    var size = tester.getSize(find.byKey(const Key('unfold-workspace')));
    final before = camera.pan;
    session.beginEdit();
    session.place(session.pieces.single.id, position: const Offset(100, 50));
    await tester.pump(const Duration(milliseconds: 100));
    expect(
      camera.pan,
      before,
      reason: 'Dragging must not chase the moving piece.',
    );
    session.finishEdit();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(camera.pan, isNot(before));
    await tester.pumpAndSettle();
    var bounds = SheetCamera.paperBounds(session.pieces)!;
    expect(
      (camera.screen(bounds.center, size) - size.center(Offset.zero)).distance,
      lessThan(.1),
    );
    expect(camera.scale, closeTo(camera.fitScale(bounds, size), .001));

    camera.scale *= 3;
    camera.pan = -bounds.center * camera.scale;
    final zoomedScale = camera.scale, zoomedPan = camera.pan;
    session.beginEdit();
    session.place(session.pieces.single.id, position: const Offset(105, 50));
    session.finishEdit();
    await tester.pumpAndSettle();
    expect(camera.scale, zoomedScale);
    expect(camera.pan, zoomedPan);
    await tap(tester, find.byKey(const Key('unfold-fit')));
    bounds = SheetCamera.paperBounds(session.pieces)!;
    expect(camera.scale, closeTo(camera.fitScale(bounds, size), .001));
    expect(
      (camera.screen(bounds.center, size) - size.center(Offset.zero)).distance,
      lessThan(.1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('pinch and wheel overscroll spring back to padded extents', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.pillow);
    session.selectFaces(session.model.faces.map((f) => f.id));
    session.unload();
    await open(tester, session);
    await toggleView(tester);
    final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    final camera = sheetPainter(tester).camera;
    final bounds = SheetCamera.paperBounds(session.pieces)!;
    final fit = camera.fitScale(bounds, rect.size);
    final a = await tester.startGesture(
      rect.center - const Offset(100, 0),
      pointer: 1,
    );
    final b = await tester.startGesture(
      rect.center + const Offset(100, 0),
      pointer: 2,
    );
    await a.moveTo(rect.center - const Offset(80, 0));
    await b.moveTo(rect.center + const Offset(80, 0));
    await tester.pump();
    await a.moveTo(rect.center - const Offset(10, 0));
    await b.moveTo(rect.center + const Offset(10, 0));
    await tester.pump();
    expect(camera.scale, lessThan(fit));
    expect(camera.scale, greaterThan(fit * .84));
    await a.up();
    await b.up();
    await tester.pumpAndSettle();
    expect(camera.scale, closeTo(fit, .001));
    expect(
      (camera.screen(bounds.center, rect.size) - rect.size.center(Offset.zero))
          .distance,
      lessThan(.1),
    );
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: rect.center,
        scrollDelta: const Offset(0, 3000),
      ),
    );
    await tester.pump();
    expect(camera.scale, lessThan(fit));
    expect(camera.scale, greaterThan(fit * .84));
    await tester.pump(const Duration(milliseconds: 180));
    await tester.pumpAndSettle();
    expect(camera.scale, closeTo(fit, .001));
    // Background panning has bounded elastic travel and settles to center.
    await tester.dragFrom(
      rect.topLeft + const Offset(8, 8),
      const Offset(120, 20),
    );
    await tester.pumpAndSettle();
    expect(
      (camera.screen(bounds.center, rect.size) - rect.size.center(Offset.zero))
          .distance,
      lessThan(.1),
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('overlapping pieces fade red and recover over 300 milliseconds', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.pillow);
    session.selectFaces(session.model.faces.map((f) => f.id));
    session.unload();
    session.split();
    await open(tester, session);
    await toggleView(tester);
    final a = session.pieces.first, b = session.pieces[1];
    session.selectPiece(a.id);
    session.beginEdit();
    session.place(
      a.id,
      position: a.position + b.bounds.center - a.bounds.center,
    );
    session.finishEdit();
    await tester.pump();
    expect(sheetPainter(tester).invalidAmounts[a.id], closeTo(0, .01));
    await tester.pump(const Duration(milliseconds: 150));
    expect(sheetPainter(tester).invalidAmounts[a.id], closeTo(.5, .01));
    expect(sheetPainter(tester).invalidAmounts[b.id], closeTo(.5, .01));
    await tester.pump(const Duration(milliseconds: 150));
    expect(sheetPainter(tester).invalidAmounts[a.id], 1);
    await screenshot(tester, 'overlap-red');
    expect(session.error, isNull);
    expect(session.invalidPieceIds, containsAll([a.id, b.id]));
    session.beginEdit();
    session.place(a.id, position: a.position);
    session.finishEdit();
    await tester.pump();
    expect(sheetPainter(tester).invalidAmounts[a.id], 1);
    await tester.pump(const Duration(milliseconds: 150));
    expect(sheetPainter(tester).invalidAmounts[a.id], closeTo(.5, .01));
    await tester.pump(const Duration(milliseconds: 150));
    expect(sheetPainter(tester).invalidAmounts[a.id], 0);
    expect(sheetPainter(tester).invalidAmounts[b.id], 0);
    expect(session.invalidPieceIds, isEmpty);
    await tester.pumpAndSettle();
    await screenshot(tester, 'camera-grid-valid');
    expect(tester.takeException(), isNull);
  });

  testWidgets('only rapid double taps quarter-turn the same piece', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.pillow);
    session.selectFaces(session.model.faces.map((f) => f.id));
    session.unload();
    await open(tester, session);
    await toggleView(tester);
    Offset piecePoint() {
      final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
      return rect.topLeft +
          sheetPainter(
            tester,
          ).camera.screen(session.pieces.single.bounds.center, rect.size);
    }

    final before = session.pieces.single.turns;
    await tester.tapAt(piecePoint());
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(piecePoint());
    await tester.pumpAndSettle();
    expect(session.pieces.single.turns, (before + 6) % 24);
    session.undo();
    await tester.pumpAndSettle();
    expect(session.pieces.single.turns, before);
    await tester.tapAt(piecePoint());
    await tester.pump(const Duration(milliseconds: 260));
    await tester.tapAt(piecePoint());
    await tester.pumpAndSettle();
    expect(session.pieces.single.turns, before);
    expect(tester.takeException(), isNull);
  });

  testWidgets('stack counts have separate colored paper extents', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.table);
    for (final face
        in session.model.faces
            .where(
              (f) =>
                  f.id.startsWith('leg') &&
                  (f.id.endsWith('/top') || f.id.endsWith('/bottom')),
            )
            .take(6)) {
      session.selectFace(face.id);
      session.unload();
    }
    final pieces = session.pieces;
    void stack(PaperPiece source, int targetId) {
      final target = session.pieces.firstWhere((p) => p.id == targetId);
      session.selectPiece(source.id);
      session.beginEdit();
      session.place(
        source.id,
        position: source.position + target.bounds.center - source.bounds.center,
      );
      session.finishEdit(stack: session.stackCandidate(session.selection!, 1));
    }

    stack(pieces[1], pieces[0].id);
    stack(pieces[3], pieces[2].id);
    stack(pieces[4], pieces[2].id);
    var left = 0.0;
    session.beginEdit();
    for (final stock in paperStocks(session.pieces)) {
      final shift = Offset(left - stock.bounds.left, -stock.bounds.top);
      for (final p in stock.pieces) {
        session.place(p.id, position: p.position + shift);
      }
      left += stock.bounds.width + 4;
    }
    session.finishEdit();
    session.selectPiece(null);
    await open(tester, session);
    await toggleView(tester);
    expect(paperStocks(session.pieces).map((s) => s.count), [1, 2, 3]);
    expect(session.invalidPieceIds, isEmpty);
    await screenshot(tester, 'stock-palette');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'selection previews stage without committing and unload fades in place',
    (tester) async {
      final s = UnfoldSession(UnfoldCraft.chair);
      await open(tester, s);
      final faces = s.model.faces.where((f) => f.part == 'back').toList();
      s.selectFace(faces.first.id);
      await tester.pumpAndSettle();
      final first = sheetPainter(tester);
      expect(first.previews, isNotEmpty);
      expect(s.pieces, isEmpty);
      expect(s.score.paper, 0);
      final oldScale = first.camera.scale;
      s.selectFaces(faces.map((f) => f.id));
      await tester.pump();
      expect(first.camera.scale, oldScale);
      await tester.pumpAndSettle();
      final preview = sheetPainter(tester);
      final size = tester.getSize(find.byKey(const Key('unfold-workspace')));
      final bounds = SheetCamera.paperBounds(preview.previews)!;
      expect(
        (preview.camera.screen(bounds.center, size) - size.center(Offset.zero))
            .distance,
        lessThan(.1),
      );
      expect(
        preview.camera.scale,
        closeTo(preview.camera.fitScale(bounds, size), .001),
      );
      final positions = preview.previews.map((p) => p.position).toList();
      await tester.tap(find.byKey(const Key('unfold-unload')));
      await tester.pump();
      expect(s.pieces.map((p) => p.position), positions);
      expect(modelView(tester).breakaways, isNotEmpty);
      expect(
        modelView(
          tester,
        ).breakaways.every((p) => !p.pushAway && p.distance(.5) == 0),
        isTrue,
      );
      expect(sheetPainter(tester).previews, isNotEmpty);
      expect(sheetPainter(tester).displayPieces, isEmpty);
      expect(
        tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((p) => p.painter)
            .whereType<FlightPainter>(),
        isEmpty,
      );
      await tester.pump(const Duration(milliseconds: 175));
      expect(modelView(tester).breakawayProgress, closeTo(.5, .01));
      await tester.pump(const Duration(milliseconds: 175));
      expect(modelView(tester).breakawayProgress, closeTo(1, .01));
      await tester.pumpAndSettle();
      expect(modelView(tester).breakaways, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'tapping the pinned face moves the cursor without increasing the count',
    (tester) async {
      final s = UnfoldSession(UnfoldCraft.pillow);
      await open(tester, s);
      final cam = modelView(tester).camera;
      final first = s.model.faces.first;
      s.visitFace(first.id);
      s.togglePin();
      final last = s.graph.neighbors[first.id]!.keys.first;
      s.visitFace(last);
      await tester.pumpAndSettle();
      cam
        ..yaw = math.atan2(first.normal.x, first.normal.y)
        ..elevation = math.asin(first.normal.z)
        ..focus = first.center;
      s.applySelectionLimit();
      await tester.pumpAndSettle();
      final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
      expect(cam.hit(s, rect.size, rect.size.center(Offset.zero)), first.id);
      final parents = Map.of(s.selectionParents);
      await tester.tapAt(rect.center);
      await tester.pumpAndSettle();
      expect(s.cursorFace, first.id);
      expect(s.selectedFaces.length, 2);
      expect(s.selectionParents, parents);
      expect(sheetPainter(tester).session.cursorFace, first.id);
    },
  );

  testWidgets('quarter-turn spins quickly and completes within 200 ms', (
    tester,
  ) async {
    final s = UnfoldSession(UnfoldCraft.pillow);
    s.selectFaces(s.model.faces.map((f) => f.id));
    s.unload();
    await open(tester, s);
    await toggleView(tester);
    final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    final p = s.pieces.single;
    final point =
        rect.topLeft +
        sheetPainter(tester).camera.screen(p.bounds.center, rect.size);
    await tester.tapAt(point);
    await tester.pump(const Duration(milliseconds: 80));
    await tester.tapAt(point);
    await tester.pump();
    expect(sheetPainter(tester).turnOffsets[p.id], -6);
    await tester.pump(const Duration(milliseconds: 50));
    final spinning = sheetPainter(tester);
    expect(spinning.turnOffsets[p.id], inExclusiveRange(-3, 0));
    expect(spinning.stockBounds, isNull);
    expect(spinning.displayPieces.single.bounds, isNot(s.pieces.single.bounds));
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      sheetPainter(tester).turnOffsets.values.every((v) => v.abs() < 1e-6),
      isTrue,
    );
    expect(
      sheetPainter(tester).displayPieces.single.bounds,
      s.pieces.single.bounds,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('scissors click separates a fold with a 200 ms nudge', (
    tester,
  ) async {
    final s = UnfoldSession(UnfoldCraft.pillow);
    s.selectFaces(s.model.faces.map((f) => f.id));
    s.unload();
    await open(tester, s);
    await toggleView(tester);
    await tap(tester, find.byKey(const Key('unfold-scissors')));
    final piece = s.pieces.single,
        h = s.pieces.single.layers.first.hinges.first;
    final face = piece.layers.first.faces.firstWhere((f) => f.id == h.a);
    final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    final midpoint = piece.transform(
      (face.ring[h.edgeA] + face.ring[(h.edgeA + 1) % face.ring.length]) / 2,
    );
    final point =
        rect.topLeft + sheetPainter(tester).camera.screen(midpoint, rect.size);
    await tester.tapAt(point);
    await tester.pump();
    expect(s.pieces.length, 2);
    final start = sheetPainter(tester).positionOffsets.values.single.distance;
    expect(start, greaterThan(0));
    await tester.pump(const Duration(milliseconds: 50));
    expect(
      sheetPainter(tester).positionOffsets.values.single.distance,
      lessThan(start * .5),
    );
    await tester.pump(const Duration(milliseconds: 150));
    expect(
      sheetPainter(
        tester,
      ).positionOffsets.values.every((v) => v.distance < 1e-6),
      isTrue,
    );
    await tester.pumpAndSettle();
    s.undo();
    await tester.pumpAndSettle();
    expect(s.pieces.length, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Dev Tools persist while craft progress stays fresh', (
    tester,
  ) async {
    late Directory directory;
    late _TrackedSettingsStore store;
    await tester.runAsync(() async {
      directory = await Directory.systemTemp.createTemp(
        'unfold-view-settings-',
      );
      store = _TrackedSettingsStore(directory);
      await store.saveSettings((UnfoldSettings()..maxFaces = 8).toJson());
      final oldCraft = UnfoldSession(UnfoldCraft.chair);
      oldCraft.selectFace(oldCraft.model.faces.first.id);
      oldCraft.unload();
      await store.save(UnfoldCraft.chair, oldCraft.toJson());
    });
    addTearDown(() => directory.delete(recursive: true));
    Future<void> settleIo(bool Function() done) async {
      for (var i = 0; i < 200 && !done(); i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
        await tester.pump();
      }
      expect(done(), isTrue);
    }

    Widget view() => MaterialApp(
      home: UnfoldCraftingView(
        settingsStore: store,
        sceneBuilder: (_, _) => const SizedBox.expand(),
      ),
    );
    await tester.pumpWidget(view());
    await tester.pump();
    await settleIo(() => modelView(tester).session.settings.maxFaces == 8);
    await tester.pumpAndSettle();
    final s = modelView(tester).session;
    expect(s.settings.maxFaces, 8);
    expect(s.pieces, isEmpty);
    s.selectFace(s.model.faces.first.id);
    s.unload();
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('unfold-dev-tools')));
    for (final key in ['unfold-invert-orbit', 'unfold-invert-pan']) {
      tester.widget<SwitchListTile>(find.byKey(Key(key))).onChanged!(false);
      await tester.pump();
    }
    await tester.scrollUntilVisible(
      find.byKey(const Key('unfold-face-limit')),
      150,
    );
    tester
        .widget<Slider>(find.byKey(const Key('unfold-face-limit')))
        .onChanged!(24);
    await tester.pump();
    // Leave immediately after editing; no modal-close save is required.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(view());
    await tester.pump();
    await settleIo(() => modelView(tester).session.settings.maxFaces == 24);
    await tester.pumpAndSettle();
    expect(modelView(tester).session.settings.maxFaces, 24);
    expect(modelView(tester).session.settings.invertOrbit, isFalse);
    expect(modelView(tester).session.settings.invertPan, isFalse);
    expect(modelView(tester).session.pieces, isEmpty);
    expect(modelView(tester).session.canUndo, isFalse);
    await toggleView(tester);
    await tap(tester, find.byKey(const Key('unfold-dev-tools')));
    await tester.scrollUntilVisible(
      find.byKey(const Key('unfold-face-limit')),
      150,
    );
    expect(
      tester.widget<Slider>(find.byKey(const Key('unfold-face-limit'))).value,
      24,
    );
    await tap(tester, find.byTooltip('Reset settings'));
    await settleIo(() => store.writesPending == 0);
    final saved = await tester.runAsync(store.loadSettings);
    expect(saved!['maxFaces'], 16);
    expect(saved['invertOrbit'], isTrue);
    expect(saved['invertPan'], isTrue);
    final legacy = await tester.runAsync(() => store.load(UnfoldCraft.chair));
    expect(legacy!['pieces'], isNotEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reopening starts a fresh fused chair with default settings', (
    tester,
  ) async {
    Widget freshView() => MaterialApp(
      home: UnfoldCraftingView(
        persistSettings: false,
        sceneBuilder: (_, _) => const SizedBox.expand(),
      ),
    );
    await tester.pumpWidget(freshView());
    await tester.pumpAndSettle();
    final previous = modelView(tester).session;
    previous.selectFace(previous.model.faces.first.id);
    previous.unload();
    previous.settings.maxFaces = 4;
    previous.gridSnap = false;
    await tester.pumpAndSettle();
    expect(previous.pieces, isNotEmpty);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(freshView());
    await tester.pumpAndSettle();
    final fresh = modelView(tester).session;
    expect(fresh, isNot(same(previous)));
    expect(fresh.model.craft, UnfoldCraft.fusedChair);
    expect(fresh.pieces, isEmpty);
    expect(fresh.selectedFaces, isEmpty);
    expect(fresh.canUndo, isFalse);
    expect(fresh.bestCost, isNull);
    expect(fresh.settings.maxFaces, 16);
    expect(fresh.gridSnap, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Fused chair is the default and keeps its GPU scene when focus changes',
    (tester) async {
      final sources = <Object>{};
      await tester.pumpWidget(
        MaterialApp(
          home: UnfoldCraftingView(
            persistSettings: false,
            sceneBuilder: (scene, renderer) {
              sources.add(scene);
              expect(renderer.requested, SceneBackend.gpu);
              return const SizedBox.expand();
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(modelView(tester).session.model.craft, UnfoldCraft.fusedChair);
      await toggleView(tester);
      await toggleView(tester);
      expect(sources.length, 1);
      expect(tester.takeException(), isNull);
    },
  );

  for (final inverted in [true, false]) {
    testWidgets(
      '3D orbit direction ($inverted) works before and during selection',
      (tester) async {
        final s = UnfoldSession(UnfoldCraft.pillow)
          ..settings.invertOrbit = inverted;
        await open(tester, s);
        final camera = modelView(tester).camera;
        for (final selecting in [false, true]) {
          if (selecting) {
            s.visitFace(s.model.faces.first.id);
            await tester.pumpAndSettle();
          }
          final rect = tester.getRect(
            find.byKey(const Key('unfold-workspace')),
          );
          final yaw = camera.yaw, elevation = camera.elevation;
          final gesture = await tester.startGesture(
            rect.topLeft + const Offset(15, 15),
          );
          await gesture.moveBy(const Offset(40, 30));
          await tester.pump();
          expect(camera.yaw, inverted ? greaterThan(yaw) : lessThan(yaw));
          expect(
            camera.elevation,
            inverted ? greaterThan(elevation) : lessThan(elevation),
          );
          await gesture.cancel();
          await tester.pumpAndSettle();
        }
      },
    );

    testWidgets(
      '3D pan direction ($inverted) matches distance without pointer jumps',
      (tester) async {
        final s = UnfoldSession(UnfoldCraft.chair)
          ..settings.invertPan = inverted;
        await open(tester, s);
        final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
        final c = modelView(tester).camera;
        final a = await tester.startGesture(
          rect.topLeft + const Offset(25, 30),
          pointer: 1,
        );
        final b = await tester.startGesture(
          rect.topLeft + const Offset(85, 30),
          pointer: 2,
        );
        await a.moveBy(const Offset(0, 25));
        await b.moveBy(const Offset(0, 25));
        await tester.pump();
        final before = c.project(s.model.center, s.model, rect.size);
        final yaw = c.yaw, elevation = c.elevation;
        await a.moveBy(const Offset(32, 18));
        await b.moveBy(const Offset(32, 18));
        await tester.pump();
        expect(
          (c.project(s.model.center, s.model, rect.size) -
                  before -
                  const Offset(32, 18) * (inverted ? -1 : 1))
              .distance,
          lessThan(.01),
        );
        expect(c.yaw, yaw);
        expect(c.elevation, elevation);
        final beforeFingerChange = c.project(
          s.model.center,
          s.model,
          rect.size,
        );
        final third = await tester.startGesture(
          rect.topLeft + const Offset(230, 180),
          pointer: 3,
        );
        await third.moveBy(const Offset(1, 0));
        await tester.pump();
        expect(
          (c.project(s.model.center, s.model, rect.size) - beforeFingerChange)
              .distance,
          lessThan(2),
        );
        await third.up();
        await tester.pump();
        expect(
          (c.project(s.model.center, s.model, rect.size) - beforeFingerChange)
              .distance,
          lessThan(2),
        );
        await a.up();
        await b.up();
        await tester.pumpAndSettle();
        expect(s.selectedFaces, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final inverted in [true, false]) {
    testWidgets(
      'panning selects the reticle face on final release ($inverted)',
      (tester) async {
        final s = strip(count: 5)..settings.invertPan = inverted;
        // Even when orbit uses normals, panning must target the reticle.
        s.settings.faceTargeting = FaceTargeting.normals;
        await open(tester, s);
        s.visitFace('1');
        await tester.pumpAndSettle();
        final c = modelView(tester).camera;
        c
          ..yaw = math.pi
          ..elevation = 0
          ..focus = s.model.byId['1']!.center
          ..zoom = 1
          ..pan = Offset.zero;
        final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
        final a = await tester.startGesture(
          rect.center + const Offset(-45, 80),
          pointer: 1,
        );
        final b = await tester.startGesture(
          rect.center + const Offset(45, 80),
          pointer: 2,
        );
        await a.moveBy(const Offset(0, 25));
        await b.moveBy(const Offset(0, 25));
        await tester.pump();
        final shift =
            (c.project(s.model.byId['2']!.center, s.model, rect.size) -
                rect.size.center(Offset.zero)) *
            (inverted ? 1 : -1);
        await a.moveBy(shift);
        await b.moveBy(shift);
        await tester.pump();
        final reticle =
            tester
                    .widget<CustomPaint>(
                      find.byKey(const Key('unfold-reticle')),
                    )
                    .painter!
                as ReticlePainter;
        expect(reticle.candidate, '2');
        expect(s.currentFace, '1');
        await a.up();
        await tester.pump();
        expect(s.currentFace, '1');
        await b.up();
        await tester.pumpAndSettle();
        expect(s.currentFace, '2');
        expect(s.selectedFaces, {'1', '2'});
        expect(c.yaw, math.pi);
        expect(c.elevation, 0);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('local orbit highlights by normals and commits only on release', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.pillow)
      ..settings.faceTargeting = FaceTargeting.normals;
    await open(tester, session);
    expect(find.byKey(const Key('unfold-select')), findsNothing);
    expect(find.byKey(const Key('unfold-orbit')), findsNothing);
    var rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    final cam = modelView(tester).camera;
    final first = cam.hit(session, rect.size, rect.size.center(Offset.zero))!;
    final background = rect.topLeft + const Offset(8, 8);
    expect(cam.hit(session, rect.size, const Offset(8, 8)), isNull);
    await tester.tapAt(background);
    await tester.pump(const Duration(milliseconds: 230));
    await tester.pumpAndSettle();
    expect(session.currentFace, first);
    expect(cam.zoom, greaterThan(1));
    rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    expect((cam.focus! - session.navigationTarget).length, lessThan(.001));
    final neighbor = session.navigationFaces.firstWhere(
      (f) => f.id != first && f.normal.z.abs() < .5,
    );
    final yaw = cam.yaw, elevation = cam.elevation;
    final turn =
        (math.atan2(neighbor.normal.x, neighbor.normal.y) - yaw + math.pi) %
            (2 * math.pi) -
        math.pi;
    final drag = Offset(turn, -elevation) / session.settings.orbitSensitivity;
    final gesture = await tester.startGesture(rect.center);
    await gesture.moveBy(drag);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 90));
    ReticlePainter reticle() => tester
        .widgetList<CustomPaint>(find.byType(CustomPaint))
        .map((p) => p.painter)
        .whereType<ReticlePainter>()
        .single;
    expect(reticle().candidate, neighbor.id);
    expect(modelView(tester).hoveredFace, neighbor.id);
    expect(modelView(tester).hoverAmount, inExclusiveRange(0, 1));
    expect(sheetPainter(tester).session.cursorFace, first);
    expect(cam.yaw, closeTo(yaw + turn, .001));
    expect(reticle().progress, inExclusiveRange(0, 1));
    expect(session.selectedFaces, {first});
    await gesture.up();
    expect(session.currentFace, neighbor.id);
    final releasedYaw = cam.yaw, releasedElevation = cam.elevation;
    await tester.pumpAndSettle();
    expect(cam.yaw, releasedYaw);
    expect(cam.elevation, releasedElevation);
    expect((cam.focus! - session.navigationTarget).length, lessThan(.001));
    expect(session.selectedFaces.length, 2);
    expect(session.preview().single.hinges.single.a, first);
    await tap(tester, find.byKey(const Key('unfold-unload')));
    expect(session.unloaded, {first, neighbor.id});
    expect(session.currentFace, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pointer cancellation never commits an orbit candidate', (
    tester,
  ) async {
    for (final pan in [false, true]) {
      await tester.pumpWidget(const SizedBox.shrink());
      final s = UnfoldSession(UnfoldCraft.pillow)
        ..settings.faceTargeting = FaceTargeting.normals;
      await open(tester, s);
      var rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
      await tester.tapAt(rect.center);
      await tester.pumpAndSettle();
      final current = s.currentFace!;
      final cam = modelView(tester).camera;
      final next = s.navigationFaces.firstWhere(
        (f) => f.id != current && f.normal.z.abs() < .5,
      );
      final turn =
          (math.atan2(next.normal.x, next.normal.y) - cam.yaw + math.pi) %
              (2 * math.pi) -
          math.pi;
      rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
      final first = await tester.startGesture(rect.center, pointer: 1);
      await first.moveBy(
        Offset(turn, -cam.elevation) / s.settings.orbitSensitivity,
      );
      await tester.pump();
      expect(cam.facingNeighbor(s), next.id);
      if (!pan) {
        await first.cancel();
      } else {
        final second = await tester.startGesture(
          rect.center + const Offset(40, 0),
          pointer: 2,
        );
        await tester.pump();
        expect(s.selectedFaces, {current});
        await second.moveBy(const Offset(20, 10));
        await second.cancel();
        await first.up();
      }
      await tester.pumpAndSettle();
      expect(s.selectedFaces, {current});
      expect(s.currentFace, current);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('new adjacent faces fade in while peeled selections fade out', (
    tester,
  ) async {
    final s = UnfoldSession(UnfoldCraft.chair);
    await open(tester, s);
    final first = s.model.faces.first;
    s.visitFace(first.id);
    await tester.pumpAndSettle();
    final opposite = s.model.faces.firstWhere(
      (f) =>
          f.part == first.part &&
          f.id != first.id &&
          !s.graph.neighbors[first.id]!.containsKey(f.id),
    );
    final before = modelView(tester).faceOpacities![opposite.id]!;
    expect(before, lessThan(1));
    s.visitFace(s.graph.neighbors[first.id]!.keys.first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final middle = modelView(tester).faceOpacities![opposite.id]!;
    expect(middle, greaterThan(before));
    expect(middle, lessThan(1));
    expect(
      modelView(tester).faceOpacities![first.id],
      inExclusiveRange(.42, 1),
    );
    await tester.pumpAndSettle();
    expect(modelView(tester).faceOpacities![opposite.id], 1);
  });

  testWidgets('selection orbit crosses both poles without a 180 degree limit', (
    tester,
  ) async {
    final s = UnfoldSession(UnfoldCraft.pillow);
    await open(tester, s);
    var rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    await tester.tapAt(rect.center);
    await tester.pumpAndSettle();
    rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    final c = modelView(tester).camera, first = s.currentFace;
    final start = c.elevation, eye = c.eye.clone();
    final gesture = await tester.startGesture(rect.center);
    for (var i = 1; i <= 4; i++) {
      await gesture.moveBy(
        Offset(0, math.pi / 2 / s.settings.orbitSensitivity),
      );
      await tester.pump();
      expect(c.elevation, closeTo(start + i * math.pi / 2, .001));
      expect(c.up.dot(c.eye).abs(), lessThan(1e-8));
      expect(
        c
            .sceneCamera(s.model, rect.size)
            .viewMatrix
            .storage
            .every((v) => v.isFinite),
        isTrue,
      );
    }
    expect((c.eye - eye).length, lessThan(1e-8));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(s.currentFace, first);
  });

  testWidgets(
    'reticle selects on release and recenters the next neighborhood; targeting mode is adjustable',
    (tester) async {
      final s = UnfoldSession(UnfoldCraft.pillow);
      await open(tester, s);
      var rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
      await tester.tapAt(rect.center);
      await tester.pumpAndSettle();
      final c = modelView(tester).camera, first = s.currentFace!;
      final oldTarget = c.focus!.clone(), zoom = c.zoom;
      final next = s.navigationFaces.firstWhere(
        (f) => f.id != first && f.normal.z.abs() < .5,
      );
      final direction = (next.center - s.navigationTarget).normalized();
      final turn =
          (math.atan2(direction.x, direction.y) - c.yaw + math.pi) %
              (2 * math.pi) -
          math.pi;
      final pitch = math.asin(direction.z) - c.elevation;
      rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
      final gesture = await tester.startGesture(rect.center);
      await gesture.moveBy(Offset(turn, pitch) / s.settings.orbitSensitivity);
      await tester.pump();
      expect(c.hit(s, rect.size, rect.size.center(Offset.zero)), next.id);
      expect(modelView(tester).hoveredFace, next.id);
      expect(s.currentFace, first);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(s.currentFace, next.id);
      expect((c.focus! - s.navigationTarget).length, lessThan(.001));
      expect((c.focus! - oldTarget).length, greaterThan(.001));
      expect(c.zoom, closeTo(zoom, .001));
      await tap(tester, find.byKey(const Key('unfold-dev-tools')));
      tester
          .widget<DropdownButton<FaceTargeting>>(
            find.byKey(const Key('unfold-face-targeting')),
          )
          .onChanged!(FaceTargeting.normals);
      await tester.pumpAndSettle();
      expect(s.settings.faceTargeting, FaceTargeting.normals);
      tester
          .widget<DropdownButton<FaceTargeting>>(
            find.byKey(const Key('unfold-face-targeting')),
          )
          .onChanged!(FaceTargeting.reticle);
      await tester.pumpAndSettle();
      expect(s.settings.faceTargeting, FaceTargeting.reticle);
    },
  );

  testWidgets(
    'first face zoom uses the post-layout fit and Dev Tools multiplier',
    (tester) async {
      for (final size in [const Size(360, 780), const Size(900, 400)]) {
        await tester.pumpWidget(const SizedBox.shrink());
        final s = UnfoldSession(UnfoldCraft.pillow);
        await open(tester, s, size: size);
        var rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
        await tester.tapAt(rect.center);
        await tester.pumpAndSettle();
        rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
        final camera = modelView(tester).camera;
        final face = s.model.byId[s.currentFace]!;
        final fit = camera.faceFitZoom(
          s.model,
          rect.size,
          face,
          s.navigationTarget,
        );
        expect(s.settings.firstFaceZoom, .8);
        expect(camera.zoom, closeTo(fit * .8, .001));
        await tap(tester, find.byKey(const Key('unfold-dev-tools')));
        tester
            .widget<Slider>(find.byKey(const Key('unfold-first-face-zoom')))
            .onChanged!(1);
        await tester.pumpAndSettle();
        expect(s.settings.firstFaceZoom, 1);
        expect(camera.zoom, closeTo(fit, .001));
        await tap(tester, find.byTooltip('Close Dev Tools'));
      }
    },
  );

  testWidgets(
    'Dev Tools lens switch dollies smoothly and preserves target framing',
    (tester) async {
      await open(tester, UnfoldSession(UnfoldCraft.chair));
      final cam = modelView(tester).camera;
      expect(cam.lens, 50);
      await tap(tester, find.byKey(const Key('unfold-dev-tools')));
      tester
          .widget<SwitchListTile>(find.byKey(const Key('unfold-perspective')))
          .onChanged!(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 180));
      expect(cam.lens, inExclusiveRange(50, 1000));
      await tester.pumpAndSettle();
      expect(cam.lens, closeTo(1000, .001));
      tester
          .widget<SwitchListTile>(find.byKey(const Key('unfold-perspective')))
          .onChanged!(true);
      await tester.pumpAndSettle();
      expect(cam.lens, closeTo(50, .001));
    },
  );

  testWidgets(
    'Dev Tools changes the face cap in either view and trims selection',
    (tester) async {
      final session = UnfoldSession(UnfoldCraft.chair);
      await open(tester, session);
      expect(session.settings.maxFaces, 16);
      session.selectFaces(session.model.faces.map((f) => f.id));
      await tester.pumpAndSettle();
      expect(session.selectedFaces.length, 16);
      await tap(tester, find.byTooltip('Dev Tools'));
      for (final key in ['unfold-invert-orbit', 'unfold-invert-pan']) {
        final toggle = tester.widget<SwitchListTile>(find.byKey(Key(key)));
        expect(toggle.value, isTrue);
        toggle.onChanged!(false);
        await tester.pumpAndSettle();
      }
      expect(session.settings.invertOrbit, isFalse);
      expect(session.settings.invertPan, isFalse);
      var slider = tester.widget<Slider>(
        find.byKey(const Key('unfold-face-limit')),
      );
      expect(slider.value, 16);
      slider.onChanged!(4);
      await tester.pumpAndSettle();
      expect(session.selectedFaces.length, 4);
      await tap(tester, find.byTooltip('Close Dev Tools'));
      await toggleView(tester);
      await tap(tester, find.byTooltip('Dev Tools'));
      for (final key in ['unfold-invert-orbit', 'unfold-invert-pan']) {
        final toggle = tester.widget<SwitchListTile>(find.byKey(Key(key)));
        expect(toggle.value, isFalse);
        toggle.onChanged!(true);
        await tester.pumpAndSettle();
      }
      expect(session.settings.invertOrbit, isTrue);
      expect(session.settings.invertPan, isTrue);
      slider = tester.widget<Slider>(
        find.byKey(const Key('unfold-face-limit')),
      );
      expect(slider.value, 4);
      slider.onChanged!(24);
      await tester.pumpAndSettle();
      expect(session.settings.maxFaces, 24);
      await screenshot(tester, 'dev-tools');
      await tap(tester, find.byTooltip('Close Dev Tools'));
      expect(find.text('Orbit'), findsNothing);
      expect(find.text('Snaps'), findsNothing);
      expect(find.byTooltip('Snaps'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'slow face taps preserve selection and a background orbit selects on release',
    (tester) async {
      final session = UnfoldSession(UnfoldCraft.pillow);
      await open(tester, session);
      var rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
      await tester.tapAt(rect.center);
      await tester.pumpAndSettle();
      final selected = Set.of(session.selectedFaces);
      rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
      await tester.tapAt(rect.center);
      await tester.pump(const Duration(milliseconds: 240));
      await tester.tapAt(rect.center);
      await tester.pumpAndSettle();
      expect(session.selectedFaces, selected);
      final camera = modelView(tester).camera,
          yaw = modelView(tester).camera.yaw;
      await tester.dragFrom(
        rect.topLeft + const Offset(8, 8),
        const Offset(60, 0),
      );
      await tester.pumpAndSettle();
      expect(camera.yaw, greaterThan(yaw));
      expect(session.selectedFaces, containsAll(selected));
      expect(
        session.selectedFaces.length,
        greaterThanOrEqualTo(selected.length),
      );
    },
  );

  testWidgets('rotation ring uses 15 degree steps and one undo transaction', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.pillow);
    await open(tester, session);
    session.selectFaces(session.model.faces.map((f) => f.id));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('unfold-unload')));
    await toggleView(tester);
    await tap(tester, find.byTooltip('Rotate'));
    final ring = tester.widget<RotationGizmo>(find.byType(RotationGizmo));
    final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    final from = rect.topLeft + ring.center + Offset(ring.ringRadius, 0);
    final to =
        rect.topLeft +
        ring.center +
        Offset(ring.ringRadius * .7071, ring.ringRadius * .7071);
    await tester.dragFrom(from, to - from);
    await tester.pumpAndSettle();
    expect(session.selection!.turns, 3);
    await tap(tester, find.byIcon(Icons.close));
    session.undo();
    expect(session.pieces.single.turns, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile pillow unload, transform and return loop', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.pillow);
    await open(tester, session);
    await screenshot(tester, 'pillow-3d');
    session.selectFaces(session.model.faces.map((f) => f.id));
    final workspace = find.byKey(const Key('unfold-workspace'));
    var rect = tester.getRect(workspace);
    await tester.pumpAndSettle();
    expect(session.selectedFaces.length, 6);
    await tap(tester, find.byKey(const Key('unfold-unload')));
    expect(session.unloaded.length, 6);
    expect(session.pieces.length, 1);
    await toggleView(tester);
    expect(find.byKey(const Key('unfold-return')), findsOneWidget);
    await screenshot(tester, 'pillow-2d');
    final p = session.selection!;
    final painter = sheetPainter(tester);
    rect = tester.getRect(workspace);
    final face = p.layers.first.faces.first;
    final center =
        face.ring.reduce((a, b) => a + b) / face.ring.length.toDouble();
    final from =
        rect.topLeft + painter.camera.screen(p.transform(center), rect.size);
    await tester.dragFrom(from, const Offset(55, 40));
    await tester.pumpAndSettle();
    expect(
      session.selection!.position,
      predicate<Offset>((v) => (v - p.position).distance > .1),
    );
    await tap(tester, find.byTooltip('Mirror'));
    expect(session.selection!.mirrored, isTrue);
    await tap(tester, find.byKey(const Key('unfold-return')));
    expect(session.pieces, isEmpty);
    expect(session.unloaded, isEmpty);
    await tap(tester, find.byTooltip('Undo'));
    expect(session.unloaded.length, 6);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'background double tap before selection opens 2D without selecting a face',
    (tester) async {
      final s = UnfoldSession(UnfoldCraft.chair);
      await open(tester, s);
      final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
      final background = rect.topLeft + const Offset(8, 8);
      await tester.tapAt(background);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(background);
      await tester.pumpAndSettle();
      expect(find.byTooltip('3D'), findsOneWidget);
      expect(s.selectedFaces, isEmpty);
      await tester.pump(const Duration(milliseconds: 300));
      expect(s.selectedFaces, isEmpty);
    },
  );

  testWidgets('background double tap switches to 2D and preserves selection', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.pillow);
    await open(tester, session);
    final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    final id = modelView(
      tester,
    ).camera.hit(session, rect.size, rect.size.center(Offset.zero))!;
    await tester.tapAt(rect.center);
    await tester.pumpAndSettle();
    expect(session.selectedFaces, {id});
    final background = rect.topLeft + const Offset(10, 10);
    await tester.tapAt(background);
    expect(session.selectedFaces, {id});
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tapAt(background);
    await tester.pumpAndSettle();
    expect(session.selectedFaces, {id});
    expect(find.byTooltip('3D'), findsOneWidget);
    await toggleView(tester);
    expect(session.selectedFaces, {id});
    await tap(tester, find.byTooltip('Clear selection'));
    expect(session.selectedFaces, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'four table legs stack through dragging with undo and layer returns',
    (tester) async {
      final session = UnfoldSession(UnfoldCraft.table)..settings.maxFaces = 64;
      await open(tester, session, size: const Size(1000, 800));
      session.selectFaces(session.model.faces.map((f) => f.id));
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const Key('unfold-unload')));
      await toggleView(tester);
      final legs = session.pieces
          .where((p) => p.layers.first.faces.first.id.startsWith('leg'))
          .toList();
      final targetId = legs.first.id;
      for (final leg in legs.skip(1)) {
        final target = session.pieces.firstWhere((p) => p.id == targetId);
        final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
        final camera = sheetPainter(tester).camera;
        final ring = leg.layers.first.faces.first.ring;
        final local = ring.reduce((a, b) => a + b) / ring.length.toDouble();
        final from =
            camera.screen(leg.transform(local), rect.size) + rect.topLeft;
        final delta = (target.bounds.center - leg.bounds.center) * camera.scale;
        await tester.dragFrom(from, delta);
        await tester.pumpAndSettle();
      }
      expect(session.pieces.firstWhere((p) => p.id == targetId).count, 4);
      expect(session.score.pieces, 5);
      await screenshot(tester, 'table-stack');
      await tap(tester, find.byTooltip('Piece actions'));
      await tap(tester, find.text('Return faces…'));
      expect(find.text('Layer 1'), findsOneWidget);
      await tester.tap(find.byType(CheckboxListTile).first);
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('Return selected faces'));
      expect(session.unloaded.length, session.model.faces.length - 1);
      await tap(tester, find.byTooltip('Undo'));
      expect(session.canCraft, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'craft completion and narrow landscape controls have no overflow',
    (tester) async {
      final session = UnfoldSession(UnfoldCraft.bed)..settings.maxFaces = 64;
      await open(tester, session, size: const Size(640, 360));
      session.selectFaces(session.model.faces.map((f) => f.id));
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const Key('unfold-unload')));
      await toggleView(tester);
      await tap(tester, find.byKey(const Key('unfold-finish')));
      expect(session.completed, isTrue);
      expect(session.bestCost, isNotNull);
      expect(find.text('Crafted'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('pinch cancels an in-progress piece move without an undo entry', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.pillow);
    await open(tester, session);
    session.selectFaces(session.model.faces.map((f) => f.id));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('unfold-unload')));
    await toggleView(tester);
    final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    final piece = session.selection!, painter = sheetPainter(tester);
    final ring = piece.layers.first.faces.first.ring;
    final center = ring.reduce((a, b) => a + b) / ring.length.toDouble();
    final point =
        rect.topLeft +
        painter.camera.screen(piece.transform(center), rect.size);
    final first = await tester.startGesture(point, pointer: 1);
    await first.moveBy(const Offset(15, 0));
    await tester.pump();
    final second = await tester.startGesture(
      point + const Offset(30, 30),
      pointer: 2,
    );
    await second.moveBy(const Offset(20, 20));
    await tester.pump();
    await first.up();
    await second.up();
    await tester.pumpAndSettle();
    expect(session.pieces.single.position, piece.position);
    session.undo();
    expect(session.pieces, isEmpty);
    expect(tester.takeException(), isNull);
  });
}
