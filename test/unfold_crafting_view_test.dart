import 'dart:io';
import 'dart:ui' as ui;

import 'package:flatmates/screens/unfold_crafting_view.dart';
import 'package:flatmates/unfold_crafting/model.dart';
import 'package:flatmates/unfold_crafting/model_scene.dart';
import 'package:flatmates/unfold_crafting/marquee.dart';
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
    await tester.pumpAndSettle();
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

  testWidgets('paper bounds follow committed edits only when fully visible', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.pillow);
    session.selectFaces(session.model.faces.map((f) => f.id));
    session.unload();
    await open(tester, session);
    await tap(tester, find.byKey(const Key('unfold-switch')));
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
    await tap(tester, find.byKey(const Key('unfold-switch')));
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
    await tap(tester, find.byKey(const Key('unfold-switch')));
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
    await tap(tester, find.byKey(const Key('unfold-switch')));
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
    await tap(tester, find.byKey(const Key('unfold-switch')));
    expect(paperStocks(session.pieces).map((s) => s.count), [1, 2, 3]);
    expect(session.invalidPieceIds, isEmpty);
    await screenshot(tester, 'stock-palette');
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'selection previews stage without committing and unload breaks away',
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
      expect(sheetPainter(tester).previews, isEmpty);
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

  testWidgets('quarter-turn spins quickly and completes within 200 ms', (
    tester,
  ) async {
    final s = UnfoldSession(UnfoldCraft.pillow);
    s.selectFaces(s.model.faces.map((f) => f.id));
    s.unload();
    await open(tester, s);
    await tap(tester, find.byKey(const Key('unfold-switch')));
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
    await tap(tester, find.byKey(const Key('unfold-switch')));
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
    expect(modelView(tester).session.pieces, isEmpty);
    expect(modelView(tester).session.canUndo, isFalse);
    await tap(tester, find.byKey(const Key('unfold-switch')));
    await tap(tester, find.byKey(const Key('unfold-dev-tools')));
    expect(
      tester.widget<Slider>(find.byKey(const Key('unfold-face-limit'))).value,
      24,
    );
    await tap(tester, find.byTooltip('Reset settings'));
    await settleIo(() => store.writesPending == 0);
    final saved = await tester.runAsync(store.loadSettings);
    expect(saved!['maxFaces'], 16);
    final legacy = await tester.runAsync(() => store.load(UnfoldCraft.chair));
    expect(legacy!['pieces'], isNotEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reopening starts a fresh chair with default settings', (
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
    expect(fresh.model.craft, UnfoldCraft.chair);
    expect(fresh.pieces, isEmpty);
    expect(fresh.selectedFaces, isEmpty);
    expect(fresh.canUndo, isFalse);
    expect(fresh.bestCost, isNull);
    expect(fresh.settings.maxFaces, 16);
    expect(fresh.gridSnap, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Chair is the default and keeps its GPU scene when focus changes',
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
      expect(modelView(tester).session.model.craft, UnfoldCraft.chair);
      await tap(tester, find.byKey(const Key('unfold-switch')));
      await tap(tester, find.byKey(const Key('unfold-switch')));
      expect(sources.length, 1);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'leftward crossing and rightward window marquees have distinct semantics and strokes',
    (tester) async {
      final session = UnfoldSession(UnfoldCraft.pillow);
      await open(tester, session);
      await tap(tester, find.byKey(const Key('unfold-select')));
      expect(find.byTooltip('Select through'), findsNothing);
      final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
      final projected = modelView(tester).camera.faces(session, rect.size);
      final face = projected.firstWhere((f) => f.face.id == 'body/top');
      final center =
          face.ring.reduce((a, b) => a + b) / face.ring.length.toDouble();
      final box = Rect.fromCenter(
        center: rect.topLeft + center,
        width: 26,
        height: 26,
      );
      for (final crossing in [false, true]) {
        final gesture = await tester.startGesture(
          crossing ? box.topRight : box.topLeft,
        );
        await gesture.moveTo(crossing ? box.bottomLeft : box.bottomRight);
        await tester.pump();
        final marquee = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((p) => p.painter)
            .whereType<MarqueePainter>()
            .single;
        expect(marquee.crossing, crossing);
        await gesture.up();
        await tester.pumpAndSettle();
        if (crossing) {
          expect(session.selectedFaces, contains(face.face.id));
        } else {
          expect(session.selectedFaces, isEmpty);
        }
      }
      expect(tester.takeException(), isNull);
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
      var slider = tester.widget<Slider>(
        find.byKey(const Key('unfold-face-limit')),
      );
      expect(slider.value, 16);
      slider.onChanged!(4);
      await tester.pumpAndSettle();
      expect(session.selectedFaces.length, 4);
      await tap(tester, find.byTooltip('Close Dev Tools'));
      await tap(tester, find.byKey(const Key('unfold-switch')));
      await tap(tester, find.byTooltip('Dev Tools'));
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
    'quick face taps toggle individually and never trigger a view switch',
    (tester) async {
      final session = UnfoldSession(UnfoldCraft.pillow);
      await open(tester, session);
      await tap(tester, find.byKey(const Key('unfold-select')));
      String? id;
      for (var i = 0; i < 2; i++) {
        final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
        final painter = modelView(tester);
        final f = painter.camera
            .faces(session, rect.size)
            .where((p) => p.front)
            .last;
        id = f.face.id;
        await tester.tapAt(
          rect.topLeft +
              f.ring.reduce((a, b) => a + b) / f.ring.length.toDouble(),
        );
        await tester.pump(const Duration(milliseconds: 40));
        expect(session.selectedFaces, i == 0 ? {id} : isEmpty);
      }
      expect(find.byTooltip('2D'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('chair marquee stops at 16 and unloads precisely those faces', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.chair);
    await open(tester, session);
    await tap(tester, find.byKey(const Key('unfold-select')));
    expect(find.byTooltip('Select through'), findsNothing);
    final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
    await tester.dragFrom(
      rect.topLeft + const Offset(4, 4),
      Offset(rect.width - 8, rect.height - 8),
    );
    await tester.pumpAndSettle();
    expect(session.selectedFaces.length, 16);
    final selected = Set.of(session.selectedFaces);
    await tap(tester, find.byKey(const Key('unfold-unload')));
    expect(session.unloaded, selected);
    expect(session.canCraft, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('rotation ring uses 15 degree steps and one undo transaction', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.pillow);
    await open(tester, session);
    session.selectFaces(session.model.faces.map((f) => f.id));
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const Key('unfold-unload')));
    await tap(tester, find.byKey(const Key('unfold-switch')));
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

  testWidgets('mobile marquee unloads pillow, transforms it, and returns it', (
    tester,
  ) async {
    final session = UnfoldSession(UnfoldCraft.pillow);
    await open(tester, session);
    await screenshot(tester, 'pillow-3d');
    await tap(tester, find.byKey(const Key('unfold-select')));
    expect(find.byTooltip('Select through'), findsNothing);
    final workspace = find.byKey(const Key('unfold-workspace'));
    var rect = tester.getRect(workspace);
    await tester.dragFrom(
      rect.topLeft + const Offset(8, 8),
      Offset(rect.width - 16, rect.height - 16),
    );
    await tester.pumpAndSettle();
    expect(session.selectedFaces.length, 6);
    await tap(tester, find.byKey(const Key('unfold-unload')));
    expect(session.unloaded.length, 6);
    expect(session.pieces.length, 1);
    await tap(tester, find.byKey(const Key('unfold-switch')));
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
    'tap selects only the visible face; background double tap switches views',
    (tester) async {
      final session = UnfoldSession(UnfoldCraft.pillow);
      await open(tester, session);
      await tap(tester, find.byKey(const Key('unfold-select')));
      final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
      final painter = modelView(tester);
      final f = painter.camera
          .faces(session, rect.size)
          .where((p) => p.front)
          .last;
      final p = f.ring.reduce((a, b) => a + b) / f.ring.length.toDouble();
      await tester.tapAt(rect.topLeft + p);
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(session.selectedFaces, {f.face.id});
      final background = rect.topLeft + const Offset(10, 10);
      await tester.tapAt(background);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(background);
      await tester.pumpAndSettle();
      expect(find.byTooltip('3D'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'four table legs stack through dragging with undo and layer returns',
    (tester) async {
      final session = UnfoldSession(UnfoldCraft.table)..settings.maxFaces = 64;
      await open(tester, session, size: const Size(1000, 800));
      session.selectFaces(session.model.faces.map((f) => f.id));
      await tester.pumpAndSettle();
      await tap(tester, find.byKey(const Key('unfold-unload')));
      await tap(tester, find.byKey(const Key('unfold-switch')));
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
      await tap(tester, find.byKey(const Key('unfold-switch')));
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
    await tap(tester, find.byKey(const Key('unfold-switch')));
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
