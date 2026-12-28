import 'package:flatmates/geometry/geometry.dart' show Geometry;
import 'package:flutter_test/flutter_test.dart';
import 'package:vector_math/vector_math_64.dart' show Matrix4;
import 'package:flatmates/room_builder/controller.dart';
import 'package:flatmates/room_builder/model.dart';
import 'package:flatmates/room_builder/mesh_edits.dart';
import 'package:flatmates/room_builder/render_cache.dart';
import 'package:flatmates/room_builder/friend_simulation.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

double surfaceArea(Geometry geometry) =>
    geometry.faces.fold(0.0, (total, face) {
      final a = geometry.vertices[face.first];
      for (var i = 1; i + 1 < face.length; i++) {
        total +=
            (geometry.vertices[face[i]] - a)
                .cross(geometry.vertices[face[i + 1]] - a)
                .length /
            2;
      }
      return total;
    });

void main() {
  test(
    'furniture face cuts change only that face, persist, undo, and move with the craft',
    () {
      final w = RoomBuilderController();
      addTearDown(w.dispose);
      w.place(w.preview(RoomItem.square, const Offset(.75, .75)));
      w.place(
        w.preview(
          RoomItem.desk,
          const Offset(.75, .75),
          support: w.surface(w.volumes.single.id, 'floor'),
        ),
      );
      final desk = w.entities.values.singleWhere(
        (e) => e.item == RoomItem.desk,
      );
      final cache = RoomRenderCache(), edits = RoomMeshEdits();
      final meshes = cache.itemMeshes(desk), mesh = meshes.first;
      final source = mesh.geometry;
      final index = source.faces.indexWhere((face) {
        final points = face.map((i) => source.vertices[i]).toList();
        return (points[0].y - .352).abs() < .03 &&
            points.every((p) => (p.y - points[0].y).abs() < 1e-6);
      });
      expect(index, greaterThanOrEqualTo(0));
      final surface = edits.surface(mesh, index)!;
      final bounds = surface.frame.region.bounds;
      final cut = rectangle(
        bounds.width * .2,
        bounds.height * .2,
        origin: bounds.topLeft + Offset(bounds.width * .3, bounds.height * .3),
      ).outer;
      expect(
        w.draw(
          desk.id,
          surface.key,
          [...cut, cut.first],
          cut: true,
          meshSurface: surface,
          meshFrame: transformEditFrame(
            surface.frame,
            Matrix4.inverted(editAnchor(w, desk.id, mesh)),
          ),
        ),
        isNull,
      );
      edits.apply(w, meshes);
      expect(mesh.geometry, isNot(same(source)));
      final updated = mesh.geometry;
      final remaining = edits.refreshSurface(w, surface, mesh);
      expect(
        remaining.regions.fold(0.0, (a, r) => a + r.area),
        closeTo(surface.frame.region.area * .96, 1e-7),
      );
      edits.apply(w, meshes);
      expect(mesh.geometry, same(updated));
      w.history(false);
      edits.apply(w, meshes);
      expect(mesh.geometry, same(source));
      w.history(true);
      final loaded = RoomBuilderController.fromJson(w.toJson());
      addTearDown(loaded.dispose);
      final loadedMesh = cache.itemMeshes(loaded.entities[desk.id]!).first;
      edits.apply(loaded, [loadedMesh]);
      expect(loadedMesh.geometry.faces.length, updated.faces.length);
      final proposal = loaded.previewMove(
        desk.id,
        const Offset(1, .9),
        support: loaded.surface(loaded.volumes.single.id, 'floor'),
        snap: false,
      );
      expect(loaded.moveFurniture(desk.id, proposal), isNull);
      final moved = cache.itemMeshes(loaded.entities[desk.id]!).first;
      edits.apply(loaded, [moved]);
      expect(moved.geometry.faces.length, updated.faces.length);
      expect(
        loaded.moveFurniture(
          desk.id,
          loaded.previewMove(
            desk.id,
            const Offset(1, .9),
            support: loaded.surface(loaded.volumes.single.id, 'floor'),
            snap: false,
            alignment: .37,
          ),
        ),
        isNull,
      );
      final rotated = cache.itemMeshes(loaded.entities[desk.id]!).first;
      edits.apply(loaded, [rotated]);
      expect(
        surfaceArea(rotated.geometry),
        closeTo(surfaceArea(updated), 1e-7),
      );

      expect(loaded.marks.single.meshFrame, isNotNull);
    },
  );
  test(
    'friend surface cuts survive pose changes and undo without modifying shared geometry',
    () {
      final w = RoomBuilderController();
      addTearDown(w.dispose);
      w.place(w.preview(RoomItem.square, const Offset(.75, .75)));
      final simulation = RoomFriendSimulation()..sync(w);
      addTearDown(simulation.dispose);
      final mesh = simulation.actors.values.first.body;
      final source = mesh.geometry;
      final edits = RoomMeshEdits();
      final surfaces = [
        for (var i = 0; i < source.faces.length; i++) edits.surface(mesh, i)!,
      ]..sort((a, b) => b.frame.region.area.compareTo(a.frame.region.area));
      final surface = surfaces.first;
      final center =
          surface.frame.region.outer.reduce((a, b) => a + b) /
          surface.frame.region.outer.length.toDouble();
      final cut = surface.frame.region.outer
          .map((p) => center + (p - center) * .3)
          .toList();
      expect(
        w.draw(
          surface.owner,
          surface.key,
          [...cut, cut.first],
          cut: true,
          meshSurface: surface,
          meshFrame: transformEditFrame(
            surface.frame,
            Matrix4.inverted(editAnchor(w, surface.owner, mesh)),
          ),
        ),
        isNull,
      );
      edits.apply(w, [mesh]);
      final edited = mesh.geometry;
      expect(edited, isNot(same(source)));
      expect(
        edits
            .refreshSurface(w, surface, mesh)
            .regions
            .fold(0.0, (a, r) => a + r.area),
        closeTo(surface.frame.region.area * .91, 1e-7),
      );
      mesh.setPosition(mesh.position + Vector3(.6, .1, .2));
      mesh.setRotation(Vector3(.2, .7, .1));
      edits.apply(w, [mesh]);
      expect(mesh.geometry, same(edited));
      final loaded = RoomBuilderController.fromJson(w.toJson());
      addTearDown(loaded.dispose);
      final next = RoomFriendSimulation()..sync(loaded);
      addTearDown(next.dispose);
      final restored = next.actors.values.first.body;
      edits.apply(loaded, [restored]);
      expect(restored.geometry.faces.length, edited.faces.length);
      w.history(false);
      edits.apply(w, [mesh]);
      expect(mesh.geometry, same(source));
    },
  );
}
