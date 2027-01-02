import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/craft_content/definition.dart';
import 'package:flatmates/craft_content/generated.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';

void main() {
  test(
    'publishing later content cannot reinterpret legacy world stock or future stock saves',
    () {
      final original = contentRegistry.latest['desk']!,
          facade = craftDefinitions['desk']!;
      addTearDown(() {
        contentRegistry.latest['desk'] = original;
        craftDefinitions['desk'] = facade;
      });
      contentRegistry.latest['desk'] = contentRegistry.resolve(
        const CraftRef('desk', 1),
      );
      craftDefinitions['desk'] = craftDefinition('desk', 1);
      final legacy = RoomBuilderController();
      addTearDown(legacy.dispose);
      final snapshot = jsonDecode(legacy.encode()) as Map<String, dynamic>;
      final quantity = legacy.stock[RoomItem.desk];
      contentRegistry.latest['desk'] = contentRegistry.resolve(
        const CraftRef('desk', 2),
      );
      craftDefinitions['desk'] = craftDefinition('desk', 2);
      final restored = RoomBuilderController.fromJson(snapshot);
      addTearDown(restored.dispose);
      expect(restored.stock[RoomItem.desk], quantity);
      expect(restored.stock[RoomItem.craft('desk', 2)], 0);
      restored.activatePaperEconomy();
      expect(
        restored.paper!.personal.inventory.stacks
            .where((s) => s.item.kind == 'desk')
            .single
            .item
            .contentRevision,
        1,
      );
      final fresh = RoomBuilderController();
      addTearDown(fresh.dispose);
      final next = RoomBuilderController.fromJson(jsonDecode(fresh.encode()));
      addTearDown(next.dispose);
      expect(
        next.stock[RoomItem.craft('desk', 2)],
        fresh.stock[RoomItem.craft('desk', 2)],
      );
      expect(next.stock[RoomItem.desk] ?? 0, 0);
      expect(RoomItem.craft('desk', 2).assignmentActivity, 'work');
    },
  );
}
