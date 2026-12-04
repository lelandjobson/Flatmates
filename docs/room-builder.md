# Room builder

The development route `room_builder` (`/room-builder`) is an independent game
prototype on the programs_b branch. Its save lives in application support under
`room-builder/world.json`; protoplane and pipeline saves remain independent.

## Controls

The world reticle stays in the center. Build taps commit their preview on
pointer-up; only Edit installs the double-tap recognizer, avoiding its 300 ms
single-tap wait. Drags and pinches still cancel placement.
Invalid placements hide the preview and show an X reticle. Attempting an invalid
operation briefly pulses the cursor red instead of showing a bottom alert.
Edit feedback appears at the attempted action; reduced motion uses a static
red flash. The embedded blueprint workspace follows the same behavior.
Drag to pan after placing the first room; pinch or scroll to zoom. Upper corners
rotate the isometric camera. Arrows beside the bottom menu cycle through Build
and Edit with directional sliding transitions, preserving each set's selection
and scroll position. The bottom-center icon identifies the active set. The
`devtools` button below the upper-left rotation control opens World and Inventory
tabs; Clear World lives there and restores the original inventory preset.
The World tab also has a Volume snap distance slider (0.25–3 units, default 0.85),
which updates previews live. This dev setting lasts for the current session
and does not create undo entries or save writes.

Build shows two full rows of the catalog, with a partial third row as a
scrolling hint. Up to seven columns fit across; smaller screens show fewer
columns to preserve touch targets of at least 44 pixels. Scroll vertically between
categories and horizontally between items; tap an item to center/select it.
With more than two categories, vertical scrolling wraps in both directions.
The selected row snaps to the top, and its centered item becomes active as it
crosses that slot during scrolling. Each category independently remembers its
horizontal position: scrolling or tapping an item in one row leaves the other
rows in place. Vertical scrolling selects the incoming row's centered item,
including when cycling back around to that category. Tapping a lower row brings it
to the top. Short rows have blank space and finite horizontal ends. Rows of
seven or more items wrap horizontally. Long press an item to open its interactive blueprint, with a growth pulse,
haptic feedback, fade, and world blur. X, Back, or Escape closes the overlay.
Blueprint edits are saved separately and never spend or produce world inventory.

In Edit mode, double tap anywhere in the world to enter **global focus**.
The camera locks at its current position, angle and zoom; all rooms stay visible.
A centered square reticle expands into a glowing viewport border using
`easeInOutCubic` over 300 ms, with its stroke increasing from 2 to 6 pixels.
Leaving focus collapses the border back to the centered reticle over 150 ms.
Reduced motion switches immediately.

While globally focused, the tool reticle follows touch, drag or mouse hover.
Pencil and scissors drags pick a room face at the start of each stroke and snap
to its contextual grid, vertices and boundaries. A later stroke can use another
face without leaving focus. Closed scissors outlines make holes; outlines
ending on the outer boundary remove the smaller enclosed region, previewed in
orange. Trash taps or drags highlight objects; tapping a highlighted object
removes it. Undo/redo covers world changes within the session.

Double tap again, pinch to zoom out, or scroll outward to leave global focus.
Two-finger gestures cancel pending strokes, and the exiting pinch is consumed
so it cannot also move the camera or create a mark. Returning to Build also
leaves global focus. Outside focus, drags pan and pinch/scroll zoom normally.

## World rules

Square rooms and equilateral triangular rooms have 1.5-unit wall lengths and
unit height: 50% larger horizontally, with 2.25× their former floor area.
Architecture and furniture retain their original physical dimensions. The first room establishes the origin. Later rooms share a full face
with any existing room, including the first. Snapping chooses the nearest
non-overlapping attachment across the whole structure, including rotated
square-to-triangle connections. After the first room, snapping is limited to
the configured snap distance between the reticle's ground position and the
candidate center (0.85 world units by default). Beyond that range,
placement becomes invalid immediately and the volume ghost fades away over
100 ms. Valid ghosts fade in over 100 ms; changing snap targets crossfades them.
Fading ghosts cannot be placed, and a committed ghost is removed immediately
so it does not cover the new volume's creation animation. Reduced motion skips
the ghost fade. These transitions reuse cached mesh geometry. Rooms must
not overlap; corner-only or partial-edge contacts do not connect them. Placement
revalidates before spending stock, including rejecting a stale preview whose
space has become occupied or whose supporting room has been removed. Unrelated
placements do not invalidate a preview.

The room graph distinguishes shared-face adjacency from surface support.
Deletion may remove a room only if the remaining rooms stay connected; supported
architecture and furniture are removed with their support and refunded. Doors
and windows cut exterior walls. Removing them restores their own
opening without erasing independently drawn cuts. Full shared edges have no wall
on either room: joined volumes form one open interior. These openings are derived
from adjacency for rendering, picking and tool/attachment validation, including
existing saves. Deleting a neighbor restores the exposed wall and its saved cuts
and drawings. Door/window frames on a shared edge are hidden while the wall is
absent and reappear when it becomes exterior again. Cuts cannot remove an entire face or undermine
an existing attachment. Drawings clip to intact material after a cut.

Rooms stay flat for this iteration. Columns, desks, chairs and beds attach to
floors; pillows also attach to furniture tops. Doors and windows attach to exterior
walls on any room. While placing either, walls stay opaque so the support remains
visible. Otherwise zoom cutaways require an intact wall to obstruct the floor
point under the reticle or furniture inside the room. Aiming outside an empty
room does not hide walls. Rays through existing openings do not count as
obstructions, and back walls stay solid. Orthographic visibility uses parallel
view rays and actual face normals, including diagonal triangle walls. Existing
zoom/proximity easing remains, with an eased threshold at wall edges. These are
presentation changes; shared-edge walls remain absent regardless of the camera.
Each item begins with a saved random quantity from 5 through 10. Placement spends
one; deletion refunds it. The smallest odd square enclosing room bounds, measured in 1.5-unit tiles, sets
the level (1×1, 3×3, 5×5…), with the highest unlocked level retained until clear.

