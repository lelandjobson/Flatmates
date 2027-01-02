// One-time importer for the frozen Room Builder catalog.
import 'dart:convert';
import 'dart:io';
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/assembly_slots.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/furniture_parts.dart';
import 'package:flatmates/room_builder/occupancy.dart';

void main() {
  test('export legacy catalog without changing its geometry', () {
    final directory = Directory('assets/craft_content/source')..createSync(recursive: true);
    for (final d in craftDefinitions.values) {
      final item = RoomItem.values.byName(d.id);
      final entity = RoomEntity(item, CraftObject(id: 'source', planeId: 'source',
        kind: CraftKind.solidVolume, region: rectangle(item.size.width, item.size.height)), groundFrame('source'));
      final data = <String,dynamic>{
        'schema': 1, 'id': d.id, 'revision': 1, 'label': d.label,
        'shortName': d.shortName, 'legacy': true, 'kind': d.pattern ? 'part' : 'assembly',
        'workSize': d.workSize, 'iconView': d.iconView.name,
        'readingEnergyCost': d.readingEnergyCost,
        'room': {'size': [item.size.width,item.size.height], 'height': item.height,
          'category': item.isCarpet ? 'carpet' : 'furniture',
          'occupancy': OccupancyProfile.forItem(item)?.toJson()},
        if(d.pattern) 'net': {'template': d.flat ? 'rectangle' : 'box',
          'dimensions': [d.dimensions!.$1,d.dimensions!.$2,d.dimensions!.$3]},
        'slots': [for(final slot in assemblySlots(d.id)) {'id': slot.id, 'part': {'id':slot.kind,'revision':1}}],
        'presentation': [for(final p in furnitureParts(entity)) {
          'id': p.id, 'region':p.region.toJson(), 'base':p.base,'height':p.height}],
      };
      File('${directory.path}/${d.id}.v1.json').writeAsStringSync('${const JsonEncoder.withIndent('  ').convert(data)}\n');
    }
    File('${directory.path}/paper.json').writeAsStringSync('${const JsonEncoder.withIndent('  ').convert({
      'schema':1,'id':'standard','width':100,'height':100,'grid':5,
    })}\n');
  });
}
