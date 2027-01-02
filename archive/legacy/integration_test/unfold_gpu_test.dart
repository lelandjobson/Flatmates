import 'dart:math' as math;
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:flatmates/rendering/gpu/gpu_scene_view.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import 'package:flatmates/screens/unfold_crafting_view.dart';
import 'package:flatmates/unfold_crafting/model.dart';
import 'package:flatmates/unfold_crafting/model_scene.dart';
import 'package:flatmates/unfold_crafting/painter.dart'
    show unfoldSelected, unfoldHover;
import 'package:flatmates/unfold_crafting/settings.dart';
import 'package:flatmates/unfold_crafting/session.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'Flutter Scene renders the chair independently of submission order',
    (tester) async {
      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('capture'),
          child: const MaterialApp(
            debugShowCheckedModeBanner: false,
            home: UnfoldCraftingView(persistSettings: false),
          ),
        ),
      );
      await tester.pump();
      var view = tester.widget<GpuSceneView>(find.byType(GpuSceneView));
      for (
        var i = 0;
        i < 150 &&
            view.controller.active != SceneBackend.gpu &&
            view.controller.failure == null;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(view.controller.failure, isNull);
      expect(view.controller.active, SceneBackend.gpu);
      expect(
        tester
            .widget<UnfoldModelView>(find.byType(UnfoldModelView))
            .session
            .model
            .craft,
        UnfoldCraft.fusedChair,
      );
      Future<void> settleGpu({int frames = 6}) async {
        // Automation can leave the desktop window unfocused. Exercise frames
        // as an active player would; the renderer suspends updates while inactive.
        tester.binding.handleAppLifecycleStateChanged(
          AppLifecycleState.resumed,
        );
        for (var i = 0; i < frames; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)),
          );
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      Future<Uint8List> capture(String name, {int frames = 6}) async {
        await settleGpu(frames: frames);
        final result = await tester.runAsync(() async {
          final boundary = tester.renderObject<RenderRepaintBoundary>(
            find.byKey(const Key('capture')),
          );
          final image = await boundary.toImage(pixelRatio: 1);
          final bytes = await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          );
          const directory = String.fromEnvironment('UNFOLD_GPU_SCREENSHOTS');
          if (directory.isNotEmpty) {
            await Directory(directory).create(recursive: true);
            final png = await image.toByteData(format: ui.ImageByteFormat.png);
            await File(
              '$directory/$name.png',
            ).writeAsBytes(png!.buffer.asUint8List());
          }
          image.dispose();
          return bytes!.buffer.asUint8List();
        });
        return result!;
      }

      for (final craft in [
        UnfoldCraft.fusedChair,
        UnfoldCraft.fusedTable,
        UnfoldCraft.fusedBed,
      ]) {
        tester
            .widget<DropdownButton<UnfoldCraft>>(
              find.byKey(const Key('unfold-craft')),
            )
            .onChanged!(craft);
        await tester.pump();
        final name = craft.label.replaceAll('_', '-');
        await capture(name);
        final fused = tester.widget<UnfoldModelView>(
          find.byType(UnfoldModelView),
        );
        expect(
          fused.session.graph
              .distances(fused.session.model.faces.first.id)
              .length,
          fused.session.model.faces.length,
        );
        final root = fused.session.model.faces.first.id;
        fused.session.visitFace(root);
        fused.session.visitFace(fused.session.unselectedAdjacentFaces.first);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        await capture('$name-peeling');
        await tester.tap(find.byKey(const Key('unfold-unload')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 500));
        expect(fused.session.unloaded.length, 2);
        fused.session.returnFaces(Set.of(fused.session.unloaded));
        await tester.pump();
        await capture('$name-returned');
        expect(fused.session.unloaded, isEmpty);
      }
      tester
          .widget<DropdownButton<UnfoldCraft>>(
            find.byKey(const Key('unfold-craft')),
          )
          .onChanged!(UnfoldCraft.chair);
      await tester.pump();
      view = tester.widget<GpuSceneView>(find.byType(GpuSceneView));
      final original = await capture('chair');
      final uploads = view.controller.stats.value.geometryUploads;
      view.scene.setMeshes(view.scene.meshes.reversed);
      final reversed = await capture('chair-reversed');
      expect(
        reversed,
        original,
        reason: 'Depth must not depend on mesh submission order.',
      );
      expect(view.controller.stats.value.geometryUploads, uploads);
      final rect = tester.getRect(find.byKey(const Key('unfold-workspace')));
      await tester.dragFrom(rect.center, const Offset(80, 20));
      final orbited = await capture('chair-orbit');
      expect(view.controller.stats.value.geometryUploads, uploads);
      final model = tester.widget<UnfoldModelView>(
        find.byType(UnfoldModelView),
      );
      final back =
          model.session.model.faces.where((f) => f.part == 'back').toList()
            ..sort(
              (a, b) => b.normal
                  .dot(model.camera.eye)
                  .compareTo(a.normal.dot(model.camera.eye)),
            );
      int backRed(Uint8List pixels) {
        final workspace = tester.getRect(
          find.byKey(const Key('unfold-workspace')),
        );
        final point =
            workspace.topLeft +
            model.camera.project(
              back.first.center,
              model.session.model,
              workspace.size,
            );
        final width = tester
            .getSize(find.byKey(const Key('capture')))
            .width
            .round();
        return pixels[(point.dy.floor() * width + point.dx.floor()) * 4];
      }

      expect(backRed(orbited), greaterThan(100));
      model.session.selectFaces(
        model.session.model.faces
            .where((f) => f.part == 'back')
            .map((f) => f.id),
      );
      final selected = await capture('chair-selected');
      expect(backRed(selected), isNot(backRed(orbited)));
      await tester.tap(find.byKey(const Key('unfold-unload')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(
        tester.widget<UnfoldModelView>(find.byType(UnfoldModelView)).breakaways,
        isNotEmpty,
      );
      await capture('chair-breakaway', frames: 1);
      await tester.pump(const Duration(milliseconds: 800));
      final unloaded = await capture('chair-unloaded');
      expect(backRed(unloaded), lessThan(80));
      expect(model.session.unloaded.length, 6);
      expect(view.scene.meshes.where((m) => m.visible).length, 30);
      expect(view.scene.gpuOverlays.any((m) => m.visible), isTrue);
      model.session.settings
        ..ghostVertices = false
        ..ghostEdgeStyle = GhostEdgeStyle.dashed
        ..ghostEdgeWidth = 2
        ..ghostEdgeOpacity = .6;
      model.session.applySelectionLimit();
      await capture('chair-ghost-edges');
      expect(
        view.scene.gpuOverlays
            .where((m) => m.visible)
            .every((m) => m.id.startsWith('ghost-edge/')),
        isTrue,
      );
      model.session.settings
        ..ghostEdges = false
        ..ghostVertices = true
        ..ghostVertexSize = 6
        ..ghostVertexTone = GhostTone.amber;
      model.session.applySelectionLimit();
      await capture('chair-ghost-vertices');
      expect(
        view.scene.gpuOverlays
            .where((m) => m.visible)
            .every((m) => m.id.startsWith('ghost/')),
        isTrue,
      );
      await tester.tap(find.byKey(const Key('unfold-switch')));
      await tester.pump(const Duration(milliseconds: 450));
      await capture('chair-sheet');
      expect(
        tester.widget<GpuSceneView>(find.byType(GpuSceneView)).controller,
        same(view.controller),
      );
      expect(view.controller.active, SceneBackend.gpu);
      expect(tester.takeException(), isNull);
      // Exercise the new reticle/graph interaction on the real GPU scene.
      model.session.undo();
      await tester.tap(find.byKey(const Key('unfold-switch')));
      await tester.pump(const Duration(milliseconds: 450));
      await tester.tap(find.byTooltip('Fit'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      var navigationRect = tester.getRect(
        find.byKey(const Key('unfold-workspace')),
      );
      final firstTarget = model.camera.hit(
        model.session,
        navigationRect.size,
        navigationRect.size.center(Offset.zero),
      );
      expect(firstTarget, isNotNull);
      await tester.tapAt(navigationRect.center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await capture('chair-reticle-focus');
      expect(model.session.currentFace, firstTarget);
      expect(view.scene.meshes.where((m) => m.visible).length, greaterThan(6));
      final neighbor = model.session.navigationFaces.firstWhere(
        (f) => f.id != firstTarget && f.normal.z.abs() < .5,
      );
      navigationRect = tester.getRect(
        find.byKey(const Key('unfold-workspace')),
      );
      final turn =
          (math.atan2(neighbor.normal.x, neighbor.normal.y) -
                  model.camera.yaw +
                  math.pi) %
              (2 * math.pi) -
          math.pi;
      final drag =
          Offset(turn, -model.camera.elevation) /
          model.session.settings.orbitSensitivity;
      final gesture = await tester.startGesture(navigationRect.center);
      await gesture.moveBy(drag);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      await capture('chair-reticle-neighbor');
      expect(
        view.scene.meshes.firstWhere((m) => m.id == neighbor.id).material.color,
        unfoldHover,
      );
      expect(model.session.cursorFace, firstTarget);
      expect(model.session.selectedFaces.length, 1);
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await capture('chair-reticle-confirmed');
      expect(model.session.currentFace, neighbor.id);
      expect(model.session.selectedFaces.length, 2);
      expect(
        view.scene.meshes.firstWhere((m) => m.id == firstTarget).material.color,
        unfoldSelected,
      );
      expect(
        view.scene.meshes.firstWhere((m) => m.id == neighbor.id).material.color,
        Colors.white,
      );
      expect(model.session.visitFace(firstTarget!), isFalse);
      final peeledMesh = view.scene.meshes.firstWhere(
        (m) => m.id == firstTarget,
      );
      expect(peeledMesh.material.opacity, lessThan(.5));
      expect(
        (peeledMesh.transformMatrix.transformed3(
                  model.session.model.byId[firstTarget]!.center,
                ) -
                model.session.model.byId[firstTarget]!.center)
            .length,
        greaterThan(.1),
      );
      await capture('chair-peeled');
      await tester.tap(find.byKey(const Key('unfold-pin')));
      await tester.pump();
      expect(model.session.pinnedFace, neighbor.id);
      final third = model.session.unselectedAdjacentFaces.first;
      model.session.visitFace(third);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await capture('chair-pinned-peel');
      expect(model.session.visitFace(neighbor.id), isTrue);
      await capture('chair-reticle-revisited');
      expect(
        view.scene.meshes.firstWhere((m) => m.id == neighbor.id).material.color,
        Colors.white,
      );
      await tester.tap(find.byKey(const Key('unfold-dev-tools')));
      await tester.pump(const Duration(milliseconds: 400));
      tester
          .widget<SwitchListTile>(find.byKey(const Key('unfold-perspective')))
          .onChanged!(false);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.tap(find.byTooltip('Close Dev Tools'));
      await tester.pump(const Duration(milliseconds: 400));
      await capture('chair-reticle-ortho');
      expect(model.camera.lens, closeTo(1000, .001));
      await tester.tap(find.byKey(const Key('unfold-unload')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await capture('chair-reticle-unloaded');
      expect(model.session.unloaded.length, 3);
      // Real GPU combo: frame all four table legs, fade the top, and depart
      // without changing the selection cursor or camera between matching legs.
      tester
          .widget<DropdownButton<UnfoldCraft>>(
            find.byKey(const Key('unfold-craft')),
          )
          .onChanged!(UnfoldCraft.table);
      await tester.pump();
      final table = tester.widget<UnfoldModelView>(
        find.byType(UnfoldModelView),
      );
      final tableGpu = tester.widget<GpuSceneView>(find.byType(GpuSceneView));
      table.session.settings.volumetricCombos = true;
      final leg = table.session.model.faces
          .firstWhere((f) => f.part.startsWith('leg'))
          .part;
      table.session.selectFaces(
        table.session.model.faces.where((f) => f.part == leg).map((f) => f.id),
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('unfold-unload')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await capture('table-combo-framed');
      final batchTarget = table.camera.focus!.clone(),
          batchZoom = table.camera.zoom;
      for (final face in table.session.model.faces.where(
        (f) => !f.part.startsWith('leg'),
      )) {
        expect(
          tableGpu.scene.meshes.firstWhere((m) => m.id == face.id).visible,
          isFalse,
        );
      }
      var capturedMiddle = false;
      for (var i = 0; i < 100 && table.session.unloaded.length < 24; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        if (table.session.unloaded.isNotEmpty) {
          expect(table.session.selectedFaces, isEmpty);
          expect((table.camera.focus! - batchTarget).length, lessThan(.001));
          expect(table.camera.zoom, closeTo(batchZoom, .001));
        }
        if (!capturedMiddle && table.session.unloaded.length == 12) {
          capturedMiddle = true;
          await capture('table-combo-midway');
        }
      }
      expect(table.session.unloaded.length, 24);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await capture('table-combo-restored');
      expect(find.byKey(const Key('unfold-reticle')), findsOneWidget);
      expect(tableGpu.scene.meshes.where((m) => m.visible).length, 6);
      final backFace = SourceFace('panel', 'panel', [
        Vector3(-20, 0, -20),
        Vector3(20, 0, -20),
        Vector3(20, 0, 20),
        Vector3(-20, 0, 20),
      ]);
      final panelSession = UnfoldSession.fromModel(
        UnfoldModel(UnfoldCraft.chair, [backFace]),
      )..settings.isolatedPauseMs = 3000;
      await tester.pumpWidget(
        RepaintBoundary(
          key: const Key('capture'),
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: UnfoldCraftingView(
              persistSettings: false,
              key: const Key('back-face-test'),
              session: panelSession,
            ),
          ),
        ),
      );
      final panel = tester.widget<GpuSceneView>(find.byType(GpuSceneView));
      for (
        var i = 0;
        i < 150 &&
            panel.controller.active != SceneBackend.gpu &&
            panel.controller.failure == null;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 100)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(panel.controller.failure, isNull);
      expect(panel.controller.active, SceneBackend.gpu);
      final backView = tester.widget<UnfoldModelView>(
        find.byType(UnfoldModelView),
      );
      expect(backFace.normal.dot(backView.camera.eye), lessThan(0));
      final pixels = await capture('back-face-visible');
      final center = tester
          .getRect(find.byKey(const Key('unfold-workspace')))
          .center;
      final width = tester
          .getSize(find.byKey(const Key('capture')))
          .width
          .round();
      expect(
        pixels[(center.dy.floor() * width + center.dx.floor()) * 4],
        greaterThan(90),
      );
      expect(panelSession.selectedFaces, isEmpty);
      for (var i = 0; i < 45 && panelSession.remainingFaces > 0; i++) {
        await tester.pump(const Duration(milliseconds: 100));
        expect(panelSession.selectedFaces, isEmpty);
      }
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 450));
      expect(panelSession.remainingFaces, 0);
      expect(find.byType(UnfoldModelView), findsNothing);
      expect(find.byKey(const Key('unfold-switch')), findsNothing);
      await capture('panel-auto-arranged');
      expect(tester.takeException(), isNull);
    },
  );
}
