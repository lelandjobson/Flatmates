import 'package:flatmates/protoplane/geometry.dart';
import 'package:flatmates/protoplane/controller.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/protoplane/construction.dart';
import 'package:flatmates/protoplane/construction_toolbar.dart';
import 'package:flatmates/protoplane/models.dart';
import 'package:flatmates/protoplane/paper_swatch_picker.dart';
import 'package:flatmates/protoplane/paper_effects.dart';
import 'package:flatmates/rendering/scene_view.dart';
import 'package:flatmates/screens/protoplane_concept_view.dart';
import 'surface_fixture.dart';
import 'surface_view_test.dart' show planView;

void main() {
  testWidgets('swatches are square and select directly without centering', (
    tester,
  ) async {
    ConstructionPaper? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: PaperSwatchPicker(
              selected: ConstructionPaper.building,
              papers: const [
                ConstructionPaper.cloth,
                ConstructionPaper.building,
              ],
              onSelected: (paper) => picked = paper,
            ),
          ),
        ),
      ),
    );
    final cloth = find.byKey(const ValueKey('paper-material-cloth'));
    expect(tester.getSize(cloth).width, tester.getSize(cloth).height);
    expect(
      tester.getTopLeft(cloth).dx,
      lessThan(
        tester
            .getTopLeft(find.byKey(const ValueKey('paper-material-building')))
            .dx,
      ),
    );
    await tester.tap(cloth);
    expect(picked, ConstructionPaper.cloth);
    expect(find.byType(ListWheelScrollView), findsNothing);
    // The previous centered picker remains independently reusable.
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 320,
            child: ConstructionMaterialWheel(
              selected: ConstructionPaper.building,
              onSelected: (_) {},
            ),
          ),
        ),
      ),
    );
    expect(find.byType(ListWheelScrollView), findsOneWidget);
  });

  for (final size in [const Size(800, 600), const Size(390, 844)]) {
    testWidgets(
      'closed loop offers paper, outside dismisses, next loop applies at $size',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });
        final c = surfaceRoomWorld();
        addTearDown(c.dispose);
        final floorId = 'surface-${c.objects.values.single.id}-floor-in-0';
        await tester.pumpWidget(
          MaterialApp(
            home: ProtoplaneConceptView(controller: c, animateFog: false),
          ),
        );
        await tester.pumpAndSettle();
        await planView(tester);
        final camera = tester
            .widget<SceneView>(find.byType(SceneView).first)
            .scene
            .camera!;
        final plane = c.planes[floorId]!;
        Offset screen(Offset p) =>
            camera.projectToScreen(plane.point(p, .009), size)!;
        final center = screen(const Offset(.5, .5));
        await tester.tapAt(center);
        await tester.pump(const Duration(milliseconds: 80));
        await tester.tapAt(center);
        await tester.pumpAndSettle();
        expect(c.constructionTool, ConstructionTool.pencil);
        Future<void> draw(Region region) async {
          final gesture = await tester.startGesture(screen(region.outer.first));
          for (final point in [...region.outer.skip(1), region.outer.first]) {
            await gesture.moveTo(screen(point));
            await tester.pump();
          }
          await gesture.up();
          await tester.pumpAndSettle();
        }

        await draw(rectangle(.25, .25, origin: const Offset(.25, .25)));
        expect(
          find.byKey(const ValueKey('closed-loop-paper-choice')),
          findsOneWidget,
        );
        expect(c.objects, hasLength(1));
        await tester.tapAt(const Offset(15, 150));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('closed-loop-paper-choice')),
          findsNothing,
        );
        expect(c.constructionTool, ConstructionTool.pencil);
        await draw(rectangle(.25, .25, origin: const Offset(.5, .5)));
        expect(
          find.byKey(const ValueKey('closed-loop-paper-choice')),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('paper-material-cloth')));
        final effects = tester
            .widgetList<CustomPaint>(find.byType(CustomPaint))
            .map((w) => w.painter)
            .whereType<PaperEffectsPainter>()
            .single
            .effects;
        expect(effects.activeCount, 1);
        expect(effects.hiddenIds, {c.objects.values.last.id});
        await tester.pumpAndSettle();
        expect(effects.activeCount, 0);
        expect(effects.hiddenIds, isEmpty);
        expect(
          find.byKey(const ValueKey('closed-loop-paper-choice')),
          findsNothing,
        );
        expect(c.objects.values.last.material, PaperMaterial.paperGreen);
        expect(c.objects.values.last.region.area, closeTo(.0625, 1e-6));
        expect(c.paperOrder.first, ConstructionPaper.cloth);
        expect(c.constructionTool, ConstructionTool.pencil);
        expect(tester.takeException(), isNull);
        c.load(c.toJson());
        expect(c.paperOrder.first, ConstructionPaper.cloth);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
  test('Paper replaces sheet material without adding another object', () {
    final c = surfaceRoomWorld();
    addTearDown(c.dispose);
    c.balances[PaperMaterial.paperGreen] = 100;
    c.balances[PaperMaterial.paperWhite] = 100;
    final floor = 'surface-${c.objects.values.single.id}-floor-in-0';
    final first = c.evaluateConstruction(
      ConstructionTool.paper,
      floor,
      const Offset(.5, .5),
      paper: ConstructionPaper.cloth,
    );
    expect(c.applyConstruction(first), isTrue);
    final sheet = c.objects.values.last;
    final swap = c.evaluateConstruction(
      ConstructionTool.paper,
      'surface-${sheet.id}',
      const Offset(.5, .5),
      paper: ConstructionPaper.building,
      replacePaper: true,
    );
    expect(swap.valid, isTrue, reason: swap.issue);
    expect(c.applyConstruction(swap), isTrue);
    expect(c.objects, hasLength(2));
    expect(c.objects[sheet.id]!.material, PaperMaterial.paperWhite);
    expect(c.paperOrder, [ConstructionPaper.building, ConstructionPaper.cloth]);
    c.undo();
    expect(c.objects[sheet.id]!.material, PaperMaterial.paperGreen);
  });
}
