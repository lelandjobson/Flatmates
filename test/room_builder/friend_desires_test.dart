import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friend_desires.dart';
import 'package:flatmates/paper_crafting/catalog.dart';
import 'package:flatmates/paper_crafting/shop_catalog.dart';
import 'move_test.dart' show furniture;

void main() {
  test(
    'desires use home furnishings and an assigned bed, without mutating gameplay',
    () {
      final world = RoomBuilderController();
      addTearDown(world.dispose);
      world.place(world.preview(RoomItem.square, const Offset(.75, .75)));
      final friend = world.friends['friend-1']!;
      final before = world.encode();
      expect(friendDesires(world, friend).map((d) => d.kind), [
        'bed',
        'lamp',
        'rug',
      ]);
      expect(world.encode(), before);
      final bed = furniture(world, RoomItem.bed, const Offset(1, 1));
      world.assignResidency(
        friend.id,
        world.volumes.first.id,
        const Offset(.3, .3),
        floorOnly: true,
      );
      expect(friendDesires(world, friend).first.kind, 'bed');
      world.assignResidency(
        friend.id,
        world.volumes.first.id,
        const Offset(1, 1),
        bedId: bed.id,
      );
      expect(friendDesires(world, friend).map((d) => d.kind), ['lamp', 'rug']);
      furniture(world, RoomItem.lamp, const Offset(.25, .25));
      furniture(world, RoomItem.rug, const Offset(.4, .9));
      expect(friendDesires(world, friend), isEmpty);
      world.delete(bed.id);
      expect(friendDesires(world, friend).first.kind, 'bed');
    },
  );
  test(
    'single and batches expire; auto remains bounded even after long runs',
    () {
      const single = FriendEmoteSequence(['♥']);
      expect(single.particles(0), hasLength(1));
      expect(single.particles(3), isEmpty);
      const batch = FriendEmoteSequence([
        '♥',
        '☺',
        '★',
      ], style: FriendEmoteStyle.batch);
      expect(batch.lifetime, lessThan(single.lifetime));
      expect(batch.particles(batch.duration), isEmpty);
      const auto = FriendEmoteSequence([
        '♥',
        '☺',
      ], style: FriendEmoteStyle.auto);
      expect(auto.particles(100000).length, inInclusiveRange(1, 2));
    },
  );
  test('screen re-entry has a thirty second session cooldown', () {
    final sessions = FriendSignalSessions();
    expect(sessions.enter('a', now: Duration.zero), true);
    expect(sessions.enter('a', now: const Duration(seconds: 29)), false);
    expect(sessions.enter('b', now: const Duration(seconds: 29)), true);
    expect(sessions.enter('a', now: const Duration(seconds: 30)), true);
    expect(
      sessions.enter('a', now: const Duration(seconds: 31), force: true),
      true,
    );
    expect(sessions.enter('a', now: const Duration(seconds: 60)), false);
    expect(sessions.enter('a', now: const Duration(seconds: 61)), true);
  });
  test(
    'lamp and rug are learnable book blueprints with distinct icon views',
    () {
      final world = RoomBuilderController(paperGame: true);
      addTearDown(world.dispose);
      expect(world.paper!.unlocked, isNot(contains('lamp')));
      expect(world.buyBook('lighting'), isNull);
      expect(world.beginReading('lighting', 'lamp'), isNull);
      world.advanceReading(5);
      expect(world.buyBook('rugs'), isNull);
      expect(world.beginReading('rugs', 'rug'), isNull);
      world.advanceReading(5);
      expect(world.paper!.unlocked, containsAll(['lamp', 'rug']));
      expect(world.paper!.coins, 0);
      expect(paperShopItems['book/lighting']!.limit, 1);
      expect(craftDefinitions['lamp']!.inputs, isNotEmpty);
      expect(craftDefinitions['rug']!.iconView, CraftIconView.top);
      expect(RoomItem.rug.isCarpet, true);
      final saved = RoomBuilderController.fromJson(world.toJson());
      addTearDown(saved.dispose);
      expect(saved.paper!.unlocked, containsAll(['lamp', 'rug']));
    },
  );
}
