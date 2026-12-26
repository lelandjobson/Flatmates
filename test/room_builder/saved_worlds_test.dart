import 'residency_helpers.dart';
import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/demos.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/store.dart';
import 'package:flatmates/pipeline/examples.dart';

void main() {
  late Directory directory;
  late RoomBuilderStore store;
  setUp(() async {
    directory = await Directory.systemTemp.createTemp('room-saved-worlds-');
    store = RoomBuilderStore(directory);
  });
  tearDown(() => directory.delete(recursive: true));

  test(
    'named saves capture complete worlds independently of later changes and autosave',
    () async {
      final world = RoomDemo.wandering.createWorld();
      addTearDown(world.dispose);
      world.saveDraft(RoomItem.desk, deskExample());
      assignFixtureResidencies(world);
      world.advancePhase();
      world.friends['friend-1']!
        ..experience = 42
        ..happiness = 73;
      final expected = world.toJson();
      final saving = store.saveNamedWorld('Home / family', world);
      world.clear();
      await store.save(world);
      final saved = await saving;
      final reopened = RoomBuilderStore(directory);
      expect((await reopened.listSavedWorlds()).single.name, 'Home / family');
      final loaded = await reopened.loadNamedWorld(saved.id);
      addTearDown(loaded.dispose);
      expect(loaded.toJson(), expected);
      expect(loaded.rooms, isNotEmpty);
      expect(
        loaded.entities.values.any((e) => e.item == RoomItem.chair),
        isTrue,
      );
      expect(loaded.friends['friend-1']!.collected, isTrue);
      final current = await reopened.load();
      addTearDown(current.dispose);
      expect(current.entities, isEmpty);
      world.restoreSavedWorld(loaded);
      expect(world.toJson(), expected);
      expect(world.canUndo, isFalse);
      loaded.clear();
      expect(world.toJson(), expected);
    },
  );

  test(
    'updates are explicit, duplicate names fail, and queued writes recover',
    () async {
      final world = RoomDemo.wandering.createWorld();
      addTearDown(world.dispose);
      final saved = await store.saveNamedWorld('Home', world);
      final before = world.encode();
      world.clear();
      await expectLater(
        store.saveNamedWorld(' home ', world),
        throwsFormatException,
      );
      final untouched = await store.loadNamedWorld(saved.id);
      addTearDown(untouched.dispose);
      expect(untouched.encode(), before);
      final updated = await store.saveNamedWorld('Home', world, id: saved.id);
      expect(updated.id, saved.id);
      expect((await store.listSavedWorlds()).length, 1);
      final loaded = await store.loadNamedWorld(saved.id);
      addTearDown(loaded.dispose);
      expect(loaded.entities, isEmpty);
      await expectLater(
        store.loadNamedWorld('../world'),
        throwsFormatException,
      );
      await expectLater(store.saveNamedWorld('', world), throwsFormatException);
      await store.saveNamedWorld('Second', world);
      expect((await store.listSavedWorlds()).length, 2);
    },
  );

  test(
    'invalid saves do not hide valid worlds or mutate the active controller',
    () async {
      final world = RoomDemo.wandering.createWorld();
      addTearDown(world.dispose);
      final good = await store.saveNamedWorld('Good', world);
      final bad = await store.saveNamedWorld('Bad', world);
      final before = world.encode();
      await File(
        '${directory.path}/saved-worlds/${bad.id}.json',
      ).writeAsString('{broken');
      expect(
        (await store.listSavedWorlds()).map((s) => s.name),
        containsAll(['Good', 'Unreadable save']),
      );
      await expectLater(store.loadNamedWorld(bad.id), throwsFormatException);
      expect(world.encode(), before);
      final loaded = await store.loadNamedWorld(good.id);
      addTearDown(loaded.dispose);
      expect(loaded.encode(), before);
      final file = File('${directory.path}/saved-worlds/${good.id}.json');
      final json = jsonDecode(await file.readAsString());
      json['world']['version'] = 999;
      await file.writeAsString(jsonEncode(json));
      await expectLater(store.loadNamedWorld(good.id), throwsFormatException);
      expect(world.encode(), before);
    },
  );

  test(
    'loading replaces room size and drafts while preserving Dev Tools tuning',
    () {
      final current = RoomBuilderController(),
          saved = RoomBuilderController(roomSide: 3);
      addTearDown(current.dispose);
      addTearDown(saved.dispose);
      current.roomSnapTolerance.value = 1.75;
      current.saveDraft(RoomItem.desk, deskExample());
      current.restoreSavedWorld(saved);
      expect(current.roomSide, 3);
      expect(current.drafts, isEmpty);
      expect(current.roomSnapTolerance.value, 1.75);
      expect(current.toJson(), saved.toJson());
      current.productionBusy = true;
      expect(() => current.restoreSavedWorld(saved), throwsStateError);
    },
  );

  test(
    'expanded demo inventory survives named saves and the following autosave',
    () async {
      final world = RoomDemo.household8.createWorld();
      addTearDown(world.dispose);
      final saved = await store.saveNamedWorld('Household', world);
      final loaded = await store.loadNamedWorld(saved.id);
      addTearDown(loaded.dispose);
      expect(loaded.entities.length, world.entities.length);
      expect(loaded.friends.values.where((f) => f.collected).length, 8);
      expect(loaded.preset, world.preset);
      await store.save(loaded);
      final reopened = await RoomBuilderStore(directory).load();
      addTearDown(reopened.dispose);
      expect(reopened.toJson(), loaded.toJson());
    },
  );
}
