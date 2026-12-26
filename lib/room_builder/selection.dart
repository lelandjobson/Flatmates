import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:vector_math/vector_math_64.dart';
import '../rendering/scene/scene.dart';
import '../rendering/scene/camera.dart';
import '../rendering/scene/scene_hit_tester.dart';
import '../rendering/mesh.dart';
import '../geometry/geometry.dart' show Geometry;
import 'controller.dart';
import 'friend_simulation.dart';

enum SelectionKind { friend, object, surface, volume, room }

typedef RoomTarget = ({SelectionKind kind, String id});
const selectionSilver = Color(0xffa8c9e5);

class RoomSelection extends ChangeNotifier {
  final _meshBounds = Expando<(Vector3, Vector3)>();
  bool _rayHitsBounds(Mesh mesh, CameraRay ray) {
    final geometry = mesh.geometry;
    if (geometry.vertices.isEmpty) return false;
    final bounds = _meshBounds[geometry] ??= _localBounds(geometry);
    final inverse = Matrix4.copy(mesh.transformMatrix);
    if (inverse.invert() == 0) return false;
    final origin = inverse.transformed3(ray.origin);
    final direction = inverse.transformed3(ray.origin + ray.direction) - origin;
    var near = 0.0, far = double.infinity;
    for (var i = 0; i < 3; i++) {
      if (direction[i].abs() < 1e-10) {
        if (origin[i] < bounds.$1[i] - 1e-7 ||
            origin[i] > bounds.$2[i] + 1e-7) {
          return false;
        }
      } else {
        var a = (bounds.$1[i] - origin[i]) / direction[i],
            b = (bounds.$2[i] - origin[i]) / direction[i];
        if (a > b) {
          final temp = a;
          a = b;
          b = temp;
        }
        if (a > near) near = a;
        if (b < far) far = b;
        if (near > far) return false;
      }
    }
    return true;
  }

  (Vector3, Vector3) _localBounds(Geometry geometry) {
    final lo = geometry.vertices.first.clone(), hi = lo.clone();
    for (final p in geometry.vertices.skip(1)) {
      for (var i = 0; i < 3; i++) {
        if (p[i] < lo[i]) lo[i] = p[i];
        if (p[i] > hi[i]) hi[i] = p[i];
      }
    }
    return (lo, hi);
  }

  /// Cached local bounds keep following independent of mesh complexity.
  Vector3? center(RoomTarget target, RoomBuilderController world, Scene scene) {
    Vector3? lo, hi;
    for (final mesh in scene.meshes) {
      final includes = switch (target.kind) {
        SelectionKind.surface => mesh.id.startsWith('${target.id}/'),
        SelectionKind.friend => mesh.id == '@friend/${target.id}/body',
        SelectionKind.room =>
          world.roomGraph.rooms[target.id]?.volumes.contains(
                mesh.id.split('/').first,
              ) ??
              false,
        _ => mesh.id.split('/').first == target.id,
      };
      if (!includes || !mesh.visible || mesh.geometry.vertices.isEmpty) {
        continue;
      }
      final bounds = _meshBounds[mesh.geometry] ??= _localBounds(mesh.geometry);
      final transform = mesh.transformMatrix;
      for (final x in [bounds.$1.x, bounds.$2.x]) {
        for (final y in [bounds.$1.y, bounds.$2.y]) {
          for (final z in [bounds.$1.z, bounds.$2.z]) {
            final p = transform.transformed3(Vector3(x, y, z));
            if (lo == null) {
              lo = p.clone();
              hi = p.clone();
            } else {
              for (var i = 0; i < 3; i++) {
                if (p[i] < lo[i]) lo[i] = p[i];
                if (p[i] > hi![i]) hi[i] = p[i];
              }
            }
          }
        }
      }
    }
    return lo == null ? null : (lo + hi!) * .5;
  }

  RoomTarget? selected, hovered;

  /// Explicit selections, including reselecting a pinned target.
  int selectionRevision = 0;
  final filters = <SelectionKind>{
    SelectionKind.object,
    SelectionKind.friend,
    SelectionKind.surface,
  };
  SelectionKind? get filter => filters.length == 1 ? filters.single : null;
  String? assigning;
  void select(RoomTarget? target) {
    selected = target;
    if (target != null) selectionRevision++;
    assigning = null;
    notifyListeners();
  }

  void hover(RoomTarget? target) {
    if (hovered == target) return;
    hovered = target;
    notifyListeners();
  }

  void setFilter(SelectionKind? kind) {
    filters
      ..clear()
      ..addAll([kind ?? SelectionKind.object]);
    if (selected != null && !filters.contains(selected!.kind)) selected = null;
    assigning = null;
    hover(null);
    notifyListeners();
  }

  void toggleFilter(SelectionKind kind) {
    setFilter(kind);
  }

  void assign([RoomTarget? friend]) {
    if (friend != null) {
      selected = friend;
      selectionRevision++;
    }
    if (selected?.kind != SelectionKind.friend) return;
    assigning = selected!.id;
    hovered = null;
    notifyListeners();
  }

  void cancel() {
    assigning = null;
    hovered = null;
    notifyListeners();
  }

  void reconcile(RoomBuilderController world) {
    bool exists(RoomTarget t) => switch (t.kind) {
      SelectionKind.surface =>
        world.surface(t.id.split('/').first, t.id.split('/')[1]) != null,
      SelectionKind.friend => world.friends.containsKey(t.id),
      SelectionKind.room => world.roomGraph.rooms.containsKey(t.id),
      _ => world.entities.containsKey(t.id),
    };
    if (selected != null && !exists(selected!)) {
      selected = null;
      assigning = null;
    }
    if (hovered != null && !exists(hovered!)) hovered = null;
    notifyListeners();
  }

