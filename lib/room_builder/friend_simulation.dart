import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart';
import '../geometry/geometry.dart';
import '../geometry/prefabs/prefab_factory.dart';
import '../tiles/tiles.dart';
import '../rendering/mesh.dart';
import '../rendering/mesh_edges.dart';
import '../gameplay/friends/friend_expression_player.dart';
import '../gameplay/friends/friend_expression_pose.dart';
import '../gameplay/friends/friend_thought.dart';
import '../gameplay/friends/friend_feeling.dart';
import '../gameplay/friends/friend_facing.dart';
import '../gameplay/flatmates/flatmate_walk_style.dart';
import 'controller.dart';
import 'friends.dart';
import 'friend_navigation.dart';
import 'presentation.dart' show roomSurfaceDepth, roomBlobSurfaceGap;

const mysteryFriendColor = Color(0xff92979e);
const friendRevealDuration = Duration(milliseconds: 600);

Mesh _friendBody(RoomFriend friend, Geometry geometry) => Mesh(
  id: '@friend/${friend.id}/body',
  name: friend.displayName,
  geometry: geometry,
  gpuUnlit: !friend.collected,
  creaseEdges: friend.collected,
  edgeCategory: MeshEdgeCategory.friends,
  material: MaterialModel(
    color: friend.collected ? friend.template.color : mysteryFriendColor,
    doubleSided: true,
    strokeEdges: false,
  ),
);

