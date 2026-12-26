import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/friend_navigation.dart';
import 'package:flatmates/room_builder/model.dart';

void main() {
  double distance(WalkCell a, WalkCell b) =>
      (FriendNavigation.at(a) - FriendNavigation.at(b)).distance;

  test(
    'A-star uses a narrow search on open floors and rejects separate components',
    () {
      final nav = FriendNavigation([rectangle(5, 5)], []);
      final start = nav.nearest(const Offset(.2, .2))!;
      final end = nav.nearest(const Offset(4.8, 4.8))!;
      final path = nav.route(start, end);
      expect(path.first, start);
      expect(path.last, end);
      expect(nav.lastRouteVisited, lessThan(nav.neighbors.length ~/ 10));
      expect(nav.route(start, end, maxVisited: 2), isEmpty);
      expect(nav.lastRouteVisited, 2);
      final separate = FriendNavigation([
        rectangle(1, 1),
        rectangle(1, 1, origin: const Offset(2, 0)),
      ], []);
      expect(
        separate.route(
          separate.nearest(const Offset(.5, .5))!,
          separate.nearest(const Offset(2.5, .5))!,
        ),
        isEmpty,
      );
      expect(separate.lastRouteVisited, 0);
    },
  );

  test(
    'diagonal and doorway bridge routes minimize actual travel distance',
    () {
      final nav = FriendNavigation(
        [rectangle(3, 2)],
        [
          rectangle(.04, .8, origin: const Offset(1.45, 0)),
          rectangle(.04, .9, origin: const Offset(1.45, 1.1)),
        ],
        passages: const [(Offset(1.2, .95), Offset(1.7, .95))],
      );
      final start = nav.nearest(const Offset(.2, .2))!;
      final end = nav.nearest(const Offset(2.8, 1.8))!;
      // Independent Dijkstra reference: no heuristic, no priority queue.
      final unsettled = <WalkCell, double>{start: 0}, settled = <WalkCell>{};
      var expected = double.infinity;
      while (unsettled.isNotEmpty) {
        final entry = unsettled.entries.reduce(
          (a, b) => a.value < b.value ? a : b,
        );
        unsettled.remove(entry.key);
        if (entry.key == end) {
          expected = entry.value;
          break;
        }
        settled.add(entry.key);
        for (final next in nav.neighbors[entry.key]!) {
          if (settled.contains(next)) continue;
          final cost = entry.value + distance(entry.key, next);
          if (cost < (unsettled[next] ?? double.infinity)) {
            unsettled[next] = cost;
          }
        }
      }
      final path = nav.route(start, end);
      expect(path, isNotEmpty);
      var actual = 0.0;
      for (var i = 1; i < path.length; i++) {
        actual += distance(path[i - 1], path[i]);
        expect(
          nav.clearSegment(
            FriendNavigation.at(path[i - 1]),
            FriendNavigation.at(path[i]),
          ),
          true,
        );
      }
      expect(actual, closeTo(expected, 1e-9));
    },
  );
}
