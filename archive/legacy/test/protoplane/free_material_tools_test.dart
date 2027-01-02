import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/protoplane/controller.dart';
import 'package:flatmates/protoplane/construction.dart';
import 'package:flatmates/protoplane/models.dart';
import 'surface_fixture.dart';
import 'housing_test.dart' show draw;

void main() {
  test('terrain cuts persist and occupied ground cannot be cut away', () {
    final c = ProtoplaneController();
    addTearDown(c.dispose);
    final id = c.startingTile;
    final region = rectangle(1, 1);
    final path = [...region.outer, region.outer.first];
    final before = jsonEncode(c.toJson());
    expect(c.cutSurfaceStroke(id, path), isTrue, reason: c.error);
    final saved = c.toJson();
    c.undo();
    expect(jsonEncode(c.toJson()), before);
    expect(c.applyVolumeStroke(id, path), isTrue);
    final occupied = jsonEncode(c.toJson());
    expect(c.cutSurfaceStroke(id, path), isFalse);
    expect(jsonEncode(c.toJson()), occupied);
    c.load(saved);
    expect(c.surfaceRegions(c.planes[id]!), isEmpty);
  });

  test('cloth can be placed outdoors without a drawn boundary', () {
    final c = ProtoplaneController()..balances[PaperMaterial.paperGreen] = 100;
    addTearDown(c.dispose);
    final e = c.evaluateConstruction(
      ConstructionTool.paper,
      c.startingTile,
      const Offset(.5, .5),
      paper: ConstructionPaper.cloth,
    );
    expect(e.valid, isTrue, reason: e.issue);
    expect(c.applyConstruction(e), isTrue);
    expect(c.objects.values.single.material, PaperMaterial.paperGreen);
    final saved = c.toJson();
    c.load(saved);
    expect(c.objects.values.single.kind, CraftKind.paperSheet);
  });
  for (final face in ['floor', 'wall-0-0']) {
    for (final paper in ConstructionPaper.values) {
      test('$paper can cover a room $face', () {
        final c = surfaceRoomWorld();
        addTearDown(c.dispose);
        c.balances[paper.material] = 100;
        final id = 'surface-${c.objects.values.single.id}-$face-in-0';
        final p = c.planes[id]!;
        final e = c.evaluateConstruction(
          ConstructionTool.paper,
          id,
          p.region.bounds.center,
          paper: paper,
        );
        expect(e.valid, isTrue, reason: e.issue);
        expect(c.applyConstruction(e), isTrue);
        c.load(c.toJson());
        expect(c.objects.values.last.material, paper.material);
        final sheet = c.objects.values.last;
        final fold = c.evaluateConstruction(
          ConstructionTool.fold,
          'surface-${sheet.id}',
          sheet.region.bounds.center,
        );
        expect(fold.valid, isTrue, reason: fold.issue);
        expect(c.applyConstruction(fold), isTrue);
        expect(
          c.objects[sheet.id]!.kind,
          paper == ConstructionPaper.cloth
              ? CraftKind.inflatedCloth
              : CraftKind.solidVolume,
        );
        c.load(c.toJson());
      });
    }
  }
  test('volume without a defined result is a silent no-op', () {
    final c = surfaceRoomWorld();
    addTearDown(c.dispose);
    final id = 'surface-${c.objects.values.single.id}-floor-in-0';
    final before = jsonEncode(c.toJson());
    expect(c.applyVolumeStroke(id, [Offset.zero]), isFalse);
    expect(c.error, isNull);
    expect(jsonEncode(c.toJson()), before);
  });
  test('generic cloth cut preserves material, undo, and saves', () {
    final c = surfaceRoomWorld()..balances[PaperMaterial.paperGreen] = 100;
    addTearDown(c.dispose);
    final floor = 'surface-${c.objects.values.single.id}-floor-in-0';
    final e = c.evaluateConstruction(
      ConstructionTool.paper,
      floor,
      const Offset(.5, .5),
      paper: ConstructionPaper.cloth,
    );
    expect(c.applyConstruction(e), isTrue, reason: e.issue);
    final sheet = c.objects.values.last;
    final region = rectangle(.25, .25, origin: const Offset(.25, .25));
    final path = [...region.outer, region.outer.first];
    final id = 'surface-${sheet.id}';
    expect(c.toolsFor(id), ConstructionTool.values.toSet());
    draw(c, id, region);
    final before = jsonEncode(c.toJson());
    expect(c.cutSurfaceStroke(id, path), isTrue, reason: c.error);
    expect(
      c.objects[sheet.id]!.region.area,
      closeTo(sheet.region.area - region.area, 1e-6),
    );
    final saved = c.toJson();
    c.undo();
    expect(jsonEncode(c.toJson()), before);
    c.load(saved);
    expect(c.objects[sheet.id]!.material, PaperMaterial.paperGreen);
    expect(jsonEncode(c.toJson()), isNot(before));
  });
  test('generic floor cut is an opening, not a door or window', () {
    final c = surfaceRoomWorld();
    addTearDown(c.dispose);
    final room = c.objects.values.single;
    final id = 'surface-${room.id}-floor-in-0';
    final region = rectangle(.25, .25, origin: const Offset(.25, .25));
    final before = jsonEncode(c.toJson());
    expect(
      c.cutSurfaceStroke(id, [...region.outer, region.outer.first]),
      isTrue,
      reason: c.error,
    );
    expect(c.objects[room.id]!.openings.single.kind, 'opening');
    final saved = c.toJson();
    c.undo();
    expect(jsonEncode(c.toJson()), before);
    c.load(saved);
    expect(c.objects[room.id]!.openings.single.kind, 'opening');
  });
}
