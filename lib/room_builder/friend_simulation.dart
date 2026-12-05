import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart';
import '../geometry/geometry.dart';
import '../geometry/prefabs/prefab_factory.dart';
import '../tiles/tiles.dart';
import '../rendering/mesh.dart';
import '../gameplay/friends/friend_expression_player.dart';
import '../gameplay/friends/friend_expression_pose.dart';
import '../gameplay/friends/friend_thought.dart';
import '../gameplay/friends/friend_feeling.dart';
import '../gameplay/friends/friend_facing.dart';
import '../gameplay/flatmates/flatmate_walk_style.dart';
import 'controller.dart';
import 'friends.dart';
import 'friend_navigation.dart';

class RoomFriendActor {
  RoomFriendActor(RoomFriend friend, Geometry geometry, this.scale, this.lift)
    : id = friend.id,
      previous = friend.position,
      next = friend.position,
      expression = FriendExpressionPlayer(seed: friend.id, presenting: true),
      thought = FriendThought(seed: friend.id),
      facing = FriendFacing(seed: friend.id, yaw: .35),
      body = Mesh(
        id: '@friend/${friend.id}/body',
        name: friend.template.name,
        geometry: geometry,
        material: MaterialModel(
          color: friend.template.color,
          doubleSided: true,
          strokeEdges: false,
        ),
      ),
      eyes = Mesh(
        id: '@friend/${friend.id}/eyes',
        name: 'Eyes',
        gpuUnlit: true,
        castsShadow: false,
        geometry: Geometry(
          id: 'eyes',
          name: 'Eyes',
          vertices: [],
          faces: [],
          colorSeed: 7,
        ),
        material: const MaterialModel(
          color: Color(0xffffffff),
          doubleSided: true,
          strokeEdges: false,
        ),
      );
  final String id;
  final double scale, lift;
  final Mesh body, eyes;
  final FriendExpressionPlayer expression;
  final FriendThought thought;
  final FriendFacing facing;
  double feelingCountdown = 5;
  FriendExpressionPose? lastPose;
  Offset previous, next;
  List<WalkCell> path = [];
  FriendNavigation? nav;
  String? room;
  double pause = 1, blocked = 0, phase = 0, yaw = .35;
  bool moving = false;
  Iterable<Mesh> get meshes => [body, eyes];
}

/// Fixed-step agents, independent from world mutation/history and UI rebuilds.
class RoomFriendSimulation extends ChangeNotifier {
  final actors = <String, RoomFriendActor>{};
  final _geometry = <int, (Geometry, double, double)>{};
  final _rng = math.Random(1729);
  double _accumulator = 0;
  Vector3? _cameraPosition;
  int simulationSteps = 0;
  bool movedSinceSave = false;
  Iterable<Mesh> get meshes => actors.values.expand((a) => a.meshes);

  void preloadGeometry() {
    for (var kind = 0; kind < 3; kind++) {
      _shape(
        RoomFriend(
          id: 'friend-1',
          kind: kind,
          level: 1,
          discovery: Offset.zero,
        ),
      );
    }
  }

  (Geometry, double, double) _shape(RoomFriend f) {
    return _geometry.putIfAbsent(f.kind, () {
      final raw = buildGeometry(
        GeometryFeature(
          id: 'friend-kind-${f.kind}',
          geometry: f.template.geometryType,
          scale: 1,
        ),
        colorSeed: 7,
      );
      final radius = raw.vertices
          .map((v) => math.sqrt(v.x * v.x + v.z * v.z))
          .reduce(math.max);
      final scale = friendRadius / radius;
      return (
        raw.scaledUniform(scale),
        scale,
        -raw.vertices.map((v) => v.y).reduce(math.min) * scale + .015,
      );
    });
  }

  void sync(RoomBuilderController world) {
    actors.removeWhere((id, _) => !world.friends.containsKey(id));
    for (final f in world.friends.values) {
      final data = _shape(f);
      final a = actors.putIfAbsent(
        f.id,
        () => RoomFriendActor(f, data.$1, data.$2, data.$3),
      );
      final room = world.friendRoom(f);
      final nav = room == null ? null : world.navigationFor(room);
      if (a.nav != nav ||
          a.room != room ||
          (a.next - f.position).distance > 1e-6) {
        a.path.clear();
        a.previous = a.next = f.position;
        a.pause = 1;
      }
      if (a.room == null && room != null) {
        a.thought.setFeeling(kFeelingsById['love']);
        a.thought.showFeelingNow();
      }
      a.room = room;
      a.nav = nav;
      a.body.visible = a.eyes.visible = !f.collected || f.homeVolume != null;
      _pose(a, f, 1, 0, inView: true);
    }
  }

  Set<Mesh> tick(
    RoomBuilderController world,
    double dt, {
    bool Function(RoomFriendActor)? inView,
    Vector3? cameraPosition,
  }) {
    _cameraPosition = cameraPosition;
    dt = dt.clamp(0.0, .1);
    _accumulator += dt;
    while (_accumulator >= 1 / 30) {
      _step(world, 1 / 30);
      _accumulator -= 1 / 30;
    }
    final changed = <Mesh>{};
    for (final a in actors.values) {
      final f = world.friends[a.id]!;
      if (!a.body.visible) continue;
      _pose(a, f, _accumulator * 30, dt, inView: inView?.call(a) ?? true);
      changed.addAll(a.meshes);
    }
    notifyListeners();
    return changed;
  }

