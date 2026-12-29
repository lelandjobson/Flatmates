import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/friend_desires.dart';
import 'package:flatmates/room_builder/thought_cloud.dart';

const desires = [
  CraftDesire('bed', 1),
  CraftDesire('lamp', .65),
  CraftDesire('rug', .45),
];

void main() {
  test(
    'cloud keeps drifting gently without overlapping or escaping its frame',
    () {
      final cloud = ThoughtCloud(desires);
      addTearDown(cloud.dispose);
      final initial = [for (final node in cloud.nodes) node.position];
      for (var frame = 0; frame < 3600; frame++) {
        cloud.advance(1 / 60);
        for (final (i, node) in cloud.nodes.indexed) {
          expect(node.position.dx.isFinite && node.position.dy.isFinite, true);
          expect(
            cloud.framingBounds.contains(
              node.position + Offset(node.radius, node.radius),
            ),
            true,
          );
          expect(
            cloud.framingBounds.contains(
              node.position - Offset(node.radius, node.radius),
            ),
            true,
          );
          for (final other in cloud.nodes.skip(i + 1)) {
            expect(
              (node.position - other.position).distance,
              greaterThanOrEqualTo(node.radius + other.radius + 14 - .001),
            );
          }
        }
      }
      expect(
        cloud.nodes.indexed.any(
          (entry) => (entry.$2.position - initial[entry.$1]).distance > 3,
        ),
        true,
      );
      final before = cloud.nodes.first.position;
      for (var frame = 0; frame < 120; frame++) {
        cloud.advance(1 / 60);
      }
      expect((cloud.nodes.first.position - before).distance, greaterThan(1));
    },
  );

  test('fixed steps agree at 30, 60 and 120 Hz and cap long stalls', () {
    final clouds = [
      for (final _ in [30, 60, 120]) ThoughtCloud(desires),
    ];
    for (final cloud in clouds) {
      addTearDown(cloud.dispose);
    }
    for (final (index, rate) in [30, 60, 120].indexed) {
      for (var i = 0; i < rate * 10; i++) {
        clouds[index].advance(1 / rate);
      }
    }
    for (var i = 0; i < desires.length; i++) {
      expect(
        (clouds[0].nodes[i].position - clouds[1].nodes[i].position).distance,
        lessThan(1e-7),
      );
      expect(
        (clouds[1].nodes[i].position - clouds[2].nodes[i].position).distance,
        lessThan(1e-7),
      );
    }
    clouds[0].advance(600);
    clouds[1].advance(.1);
    expect(clouds[0].nodes.first.position, clouds[1].nodes.first.position);
  });

  test('empty and single-node clouds remain finite', () {
    final empty = ThoughtCloud(const []),
        single = ThoughtCloud(const [CraftDesire('bed', 1)]);
    addTearDown(empty.dispose);
    addTearDown(single.dispose);
    var notifications = 0;
    empty.addListener(() => notifications++);
    for (var i = 0; i < 600; i++) {
      empty.advance(1 / 60);
      single.advance(1 / 60);
    }
    expect(notifications, 0);
    expect(single.nodes.single.position, isNot(ThoughtCloud.center));
    expect(single.framingBounds.contains(single.nodes.single.position), true);
  });
}
