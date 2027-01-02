import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'package:flatmates/paper_crafting/assembly_viewport.dart';
import 'package:flatmates/paper_crafting/model.dart';
import 'package:flatmates/rendering/gpu/renderer_controller.dart';
import '../test/paper_crafting/blueprints_test.dart' as fixtures;

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('assembly tabletop occludes colored legs on the GPU', (
    tester,
  ) async {
    final economy = PaperEconomy();
    final assembly = fixtures.desk(economy);
    final key = GlobalKey<AssemblyViewportState>();
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: const Color(0xff25292c),
          body: RepaintBoundary(
            key: const Key('capture'),
            child: ColoredBox(
              color: const Color(0xff25292c),
              child: AssemblyViewport(
                key: key,
                node: assembly,
                layout: economy.personal,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    final state = key.currentState!;
    for (
      var i = 0;
      i < 150 &&
          state.renderer.active != SceneBackend.gpu &&
          state.renderer.failure == null;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(state.renderer.failure, isNull);
    expect(state.renderer.active, SceneBackend.gpu);

    Future<Uint8List> capture(String name) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 16));
      }
      return (await tester.runAsync(() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(const Key('capture')),
        );
        final image = await boundary.toImage(pixelRatio: 1);
        final bytes = await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        );
        const directory = String.fromEnvironment('ASSEMBLY_GPU_SCREENSHOTS');
        if (directory.isNotEmpty) {
          await Directory(directory).create(recursive: true);
          final png = await image.toByteData(format: ui.ImageByteFormat.png);
          await File(
            '$directory/$name.png',
          ).writeAsBytes(png!.buffer.asUint8List());
        }
        image.dispose();
        return bytes!.buffer.asUint8List();
      }))!;
    }

    final original = await capture('colored-desk-gpu');
    // The center of the green leg's upper cap lies behind the tabletop.
    final leg = state.meshes.firstWhere((m) => m.id == 'assembly/leg-0-0');
    final top = leg.geometry.vertices
        .map((v) => v.y)
        .reduce((a, b) => a > b ? a : b);
    final cap = leg.geometry.vertices.where((v) => (v.y - top).abs() < 1e-8);
    final center =
        cap.fold<Vector3>(Vector3.zero(), (a, b) => a + b) /
        cap.length.toDouble();
    final pixel = state.scene.camera!.projectToScreen(
      leg.transformMatrix.transformed3(center),
      state.viewport,
    )!;
    final width = tester
        .getSize(find.byKey(const Key('capture')))
        .width
        .round();
    final index = (pixel.dy.floor() * width + pixel.dx.floor()) * 4;
    // White paper remains brighter in blue than the sage leg, even on the
    // shaded front edge. This also catches a blank or loading-only viewport.
    expect(original[index + 2], greaterThan(150));
    state.scene.setMeshes(state.meshes.reversed.toList());
    final reversed = await capture('colored-desk-gpu-reversed');
    expect(reversed, orderedEquals(original));
  });
}