  String title(RoomBuilderController world, RoomTarget? t) {
    if (t == null) return '';
    return switch (t.kind) {
      SelectionKind.surface => t.id.split('/')[1] == 'floor' ? 'Floor' : 'Wall',
      SelectionKind.friend => world.friends[t.id]?.displayName ?? '',
      SelectionKind.room =>
        'Room ${world.roomGraph.rooms.keys.toList().indexOf(t.id) + 1}',
      _ => world.entities[t.id]?.item.label ?? '',
    };
  }

  RoomTarget? pick(
    Offset point,
    RoomBuilderController world,
    Scene scene,
    Camera camera,
    Size viewport,
    RoomFriendSimulation actors, {
    bool Function(Mesh)? acceptsMesh,
    Set<SelectionKind>? kinds,
  }) {
    final allowed =
        kinds ?? (assigning != null ? {SelectionKind.room} : filters);
    final wantsRooms = allowed.contains(SelectionKind.room);
    final ray = camera.unprojectRay(point, viewport);
    if (ray == null) return null;
    final hits =
        SceneHitTester(
          scene: scene,
          camera: camera,
          viewportSize: viewport,
        ).hitTestAll(
          point,
          includeMesh: (m) =>
              m.visible &&
              (acceptsMesh?.call(m) ?? true) &&
              _rayHitsBounds(m, ray) &&
              m.material.opacity >= .4 &&
              (m.id.startsWith('@friend/') ||
                  world.entities.containsKey(m.id.split('/').first)),
        );
    RoomTarget? target(Mesh? m, String id) {
      if (id.startsWith('@friend/')) {
        return allowed.contains(SelectionKind.friend)
            ? (kind: SelectionKind.friend, id: id.split('/')[1])
            : null;
      }
      final e = world.entities[id.split('/').first];
      if (e == null) return null;
      if (wantsRooms && e.item.isRoom) {
        return (
          kind: SelectionKind.room,
          id: world.roomGraph.roomOfVolume[e.id]!,
        );
      }
      if (e.item.isRoom && allowed.contains(SelectionKind.surface)) {
        final parts = id.split('/');
        if (parts.length > 1 &&
            (parts[1] == 'floor' || parts[1].startsWith('wall-'))) {
          return (kind: SelectionKind.surface, id: '${e.id}/${parts[1]}');
        }
      }
      final kind = e.item.isRoom ? SelectionKind.volume : SelectionKind.object;
      return allowed.contains(kind) ? (kind: kind, id: e.id) : null;
    }

    final direct = hits.isEmpty ? null : target(null, hits.first.meshId);
    if (direct != null) return direct;
    // Expand small characters to a touch-sized target, but never through an
    // opaque wall. Actual ray hits still determine foreground occlusion.
    if (allowed.contains(SelectionKind.friend)) {
      for (final a in actors.actors.values) {
        if (!a.body.visible) continue;
        final t = (kind: SelectionKind.friend, id: a.id);
        final rect = projectedBounds(t, world, scene, camera, viewport);
        if (rect == null ||
            !Rect.fromCenter(
              center: rect.center,
              width: rect.width.clamp(44, double.infinity),
              height: rect.height.clamp(44, double.infinity),
            ).contains(point)) {
          continue;
        }
        final first = hits.firstOrNull;
        if (first == null ||
            first.meshId.startsWith('@friend/') ||
            (first.center - camera.position).length >=
                (a.body.position - camera.position).length - .15) {
          return t;
        }
      }
    }
    for (final hit in hits) {
      final picked = target(null, hit.meshId);
      if (picked != null) return picked;
      if (!wantsRooms && !allowed.contains(SelectionKind.volume)) break;
    }
    return null;
  }
}

Rect? projectedBounds(
  RoomTarget target,
  RoomBuilderController world,
  Scene scene,
  Camera camera,
  Size viewport,
) {
  bool includes(Mesh m) => switch (target.kind) {
    SelectionKind.surface => m.id.startsWith('${target.id}/'),
    SelectionKind.friend => m.id == '@friend/${target.id}/body',
    SelectionKind.room =>
      world.roomGraph.rooms[target.id]?.volumes.contains(
            m.id.split('/').first,
          ) ??
          false,
    _ => m.id.split('/').first == target.id,
  };
  Vector3? lo, hi;
  for (final mesh in scene.meshes.where((m) => includes(m) && m.visible)) {
    final transform = mesh.transformMatrix;
    for (final vertex in mesh.geometry.vertices) {
      final p = transform.transformed3(vertex);
      if (lo == null) {
        lo = p.clone();
        hi = p.clone();
      } else {
        for (var i = 0; i < 3; i++) {
          if (p[i] < lo[i]) lo[i] = p[i];
          if (p[i] > hi![i]) hi[i] = p[i];
        }
      }
    }
  }
  if (lo == null) return null;
  Rect? bounds;
  for (final x in [lo.x, hi!.x]) {
    for (final y in [lo.y, hi.y]) {
      for (final z in [lo.z, hi.z]) {
        final p = camera.projectToScreen(Vector3(x, y, z), viewport);
        if (p == null) continue;
        final r = Rect.fromLTWH(p.dx, p.dy, 0, 0);
        bounds = bounds?.expandToInclude(r) ?? r;
      }
    }
  }
  return bounds?.inflate(4);
}
