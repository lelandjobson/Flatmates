# Furniture occupancy and friend traversal

Friends can occupy chair seats, beds, twin beds, bed bases and pillows. Desks continue to use the existing beside-object work destination. The Move tool resolves the furniture under the reticle and selects its first free placement anchor; it does not use the pointer's release position. Small seats have one anchor. Larger surfaces offer additional positions with body clearance between friends.

`lib/room_builder/occupancy.dart` is the geometry and route model. `occupancy_controller.dart` owns reservations, headless stepping and world integration. `friend_simulation.dart` presents those positions with seated/resting poses and interpolated hops. The controller can call `stepOccupancy(seconds)` without a scene or renderer.

## Model metadata

An `OccupancyProfile` contains named horizontal surfaces, each with a polygon (including optional holes), height, default placement point, optional additional anchors, allowed entry edges and posture. `roam: false` restricts occupancy to the authored anchors. `roam: true` adds candidate points inside the bounded region. Entry edge indices refer to the outer polygon ring, never hole boundaries.

The placement point is independent of approach edges: manual placement prefers the placement point, while autonomous arrival chooses a reachable entry and walks from its landing point to the destination. A chair can therefore have a centered seat anchor and a front-only approach without requiring manual placement at its front edge.

Coordinates are relative to the model footprint's center: local X and local Y follow the footprint axes (world X and negative world Z before rotation); height is positive world Y above the object's support frame. Placement translation, quarter turns, free alignment and parent support height are applied when binding a profile to an instance. Only horizontal support frames are currently accepted.

The optional profile `scale` converts all lengths into world units. For example, this platform is authored in centimeters:

```json
{
  "version": 1,
  "scale": 0.01,
  "surfaces": [{
    "id": "platform",
    "region": {
      "outer": [[-20, -35], [20, -35], [20, 35], [-20, 35]],
      "holes": []
    },
    "height": 10,
    "placement": [0, 0],
    "anchors": [[0, 0]],
    "entries": [0, 1, 2, 3],
    "posture": "stand",
    "roam": true
  }]
}
```

This example is exercised by `test/fixtures/occupancy/platform.json`. Canonical saves contain world-unit metadata with the scale already applied. Surface IDs must be unique; anchors must lie inside the region; entry indices must be valid. Runtime clearance can still make an authored anchor unavailable.

Integration points:

- `CraftManifest.occupancy` parses an optional `occupancy` object in a craft manifest.
- `CraftDefinition.occupancy` carries the same profile for catalog definitions. A model importer can pass the manifest's parsed profile into its definition.
- `world.registerOccupancyProfile(entityId, profile)` binds an instance override. A `RoomItem.name` key provides a type-wide override. Instance overrides take priority, followed by type metadata and the built-in profiles.

The importer/registration path is explicit: this feature does not infer usable surfaces from arbitrary mesh bounds. Imported architecture can use the same profile on its placed entity. Physical blockers currently come from the game's furniture parts, architectural wall surfaces and roofs; an importer must also supply matching collision geometry through the existing model representation. Slopes and arbitrary mesh collision are outside this implementation.

## Navigation, capacity and animation

The graph combines existing floor/doorway routes with walk routes on each surface and hop portals across authored boundary edges. Closed room connections cannot be bypassed with furniture hops. Contact points must remain inside surviving support polygons, with clearance from all edges and holes. Routes use full-body furniture/wall/roof clearance, and hop arcs use conservative swept intervals so thin blockers between samples are not skipped.

Default limits are 0.35 units upward, 0.5 downward and 0.45 horizontally. Portals sample three positions per allowed edge and three approach distances; this is a bounded authored navigation system rather than an exhaustive solver for every possible approach. Surface candidates are capped at 2,048.

Friends reserve their destination and the next segment's landing position. Nearby friends retain three-dimensional body separation. A blocked friend waits rather than sharing a single chair anchor. Larger beds allow multiple separated occupants. Destination selection checks the existing room/doorway graph as well as the local surface path.

Happy friends (happiness at least 70 by default) can hop in place or move within their occupied region, with a 3–6 second idle interval. Night and work suppress playful hops. Playful movement never chooses a different furniture owner. Basic seated and resting poses reuse the existing friend mesh; bespoke skeletal animations are not required. Seated friends face local +V (away from the chair back). Resting friends lie face-up with their head toward local −V (the bed headboard). These poses follow the support frame, including free rotation and move previews, rather than turning toward the camera. Standing and travelling friends retain normal facing behavior.

## Editing and persistence

World saves are version 10. Each occupied friend stores a surface owner, surface ID, local point and posture. Versions 1–9 load with their previous floor locations, and the store retains a versioned backup before writing the upgrade. Registered profiles are saved with the world. Live route reservations are rebuilt after loading.

During a hop, the persistent location remains its departure support until landing. Geometry edits cancel the transient route, so saving or interrupting a jump cannot strand the friend in midair. Furniture moves/rotations retain local occupant coordinates and carry the rendered friend with the preview. Candidate transforms are rejected if a rider would collide.

Deletion or support cuts are preflighted on an isolated copy. Affected occupants are relocated to clear surviving floor in their previously reachable room component, with spacing between relocated friends. If no such floor exists, the edit returns an actionable error and leaves the world unchanged. The selected recovery positions are applied in the same undoable world operation. Undo/redo restores occupancy with the rest of the world.

## Devtools and checks

The World tab contains **Friend traversal**, **Hop rise**, **Hop drop**, **Hop gap** and **Happy hopping** controls. The universal Devtools Save persists them. The overlay shows green surface bounds/candidates, yellow placement anchors, blue entry edges/accepted hops, red blocked candidates/arcs, purple reservations and white active segments.

`occupancy_test.dart` exercises assignment arrival, reservations, bounded happy hops, sleep suppression, collision/headroom checks, holes, closed room connections, edit interruption, deletion recovery, rotation, save migration and scaled profiles. `occupancy_view_test.dart` exercises reticle-based chair placement with both touch and mouse and captures the seat/debug overlay. Existing friend, doorway, assignment, movement and settings suites provide regression coverage.
