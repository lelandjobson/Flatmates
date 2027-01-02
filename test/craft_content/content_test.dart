import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/craft_content/compiler.dart';
import 'package:flatmates/craft_content/definition.dart';
import 'package:flatmates/craft_content/generated.dart';
import 'package:flatmates/craft_content/geometry.dart';
import 'package:flatmates/craft_content/math2.dart';
import 'package:flatmates/craft_content/packing.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/model.dart';
import 'package:flatmates/paper_crafting/engine.dart';
import 'package:flatmates/room_builder/model.dart'
    show RoomEntity, RoomItem, CraftObject, CraftKind, groundFrame, rectangle;
import 'package:flatmates/room_builder/presentation.dart' show itemMeshes;

Map<String, dynamic> source(String id, [int revision = 1]) => jsonDecode(
  File('assets/craft_content/source/$id.v$revision.json').readAsStringSync(),
);
List<Map<String, dynamic>> sources() => [
  for (final f in Directory(
    'assets/craft_content/source',
  ).listSync().whereType<File>().where((f) => f.path.contains('.v')))
    jsonDecode(f.readAsStringSync()),
];
Polygon2 polygon(
  List<List<num>> vertices, [
  List<List<List<num>>> holes = const [],
]) => Polygon2(
  [for (final p in vertices) Point2(p[0].toDouble(), p[1].toDouble())],
  [
    for (final h in holes)
      [for (final p in h) Point2(p[0].toDouble(), p[1].toDouble())],
  ],
);
void main() {
  test(
    'legacy catalog geometry and generic furniture dimensions are unchanged',
    () {
      expect(craftDefinition('leg', 1).dimensions, (4.0, 30.0, 4.0));
      expect(craftDefinition('widePanel', 1).outline.bounds.width, 68);
      expect(craftDefinition('smallPanel', 1).outline.bounds.width, 38);
      expect(craftDefinition('desk', 1).revision, 1);
      expect(RoomItem.desk.size.width, .48);
      expect(
        contentRegistry
            .resolve(const CraftRef('desk', 2))
            .metadata['published'],
        true,
      );
    },
  );
  test('published modular family is used for new crafting', () {
    for (final id in ['leg', 'smallPanel', 'widePanel', 'desk', 'chair']) {
      expect(craftDefinitions[id]!.revision, 2);
    }
    expect(craftDefinitions['leg']!.dimensions, (5.0, 30.0, 5.0));
    expect(
      craftDefinitions['smallPanel']!.outline.bounds.size,
      const Size(35, 70),
    );
    expect(
      craftDefinitions['widePanel']!.outline.bounds.size,
      const Size(65, 70),
    );
    final economy = PaperEconomy();
    final engine = PaperCraftEngine(economy, economy.personal);
    expect(engine.addPattern('leg', Offset.zero), isNull);
    expect(economy.personal.nodes.last.contentRevision, 2);
    expect(engine.addAssembly('desk', const Offset(200, 0)), isNull);
    expect(economy.personal.nodes.last.contentRevision, 2);
  });
  test(
    'all imported definitions validate and compiled output is deterministic',
    () {
      final first = ContentCompiler().compile(sources());
      final second = ContentCompiler().compile(sources().reversed.toList());
      expect(first, second);
      for (final d in first.entries) {
        expect(
          jsonDecode(
            File(
              'assets/craft_content/compiled/${d.key}.json',
            ).readAsStringSync(),
          ),
          d.value,
        );
      }
    },
  );
  test(
    'invalid face, hinge, cycle, reference and component binding are rejected',
    () {
      void invalid(Map<String, dynamic> d) =>
          expect(() => ContentCompiler().compile([d]), throwsFormatException);
      final bad = source('leg')
        ..['net'] = {
          'template': 'box',
          'dimensions': [0, 30, 4],
        };
      invalid(bad);
      final box = source('leg');
      box['net'] = expandNet(box['net']);
      box['net']['hinges'][0]['a'] = [99, 99];
      invalid(box);
      final cycle = source('desk');
      cycle['slots'] = [
        {
          'id': 'self',
          'part': {'id': 'desk', 'revision': 1},
        },
      ];
      invalid(cycle);
      invalid(source('desk'));
      final unbound = source('leg');
      unbound['presentation'][0]['component'] = 'missing';
      invalid(unbound);
      final offgrid = source('leg')..['legacy'] = false;
      invalid(offgrid);
    },
  );
  test(
    'concavity, holes, diagonal contacts and material cuts use exact geometry',
    () {
      final ring = polygon(
        [
          [0, 0],
          [30, 0],
          [30, 30],
          [0, 30],
        ],
        [
          [
            [5, 5],
            [25, 5],
            [25, 25],
            [5, 25],
          ],
        ],
      );
      final insert = polygon([
        [5, 5],
        [25, 5],
        [25, 25],
        [5, 25],
      ]);
      expect(ring.valid, true);
      expect(ring.overlaps(insert), false);
      expect(ring.union(insert).single.area, 900);
      final a = polygon([
            [0, 0],
            [20, 0],
            [0, 20],
          ]),
          b = polygon([
            [20, 0],
            [20, 20],
            [0, 20],
          ]);
      expect(a.overlaps(b), false);
      expect(a.union(b).single.area, 400);
      expect(
        newBoundaryLength(ring, []),
        200,
      ); // Includes both sides of the hole.
      expect(
        a.triangles.fold(0.0, (sum, t) => sum + polygonSignedArea(t).abs()),
        a.area,
      );
    },
  );
  test('arbitrary diagonal hinge uses stable face IDs and remains joined', () {
    final a = NetFace(
      'a',
      polygon([
        [0, 0],
        [30, 0],
        [0, 30],
      ]),
    );
    final b = NetFace(
      'b',
      polygon([
        [30, 0],
        [30, 30],
        [0, 30],
      ]),
    );
    final net = NetDefinition(
      [b, a],
      [
        NetHinge(
          'diagonal',
          'a',
          'b',
          const Point2(30, 0),
          const Point2(0, 30),
          1.57079632679,
        ),
      ],
      a.polygon.union(b.polygon).single,
      null,
    );
    validateNet(net, 'diagonal');
    final pose = net.pose(1)['b']!;
    expect(pose.entry(2, 0).abs(), greaterThan(.1));
    expect(net.order.single.id, 'diagonal');
  });
  test('nested slot transforms compile to meshes without per-item code', () {
    final child = source('leg');
    final assembly = source('desk')
      ..['id'] = 'newFixture'
      ..['slots'] = [
        {
          'id': 'custom-slot',
          'part': {'id': 'leg', 'revision': 1},
          'transform': [1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 1, 2, 3, 1],
        },
      ]
      ..remove('presentation');
    final result = ContentCompiler().compile([
      child,
      assembly,
    ])['newFixture@1']!;
    final mesh = result['presentation'].single;
    expect(mesh['component'], 'custom-slot');
    expect(mesh['vertices'].first[0], greaterThanOrEqualTo(1));
    expect(mesh['vertices'].first[2], greaterThanOrEqualTo(3));
  });
  test(
    'registry loads one geometry among 2000 metadata entries and resolves pinned refs',
    () {
      var loads = 0;
      final body = contentRegistry.resolve(const CraftRef('leg', 1)).body;
      final registry = ContentRegistry([
        for (var i = 0; i < 2000; i++)
          ContentDefinition(
            {'id': 'part$i', 'revision': 1, 'kind': 'part'},
            () {
              loads++;
              return jsonEncode(body);
            },
          ),
      ]);
      expect(loads, 0);
      expect(registry.latest.length, 2000);
      registry.resolve(const CraftRef('part1999', 1)).net;
      registry.resolve(const CraftRef('part1999', 1)).net;
      expect(loads, 1);
      expect(
        () => registry.resolve(const CraftRef('part1999', 2)),
        throwsFormatException,
      );
    },
  );
  test(
    'saved nodes and inventory retain their geometry revision and production progress',
    () {
      final n = CraftNode(
        'p',
        CraftNodeKind.pattern,
        Offset.zero,
        definition: 'leg',
        contentRevision: 2,
        progress: .4,
      );
      final copy = CraftNode.fromJson(n.toJson());
      expect(copy.contentRevision, 2);
      expect(copy.region.bounds.width, 15);
      expect(copy.progress, .4);
      final legacy = n.toJson()..remove('contentRevision');
      expect(CraftNode.fromJson(legacy).region.bounds.width, 12);
      expect(
        CraftItem.fromJson(
          CraftItem('leg', ['sage'], '', 2).toJson(),
        ).contentRevision,
        2,
      );
      expect(
        CraftItem('leg', null, '', 1).key,
        isNot(CraftItem('leg', null, '', 2).key),
      );
      final entity = RoomEntity(
        RoomItem.craft('desk', 2),
        CraftObject(
          id: 'd',
          planeId: 'g',
          kind: CraftKind.solidVolume,
          region: rectangle(.48, .25),
        ),
        groundFrame('g'),
      );
      expect(RoomEntity.fromJson(entity.toJson()).item.revision, 2);
      expect(itemMeshes(entity).length, 5);
    },
  );
  test(
    'assembly rejects wrong revisions and colored components retain stable order',
    () {
      final economy = PaperEconomy(), space = economy.personal;
      final engine = PaperCraftEngine(economy, space);
      final assembly = CraftNode(
        'desk',
        CraftNodeKind.assembly,
        Offset.zero,
        definition: 'desk',
        contentRevision: 2,
      );
      final leg = CraftNode(
        'leg',
        CraftNodeKind.item,
        const Offset(100, 0),
        definition: 'leg',
        item: CraftItem('leg', null, '', 1),
      );
      space.nodes.addAll([assembly, leg]);
      expect(engine.attach(assembly, leg, 'leg-0-0'), isNotNull);
      leg.item = CraftItem('leg', ['sage'], '', 2);
      leg.contentRevision = 2;
      expect(engine.attach(assembly, leg, 'leg-0-0'), isNull);
    },
  );
  test(
    'modular witness packs one desk without reducing legacy material area',
    () {
      final job = PackingJob.fromJson({
        'id': 'desk',
        'demands': [
          {
            'craft': {'id': 'desk', 'revision': 2},
          },
        ],
      }, contentRegistry);
      final placements = [
        {'id': '0/0/top', 'sheet': 0, 'turn': 0, 'x': 0, 'y': 0},
        {'id': '0/0/leg-0-0', 'sheet': 0, 'turn': 0, 'x': 65, 'y': 0},
        {'id': '0/0/leg-0-1', 'sheet': 0, 'turn': 0, 'x': 80, 'y': 0},
        {'id': '0/0/leg-1-0', 'sheet': 0, 'turn': 1, 'x': 0, 'y': 70},
        {'id': '0/0/leg-1-1', 'sheet': 0, 'turn': 1, 'x': 30, 'y': 80},
      ];
      final analyzer = PackingAnalyzer(contentRegistry),
          result = analyzer.verify(job, placements);
      expect(result['valid'], true);
      expect(result['materialArea'], 6750);
      expect(result['materialArea'], greaterThan(6368));
      final collided = [
        for (final p in placements) {...p},
      ];
      collided[1]['x'] = 0;
      expect(analyzer.verify(job, collided)['valid'], false);
    },
  );
  test(
    'checked-in packing reports have exact valid witnesses, including color separation',
    () {
      final analyzer = PackingAnalyzer(contentRegistry);
      for (final f in Directory(
        'assets/craft_content/reports',
      ).listSync().whereType<File>()) {
        final report = jsonDecode(f.readAsStringSync());
        final job = PackingJob.fromJson(report['job'], contentRegistry);
        expect(
          analyzer.verify(job, report['placements'])['valid'],
          true,
          reason: f.path,
        );
      }
      final job = PackingJob.fromJson({
        'id': 'colors',
        'demands': [
          {
            'craft': {'id': 'rug', 'revision': 1},
            'color': 'sage',
          },
          {
            'craft': {'id': 'rug', 'revision': 1},
            'color': 'rose',
          },
        ],
      }, contentRegistry);
      expect(
        analyzer.verify(job, [
          {'id': '0/0', 'sheet': 0, 'turn': 0, 'x': 0, 'y': 0},
          {'id': '1/0', 'sheet': 0, 'turn': 0, 'x': 50, 'y': 0},
        ])['valid'],
        false,
      );
    },
  );
}