## Implementation

`RoomBuilderController` owns entities, local support frames, face marks,
inventory, blueprint drafts and atomic history commands. Shared-face adjacency
is derived from room footprints. Stable source marks and architectural entities
produce both sides of openings through the existing protoplane room-panel model.
The canonical geometry remains intact when zoom cutaways hide rendered faces.
Roofs are omitted from both previews and placed rooms, keeping interiors
visible. Floors use a slightly darker paper shade than walls, making the
interior easier to distinguish through openings.

`RoomSurfaceShades` builds adjacency from nominal face edges and greedily
assigns four subtle RGB offsets (0, −3, +3, −6), choosing the least-used shade
among already-colored neighbors. This includes neighboring room floors and
wall edges. Assignments are deterministic and stay stable through camera
changes and cuts.

`RoomPaperAtlas` bakes four neutral swatches from the existing white paper asset
once into a shared 520×520 image, including two-pixel gutters. Room panels
reuse the atlas while the renderer clips it to intact faces and multiplies it
by material shade, lighting and animation color. Cuts, zoom and placement
animation do not rebake the texture. Orthographic face visibility and lighting
use the parallel viewing direction, keeping wall sides stable as the camera
pans across their planes. Near-clipped wall polygons retain their atlas
mapping instead of falling back to flat material.

Rejected commands emit transient `OperationEvent` values through the controller's
`operationEvents` stream. `OperationOpcode` distinguishes placement, deletion,
drawing, cutting, and blueprint rejections; `OperationCursor` subscribes and
maps those opcodes to feedback. Reason strings are available to accessibility
without visible toast text. Preview checks are silent. Events never enter saved
state or undo history, and repeated rejections restart the pulse. Successful
room placement emits `volumeCreated` with the room ID: the view fades white
geometry in over 80 ms, then blends it to its material over 500 ms. Loading and
undo/redo do not replay creation; reduced motion skips the animation.

The view reuses SceneView, MapLookCameraController, SceneHitTester, room panel
geometry and polygon operations. Intersections and boundary interval clipping
use the repository's Boost-derived geometry primitives. Global focus pauses camera navigation; each stroke uses its own supporting
face frame without modifying the camera or world coordinates. Saves are isolated,
versioned, queued and atomically renamed; an unreadable save blocks editing so
it cannot be overwritten by a fresh world.

PipelineNodeEditor accepts optional `embedded` chrome and `onChanged` callbacks.
The embedded editor fixes the blueprint and hides routing controls, while its
standalone behavior remains unchanged. Four additional simple blueprints cover
the room shapes, column and pillow; existing craft blueprints supply other items.

## Verification

Controller tests cover mixed polygons, connectivity, support, openings, direct
cuts, drawing over holes, inventory, stale proposals, history and queued saves.
Widget tests cover compact portrait/landscape layouts, selection versus long
press, haptics, overlay persistence, focus, direct drawing/cutting, cursor
feedback, directional control switching, tabbed devtools and creation timing.
Rendering tests verify atlas reuse, hole clipping, material tint, open tops and
stable adjacency shades. Optional
screenshots use `ROOM_SCREENSHOTS` and the existing `PIPELINE_FONT_DIR` defines.

## Placement performance

`test/room_builder/performance_test.dart` measures virtual-clock tap latency,
creation frames, and repeated navigation through 1, 4 and 16 rooms with cuts.
It follows the existing construction benchmarks: host/debug widget CPU timings
are diagnostic comparisons, not phone GPU or frame-rate measurements. Optional
`ROOM_BENCHMARK_OUTPUT` writes JSON. Before/after results are stored under
`docs/benchmarks/room-builder-placement-{before,after}.json`.

The December 2 run removed the 300 ms gesture wait (commit now occurs on
pointer-up). At 16 rooms, navigation median CPU decreased from 9.334 to 5.208 ms
and p95 from 11.278 to 6.475 ms. Creation reused five panel geometries across
32 frames rather than generating 160. At 16 rooms, 30 navigation samples reused
80 panel geometries rather than generating 2,400. Raster/GPU time was not
measured; the renderer still paints each visible face.

The controller caches derived surfaces until a world change or history restore.
`RoomRenderCache` uses weak identity keys for panel geometry and placed objects,
and retains only the latest preview. Camera movement, selection and creation
fades update presentation without repeating polygon clipping or mesh generation.
Cuts, openings, deletion, clear and undo/redo invalidate derived surfaces before
notifying the view. Saves remain queued and atomic.

## Room size migration

Version 2 saves record the room side length (1.5 units by default). Version 1
worlds expand once on load: connected room footprints and face annotations
scale horizontally, while room heights and paper thickness remain unchanged.
Furniture and architecture keep their size and are re-anchored on their resized
supports; nested supports such as pillows on beds move with their parent.
Graph IDs, stock, inventory presets, drafts and unlocked levels are preserved.
The original file is retained as `world.v1.json` before the next atomic save.
Version 2 reloads and undo/redo never apply the migration again.

Unit-coordinate fixtures explicitly use one-unit worlds; room-size tests cover
the default enlarged footprint, all square/triangle attachment combinations,
extra furniture capacity, migration, save round-trips and camera centering.

## GPU room renderer

The room builder now opts into a persistent, depth-tested Flutter Scene backend.
See [renderer setup, diagnostics, and native tests](room-renderer.md). Other
views retain the Canvas painter. A full native rebuild enables the new backend;
room devtools can switch back to Canvas for comparison.
