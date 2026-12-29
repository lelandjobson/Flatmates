import 'dart:math' as math;
import 'dart:ui';
import '../geometry/geometry.dart' show Geometry, MaterialModel;
import '../protoplane/meshes.dart' show regionGeometry;
import '../rendering/blob_shadow.dart';
import '../rendering/mesh.dart';
import 'controller.dart';
import 'friend_navigation.dart' show friendRadius;
import 'friend_simulation.dart';
import 'model.dart';
import 'presentation.dart'
    show roomSurfaceDepth, roomBlobSurfaceGap, furniturePresentationLift;

/// Receiver geometry is cached by surface identity. Moving actors only change
/// ellipse uniforms; a floor crossing adds/removes the affected receiver draws.
/// The volume spatial index bounds searches, including shadows across seams.
class RoomBlobShadows {
  final _geometry = Expando<List<Geometry>>();
  final _static = <String, Mesh>{}, _friends = <String, Mesh>{};
  List<RoomSurface>? _surfaces;
  final _floors = <String, RoomSurface>{};
  Iterable<Mesh> get meshes => [..._static.values, ..._friends.values];
  int geometryBuilds = 0;

  void _receivers(RoomBuilderController world) {
    if (identical(_surfaces, world.surfaces)) return;
    _surfaces = world.surfaces;
    _floors.clear();
    for (final s in _surfaces!) {
      if (s.key == 'floor') _floors[s.owner] = s;
    }
  }

  List<Geometry> _receiver(RoomSurface surface) => _geometry[surface] ??= [
    for (final (i, region) in surface.regions.indexed)
      _makeGeometry(surface, region, i),
  ];

  Geometry _makeGeometry(RoomSurface surface, Region region, int i) {
    geometryBuilds++;
    return regionGeometry(
      'blob/${surface.owner}/${surface.key}/$i',
      surface.frame,
      region,
      0,
      base:
          (surface.key == 'floor' ? roomSurfaceDepth : 0) + roomBlobSurfaceGap,
    );
  }

  void _add(
    Map<String, Mesh> result,
    Map<String, Mesh> old,
    RoomBuilderController world,
    BlobShadowSettings settings,
    String id,
    Offset center,
    Size radius, {
    RoomSurface? support,
    Set<Mesh>? changed,
  }) {
    final radians = settings.direction * math.pi / 180;
    center += Offset(math.cos(radians), math.sin(radians)) * settings.offset;
    radius = Size(radius.width * settings.size, radius.height * settings.size);
    final bounds = Rect.fromCenter(
      center: center,
      width: radius.width * 2,
      height: radius.height * 2,
    );
    final receivers = support != null && support.key != 'floor'
        ? [support]
        : [
            for (final volume in world.volumeGraph.index.query(bounds))
              ?_floors[volume],
          ];
    for (final receiver in receivers) {
      // Floors are world-aligned in this flat world; top surfaces carry their
      // authored frame. Broad phase only; real region triangles clip the blob.
      if (receiver.key == 'floor' &&
          !receiver.frame.region.bounds.overlaps(bounds)) {
        continue;
      }
      for (final (i, geometry) in _receiver(receiver).indexed) {
        final key = '@blob/$id/${receiver.owner}/${receiver.key}/$i';
        final mesh =
            old[key] ??
            Mesh(
              id: key,
              name: 'Blob shadow',
              geometry: geometry,
              groundPlane: receiver.key == 'floor',
              gpuUnlit: true,
              castsShadow: false,
              material: const MaterialModel(
                color: Color(0xff000000),
                opacity: .38,
                doubleSided: true,
                strokeEdges: false,
              ),
            );
        mesh.geometry = geometry;
        // Furniture-top receivers follow the same display lift as their host;
        // floor receivers remain directly above the architectural floor slab.
        final host = world.entities[receiver.owner];
        mesh.position.y = receiver.key == 'floor' || host == null
            ? 0
            : furniturePresentationLift(host);
        final previous = mesh.blobShadow;
        if (previous == null ||
            previous.center != center ||
            previous.radius != radius ||
            previous.blur != settings.blur) {
          mesh.blobShadow = BlobShadow(
            center: center,
            radius: radius,
            blur: settings.blur,
          );
          changed?.add(mesh);
        }
        result[key] = mesh;
      }
    }
  }

  void rebuild(
    RoomBuilderController world,
    RoomFriendSimulation actors,
    BlobShadowSettings settings, {
    // World X/Z displacement, keyed by entity ID or `friend/<id>`.
    // Held objects project onto the floors beneath their preview, without lift.
    Map<String, Offset> dragOffsets = const {},
    double dragAngle = 0,
    Offset dragPivot = Offset.zero,
  }) {
    _receivers(world);
    final next = <String, Mesh>{};
    if (settings.enabled) {
      for (final e in world.visibleItems.where((e) => !e.item.isOpening)) {
        final points = e.object.region.outer.map(e.frame.point).toList();
        var left = double.infinity,
            right = -double.infinity,
            top = double.infinity,
            bottom = -double.infinity;
        for (final p in points) {
          final point = dragOffsets.containsKey(e.id)
              ? rotatePlacementPoint(Offset(p.x, -p.z), dragPivot, 0, dragAngle)
              : Offset(p.x, -p.z);
          left = math.min(left, point.dx);
          right = math.max(right, point.dx);
          top = math.min(top, point.dy);
          bottom = math.max(bottom, point.dy);
        }
        _add(
          next,
          _static,
          world,
          settings,
          e.id,
          Offset((left + right) / 2, (top + bottom) / 2) +
              (dragOffsets[e.id] ?? Offset.zero),
          Size(
            math.max(.06, (right - left) / 2),
            math.max(.06, (bottom - top) / 2),
          ),
          support: dragOffsets.containsKey(e.id) || e.support == null
              ? null
              : world.surface(e.support!, e.face ?? 'floor'),
        );
      }
    }
    _static
      ..clear()
      ..addAll(next);
    updateFriends(world, actors, settings, dragOffsets: dragOffsets);
  }

  /// Returns whether receiver membership changed and the material-only updates.
  ({bool topology, Set<Mesh> changed}) updateFriends(
    RoomBuilderController world,
    RoomFriendSimulation actors,
    BlobShadowSettings settings, {
    Map<String, Offset> dragOffsets = const {},
  }) {
    _receivers(world);
    final next = <String, Mesh>{}, changed = <Mesh>{};
    if (settings.enabled) {
      for (final actor in actors.actors.values) {
        final friend = world.friends[actor.id];
        if (friend == null ||
            !friend.collected ||
            friend.homeVolume == null ||
            !actor.body.visible) {
          continue;
        }
        final p = actor.body.position;
        _add(
          next,
          _friends,
          world,
          settings,
          'friend/${actor.id}',
          Offset(p.x, -p.z) +
              (dragOffsets['friend/${actor.id}'] ?? Offset.zero),
          const Size(friendRadius, friendRadius),
          support: dragOffsets.containsKey('friend/${actor.id}')
              ? null
              : world.occupiedShadowSurface(friend),
          changed: changed,
        );
      }
    }
    final topology =
        next.length != _friends.length ||
        next.keys.any((id) => !_friends.containsKey(id));
    _friends
      ..clear()
      ..addAll(next);
    return (topology: topology, changed: changed);
  }
}
