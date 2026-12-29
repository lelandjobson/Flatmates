import 'dart:convert';
import 'package:vector_math/vector_math_64.dart' show Vector3;
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/friends.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/friend_simulation.dart';
import 'package:flatmates/room_builder/dev_settings.dart';
import 'package:flatmates/room_builder/blob_shadows.dart';
import 'package:flatmates/rendering/blob_shadow.dart';
import 'package:flatmates/room_builder/store.dart';
import 'move_test.dart' show world, furniture;

void main() {
  test(
    'headless assignment arrives by walking and jumping, with a restart-safe airborne location',
    () {
      final w = world();
      final bed = furniture(w, RoomItem.bed, const Offset(.75, .8));
      final f = w.friends['friend-1']!;
      expect(
        w.setActivityLocation(
          f.id,
          DayPhase.morning,
          ActivityLocation(bed.id, Offset.zero),
        ),
        isNull,
      );
      var airborne = false;
      for (var i = 0; i < 1200 && f.supportLocation == null; i++) {
        w.stepOccupancy(1 / 30);
        final state = w.traversal[f.id];
        if (state?.segment?.kind == TraversalKind.hop) {
          airborne = true;
          final segment = state!.segment!;
          expect(w.friendSupport(f), segment.from);
          final saved = RoomBuilderController.fromJson(jsonDecode(w.encode()));
          expect(saved.friendSupport(saved.friends[f.id]!), segment.from);
          saved.dispose();
        }
      }
      expect(airborne, true);
      expect(f.supportLocation?.owner, bed.id);
      for (var i = 0; i < 300; i++) {
        w.stepOccupancy(1 / 30);
      }
      expect(f.posture, OccupancyPosture.rest);
      expect(w.occupancy.valid(f.supportLocation!), true);
      final builds = w.occupancyBuilds;
      for (var i = 0; i < 100; i++) {
        w.stepOccupancy(1 / 30);
      }
      expect(w.occupancyBuilds, builds);
    },
  );

  test(
    'single seats reserve capacity; larger beds allow separated friends',
    () {
      final w = world();
      final chair = furniture(w, RoomItem.chair, const Offset(.75, .8));
      final second = w.friends['friend-2']!
        ..collected = true
        ..homeVolume = w.rooms.first.id
        ..position = const Offset(1.2, .4);
      final at = w.placementOnFurniture(chair.id, 'friend-1')!;
      expect(w.moveFriendToSupport('friend-1', at), isNull);
      expect(w.placementOnFurniture(chair.id, second.id), isNull);
      expect(w.moveFriendToSupport(second.id, at), isNotNull);
      expect(w.moveFriend('friend-1', const Offset(.3, .3)), isNull);
      final bed = furniture(w, RoomItem.bed, const Offset(2.2, .8));
      expect(
        w.moveFriendToSupport(
          'friend-1',
          w.placementOnFurniture(bed.id, 'friend-1')!,
        ),
        isNull,
      );
      final other = w.placementOnFurniture(bed.id, second.id);
      expect(other, isNotNull);
      expect(w.moveFriendToSupport(second.id, other!), isNull);
      expect(
        (w.friends['friend-1']!.position - second.position).distance,
        greaterThanOrEqualTo(.24 - 1e-7),
      );
    },
  );

  test('happy hops stay supported and sleep suppresses play', () {
    final w = world();
    final chair = furniture(w, RoomItem.chair, const Offset(.75, .8));
    final f = w.friends['friend-1']!..happiness = 90;
    final at = w.placementOnFurniture(chair.id, f.id)!;
    w.moveFriendToSupport(f.id, at);
    var hopped = false;
    for (var i = 0; i < 400; i++) {
      w.stepOccupancy(1 / 30);
      hopped |= w.traversal[f.id]!.segment?.kind == TraversalKind.hop;
      expect(f.supportLocation, at);
    }
    expect(hopped, true);
    w.dayTick = 6;
    w.traversal.clear();
    for (var i = 0; i < 400; i++) {
      w.stepOccupancy(1 / 30);
      expect(w.traversal[f.id]!.moving, false);
    }
  });

  test(
    'occupied deletion relocates safely, while destroying its last floor is rejected',
    () {
      final w = world();
      final bed = furniture(w, RoomItem.bed, const Offset(.75, .8));
      w.moveFriendToSupport(
        'friend-1',
        w.placementOnFurniture(bed.id, 'friend-1')!,
      );
      final before = w.encode();
      expect(w.delete(bed.id), isNull);
      expect(w.friends['friend-1']!.supportLocation, isNull);
      expect(
        w.friendDropIssue('friend-1', w.friends['friend-1']!.position),
        isNull,
      );
      w.history(false);
      expect(w.encode(), before);
      final issue = w.occupiedEditIssue((copy) => copy.entities.clear());
      expect(issue, isNotNull);
      expect(w.encode(), before);
    },
  );

  test(
    'metadata, elevated architecture, limits, and Devtools settings are reusable',
    () {
      final w = world();
      final base = furniture(w, RoomItem.bedBase, const Offset(.75, .8));
      final profile = OccupancyProfile.fromJson(
        jsonDecode(
          File('test/fixtures/occupancy/platform.json').readAsStringSync(),
        ),
      );
      expect(profile.surfaces.single.height, closeTo(.1, 1e-8));
      expect(profile.surfaces.single.region.bounds.width, closeTo(.4, 1e-8));
      expect(
        OccupancyProfile.fromJson(profile.toJson()).toJson(),
        profile.toJson(),
      );
      w.registerOccupancyProfile(base.id, profile);
      final at = w.placementOnFurniture(base.id, 'friend-1')!;
      expect(w.routeToSupport(w.friends['friend-1']!, at), isNotNull);
      w.hopRise.value = .05;
      expect(w.routeToSupport(w.friends['friend-1']!, at), isNull);
      w.showTraversal.value = true;
      w.happyHopThreshold.value = 82;
      final saved = RoomDevSettings.capture(w, null);
      final other = RoomBuilderController();
      addTearDown(other.dispose);
      RoomDevSettings.apply(saved, other, null);
      expect(other.showTraversal.value, true);
      expect(other.hopRise.value, .05);
      expect(other.happyHopThreshold.value, 82);
      expect(
        () => OccupancyProfile.fromJson({
          'version': 1,
          'surfaces': [
            {
              'id': 'bad',
              'height': 1,
              'region': rectangle(.2, .2).toJson(),
              'placement': [5, 5],
            },
          ],
        }),
        throwsFormatException,
      );
    },
  );

  test(
    'render poses and shadows use seat height rather than the chair back',
    () {
      final w = world();
      final chair = furniture(w, RoomItem.chair, const Offset(.75, .8));
      w.moveFriendToSupport(
        'friend-1',
        w.placementOnFurniture(chair.id, 'friend-1')!,
      );
      final sim = RoomFriendSimulation()..sync(w);
      addTearDown(sim.dispose);
      final actor = sim.actors['friend-1']!;
      expect(actor.body.position.y, lessThan(.4));
      expect(actor.posture, OccupancyPosture.sit);
      expect(
        w.occupiedShadowSurface(w.friends['friend-1']!)!.frame.origin.y,
        closeTo(.227, 1e-8),
      );
      final shadows = RoomBlobShadows();
      shadows.rebuild(w, sim, const BlobShadowSettings());
      expect(
        shadows.meshes
            .where((m) => m.id.startsWith('@blob/friend/friend-1/'))
            .single
            .id,
        contains('/${chair.id}/seat/'),
      );
      shadows.updateFriends(
        w,
        sim,
        const BlobShadowSettings(),
        dragOffsets: {'friend/friend-1': const Offset(1, 0)},
      );
      expect(
        shadows.meshes
            .where((m) => m.id.startsWith('@blob/friend/friend-1/'))
            .every((m) => m.id.contains('/floor/')),
        true,
      );
      final reused = w.occupiedShadowSurface(w.friends['friend-1']!);
      expect(
        identical(reused, w.occupiedShadowSurface(w.friends['friend-1']!)),
        true,
      );
    },
  );
  test('chair seat has a distinct placement anchor and reachable entry', () {
    final w = world();
    final chair = furniture(w, RoomItem.chair, const Offset(.75, .75));
    final placements = w.occupancy.placements(chair.id);
    expect(placements, isNotEmpty);
    final target = placements.first;
    expect(w.occupancy.point(target)!.y, closeTo(.227, .0001));
    final route = w.routeToSupport(w.friends['friend-1']!, target);
    expect(
      route,
      isNotNull,
      reason:
          'portals ${w.occupancy.portals.length}, rejected ${w.occupancy.rejected.length}',
    );
    expect(route!.any((s) => s.kind == TraversalKind.hop), true);
    expect(w.moveFriendToSupport('friend-1', target), isNull);
    final friend = w.friends['friend-1']!;
    expect(friend.supportLocation, target);
    expect(friend.posture, OccupancyPosture.sit);
    final loaded = RoomBuilderController.fromJson(jsonDecode(w.encode()));
    addTearDown(loaded.dispose);
    expect(loaded.friends['friend-1']!.supportLocation, target);
  });
  test(
    'bed bounded region and manual placement retain support through rotation',
    () {
      final w = world();
      final bed = furniture(w, RoomItem.bed, const Offset(.75, .75));
      final target = w.placementOnFurniture(bed.id, 'friend-1')!;
      expect(w.occupancy.placements(bed.id).length, greaterThan(1));
      expect(w.moveFriendToSupport('friend-1', target), isNull);
      final before = w.encode();
      expect(w.rotateFurniture(bed.id), isNull);
      expect(w.friends['friend-1']!.supportLocation, target);
      w.history(false);
      expect(w.encode(), before);
    },
  );
  for (final item in [
    RoomItem.bed,
    RoomItem.twinBed,
    RoomItem.bedBase,
    RoomItem.pillow,
    RoomItem.chair,
  ]) {
    test(
      '${item.name} poses follow furniture axes, independent of camera and friend shape',
      () {
        for (var kind = 0; kind < 3; kind++) {
          final w = world();
          final host = furniture(w, item, const Offset(.75, .75));
          final friend = w.friends['friend-1']!;
          // Each shape must have its own correctly grounded resting transform.
          final data = friend.toJson()..['kind'] = kind;
          w.friends[friend.id] = RoomFriend.fromJson(data);
          final f = w.friends[friend.id]!..happiness = 0;
          w.moveFriendToSupport(f.id, w.placementOnFurniture(host.id, f.id)!);
          final sim = RoomFriendSimulation();
          addTearDown(sim.dispose);
          for (var turn = 0; turn < 4; turn++) {
            sim.sync(w);
            final actor = sim.actors[f.id]!;
            final surface = w.occupancy.surfaces[f.supportLocation!.key]!;
            void checkPose() {
              final transform = actor.body.transformMatrix;
              final origin = transform.transformed3(Vector3.zero());
              final face = (transform.transformed3(Vector3(0, 0, 1)) - origin)
                  .normalized();
              final head = (transform.transformed3(Vector3(0, 1, 0)) - origin)
                  .normalized();
              if (item == RoomItem.chair) {
                expect((face - surface.frame.v).length, lessThan(1e-7));
                expect(head.y, closeTo(1, 1e-7));
              } else {
                expect(face.y, closeTo(1, 1e-7));
                expect((head + surface.frame.v).length, lessThan(1e-7));
                final lowest = actor.body.geometry.vertices
                    .map((p) => transform.transformed3(p).y)
                    .reduce((a, b) => a < b ? a : b);
                expect(lowest, closeTo(actor.groundHeight, 1e-7));
              }
              expect(actor.eyes.rotation, actor.body.rotation);
              expect(actor.eyes.yawThenPitch, actor.body.yawThenPitch);
              expect(actor.eyes.travelYaw, actor.body.travelYaw);
            }

            checkPose();
            for (var i = 0; i < 100; i++) {
              sim.tick(w, .1, cameraPosition: Vector3(i < 50 ? 4 : -4, 3, 2));
            }
            checkPose();
            expect(w.rotateFurniture(host.id), isNull);
          }
          expect(w.moveFriend(f.id, const Offset(.3, .3)), isNull);
          sim.sync(w);
          expect(sim.actors[f.id]!.body.rotation.x, 0);
          expect(sim.actors[f.id]!.body.yawThenPitch, false);
        }
      },
    );
  }

  test('swept hops reject thin walls and insufficient overhead clearance', () {
    const a = SurfaceLocation.ground(Offset(-.2, 0));
    const b = SurfaceLocation.ground(Offset(.2, 0));
    final graph = OccupancyTopology(entities: [], surfaces: []);
    expect(graph.jump(a, b), isNotNull);
    graph.obstacles.add(
      OccupancyObstacle(
        rectangle(.002, 1, origin: const Offset(.013, -.5)),
        0,
        1,
      ),
    );
    expect(graph.jump(a, b), isNull);
    graph.obstacles.clear();
    graph.obstacles.add(
      OccupancyObstacle(
        rectangle(1, 1, origin: const Offset(-.5, -.5)),
        .24,
        .3,
      ),
    );
    expect(graph.valid(a), true);
    expect(graph.jump(a, b), isNull);
  });

  test('surface paths respect holes, boundaries and authored entry edges', () {
    final region = Region(
      rectangle(1, 1, origin: const Offset(-.5, -.5)).outer,
      [rectangle(.2, .2, origin: const Offset(-.1, -.1)).outer],
    );
    final definition = OccupancySurfaceDefinition(
      id: 'ring',
      region: region,
      height: .1,
      placement: const Offset(-.3, 0),
      entries: [2],
    );
    final surface = OccupancySurface(
      'platform',
      definition,
      groundFrame('test'),
      [region],
    );
    expect(surface.supports(Offset.zero), false);
    expect(surface.supports(const Offset(.49, 0)), false);
    expect(
      surface.clearSegment(const Offset(-.3, 0), const Offset(.3, 0)),
      false,
    );
    final graph = OccupancyTopology(entities: [], surfaces: []);
    graph.surfaces[surface.key] = surface;
    final path = graph.surfaceRoute(
      surface.at(const Offset(-.3, 0)),
      surface.at(const Offset(.3, 0)),
    );
    expect(path, isNotNull);
    for (final segment in path!) {
      expect(surface.clearSegment(segment.from.local, segment.to.local), true);
    }
    final w = world();
    final chair = furniture(w, RoomItem.chair, const Offset(.75, .8));
    final seat = w.occupancy.surfaces.values.single;
    for (final portal in w.occupancy.portals.where(
      (p) => p.to.owner == chair.id,
    )) {
      expect(seat.frame.local(portal.start).dy, greaterThan(0));
    }
  });

  test('closed room connections prevent furniture routes', () {
    final w = world();
    final volume = w.volumes.first;
    final wall = w.baseSurface(volume.id, w.sharedWalls(volume).single)!;
    final p = wall.frame.point(Offset(wall.frame.region.bounds.width / 2, 0));
    expect(w.place(w.preview(RoomItem.partition, Offset(p.x, -p.z))), isNull);
    final bed = furniture(
      w,
      RoomItem.bed,
      const Offset(2.25, .8),
      support: w.surface(w.volumes.last.id, 'floor'),
    );
    final target = w.placementOnFurniture(bed.id, 'friend-1')!;
    expect(w.routeToSupport(w.friends['friend-1']!, target), isNull);
  });

  test(
    'simultaneous assignments reserve one seat and edits interrupt airborne travel safely',
    () {
      final w = world();
      final chair = furniture(w, RoomItem.chair, const Offset(.75, .8));
      final second = w.friends['friend-2']!
        ..collected = true
        ..homeVolume = w.volumes.first.id
        ..position = const Offset(1.2, .4);
      for (final id in ['friend-1', second.id]) {
        w.setActivityLocation(
          id,
          DayPhase.morning,
          ActivityLocation(chair.id, Offset.zero),
        );
      }
      var airborne = false;
      for (var i = 0; i < 1200; i++) {
        w.stepOccupancy(1 / 30);
        final reservations = w.traversal.values.where(
          (s) => s.intent?.owner == chair.id,
        );
        expect(reservations.length, lessThanOrEqualTo(1));
        if (w.traversal.values.any(
          (s) => s.segment?.kind == TraversalKind.hop,
        )) {
          airborne = true;
          break;
        }
      }
      expect(airborne, true);
      expect(w.delete(chair.id), isNull);
      expect(w.traversal, isEmpty);
      for (final f in [w.friends['friend-1']!, second]) {
        expect(f.supportLocation, isNull);
        expect(w.friendDropIssue(f.id, f.position), isNull);
      }
    },
  );

  test(
    'removing an occupied volume relocates its friend into surviving connected floor',
    () {
      final w = world();
      final bed = furniture(w, RoomItem.bed, const Offset(.75, .8));
      final f = w.friends['friend-1']!;
      w.moveFriendToSupport(f.id, w.placementOnFurniture(bed.id, f.id)!);
      final surviving = w.volumes.last.id;
      expect(w.delete(w.volumes.first.id), isNull);
      expect(f.supportLocation, isNull);
      expect(f.homeVolume, surviving);
      expect(w.friendDropIssue(f.id, f.position), isNull);
    },
  );

  test(
    'v9 migration keeps a backup and custom occupancy survives v10 saves',
    () async {
      final w = world();
      final base = furniture(w, RoomItem.bedBase, const Offset(.75, .8));
      w.registerOccupancyProfile(
        base.id,
        OccupancyProfile.fromJson(
          jsonDecode(
            File('test/fixtures/occupancy/platform.json').readAsStringSync(),
          ),
        ),
      );
      final loaded = RoomBuilderController.fromJson(jsonDecode(w.encode()));
      addTearDown(loaded.dispose);
      expect(
        loaded.occupancyProfiles[base.id]!.toJson(),
        w.occupancyProfiles[base.id]!.toJson(),
      );
      expect(loaded.placementOnFurniture(base.id, 'friend-1'), isNotNull);
      final directory = await Directory.systemTemp.createTemp(
        'occupancy-migration',
      );
      addTearDown(() => directory.delete(recursive: true));
      final old = w.toJson()..['version'] = 9;
      old.remove('occupancyProfiles');
      final text = jsonEncode(old);
      await File('${directory.path}/world.json').writeAsString(text);
      final store = RoomBuilderStore(directory);
      final migrated = await store.load();
      addTearDown(migrated.dispose);
      await store.save(migrated);
      expect(
        await File('${directory.path}/world.v9.json').readAsString(),
        text,
      );
      expect(migrated.friends['friend-1']!.supportLocation, isNull);
    },
  );
}
