import 'dart:async';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/cut_effect.dart';
import 'package:flatmates/room_builder/dev_settings.dart';
import 'package:flatmates/room_builder/dev_settings_store.dart';
import 'package:flatmates/room_builder/dev_tools.dart';
import 'package:flatmates/room_builder/ui_theme.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/screens/room_builder_view.dart';

void main() {
  test(
    'all editable Devtools settings round trip through one atomic JSON save',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'flatmates-devtools-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final store = RoomDevSettingsStore(
        File('${directory.path}/devtools.json'),
      );
      final world = RoomBuilderController(paperGame: true);
      final renderer = SceneRendererController();
      addTearDown(world.dispose);
      addTearDown(renderer.dispose);
      world.wallAlignment.value = false;
      world.roomSnapTolerance.value = 1.7;
      world.shakeTravelFraction.value = .23;
      world.shakeDurationMs.value = 875;
      world.fadeNearbyObjects.value = false;
      world.focusBackgroundOpacity.value = .42;
      world.focusBackgroundSaturation.value = .33;
      world.showRoomColors.value = false;
      world.showGraph.value = false;
      world.showAssignmentIcons.value = false;
      world.assignmentIconSize.value = 17;
      world.unownedCraftStyle.value = CraftIconStyle.whiteFaces;
      world.showFriendWaypoints.value = true;
      world.cutEffects.style = CutEffectStyle.fadeFall;
      for (final style in CutEffectStyle.values) {
        world.cutEffects.setDurationMs(style, 100 + style.index * 100);
      }
      world.uiTheme.highlightColor = Colors.orange;
      world.uiTheme.craftingInset = .06;
      world.uiTheme.showCraftNames = false;
      world.uiTheme.showXpLowerLimit = true;
      for (final panel in RoomPanelKind.values) {
        world.uiTheme.update(
          panel,
          const RoomPanelStyle(
            color: Colors.blue,
            foreground: Colors.yellow,
            opacity: .3,
            radius: 12,
            padding: 7,
            bevel: .2,
            shadow: .7,
          ),
        );
      }
      world.paper!.balance.personalWork = 2400;
      world.paper!.balance.friendWork = 1700;
      world.paper!.balance.chevrons = 9;
      renderer.select(SceneBackend.gpu);
      renderer.setShadows(true);
      renderer.setShadowResolution(2048);
      for (var i = 0; i < 3; i++) {
        renderer.setSunAngle(i, 35.0 * (i + 1));
      }
      renderer.selectEdgeCategory(MeshEdgeCategory.furniture);
      var edges = renderer.meshEdges.copyWith(
        enabled: false,
        width: 2,
        color: Colors.red,
        pattern: LinePattern.dotted,
      );
      for (final category in MeshEdgeCategory.values) {
        edges = edges.withCategory(
          category,
          MeshEdgeSettings(
            enabled: category.index.isEven,
            width: 3,
            color: Colors.purple,
            pattern: LinePattern.dashed,
          ),
        );
      }
      renderer.updateMeshEdges(edges);
      renderer.updateBlobShadows(
        const BlobShadowSettings(
          enabled: false,
          blur: .3,
          direction: -60,
          offset: .25,
          size: 2,
        ),
      );
      renderer.updateRetro(
        const RetroRenderSettings(
          pixelation: true,
          pixelSize: 6,
          smoothing: false,
          coarseTextures: true,
          texelStep: 8,
          reducedColors: true,
          colorBits: 4,
          dithering: true,
          ditherStrength: .8,
          vertexSnapping: true,
          snapStrength: .7,
          textureWobble: true,
          wobbleStrength: 1.8,
        ),
      );
      final expected = RoomDevSettings.capture(world, renderer);
      await store.save(expected);
      final restored = RoomBuilderController(paperGame: true);
      final restoredRenderer = SceneRendererController();
      addTearDown(restored.dispose);
      addTearDown(restoredRenderer.dispose);
      RoomDevSettings.apply(
        (await RoomDevSettingsStore(store.file).load())!,
        restored,
        restoredRenderer,
      );
      expect(RoomDevSettings.capture(restored, restoredRenderer), expected);
      expect(await File('${store.file.path}.pending').exists(), false);
      // Saving from a demo without these tabs preserves their last committed values.
      final plain = RoomBuilderController();
      addTearDown(plain.dispose);
      await store.save(RoomDevSettings.capture(plain, null));
      final merged = (await store.load())!;
      expect(merged['crafting'], expected['crafting']);
      expect(merged['renderer'], expected['renderer']);
    },
  );

  test(
    'invalid fields are ignored or clamped and save repairs malformed JSON',
    () async {
      final world = RoomBuilderController();
      final renderer = SceneRendererController();
      addTearDown(world.dispose);
      addTearDown(renderer.dispose);
      RoomDevSettings.apply(
        {
          'version': 1,
          'world': {
            'wallAlignment': 'no',
            'roomSnapTolerance': 100,
            'assignmentIconSize': -1,
            'unownedCraftStyle': 'missing',
            'shakeDurationMs': double.nan,
          },
          'renderer': {
            'backend': 'missing',
            'retro': {'pixelSize': 55, 'snapStrength': double.infinity},
            'sunAngles': [double.nan, 1000, 'bad'],
          },
        },
        world,
        renderer,
      );
      expect(world.wallAlignment.value, true);
      expect(world.roomSnapTolerance.value, 3);
      expect(world.assignmentIconSize.value, 6);
      expect(world.unownedCraftStyle.value, CraftIconStyle.wireframe);
      expect(renderer.sunAngle(1), 180);
      expect(renderer.retro.pixelSize, 3);
      expect(renderer.retro.snapStrength, .5);
      final directory = await Directory.systemTemp.createTemp(
        'flatmates-devtools-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final file = File('${directory.path}/devtools.json');
      await file.writeAsString('{broken');
      final store = RoomDevSettingsStore(file);
      await expectLater(store.load(), throwsFormatException);
      await store.save(RoomDevSettings.capture(world, renderer));
      expect((await store.load())!['version'], 1);
    },
  );

  testWidgets(
    'one Save control remains available across tabs and can retry a failed write',
    (tester) async {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      var fail = true;
      var writes = 0;
      var pending = Completer<void>();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: RoomBuilderDevTools(
              world: world,
              onClose: () {},
              onClear: () {},
              onSaveSettings: () async {
                writes++;
                await pending.future;
                if (fail) throw const FileSystemException('Test write failed');
              },
            ),
          ),
        ),
      );
      final save = find.byKey(const Key('save-devtools-settings'));
      await tester.tap(find.text('UI theme'));
      await tester.pumpAndSettle();
      expect(save, findsOneWidget);
      await tester.tap(save);
      await tester.pump();
      expect(tester.widget<TextButton>(save).onPressed, isNull);
      pending.complete();
      await tester.pumpAndSettle();
      expect(find.text('Could not save settings. Try again.'), findsOneWidget);
      fail = false;
      pending = Completer<void>();
      await tester.tap(save);
      pending.complete();
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(writes, 2);
      expect(tester.widget<TextButton>(save).onPressed, isNotNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('a new room view restores saved settings before placement', (
    tester,
  ) async {
    final directory = (await tester.runAsync(
      () => Directory.systemTemp.createTemp('flatmates-devtools-'),
    ))!;
    addTearDown(() => directory.delete(recursive: true));
    final store = RoomDevSettingsStore(File('${directory.path}/devtools.json'));
    final original = RoomBuilderController(paperGame: true);
    addTearDown(original.dispose);
    original.wallAlignment.value = false;
    original.assignmentIconSize.value = 18;
    original.paper!.balance.personalWork = 3200;
    await tester.runAsync(
      () => store.save(RoomDevSettings.capture(original, null)),
    );
    final next = RoomBuilderController(paperGame: true);
    addTearDown(next.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: RoomBuilderView(
          controller: next,
          devSettingsStore: store,
          animateFriends: false,
        ),
      ),
    );
    // Drain real file I/O independently of Flutter's simulated animation clock.
    for (var i = 0; i < 20 && next.wallAlignment.value; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(next.wallAlignment.value, false);
    expect(next.assignmentIconSize.value, 18);
    expect(next.paper!.balance.personalWork, 3200);
    next.wallAlignment.value = true;
    next.cutEffects.setDurationMs(CutEffectStyle.pop, 550);
    await tester.tap(find.text('devtools'));
    await tester.pumpAndSettle();
    final committed = (await tester.runAsync(() async {
      await tester.tap(find.byKey(const Key('save-devtools-settings')));
      return store.load();
    }))!;
    await tester.pumpAndSettle();
    expect((committed['world'] as Map)['wallAlignment'], true);
    expect(((committed['cutEffects'] as Map)['durations'] as Map)['pop'], 550);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });
}