class RoomFriendActor {
  RoomFriendActor(RoomFriend friend, Geometry geometry, this.scale, this.lift)
    : id = friend.id,
      previous = friend.position,
      next = friend.position,
      expression = FriendExpressionPlayer(seed: friend.id, presenting: true),
      thought = FriendThought(seed: friend.id),
      facing = FriendFacing(seed: friend.id, yaw: .35),
      mystery = !friend.collected,
      body = _friendBody(friend, geometry),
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
  // Geometry-to-bottom distance; the floor clearance must not squash/stretch.
  final double scale, lift;
  double groundHeight = roomSurfaceDepth + roomBlobSurfaceGap + .003;
  Mesh body;
  final Mesh eyes;
  bool mystery;
  double? revealProgress;
  final FriendExpressionPlayer expression;
  final FriendThought thought;
  final FriendFacing facing;
  double feelingCountdown = 5;
  FriendExpressionPose? lastPose;
  Offset previous, next;
  Offset? activityTarget;
  List<WalkCell> path = [];
  FriendNavigation? nav;
  String? room;
  double pause = 1, blocked = 0, phase = 0, yaw = .35;
  bool moving = false;
  OccupancyPosture posture = OccupancyPosture.stand;
  double previousHeight = 0;
  double? supportYaw;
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
        -raw.vertices.map((v) => v.y).reduce(math.min) * scale,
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
      // Cache the receiving height on world changes, never scan geometry or
      // query surfaces in the animation loop. Room floors include a base offset.
      final floor = f.homeVolume == null
          ? null
          : world.surface(f.homeVolume!, 'floor');
      a.groundHeight =
          (f.supportLocation == null
              ? (floor?.frame.origin.y ?? 0)
              : world.friendSupportPoint(f).y + .003) +
          roomSurfaceDepth +
          roomBlobSurfaceGap +
          .003;
      a.posture = f.posture;
      a.supportYaw = _supportYaw(world, f);
      a.previousHeight = a.groundHeight;
      if (a.mystery == f.collected) {
        a.mystery = !f.collected;
        a.body = _friendBody(f, data.$1);
      }
      if (!f.collected) a.revealProgress = null;
      final room = world.friendRoom(f);
      final nav = f.collected
          ? world.navigationForActivity(f, world.activeLocation(f))
          : null;
      if (a.activityTarget != f.activity?.target ||
          a.nav != nav ||
          a.room != room ||
          (a.next - f.position).distance > 1e-6) {
        a.path.clear();
        a.previous = a.next = f.position;
        a.pause = 0;
      }
      if (a.room == null && room != null) {
        a.thought.setFeeling(kFeelingsById['love']);
        a.thought.showFeelingNow();
      }
      a.activityTarget = f.activity?.target;
      a.room = room;
      a.nav = nav;
      _visibility(a, f);
      _pose(a, f, 1, 0, inView: true);
    }
  }

  double? _supportYaw(RoomBuilderController world, RoomFriend friend) {
    final support = world.occupancy.surfaces[friend.supportLocation?.key];
    if (support == null) return null;
    // Local +V points away from the chair back / bed headboard. Mesh faces +Z.
    return math.atan2(support.frame.v.x, support.frame.v.z);
  }

  void _visibility(RoomFriendActor a, RoomFriend f) {
    a.body.visible =
        !f.collected ||
        f.homeVolume != null ||
        f.activity != null ||
        a.revealProgress != null;
    a.eyes.visible = a.body.visible && f.collected;
  }

  /// Presentation only: collection events drive this; loading/sync never does.
  Set<Mesh> reveal(RoomBuilderController world, String id, double progress) {
    final a = actors[id], f = world.friends[id];
    if (a == null || f == null || !f.collected) return {};
    a.revealProgress = progress < 1 ? progress.clamp(0.0, 1.0) : null;
    _visibility(a, f);
    _pose(a, f, 1, 0, inView: true);
    notifyListeners();
    return a.meshes.toSet();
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
    final elevated = world.stepOccupancy(dt);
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
      a.previousHeight = a.groundHeight;
      if (elevated.contains(a.id)) {
        final state = world.traversal[a.id]!;
        final p =
            state.position ?? world.friendSupportPoint(world.friends[a.id]!);
        a.supportYaw = _supportYaw(world, world.friends[a.id]!);
        a.next = Offset(p.x, -p.z);
        a.groundHeight = p.y + roomSurfaceDepth + roomBlobSurfaceGap + .006;
        a.moving = state.moving;
        a.posture = state.moving
            ? OccupancyPosture.stand
            : world.friends[a.id]!.posture;
        final delta = a.next - a.previous;
        if (delta.distance > 1e-6) a.yaw = math.atan2(delta.dx, -delta.dy);
        movedSinceSave |= a.moving;
        continue;
      }
      a.posture = OccupancyPosture.stand;
      a.supportYaw = null;
      a.moving = false;
      final nav = a.nav;
      if (nav == null || !a.body.visible || a.revealProgress != null) continue;
      a.pause -= dt;
      if (a.path.isEmpty && a.pause <= 0) {
        final start = nav.nearest(
          a.next,
          available: (p) => nav.clearSegment(a.next, p),
        );
        if (start == null) continue;
        final destination = a.activityTarget;
        if (destination == null || (a.next - destination).distance < 1e-6) {
          a.pause = 1;
          continue;
        }
        final end = nav.nearest(destination);
        if (end != null) a.path = nav.route(start, end);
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
        if ((a.groundHeight - other.groundHeight).abs() >= friendHeight) {
          continue;
        }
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
        : (1 + math.sin(a.phase * 2)) * .004;
    final reveal = a.revealProgress;
    final jump = reveal == null ? 0.0 : math.sin(math.pi * reveal) * .28;
    final stretch = reveal == null ? 0.0 : math.sin(2 * math.pi * reveal) * .16;
    final seated = a.posture == OccupancyPosture.sit;
    final resting = a.posture == OccupancyPosture.rest;
    final bodyY = seated ? .75 : 1.0;
    final bottomLift = resting
        ? -a.body.geometry.vertices.map((v) => v.z).reduce(math.min)
        : a.lift * bodyY;
    final position = Vector3(
      p.dx,
      bottomLift * (1 + stretch) +
          lerpDouble(a.previousHeight, a.groundHeight, t)! +
          (resting ? 0 : hop) +
          jump,
      -p.dy,
    );
    final supportYaw = seated || resting ? a.supportYaw : null;
    if (supportYaw != null) {
      // Reset camera-facing state while supported; the furniture owns the pose.
      a.facing.tick(0, moving: true, travelYaw: supportYaw, rotationInertia: 0);
    } else {
      a.facing.tick(
        dt,
        moving: a.moving,
        travelYaw: a.yaw,
        cameraYaw: inView && _cameraPosition != null
            ? FriendFacing.cameraFacingYaw(position, _cameraPosition!)
            : null,
        rotationInertia: .2,
      );
    }
    final yaw = supportYaw ?? a.facing.yaw;
    for (final mesh in a.meshes) {
      mesh.setPosition(position);
      // Lay the body back in furniture-local space, then rotate with its host.
      // Applying pitch after world yaw would roll the body as the bed turns.
      mesh.yawThenPitch = resting;
      mesh.travelYaw = yaw;
      mesh.setRotation(Vector3(resting ? -math.pi / 2 : 0, yaw, 0));
      mesh.setScale(
        Vector3(1 - stretch * .5, (1 + stretch) * bodyY, 1 - stretch * .5),
      );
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
      final center = eye.center;
      for (final point in eye.ring) {
        final p = f.eyeVariation.point(point, center);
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
