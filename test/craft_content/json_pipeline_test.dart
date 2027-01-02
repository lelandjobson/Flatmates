import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/craft_content/compiler.dart';
import 'package:flatmates/craft_content/definition.dart';
import 'package:flatmates/craft_content/generated.dart';
import 'package:flatmates/craft_content/math2.dart';
import 'package:flatmates/craft_content/component_geometry.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/model.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'package:flatmates/paper_crafting/blueprint_engine.dart';
import 'package:flatmates/room_builder/model.dart'
    show RoomEntity, RoomItem, CraftObject, CraftKind, groundFrame, rectangle;
import 'package:flatmates/room_builder/presentation.dart' show itemMeshes;
import 'content_test.dart' show source, polygon;

void main() {
  test(
    'JSON-only diagonal part and assembly complete the real crafting pipeline',
    () {
      final triangleA = polygon([
        [0, 0],
        [30, 0],
        [0, 30],
      ]);
      final triangleB = polygon([
        [30, 0],
        [30, 30],
        [0, 30],
      ]);
      final part = source('leg')
        ..['id'] = 'angledFixture'
        ..['legacy'] = false
        ..['net'] = {
          'faces': [
            NetFace('a', triangleA).toJson(),
            NetFace('b', triangleB).toJson(),
          ],
          'hinges': [
            NetHinge(
              'diagonal',
              'a',
              'b',
              const Point2(30, 0),
              const Point2(0, 30),
              1.5707963267948966,
            ).toJson(),
          ],
          'outline': triangleA.union(triangleB).single.toJson(),
        }
        ..['presentation'] = [
          {
            'id': 'body',
            'vertices': [
              [0, 0, 0],
              [.3, 0, 0],
              [0, .3, 0],
              [.15, .15, .212132034],
            ],
            'faces': [
              [0, 1, 2],
              [1, 3, 2],
            ],
          },
        ]
        ..['room'] = {
          'size': [.3, .3],
          'height': .22,
          'category': 'furniture',
          'occupancy': null,
        };
      final assembly = source('desk')
        ..['id'] = 'angledStand'
        ..['slots'] = [
          {
            'id': 'left',
            'part': {'id': 'angledFixture', 'revision': 1},
          },
          {
            'id': 'right',
            'part': {'id': 'angledFixture', 'revision': 1},
            'transform': [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, .3, 0, 0, 1],
          },
        ]
        ..remove('presentation')
        ..['room'] = {
          'size': [.6, .3],
          'roles': ['work', 'catalog'],
          'throughput': 3,
          'height': .22,
          'category': 'furniture',
          'occupancy': null,
        };
      final compiled = ContentCompiler().compile([part, assembly]);
      for (final d in compiled.values) {
        contentRegistry.register(ContentDefinition(d, () => jsonEncode(d)));
        craftDefinitions[d['id']] = craftDefinition(d['id']);
      }
      addTearDown(() {
        for (final id in ['angledFixture', 'angledStand']) {
          craftDefinitions.remove(id);
          contentRegistry.latest.remove(id);
        }
      });
      final economy = PaperEconomy(),
          engine = PaperCraftEngine(economy, economy.personal);
      expect(engine.addSheet('sage', Offset.zero), isNull);
      final parts = <CraftNode>[];
      for (final at in [Offset.zero, const Offset(40, 0)]) {
        expect(engine.addPattern('angledFixture', at), isNull);
        final n = economy.personal.nodes.last;
        expect(engine.punch(n), isNull);
        expect(engine.fold(n), isNull);
        parts.add(n);
      }
      expect(engine.addAssembly('angledStand', const Offset(150, 0)), isNull);
      final n = economy.personal.nodes.last;
      expect(engine.attach(n, parts[0], 'left'), isNull);
      expect(engine.attach(n, parts[1], 'right'), isNull);
      expect(n.item!.colors, ['sage', 'sage']);
      expect(economy.saveBlueprint(economy.personal, {n.id}, 'ANGLE'), isNull);
      final restored = PaperEconomy.fromJson(
        jsonDecode(jsonEncode(economy.toJson())),
      );
      final program = BlueprintProgram(
        restored.blueprints.values.single.latest.layout,
      );
      expect(program.validate(), isNull);
      expect(
        program.operations.where((o) => o.kind == 'fold/diagonal').length,
        2,
      );
      final item = RoomItem.craft('angledStand');
      expect(item.assignmentActivity, 'work');
      expect(item.workThroughput, 3);
      expect(item.showInCatalog, true);
      final entity = RoomEntity(
        item,
        CraftObject(
          id: 'new',
          planeId: 'g',
          kind: CraftKind.solidVolume,
          region: rectangle(.6, .3),
        ),
        groundFrame('g'),
      );
      expect(itemMeshes(entity).map((m) => m.id), ['new/left', 'new/right']);
      expect(
        foldedComponentGeometry(
          craftDefinitions['angledFixture']!.content,
        ).vertices.any((p) => p.y.abs() > .1),
        true,
      );
    },
  );
}