  void _step(RoomBuilderController world, double dt) {
    simulationSteps++;
    final index = SpatialBuckets(.3);
    final reserved = <String, (Offset, Offset)>{};
    for (final a in actors.values.where((a) => a.body.visible)) {
      index.insert(
        a.id,
        Rect.fromCircle(center: a.next, radius: friendClearance * 2),
      );
    }
    for (final a in actors.values) {
      a.previous = a.next;
      a.moving = false;
      final nav = a.nav;
      if (nav == null || !a.body.visible) continue;
      a.pause -= dt;
      if (a.path.isEmpty && a.pause <= 0) {
        final start = nav.nearest(
          a.next,
          available: (p) => nav.clearSegment(a.next, p),
        );
        if (start == null) continue;
        // Wander locally; work stays bounded as the joined room grows.
        final candidates = <WalkCell>[];
        final reach = (.6 / friendNavStep).ceil();
        for (var x = start.$1 - reach; x <= start.$1 + reach; x++) {
          for (var y = start.$2 - reach; y <= start.$2 + reach; y++) {
            final c = (x, y);
            if (c != start &&
                nav.component[c] == nav.component[start] &&
                (FriendNavigation.at(c) - a.next).distanceSquared <= .36) {
              candidates.add(c);
            }
          }
        }
        if (candidates.isNotEmpty) {
          a.path = nav.route(
            start,
            candidates[_rng.nextInt(candidates.length)],
            maxVisited: 512,
          );
        }
        a.pause = 1 + _rng.nextDouble() * 2;
      }
      if (a.path.isEmpty) continue;
      final target = FriendNavigation.at(a.path.first), delta = target - a.next;
      final end = delta.distance <= dt * .2
          ? target
          : a.next + delta / delta.distance * (dt * .2);
      final area = Rect.fromPoints(a.next, end).inflate(friendClearance * 2);
      var free = true;
      for (final id in index.query(area)) {
        if (id == a.id) continue;
        final other = actors[id]!;
        final motion = reserved[id] ?? (other.next, other.next);
        if (segmentDistance(a.next, end, motion.$1, motion.$2) <
            friendClearance * 2 - 1e-7) {
          free = false;
          break;
        }
      }
      if (!free) {
        a.blocked += dt;
        if (a.blocked > .7) {
          a.path.clear();
          a.pause = .4 + _rng.nextDouble();
          a.blocked = 0;
        }
        continue;
      }
      a.blocked = 0;
      reserved[a.id] = (a.next, end);
      index.insert(a.id, area);
      a.next = end;
      if (delta.distance > 1e-6) a.yaw = math.atan2(delta.dx, -delta.dy);
      a.moving = delta.distance > 1e-6;
      if ((end - target).distance < 1e-7) a.path.removeAt(0);
      world.friends[a.id]!.position = end;
      movedSinceSave |= a.moving;
    }
  }

  void _pose(
    RoomFriendActor a,
    RoomFriend f,
    double t,
    double dt, {
    required bool inView,
  }) {
    a.phase += dt;
    final p = Offset.lerp(a.previous, a.next, t)!;
    final hop = a.moving
        ? FlatmateWalkStyle.hop
              .pose(
                t: (a.phase * 2) % 1,
                segmentIndex: (a.phase * 2).floor(),
                swaySeed: a.id,
                bodySize: .03,
              )
              .up
        : math.sin(a.phase * 2) * .004;
    final position = Vector3(p.dx, a.lift + hop, -p.dy);
    a.facing.tick(
      dt,
      moving: a.moving,
      travelYaw: a.yaw,
      cameraYaw: inView && _cameraPosition != null
          ? FriendFacing.cameraFacingYaw(position, _cameraPosition!)
          : null,
      rotationInertia: .2,
    );
    for (final mesh in a.meshes) {
      mesh.setPosition(position);
      mesh.setRotation(Vector3(0, a.facing.yaw, 0));
    }
    a.thought.tick(dt, inView: inView, hovered: false);
    if (!inView) return;
    a.feelingCountdown -= dt;
    if (a.feelingCountdown <= 0) {
      a.feelingCountdown = 8 + _rng.nextDouble() * 7;
      final moods = ['happy', 'curious', 'sleepy'];
      a.thought.setFeeling(kFeelingsById[moods[_rng.nextInt(moods.length)]]);
    }
    a.expression.tick(dt, moving: false);
    final pose = a.expression.current;
    if (identical(pose, a.lastPose)) return;
    a.lastPose = pose;
    final config = f.template.expression;
    if (config == null) return;
    final vertices = <Vector3>[];
    final faces = <List<int>>[];
    for (final eye in [pose.left, pose.right]) {
      final start = vertices.length;
      for (final p in eye.ring) {
        vertices.add(
          Vector3(
            p.dx * config.eyeSpacing * a.scale,
            (config.eyeHeight + p.dy * config.eyeSpacing) * a.scale,
            config.eyeForwardOffset * a.scale + .001,
          ),
        );
      }
      faces.add(List.generate(eye.ring.length, (i) => start + i));
    }
    a.eyes.geometry = Geometry(
      id: a.eyes.id,
      name: 'Eyes',
      vertices: vertices,
      faces: faces,
      colorSeed: 7,
    );
  }
}
