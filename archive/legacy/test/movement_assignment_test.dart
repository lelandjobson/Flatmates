import 'package:flatmates/gameplay/flatmates/movement_assignment.dart';
import 'package:flatmates/gameplay/flatmates/movement_profile.dart';
import 'package:flatmates/gameplay/friends/friend_instance.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('assigning a friend replaces their previous pattern', () {
    final first = MovementAssignments.empty.assign(
      friendId: kCubeFriend.id,
      patternId: 'smooth1',
    );
    final second = first.assign(
      friendId: kCubeFriend.id,
      patternId: 'slow1',
    );
    expect(second.patternIdFor(kCubeFriend.id), 'slow1');
    expect(second.friendIdsFor('smooth1'), isEmpty);
    expect(second.friendIdsFor('slow1'), [kCubeFriend.id]);
  });

  test('two friends can share a pattern, but a friend has only one', () {
    final map = MovementAssignments.empty
        .assign(friendId: kCubeFriend.id, patternId: 'smooth1')
        .assign(friendId: kHexPrismFriend.id, patternId: 'smooth1')
        .assign(friendId: kHexPrismFriend.id, patternId: 'slow1');
    expect(map.patternIdFor(kCubeFriend.id), 'smooth1');
    expect(map.patternIdFor(kHexPrismFriend.id), 'slow1');
    expect(map.friendIdsFor('smooth1'), [kCubeFriend.id]);
  });

  test('JSON round-trips assignments', () {
    final original = MovementAssignments({
      kCubeFriend.id: 'smooth1',
      kConeFriend.id: 'slow1',
    });
    expect(MovementAssignments.fromJson(original.toJson()), original);
  });

  test('duplicate id is unique and does not reuse the source', () {
    expect(movementPatternCopyId('smooth1', ['smooth1']), 'smooth1-copy');
    expect(
      movementPatternCopyId('smooth1', ['smooth1', 'smooth1-copy']),
      'smooth1-copy-2',
    );
    expect(movementPatternCopyName('Smooth1'), 'Smooth1 copy');
  });

  test('duplicate leaves the original friend assignment on the source pattern', () {
    final assignments = MovementAssignments({
      kCubeFriend.id: 'smooth1',
    });
    final copyId = movementPatternCopyId('smooth1', ['smooth1']);
    expect(assignments.patternIdFor(kCubeFriend.id), 'smooth1');
    expect(assignments.friendIdsFor(copyId), isEmpty);
  });

  test('movementPatternsByFriend uses assignment then fallback', () {
    const smooth = MovementProfile(id: 'smooth1', name: 'Smooth1');
    const fallback = MovementProfile(id: 'default', name: 'Default');
    final mapped = movementPatternsByFriend(
      assignments: MovementAssignments({
        kCubeFriend.id: 'smooth1',
        kHexPrismFriend.id: 'missing',
      }),
      catalog: const [smooth, fallback],
      fallback: fallback,
    );
    expect(mapped[kCubeFriend.id], smooth);
    expect(mapped[kHexPrismFriend.id], fallback);
    expect(mapped[kConeFriend.id], fallback);
  });
}
