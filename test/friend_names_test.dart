import 'dart:convert';

import 'package:flatmates/gameplay/friend_animation_config.dart';
import 'package:flatmates/gameplay/friends/friend_instance.dart';
import 'package:flatmates/gameplay/recording/game_recording.dart';
import 'package:flatmates/rendering/iso/friend_expression.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'package:flatmates/user/friend_names.dart';
import 'package:flatmates/user/friend_provider.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart';

RoomFriend encounter(int level, {String? name}) => RoomFriend(
  id: 'friend-$level',
  kind: (level - 1) % 3,
  level: level,
  discovery: Offset.zero,
  name: name,
);

void main() {
  test('pool has 250 distinct short names, including the requested sounds', () {
    expect(friendNames, hasLength(250));
    expect(
      friendNames.map((name) => name.toLowerCase()).toSet(),
      hasLength(250),
    );
    expect(friendNames, containsAll(['Beep', 'Boop', 'Chew']));
    expect(
      friendNames.every((name) => RegExp(r'^[A-Z][a-z]{1,7}$').hasMatch(name)),
      isTrue,
    );
  });

  test('first 250 encounters have distinct names independent of shape', () {
    final friends = [for (var i = 1; i <= 250; i++) encounter(i)];
    expect(friends.map((f) => f.name).toSet(), hasLength(250));
    expect(friends[0].typeId, friends[3].typeId);
    expect(friends[0].name, isNot(friends[3].name));
    expect(encounter(251).name, friends.first.name);
    expect(friendNameForId('tenant-1'), friends.first.name);
  });

  test(
    'legacy saves acquire stable names and keep identity and mystery state',
    () {
      final original = encounter(12);
      final oldSave = original.toJson()..remove('name');
      final first = RoomFriend.fromJson(oldSave);
      final second = RoomFriend.fromJson(oldSave);
      expect(first.name, second.name);
      expect(first.id, original.id);
      expect(first.typeId, original.typeId);
      expect(first.displayName, 'Mystery friend');
      first.collected = true;
      expect(first.displayName, first.name);
      final restored = RoomFriend.fromJson(
        jsonDecode(jsonEncode(first.toJson())),
      );
      expect(restored.name, first.name);
      expect(restored.displayName, first.displayName);
      expect(restored.toJson(), first.toJson());
    },
  );

  test('saved personal names survive even when not in the default pool', () {
    final custom = encounter(4, name: 'Sprinkle');
    final restored = RoomFriend.fromJson(custom.toJson());
    expect(restored.name, 'Sprinkle');
    expect(encounter(4, name: ' ').name, encounter(4).name);
  });

  test('shape templates and personal instance names remain separate', () {
    expect(kBedroomFriendTemplates.map((f) => f.typeId), [
      'cube',
      'hex_prism',
      'cone',
    ]);
    for (final template in kBedroomFriendTemplates) {
      expect(template.name, template.typeId);
      final actor = FriendInstance(
        id: 'friend-9',
        friend: template,
        position: Vector3.zero(),
      );
      expect(actor.friend.name, friendNameForId(actor.id));
      expect(actor.friend.id, template.id);
      expect(actor.friend.typeId, template.typeId);
      expect(actor.clone().friend.name, actor.friend.name);
      expect(eyeProfileKey(actor.friend), template.id);
    }
    final provider = MockFriendProvider();
    addTearDown(provider.dispose);
    expect(provider.friends.every((f) => friendNames.contains(f.name)), isTrue);
  });

  test('recordings load legacy names and persist explicit personal names', () {
    final json = GameRecording.empty().toJson();
    json['friends'] = [
      {
        'id': 'old-instance',
        'friendId': kHexPrismFriend.id,
        'position': [0, 0, 0],
      },
      {
        'id': 'custom-instance',
        'friendId': kCubeFriend.id,
        'position': [1, 0, 1],
        'name': 'Sprinkle',
      },
    ];
    final loaded = GameRecording.fromJson(json);
    expect(loaded.friends.first.friend.name, friendNameForId('old-instance'));
    expect(loaded.friends.first.friend.typeId, 'hex_prism');
    expect(loaded.friends.last.friend.name, 'Sprinkle');
    final restored = GameRecording.fromJson(
      jsonDecode(jsonEncode(loaded.toJson())),
    );
    expect(
      restored.friends.map((f) => f.friend.name),
      loaded.friends.map((f) => f.friend.name),
    );
  });

  test(
    'hex_prism settings accept legacy expression and animation identifiers',
    () {
      ExpressionRegistry.registerDefaults();
      expect(
        ExpressionRegistry.get('hex_prism'),
        FriendExpressionConfig.hexPrism,
      );
      expect(ExpressionRegistry.get('frog'), FriendExpressionConfig.hexPrism);
      expect(
        FriendAnimationConfig.forFriendType('hex_prism'),
        FriendAnimationConfig.hexPrism,
      );
      expect(
        FriendAnimationConfig.forFriendType('frogman'),
        FriendAnimationConfig.hexPrism,
      );
    },
  );
}
