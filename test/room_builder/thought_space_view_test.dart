import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/craft_icon.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friend_signals.dart';
import 'package:flatmates/room_builder/friend_desires.dart';
import 'package:flatmates/room_builder/friend_card.dart';
import 'package:flatmates/room_builder/thought_space.dart';
import 'package:flatmates/paper_crafting/shop.dart';
import 'package:flatmates/paper_crafting/workspace.dart';
import '../support/screenshot_fonts.dart' show loadScreenshotFonts;
import 'editing_helpers.dart' show openFriendCard;
import 'view_test.dart' show app, screenshot;

void main() {
  setUpAll(loadScreenshotFonts);
  for (final size in [const Size(390, 844), const Size(844, 390)]) {
    testWidgets(
      'thought space floats read-only wireframes, pans and closes at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final world = RoomBuilderController(paperGame: true);
        addTearDown(world.dispose);
        world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
        await tester.pumpWidget(app(world));
        await tester.pumpAndSettle();
        await openFriendCard(tester);
        final bubble = find.byType(DesireBubble);
        expect(tester.widget<DesireBubble>(bubble).large, true);
        expect(
          tester
              .widget<CraftIcon>(
                find.descendant(of: bubble, matching: find.byType(CraftIcon)),
              )
              .style,
          CraftIconStyle.silhouette,
        );
        await screenshot(tester, 'thought-silhouette-${size.width.toInt()}');
        final before = world.encode();
        await tester.tap(bubble);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        final space = find.byType(ThoughtSpace);
        expect(space, findsOneWidget);
        final bed = find.byKey(const Key('thought-craft-bed'));
        final lamp = find.byKey(const Key('thought-craft-lamp'));
        final start = tester.getCenter(bed);
        final drawing = tester.widget<CraftIcon>(
          find.descendant(of: bed, matching: find.byType(CraftIcon)),
        );
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect((tester.getCenter(bed) - start).distance, greaterThan(.5));
        expect(
          tester.widget<CraftIcon>(
            find.descendant(of: bed, matching: find.byType(CraftIcon)),
          ),
          same(drawing),
        );
        expect(
          tester
              .widgetList<CraftIcon>(
                find.descendant(of: space, matching: find.byType(CraftIcon)),
              )
              .every((icon) => icon.style == CraftIconStyle.wireframe),
          true,
        );
        await tester.tapAt(tester.getCenter(lamp));
        await tester.pump();
        expect(find.byKey(const Key('thought-blueprint')), findsNothing);
        expect(find.byType(PaperShop), findsNothing);
        expect(find.byType(PaperCraftWorkspace), findsNothing);
        final viewer = find.descendant(
          of: space,
          matching: find.byType(InteractiveViewer),
        );
        final camera = tester
            .widget<InteractiveViewer>(viewer)
            .transformationController!;
        final prior = camera.value.clone();
        await tester.drag(viewer, const Offset(35, 20));
        await tester.pump(const Duration(milliseconds: 100));
        expect(camera.value, isNot(prior));
        final panned = camera.value.clone();
        await tester.pump(const Duration(milliseconds: 100));
        expect(camera.value, panned);
        expect(world.encode(), before);
        await screenshot(tester, 'thought-floating-${size.width.toInt()}');
        await tester.tap(find.byKey(const Key('close-thought-space')));
        await tester.pumpAndSettle();
        expect(space, findsNothing);
        expect(find.byType(RoomFriendCard), findsOneWidget);
        await tester.tap(find.byType(DesireBubble));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(space, findsNothing);
        expect(world.encode(), before);
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('small and enlarged bubbles use the same grey silhouette', (
    tester,
  ) async {
    for (final large in [false, true]) {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: DesireBubble(kind: 'lamp', large: large),
          ),
        ),
      );
      expect(
        tester.widget<CraftIcon>(find.byType(CraftIcon)).style,
        CraftIconStyle.silhouette,
      );
    }
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'floating pauses when hidden, backgrounded or reduced, and stops on dispose',
    (tester) async {
      Widget space({bool reduced = false, bool enabled = true}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: TickerMode(
            enabled: enabled,
            child: ThoughtSpace(
              origin: const Rect.fromLTWH(50, 50, 58, 44),
              desires: const [CraftDesire('bed', 1), CraftDesire('lamp', .65)],
              name: 'Beep',
              onClose: () {},
            ),
          ),
        ),
      );
      await tester.pumpWidget(space());
      await tester.pump(const Duration(milliseconds: 500));
      final state = tester.state<ThoughtSpaceState>(find.byType(ThoughtSpace));
      final cloud = state.cloud;
      await tester.pumpWidget(space());
      expect(state.cloud, same(cloud));
      await tester.pumpWidget(space(enabled: false));
      final hidden = cloud.nodes.first.position;
      await tester.pump(const Duration(seconds: 3));
      expect(cloud.nodes.first.position, hidden);
      await tester.pumpWidget(space(reduced: true));
      await tester.pumpAndSettle();
      final still = cloud.nodes.first.position;
      await tester.pump(const Duration(seconds: 3));
      expect(cloud.nodes.first.position, still);
      await tester.pumpWidget(space());
      state.didChangeAppLifecycleState(AppLifecycleState.paused);
      final paused = cloud.nodes.first.position;
      await tester.pump(const Duration(seconds: 3));
      expect(cloud.nodes.first.position, paused);
      state.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(cloud.nodes.first.position, isNot(paused));
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, false);
    },
  );

  testWidgets('preview styles render transparent, white, or colored faces', (
    tester,
  ) async {
    for (final style in CraftIconStyle.values) {
      final recorder = ui.PictureRecorder();
      CraftIconPainter(
        'rug',
        colors: const ['sage'],
        style: style,
      ).paint(Canvas(recorder), const Size(100, 100));
      final picture = recorder.endRecording();
      final bytes = (await tester.runAsync(() async {
        final image = await picture.toImage(100, 100);
        final data = await image.toByteData(format: ui.ImageByteFormat.rawRgba);
        image.dispose();
        return data;
      }))!;
      picture.dispose();
      final center = List.generate(
        4,
        (i) => bytes.getUint8((50 * 100 + 50) * 4 + i),
      );
      if (style == CraftIconStyle.wireframe) {
        expect(center[3], 0);
      } else if (style == CraftIconStyle.whiteFaces) {
        expect(center, [255, 255, 255, 255]);
      } else if (style == CraftIconStyle.silhouette) {
        expect(center, [153, 153, 153, 255]);
      } else {
        expect(center[3], 255);
        expect(center.sublist(0, 3).toSet().length, greaterThan(1));
      }
    }
  });

  testWidgets(
    'auto emotes loop with at most two live particles and stop when removed',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SizedBox(
            width: 80,
            height: 120,
            child: FriendEmotePlayer(
              sequence: FriendEmoteSequence([
                '♥',
                '☺',
              ], style: FriendEmoteStyle.auto),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(seconds: 10));
      expect(find.byType(Text).evaluate().length, inInclusiveRange(1, 2));
      expect(tester.binding.hasScheduledFrame, true);
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('reduced motion opens and closes thought space immediately', (
    tester,
  ) async {
    var closed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(disableAnimations: true),
          child: ThoughtSpace(
            origin: const Rect.fromLTWH(50, 50, 116, 88),
            desires: const [CraftDesire('bed', 1)],
            name: 'Beep',
            onClose: () => closed = true,
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('close-thought-space')));
    expect(closed, true);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
  testWidgets('ambient signals finish once and do not retrigger on remount', (
    tester,
  ) async {
    final sessions = FriendSignalSessions();
    Widget signals() => MaterialApp(
      home: SizedBox(
        width: 120,
        height: 160,
        child: FriendSignals(
          id: 'a',
          desires: const [CraftDesire('bed', 1)],
          sessions: sessions,
          emotes: const FriendEmoteSequence(['♥']),
        ),
      ),
    );
    await tester.pumpWidget(signals());
    await tester.pump(const Duration(milliseconds: 1400));
    expect(find.byType(DesireBubble), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(DesireBubble), findsNothing);
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(signals());
    await tester.pump(const Duration(seconds: 2));
    expect(find.byType(DesireBubble), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
}
