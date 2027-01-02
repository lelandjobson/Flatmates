# Room builder

The current paper economy and shared-area crafting rules are documented in
[Paper crafting](paper-crafting.md). Saved worlds upgrade to version 9; the older
friend-pipeline sections below describe the retained sandbox/legacy system.

The development route `room_builder` (`/room-builder`) is an independent game
prototype on the programs_b branch. Its save lives in application support under
`room-builder/world.json`; protoplane and pipeline saves remain independent.

## Devtools settings

The header **Save** button commits settings from every Devtools tab together to
`room-builder/devtools.json` in application support. This writable JSON file
survives hot reloads, hot restarts, and app restarts; it is separate from world
geometry and construction history. A pending file is flushed and renamed only
after the write succeeds. Save errors leave the button available to retry.

The snapshot includes placement and visibility controls, occupancy size, shake
sensitivity, every cut-effect duration, all UI theme styles, crafting balance,
renderer selection, all retro effects, sun and blob shadows, and every edge
category's style. Startup restores it after loading the world. Missing settings
retain defaults; invalid numeric values are ignored or bounded. Saving from a
world without a Crafting tab preserves its previously committed values.
Inventory and renderer diagnostics are read-only; named world saves and loading
or clearing a world remain separate actions.

**God mode**, beside **Load demo**, replenishes building supplies, every catalog
craft, and every paper color to at least 999 after edits. It unlocks the craft
catalog and expands personal inventory with 999-item stacks and additional rows.
Existing colored/custom items are preserved. Turning it off stops replenishment
without removing granted items. The switch is included in Devtools Save and world
saves, and is independent of gameplay undo/redo.

## Controls

The world reticle stays in the center. Build taps commit their preview on
pointer-up; only Scissors installs the double-tap recognizer, avoiding its 300 ms
single-tap wait. Drags and pinches still cancel placement.
Invalid placements hide the preview and show an X reticle. Attempting an invalid
operation briefly pulses the cursor red instead of showing a bottom alert.
Edit feedback appears at the attempted action; reduced motion uses a static
red flash. The embedded blueprint workspace follows the same behavior.
Drag to pan after placing the first room; pinch or scroll to zoom. Twist two
fingers to spin the map in 90° increments; the rotation buttons are hidden.
A clockwise screen twist (left finger up, right finger down) spins the map
clockwise. The camera orbits the other way, preserving the map center and zoom.
The gesture compares angular change with logarithmic finger-distance change,
requires 1.5× directional dominance, and locks to pinch or twist until release.
A twist triggers once at 9°; pinches begin after roughly 8% distance change.
Finger/thumb travel directions 70–110° apart also qualify as a twist when the
line between the contacts rotates. Either finger may stay still (within 2 logical
pixels) while the other moves within ±20° of perpendicular to their starting line.
Touch updates are evaluated together once per frame, with pending movement
flushed on release, so event ordering cannot prematurely lock a pinch.
Finger pairs closer than 40 logical pixels and input with three or more fingers
cannot trigger a turn. Raw touch positions detect twists even when the midpoint
and distance stay fixed; trackpad rotation uses the same intent classifier.
Isolation retains its existing pinch/pan behavior, without map turns. Orthographic zoom changes magnification while the
physical eye stays at least eight units from its target, outside the one-unit
walls. The zoom range remains 0.6–30; panning uses the projection scale rather
than physical eye distance, so close zoom does not clip through walls or jump
when panning. CPU rendering, GPU rendering and picking share that camera pose. A persistent centered row of bottom icons switches
between Selection (Properties), Build, Inventory, and Statistics from left to right,
preserving each set's selection and scroll position. Build is active when a world starts. Store opens from its left-side tab as an inset page over the blurred
world; crafting areas keep their right-side tabs. All three panels are inset on
every edge with rounded corners. Panels cover opposite-side
tabs, which stay behind the blur/dismiss barrier. Blur and sliding run together
from the first animation frame. Panels have no X: their active tab dismisses them,
as do the exposed background and Escape/Back. Store and library content use the
full panel width beneath the floating tab, so cover flow stays centered and
reaches the outer edge. Store uses a dark purple gradient; library uses dark
green, with matching purple and green tabs. Closed crafting tabs keep their
workspace colors; the remembered workspace only highlights while open. Neither
Store nor Library has a top title. While reading, the library tab is hidden and a
55% black scrim dims the fan. Tapping outside the book (including the exposed
world strip) or pressing Escape closes the book first. Book hit testing accounts
for zoom and pan, so page interactions still work. The last browsed paper and its
collection, and the last browsed book, restore when reopening. These selections
are saved with world UI preferences, outside gameplay undo; restoring a library
selection does not open the book automatically. Toolbar panels slide
horizontally in icon order over 240 ms: later icons enter
from the right and earlier icons from the left. Opening and closing slide vertically;
reduced motion switches immediately. Rapid taps settle on the latest choice. Tapping the active icon closes its panel. With no toolset open, the
world supports panning, zooming, and rotation without placement or editing. The
`devtools` text control in the top-left safe corner opens the settings tabs; Clear World lives in
World and restores the original inventory preset.

The game viewport fills the screen, including behind the safe-area UI. Opening,
closing, scrolling, or switching toolbar menus never resizes the viewport or
changes the camera projection. Submenus retain their containers, padding, and hit
regions but draw no panel fill, stroke, bevel, or shadow. Devtools floats without panel decoration. The day counter and advance control
share the rounded top status panel with level and room extent. Sun and moon icons identify daytime and home/sleep; accessible labels identify
the active period. On narrow screens the status panel sits below
the corner devtools control to avoid overlap. Their text and standalone icons
use a tight dark halo and subtle downward shadow for separation from the scene;
control tiles keep their own surfaces. Other status capsules and the main toolbar
retain their backgrounds. Short screens scroll menu
contents while the toolbar stays reachable. Inventory cards avoid the HUD bands,
using compact inventory badges where a full card cannot fit. Statistics labels
stay anchored to their rooms without hiding near the HUD or other labels.

Devtools → UI theme independently styles Build, Edit, Properties, Crafting,
Inventory, Statistics, Shop/dialogs, the main toolbar, status capsules, and floating
cards. Each has color, opacity, corner radius, padding, bevel, shadow, a live
preview, and reset. Preferences autosave with the world, travel with saved-world
snapshots, and are independent of construction undo/redo. Older saves use the
default dark blue-gray panels. Submenu surface settings are retained for future
use but decoration is disabled; padding and corner clipping still apply.
Friend waypoints are hidden by default. Devtools → World → Friend waypoints
re-enables offscreen friend markers; **Save** retains this preference.
The World tab also has a Volume snap distance slider (0.25–3 units, default 0.85),
which updates previews live. This setting updates live without creating undo entries; **Save** retains it.

Build shows all available items in one horizontal row, with the selected item
name above it. It contains building materials only. Move, Rotate and Delete are circular floating actions around selected furniture
in Select: move above, rotation to the right, delete below. Furniture/craft actions use a
fixed 56 px radius around the projected center, independent of object size or
zoom; the group shifts inward near screen edges to keep every button reachable. Friends retain Move; the separate
Edit toolbar and selection-category filters are removed.
Tap an item to center/select it or swipe horizontally through the
catalog. The visible column count is the largest odd number that fits at least
44 pixels per item, capped at seven. Short rows have finite ends; longer rows wrap.
The previous vertically scrolling category design remains available through
`RoomCatalog(singleRow: false)` for reuse; Room Builder uses `singleRow: true`.
Long press an item to open its interactive blueprint, with a growth pulse,
haptic feedback, fade, and world blur. X, Back, or Escape closes the overlay.
Blueprint edits are saved separately and never spend or produce world inventory.

In Select, the center reticle highlights geometric entities on desktop and touch
with a warm yellow material glow, without a bounding-box outline. Furniture,
friends, partition walls, and individual built-room walls and floors are eligible;
whole rooms are only targets for friend-home assignment. Tapping selects and
centers the entity under the reticle. Double-tapping enters **isolation** for
that same reticle target on both desktop and touch, exposing an
icon-only Cut tool above the main toolbar and an exit X in the safe top-left
corner. Devtools sits beside the X while focused. Transform tools do
not appear in isolation; ordinary movement stays available outside it.
Close-up Select previews the tool-dot grid on the actual wall, floor, or furniture
face under the reticle, using the same visible-mesh pick as isolation. The preview
hides beyond a 6-unit preview range; an isolated face retains its grid
at every zoom. Movement, friend cards/planning, and location assignments suppress
these editing guides.

Isolation keeps that exact architectural surface, including all remaining
fragments, or all meshes of the selected furniture/friend. Other walls, floors, furniture, and friends fade to 15% opacity and
pass clicks through; ink, dots, and cut feedback remain on the key surface.
Graph/friend overlays stay hidden and background objects do not cast shadows.
Devtools → World provides **Focus background opacity** and **Focus background
saturation**, each from 0–100%. Defaults are 15% opacity and 100% saturation.
These controls update live, independently of nearby-object fading, and are included in **Save**.
Even at 100% opacity the background cannot intercept edits or focus picking;
0% opacity restores complete isolation and 0% saturation makes it grayscale.
The key surface keeps its original color and full opacity. Background meshes
retain their renderer resources; GPU saturation is a material parameter applied
to texture, vertex and edge colors, without geometry uploads. Canvas applies a
matching color filter. Friend animation pauses while focused. Exiting
restores the scene. Tapping another face on the isolated object changes the editing plane.
A centered square reticle expands into a glowing viewport border using
`easeInOutCubic` over 300 ms, with its stroke increasing from 2 to 6 pixels.
Leaving focus collapses the border back to the centered reticle over 150 ms.
The same expansion remains visible for every focused target, including collected
friends showing their plans. Reduced motion switches immediately.

While globally focused, the expanded reticle stays fixed at the viewport border.
A separate circular operation cursor replaces the hand while cutting. It follows
the mouse, or the active touch, without moving the expanded focus border. It hides
when the pointer leaves the world, a touch ends, or a two-finger gesture begins. Drags that begin on material (including boundary-dot capture areas) cut on the
chosen face and connect its visible
grid dots, vertices and grid/boundary intersections. The plane remains pinned
for the duration of the stroke. A dot captures the pointer only within a small screen-space
radius, with gaps between neighboring capture areas to suppress jitter. Straight
runs collapse to their endpoints and retracing removes the trailing path. Cuts
reject crossing segments and stop accepting points once the outline closes.
Whole grids fade in and out over 200 ms, including their corner markers. When
the reticle changes faces, the departing grid fades on its original surface while
the incoming grid appears on the new surface. Both Canvas and GPU keep outgoing
guides alive until fully transparent; GPU fade ticks update material coverage
without rebuilding geometry. Reversals resume from current opacity.
Zoom-driven grid subdivisions also fade added or removed dots over 200 ms in both
renderers. Spacing also adapts to the focused face’s short dimension, targeting
four subdivisions (within the existing 1/64-unit minimum) so small furniture
faces retain interior tool targets instead of only boundary dots. Display and
cut snapping share this same power-of-two spacing. Shared coarse dots stay fully visible; reversing a zoom transition
continues from its current opacity. Snapping uses the current resolution, while
reduced motion changes the visual grid immediately. Cutting away material clears
obsolete dots immediately, without fading stale targets over the new hole.
The dot targets and camera pose stay fixed for the duration of a stroke. Dots, ink, stroke and cut previews
sit just outside the camera-facing side of the rendered wall slab. Drawing picks
that visible surface and snaps on the same plane as the dots, so both sides are
editable without the wall covering its own guides. Marks use the same canonical
wall coordinates from either side. Closed scissors outlines make holes; outlines
ending on the outer boundary remove the smaller enclosed region. Cut lines,
boundary vertices, the translucent region preview, and the active Cut icon use
bright yellow (`#FFEB3B`) in both renderers.

Trash previews the craft or architectural object under the mouse cursor on desktop
or under the central reticle on touch devices. Its material turns red with an edge
halo. One tap removes that previewed target; there is no focus-mode prerequisite
or second confirmation tap. Camera pan and zoom remain available. Moving the
cursor out of the world or switching tools clears the highlight. Existing room
connectivity, work-area, and inventory checks still apply, with an actionable
error if removal is blocked. Edit target filters and undo/redo buttons are hidden;
the existing controller history remains available internally.


Single-finger drags starting in negative space pan the camera. Two-finger
pinches cancel pending strokes, pan and zoom without leaving isolation; scroll
also zooms. Exit, Escape, Back, background double-tap, or choosing another main
tool leaves isolation. A cut never changes the camera pose when released.

Furniture and friend cuts use the same region subtraction as architecture.
Their face frames are saved relative to the owner, so cuts survive save/load,
undo/redo, movement and rotation. Edited mesh faces are triangulated around holes;
reselecting a triangle restores the original face's editing plane, allowing
subsequent cuts across triangulation edges. Only coplanar material is removed.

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
architecture and furniture are removed with their support and refunded. Window
pieces cut exterior walls. Removing a window restores its own opening without
erasing independently drawn cuts. Doorways are floor-level wall cuts. Full shared edges have no wall
on either room: joined volumes form one open interior. These openings are derived
from adjacency for rendering, picking and tool/attachment validation, including
existing saves. Deleting a neighbor restores the exposed wall and its saved cuts
and drawings. Window frames on a shared edge are hidden while the wall is
absent and reappear when it becomes exterior again. Cuts cannot remove an entire face or undermine
an existing attachment. Drawings clip to intact material after a cut.

**Wall alignment** in Devtools → World is enabled by default. When a placement
reticle hits a visible, solid wall face, new or moved furniture aligns with that
wall and rests flush at its base. Friends land at the same vertical projection
with their navigation clearance. Internal walls prefer the camera-facing floor;
blocked placement stays invalid instead of switching sides to bypass obstacles.
Wall openings and deliberately hidden faces do not attract placement. Disabling
alignment immediately restores the ordinary support-plane projection, including
while carrying an item. Preview and commit use the same target; cancellation
and undo retain their existing behavior.

Rooms stay flat for this iteration. Columns, desks, chairs and beds attach to
floors; pillows also attach to furniture tops. Windows attach to exterior walls
or partitions. Devtools → World has **Fade nearby objects**, enabled by default.
Walls and furniture fade linearly from 5% at zero distance to 100% at 1.5 volume
widths, measured from the virtual zoom eye to the nearest object surface. This
keeps fading tied to zoom even though the physical orthographic eye stays back.
Floors remain solid placement surfaces. Faded objects pass ordinary placement,
selection and trash clicks through; Properties, Move, and Trash keep nearby
furniture opaque and pickable at every zoom level. Trash still respects explicit
shake hiding. Scissors bypass proximity and
manual hiding for all objects outside their isolated focus, independently of
this toggle; switching tools restores the other tool's visibility policy.
Attached objects inherit their support's fade outside tools that keep them opaque. This setting is included in the Devtools save and does not change construction history.
Disabling it restores proximity-faded objects; shake-hidden objects keep their
independent visibility state.
In Edit's Trash tool, a back-and-forth pan hides the wall or furniture under the center reticle at the
start of that gesture. The default requires at least 500 ms of continuous motion,
total travel of 20% of viewport width, and two prominent reversals (three legs).
Travel is measured along the oscillation axis, so vertical and diagonal shakes
work too. A reversal must cover 10% of the total travel threshold; tiny jitter
cannot accumulate toward a shake. Net displacement must be at most half the
travel. A 200 ms pause, a turn around a corner, or exceeding the detection window
(the larger of one second or twice the minimum duration) resets detection.
Devtools → World exposes **Shake travel** (5–50% width; lower is more sensitive)
and **Shake duration** (250–1500 ms). Changes apply to the next gesture and are included in the Devtools save, outside construction history. One
gesture hides one target, fading it out over 200 ms. Ordinary pans, pinches,
rotation, Crafting, Scissors, and focused editing never trigger a shake. Hidden walls also
hide their window frames; hidden furniture hides its supported items and shadows.
Zooming out 15% from the closest distance reached since hiding restores the
objects over 200 ms. An outward zoom at the maximum zoom distance also restores
them. Reduced motion switches visibility immediately. This state is local to the
view: it never deletes geometry, changes navigation, spends inventory or enters
save/history. Leaving Edit clears shake hiding; Build continues to use the
default-on zoom-distance fade. Properties and closed toolsets ignore shakes. Hidden geometry is excluded from picking and editing until restored.
Shared-edge walls remain absent because of structure geometry, independently of
this presentation state.

## Implementation

`RoomBuilderController` owns entities, local support frames, face marks,
inventory, blueprint drafts and atomic history commands. Shared-face adjacency
is derived from room footprints. Stable source marks and architectural entities
produce both sides of openings through the existing protoplane room-panel model.
The canonical geometry remains intact when camera shakes hide rendered faces.
Roofs are omitted from both previews and placed rooms, keeping interiors
visible. Floors use a slightly darker paper shade than walls, making the
interior easier to distinguish through openings.

All walls share one base material color and all floors share another. There
are no per-room or per-face color offsets; lighting supplies directional shade.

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
maps those opcodes to cursor feedback. Rejection reasons also appear as red,
shadowed text above the active toolbar for three seconds. Preview checks are silent. Events never enter saved
state or undo history, and repeated rejections restart the pulse. Successful
placement emits `entityPlaced` with the placed entity ID, including partition walls,
furniture, every room shape, bare floors, and floor-to-room upgrades. The view
triggers one light haptic impact, fades white geometry in over 80 ms, then blends
it to its original material colors over 500 ms. Catalog taps and inventory drops
share this path. Loading, rejected placements, and undo/redo do not replay creation;
reduced motion skips the animation while preserving the haptic response.

The view reuses SceneView, MapLookCameraController, SceneHitTester, room panel
geometry and polygon operations. Intersections and boundary interval clipping
use the repository's Boost-derived geometry primitives. Isolated cuts pause camera motion only while drawing; each stroke uses its pinned supporting
face frame without modifying the camera or world coordinates. Saves are isolated,
versioned, queued and atomically renamed; an unreadable save blocks editing so
it cannot be overwritten by a fresh world.

Devtools has a separate **Saved worlds** tab. **Save new** captures the complete
current world under a unique name; **Update save** explicitly replaces the
selected entry. The **Load world** dropdown lists saved worlds newest first and
loads the selected snapshot. Named saves live in `room-builder/saved-worlds/`
and remain independent of `world.json` autosave. Rooms, furniture and attachments,
wall edits, friends and positions, home assignments, schedules, inventory,
production progress, day/phase and blueprint drafts use the existing world
serialization. Camera focus, selection, animations and undo/redo history reset
when loading; session Dev Tools tuning is retained. Failed or unreadable loads
leave the active world intact. Expanded demo inventories also round-trip.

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
Version 2 and 3 reloads and undo/redo never apply the size migration again.

Unit-coordinate fixtures explicitly use one-unit worlds; room-size tests cover
the default enlarged footprint, all square/triangle attachment combinations,
extra furniture capacity, migration, save round-trips and camera centering.

## GPU room renderer

The room builder now opts into a persistent, depth-tested Flutter Scene backend.
See [renderer setup, diagnostics, and native tests](room-renderer.md). Other
views retain the Canvas painter. A full native rebuild enables the new backend;
room devtools can switch back to Canvas for comparison.

### Partition walls

Architecture includes a partition wall that snaps to the nearest shared room edge within the volume snap tolerance. It fills the whole edge at the room's height, including diagonal triangle edges. Existing exterior walls cannot be doubled. Partitions use the wall paper atlas and support windows and face drawing/cutting, including floor-level doorway cuts. Their support edge, inventory, dependent attachments, and edits participate in saves, deletion, and undo/redo. Removing the neighboring room retains the partition without rendering a duplicate exterior wall. Older saves receive eight partitions without changing other stock. Long press opens a simple rectangular partition blueprint.

The room camera near plane is 0.0001 world units, reducing close-camera wall clipping.

### Placement guides and actions

Non-volume previews retain a footprint when placement fails: a pale green outline marks valid support and a red outline marks invalid support or overlap. The guide follows the supporting plane across holes and just beyond an edge; unsupported furniture falls back to the ground plane. Valid items keep their hologram. Room volumes retain their X-only rejection behavior. The footprint is a single green/red line on the support plane, depth-tested underneath the hologram with either renderer. The action buttons stay at display resolution.

`RoomItem.placementActions` declares the available commands. Rotatable furniture
has a 48-pixel action beside the footprint that opens the rotation handle and
angle readout. Dragging the handle adjusts the angle continuously; panning moves
the reticle placement, a world tap places it, and X or Escape cancels rotation.
The handle has a 48-pixel hit target, a contrasting fill and shadow, and no
circular guide strokes. Floating labels use the shared dark halo. Placed entities
save `quarterTurns` and `alignment`, defaulting to zero in older saves. The same
orientation drives support containment, collision, rendered details, preview
caching, and history. Tapping the rotation action does not place an item.

### Furniture across joined rooms

Floor placement checks the union of coplanar room floor fragments, allowing a single footprint to cross any number of open seams. Floor holes and exterior gaps remain unsupported. Overlap mapping is independent of a single room's bounds, so neighboring-room furniture cannot be missed. Intact wall material (including partition thickness and the item's occupied height) blocks a footprint, while sufficiently large wall openings remain usable. Partition placement also rejects existing intersecting furniture.

The saved support ID remains an anchor; `supportingRooms` derives the additional floor dependencies from the footprint. Cutting either supporting floor is rejected beneath an item. Removing either supporting room follows the existing dependent-deletion/refund behavior, including objects resting on that item. Undo and save/load preserve this behavior without a save-format migration.

### Wall aiming, contact, and reveal distance

Aiming a floor item at a visible wall drops its preview to the wall base, aligns it with the wall tangent, and positions it flush against the physical wall face. Internal walls prefer the side nearest the camera; exterior walls fall back to the side with floor support. Faded walls stop capturing floor-item placement, so the floor beyond remains reachable. Rotating cycles quarter turns relative to the wall alignment. Entity saves include optional `alignment` radians; older saves default to zero. Exact placement is revalidated without re-rounding its snapped center.

Nearby parallel furniture/wall edges attract within 0.065 units, subject to the full support and overlap checks. Boundary contact is allowed; actual positive-area overlap remains invalid.

The old Wall fade distance setting has been removed. Camera shakes control temporary disappearance for exterior walls and partitions; the separate default-on nearby fade maps their opacity with zoom distance.

### Volume, room, and object graphs

`VolumeGraph` stores volume nodes, full shared-face links, adjacency sets, and a spatial index. `RoomGraph` computes connected components after removing partition-blocked links. A doorway cut in a partition does not merge the logical rooms; the partition still describes their boundary. Alternate open paths can keep volumes in the same room. Room IDs use the oldest surviving volume in each component; adjacent rooms receive slightly different, deterministic floor tints. `world.volumes` is the tile collection; the legacy `world.rooms` getter still means volume entities for compatibility, while `world.roomGraph.rooms` contains the derived logical rooms.

`ObjectGraph` has directed child-to-support edges (including every supporting floor of a spanning item), room memberships, and undirected proximity edges. Proximity uses exact planar footprint distance up to 0.35 units, a vertical gap limit of 0.35 units, shared room membership, and partition obstruction checks. Windows can connect to nearby objects on either side of their supporting partition; unrelated furniture cannot gain a proximity link through that partition. Doorway traversal is represented separately by `DoorwayGraph`. Relationships describe proximity, not semantic furniture compatibility or pathfinding.

Volume-edge matching, floor membership lookup, object candidates, and partition obstruction candidates use spatial buckets with exact geometric checks afterward. Volume topology only rebuilds on volume changes; room components only rebuild on volume/partition changes. Object relationships rebuild lazily after world edits. Undo, load, and clear invalidate the appropriate snapshots. Camera movement, zoom, drawing the graph, and display switches reuse these snapshots. The graph overlay projects all endpoints with one camera matrix per frame and culls offscreen strokes.

Devtools → World has independent **Room colors** and **Graph display** switches, both on by default and included in the Devtools save. Amber links show open volume adjacency; closed walls have no traversable link; teal doorway links pass through each individual opening; teal links also show nearby objects; faint dotted lines show support relationships. The overlay is diagnostic, visible through geometry, and never intercepts gestures. Devtools distinguishes volume count from logical room count.

A host widget-test debug run with 256 volumes and 512 objects tested 494 proximity candidates instead of 130,816 all-pairs combinations, rebuilding all three graphs in approximately 22.5 ms. This is an edit-time CPU measurement, not a mobile frame-rate claim. See `docs/benchmarks/room-graphs-host.json` for that run.


### Doorways cut into walls

The Door architecture piece is absent from Build and Inventory. Use the existing
scissors tool to cut a contour down to the wall's bottom edge. A passage needs an
uninterrupted upright opening at least **0.24 units wide × 0.25 units high**.
These limits use the standard friend envelope: 0.10 radius, 0.02 lateral clearance
on each side, and headroom for the 0.20-high body, floor lift and walking hop.
Two 0.125-grid intervals therefore make a traversable opening in each dimension.
The
wall and floor share the renderer's 0.002-unit lift; detection uses that actual
floor threshold. Windows, low gaps, narrow slots and thin necks do not qualify.
Open strokes can start and finish on the original face boundary or on an
existing hole edge; they remove the smaller piece that is fully detached. This
allows floor-to-floor door notches and widening a doorway or window without
manually closing the contour. Straight edge-to-edge cuts are valid too. Unfinished
strokes never extend beyond the drawn segments. Snapping and both renderers use
the remaining material’s boundaries, including off-grid hole corners.
Overlapping cuts can combine into one opening. Irregular outlines are checked
against the remaining solid wall over the entire clearance height, rather than
using a cut's bounding box. Disconnected gaps do not add their widths together.

`DoorwayGraph` derives passages from the rendered wall regions after all cuts.
An internal passage also needs uninterrupted floor across its threshold and
approach strips on both sides. Doorways connect logical rooms without merging
room IDs or floor colors. The graph overlay shows these volume connections in
teal. Exterior openings never create walkable ground outside the house.

Navigation combines the connected rooms' floors and blocks solid sections of
all physical walls, including walls next to bare floor. Adjacent floor areas
without a dividing wall remain open. Each doorway is retained as a separate
passage, including multiple openings between the same pair of rooms. Existing
body/furniture clearance checks remain in place. Furniture
can block a doorway even while the opening exists. At most two exact approach
points per doorway connect to neighboring grid cells; every approach and crossing
segment must satisfy the same body clearance. This keeps minimum-width openings
walkable between navigation grid lines without increasing grid density everywhere.
Floor cuts, construction,
undo/redo and loading invalidate the relevant navigation snapshot; camera motion
and pencil strokes reuse it. All rooms in a connected component share one cached
walking graph. Routes use A* with Euclidean costs for diagonal steps and doorway
bridges; precomputed components reject unreachable destinations immediately.
Activities can choose nodes across these connections,
but destination points must still belong to their intended room or furniture.

Version 4 saves replace old placed Door entities with equivalent wall-cut marks,
preserving their holes without a frame. Retired door stock is refunded internally;
its enum/save key remains only for compatibility and legacy fixtures. Versions
1–3 are backed up as `world.v1.json`, `world.v2.json`, or `world.v3.json` before the
upgraded world is saved. Repeated loading does not duplicate the converted cuts.

### Collectible friends and Properties

The **Properties / Select** control set targets geometric entities with no
category filters. Desktop and touch hover both use the center reticle; moving the mouse does not change the prospective target.
A warm yellow material glow identifies the hovered object, without a bounding-box
border or floating name. Hovering shows no identifying text; names and details
appear in the bottom Properties UI only after explicit selection. A world tap selects and follows
the entity under the center reticle, regardless of cursor or touch position.
Dragging releases tracking and pans; when the reticle has no target, tapping
empty space immediately starts panning to that horizontal-plane location, without
waiting for the double-tap timeout. Pinning an entity still waits for that window
so recentering cannot displace the intended double-tap focus target.
Hovered friends instead receive a solid 3.5-logical-pixel silhouette stroke in the
same highlight color,
without a shadow, material glow or selection flash. The native-resolution overlay
works with both scene renderers. It projects only the hovered
body, caches the projected shape until its geometry, transform, camera or viewport
changes, and clips out internal edges without blurring or uploading GPU geometry.
Double-tap in the world to isolate the entity under the center reticle for cutting.
Desktop focus uses the same aim point as touch. Once focused, double-tapping
outside the focused object uses the actual pointer/touch location and exits;
double-tapping the object keeps focus. The top-left X clears pending tap state,
so entering and dismissing focus continues to work afterward. World drags pan
outside isolation. Select has no friends-list button; friends remain selectable
directly in the world.

Select honors zoom/proximity hiding of architecture. Walls remain selectable
until their proximity opacity drops below 60%; closer in, selection passes through
them to furniture and friends. Interior objects and the object currently being
moved stay opaque; friends' contours follow body opacity and visibility.

Explicit selection from controls such as the friend roster can still pin and
follow a target. Non-friend targets flash to the highlight color and back over 200 ms (100 ms in,
100 ms out), retaining its original material. Reduced motion skips the flash.
The camera eases to the selected object's full 3D center and follows moving
friends; zoom and orbit retain tracking. Panning, the close button, or leaving
Properties releases following.

Hovered and explicitly selected furniture share an icon-only action menu centered
on the entity's projected world center: Move at 12 o’clock, Rotate at 3 o’clock,
and Delete at 6 o’clock. Buttons stay 44 logical pixels wide on a fixed 56-pixel
radius. The menu follows the entity during camera movement, without scaling or
sliding its buttons within the object's projected bounds. On short screens the
properties panel leaves clearance near the usual hover area. Friends use the
same fixed Move offset relative to their own center, alongside
their thought bubble at 1:30. `RoomFriendThought.caretAlignment` attaches its caret to any edge or corner;
the hover bubble uses the lower-left corner to point back toward the friend.
Tapping a collected friend under the reticle opens its card; it no longer toggles
thoughts/actions or enters the old isolated planning view.
Moving the cursor from the world to that menu does not change the reticle target. Tapping Move picks up
the target: pan/zoom to position its preview, then tap anywhere in the world to
place it at the reticle-controlled preview. The confirmation tap location does
not change the destination. Action controls disappear while moving; there are
no checkmark or cancel buttons. Dragging the Move action itself instead carries
the target under the pointer and places it on release. Friends lift smoothly from
their original screen position to center on the finger over 160 ms, then follow
the finger directly. Reduced motion skips this lift animation. The reticle shrinks
to a point over 180 ms during pickup and returns afterward. Gesture cancellation
or Escape restores the original placement; switching
selection tools cancels pickup. All previews leave saved state unchanged until a
valid drop. Dropping or canceling restores selection. Delete
acts on the selected entity and uses the existing dependency, inventory, and occupied
work-area checks; a rejection keeps the selection and shows the error. Collected
friends offer Move only, and fixed architectural pieces cannot be moved.
Devtools → UI theme → 3D action buttons controls the shared light background,
dark icon color, opacity, radius, padding, edge, and shadow style for selection
and placement actions. **Selection highlight** in the same editor controls the
shared hover/selection color for object tint, selection flashes, and friend
silhouettes in both renderers. These settings persist with the world.

Following uses cached bounds and camera/projection updates, retaining scene
meshes and geometry. Ordinary picking includes individual wall/floor surfaces,
furniture, and friends, and excludes whole volumes and logical rooms.
**Assign** pauses following and targets
logical rooms while preserving the selected friend. Tapping confirms the room
under the reticle and moves the friend to its nearest free safe location.
Cancel preserves its assignment; either completion or cancel resumes following.

The roster includes discovered, collected, and unassigned friends. Tapping a
roster entry or an offscreen waypoint pans to it without changing camera angle
or zoom; an unassigned collected friend enters room assignment directly.
Touch targets are at least 44 logical pixels.

Cubeboy begins inside both possible starting-volume footprints. Committing a
volume over a wild friend's saved position collects it; previews do not. Each
new world expansion level reveals one frontier encounter, cycling the existing
Cubeboy, Frogman, and Conico characters. Encounter IDs are unique per earned
level and discovery positions persist. These use the existing prefab geometry,
eye expressions, facing behavior, hop style, and thought system. Floating emotes
express feelings; rounded white thought bubbles preview desired crafts. Edge waypoints are optional,
disabled by default, and can be enabled in Devtools → World.

Uncollected frontier friends are flat gray silhouettes: body lighting and crease
edges are disabled and eyes stay hidden. Their thought bubble persistently shows
`?`; roster labels, property labels, and offscreen waypoints also keep their
identity concealed. Committing a volume over them retains the existing collection
rule. The `friendCollected` event reveals their color/eyes, drives a 600 ms jump
with squash/stretch and an expanding ring burst, and plays the bundled 160 ms
pop in `assets/audio/friend_pop.wav`. The effect uses `audioplayers` with ambient
audio on iOS and no audio-focus interruption on Android.

Reveal state is presentation-only: it neither changes navigation nor writes to
saves. Loading and redo restore the appearance without replaying the celebration;
undo cancels an active reveal and restores the mystery state. Reduced motion
reveals immediately without the jump/burst, while retaining the sound. Body
geometry is shared across the appearance change and subsequent animation frames
update transforms without rebuilding the world. Canvas and GPU both honor the
unlit silhouette. `mystery_friends_test.dart` covers collection/history/save and
reduced motion; `integration_test/mystery_friend_test.dart` checks the native
GPU reveal and playback of the bundled effect.

Friend eye size and spacing vary independently by persistent friend ID. Size
scales range from 0.75–1.15 and spacing from 0.8–1.2 of the template proportions.
The same proportions are reused for every expression, blink, frame, actor
recreation and save reload; no animation or navigation random stream is changed.

Friends belong to this saved world. Clear resets them to the initial encounter;
undo/redo restores collection and assignment alongside the world command.
Partition changes preserve the room containing each friend's actual position.
An unsafe position is relocated within that room; if no safe position remains,
the collected friend becomes unassigned and stays available through the roster.
Several friends can share a room. Version 3 saves include their identities,
discoveries, positions, and home-volume anchors. Version 1/2 worlds migrate on
load, receiving a starting occupant and encounters for earned levels. The store
keeps the pre-migration file as `world.v1.json` or `world.v2.json`. Simulation
positions save every five seconds while moving and on lifecycle suspension;
ephemeral facial animation and thoughts are not saved.

`FriendNavigation` builds a cached 0.075-unit grid over the intact floor union
of each set of rooms connected by doorways, removing internal volume seams while
preserving floor holes.
A 0.10-unit body radius uses 0.12-unit clearance from floor boundaries,
partitions, and furniture. Segment clearance checks prevent diagonal corner
cutting. Connected components and grid routes are cached; room edits invalidate
only affected navigation snapshots. Pencil strokes and assignment reuse them.
This iteration conservatively reserves furniture footprints, including space
under desks. Friends can choose and reach activities in connected rooms; explicit
room assignment still places the friend inside the requested room.

`RoomFriendSimulation` runs at 30 fixed steps per second with interpolated
render poses, bounded catch-up, spatial neighbor buckets, and swept movement
reservations. Blocked agents wait and choose another route. Destination search examines only
a local 0.6-unit neighborhood and caps route exploration at 512 visited cells;
agents already at safe grid points use a constant-time nearest-cell lookup. It pauses while the
app is inactive and behind the blueprint overlay. Offscreen facial work is
skipped. Persistent body and eye meshes update through scoped scene
notifications: the GPU adapter synchronizes changed meshes without revisiting
static room geometry or dropping shared textures. Camera and structural changes
still request a full synchronization. Occupants no longer change wall opacity.
Shake fades reuse cached geometry. Movement
does not notify the world
controller or rebuild its topology, room, or object graphs.

`test/room_builder/friends_test.dart` covers capture/history/migration,
assignment/splits/no-space recovery, geometry clearance, multi-agent avoidance,
mobile layouts, moving bounds, waypoints, and lifecycle suspension.
`integration_test/room_friends_test.dart` verifies native GPU selection,
assignment, movement, cache reuse, and static-upload stability. Run the profile
benchmark with `FRIEND_BENCHMARK=true`; optional `FRIEND_SCREENSHOTS` writes a
native screenshot. Mac measurements for 1, 8, and 32 animated friends in 16
furnished volumes are recorded in `benchmarks/room-friends-macos.json`.
These measure Flutter UI/raster CPU and synchronization timing, not GPU execution
time or phone frame rates. Phone verification was deferred at the user's request.


### Recording the native demo

`tool/record_room_friends_demo.py` runs the separately paced
`integration_test/room_friends_demo_test.dart`, records only its Mac app window,
and writes a chaptered H.264 MP4 plus the original MOV and chapter timestamps.
It uses temporary controllers, leaving the player's saved world untouched.
The demo covers capture, Properties/assignment, furnished-room wandering,
frontier discovery, and a 32-friend household. Tap halos belong only to the demo
harness. The demo is skipped unless `DEMO_OUTPUT` is supplied.

Run `python3 tool/record_room_friends_demo.py --output /absolute/output/path
--flutter /absolute/path/to/flutter`; ffmpeg must be installed or available through
`imageio-ffmpeg`. `--edit-only` regenerates the reel from an existing capture.
The editor's app-content crop is configured for this Mac's 2× window capture.
Recordings are separate from performance runs, because capture adds system load.
Rebuild the normal `lib/main.dart` entrypoint after running the integration demo.


### Loadable demo worlds

**Devtools → World → Load demo** opens First friend, Room assignment, Furnished
room, Frontier friends, or the 1-, 8-, and 32-friend household fixtures. Preset
definitions live in `lib/room_builder/demos.dart`; the integration tests and
recording walkthrough share these builders. Inventory, objects, and initial
friend positions are deterministic. Each load starts with fresh independent
state and empty undo history, with a camera and control set suited to the scene.

Demos run on a separate temporary route with no save store. Loading another
replaces that demo route; **Return to world** restores the original world,
camera, and history. Demo edits and Clear world affect only the temporary world.
Crowd presets use expanded inventory through an explicit demo-only importer
option; ordinary saved worlds retain their inventory validation.

The current reel is saved outside the repository in
`~/Downloads/Flatmates-friends-demo/flatmates-friends-demo.mp4`; the same folder
contains `raw.mov`, `chapters.json`, and `poster.jpg`. The paced interactions are
in `integration_test/room_friends_demo_test.dart`, while
`tool/record_room_friends_demo.py` handles window capture and video editing.

### Blob shadows

Friend body height is anchored to the rendered floor top and its blob-shadow
offset, with a small fixed clearance. Idle bobbing stays above that baseline;
collection squash/stretch scales the body about its bottom without scaling the
clearance. Floor height is cached on world synchronization, while body geometry
remains shared across animation frames. Canvas draws floors and floor shadows
in its ground pass so large floor triangles cannot paint over a friend's lower
faces. Shadows on furniture tops retain ordinary depth sorting.

Devtools → Lighting has an independent **Blob shadows** toggle, enabled by
default. **Blur** controls the soft edge (0–100%), **Direction** is a world-space
angle, **Offset** is a horizontal distance in units, and **Size** scales the
object footprint (0.5–3×). Defaults are 70%, 45°, 0.06 u, and 1.3×. These settings, like the sun controls, are included in the Devtools save and do not change construction history.

Furniture, columns, and collected friends cast a 38%-opacity black ellipse onto
their receiving floor. Items on furniture cast onto their support's top surface.
Volumes, partitions, openings, placement ghosts, and uncollected friends do not
cast blobs. Floor regions provide exact clipping at room edges and cut holes;
joined floors receive the same ellipse across their seam.
During Move, held furniture, its supported items, and friends keep their blobs
on the floors beneath the preview. Shadows follow horizontal movement without
the pickup lift, cross onto new floor receivers, and disappear over empty space.
Canceling or dropping restores the normal support receivers.

The unlit alpha material evaluates one radial smoothstep with no texture,
shadow map, offscreen blur, scene-color read, or depth prepass. It depth-tests
against opaque objects and never casts sun shadows itself. A spatial bucket
lookup selects nearby receiving tiles, with receiver geometry cached by surface
identity. Actor motion updates only ellipse uniforms; receiver membership is
updated when a blob crosses a tile boundary. Canvas fallback uses a projected
radial gradient. Sun shadows, selection glow, and retro rendering remain
independent. The GPU raster fixture checks softness, movement without geometry
uploads, and foreground occlusion.

### Loading and first-use performance

Room entry now waits for the paper atlas, friend geometry, GPU uploads, and
pipeline warm-up before enabling controls. A Canvas-rendered rotating Cubeboy
remains visible during preparation; it does not depend on GPU initialization
and respects reduced-motion settings. Unsupported GPU devices still reveal the
Canvas fallback after initialization fails.

Warm-up includes double-sided normal/retro paper materials, directional-shadow
receivers and casters, blob shadows, guides, and both MSAA and single-sample
rendering. The warm-up yields between batches with an 8 ms slice budget; an
individual driver pipeline compilation cannot be interrupted. Friend animation
pauses until readiness. Actor and camera notifications coalesce into one GPU
synchronization per microtask, and friend presentation updates are capped near
60 Hz while simulation time continues to accumulate on faster displays.

`integration_test/room_hitch_test.dart` profiles cold entry, camera navigation,
following eight friends, first sun-shadow activation, and first retro activation.
Its second test performs actual taps/drags to build four volumes, place two
desks, rotate/pan/pinch the camera, enter focus, draw, undo/redo, and clear the
world. It repeats six times, disposing each world and requesting Dart GC before
sampling resident memory, Dart heap, and external allocations. Resident memory
also includes engine/driver caches, so it is not by itself a Dart leak measurement.
The whole-test frame aggregate includes loading and deliberate GC; the named
interaction phases are the useful steady-interaction measurements.

Run with `flutter drive --profile --no-dds --driver=test_driver/renderer_benchmark.dart
--target=integration_test/room_hitch_test.dart -d <device>`. To run only the
build/edit soak, add `--dart-define=ROOM_HITCH_PHASES=false`; override its length
with `--dart-define=ROOM_SOAK_CYCLES=6`. Disabling DDS lets the on-device memory
sampler connect to its own VM service, rather than a desktop loopback port.
These tests use temporary worlds, never
the player's saved world. Restore the normal `lib/main.dart` application after
running a device integration test: the test application exits on completion.

The December 4 iPhone 17 Pro profile is recorded in
`benchmarks/room-hitches-iphone.json`. First sun-shadow activation's maximum UI
frame fell from 276.3 to 11.0 ms, and first retro activation from 165.3 to 11.9 ms.
All five post-loading interaction phases stayed within 16.67 ms in that run.
Cold preparation took approximately 1.8 seconds behind the loader, including
three over-budget raster frames. The six-cycle E2E soak passed with 1,112 reported
frames, six over-budget frames including loading/GC, and maximum UI time 16.95 ms.
Resident memory ended near its initial 172 MB after peaking at 182 MB; retained
Dart heap decreased from 44 to 32 MB. This workload showed no accumulating leak,
without establishing that every possible workload is leak-free.

### Friend schedules and day phases

**Properties / Select** identifies the friend under the reticle. Tapping opens the
reusable `VerticalSplitView`: a 360 ms transition physically resizes the world
viewport above a configurable detail panel, keeping camera projection and picking
centered in the upper region. The selected friend is followed at a closer zoom;
pan gestures cannot release that lock. Pinch/scroll still adjust magnification.
Discovery opens the same card while preserving the reveal hop and particles.
Reduced motion skips the split animation and hop. The shared split panel has a
vertical gradient from its background color to dark purple. Its dismissal X sits
in a matching-color tab protruding above the panel’s top-right edge. The tab
stays visible while content scrolls and reserves no space inside the panel.

`RoomFriendCard` presents a boxed level to the left of the name and a padded,
half-opacity white pencil to rename it. Names persist and support undo. Compact
XP and smiley-icon happiness bars use the shared `StatusBar` layout: labels sit
left of the tracks, with numeric values below. Happiness is on a 0–100 scale
without a percent suffix. XP uses cumulative ranges (0–50, 50–150, 150–300), with
the lower-limit label hidden by default. The UI theme setting `showXpLowerLimit`
can restore that label without changing progression; it persists with visual
preferences and is exposed in Devtools → UI theme. Current scheduled income is
a coin icon followed by a number in the card header’s upper-right corner. Spending limits
remain internal and are not shown to the player. Its assignment
row sits inside a rounded, outlined morning-to-evening gradient, with subtle
individual cell fills for assigned locations. It reserves one quarter for
Residence and three quarters for daytime. Level 1
has one wide daytime card; level 2 divides that space into two cards; level 3
has three quarter-width cards. Each card opens its slot's world Picker directly.
There is no separate daily-assignment page. Double-tapping an assigned card clears
that location. Confirming or canceling
a pick returns to the same friend card; closing the card via a world double-tap,
X, Escape, or system Back restores the previous world framing. A single world
tap keeps the card open, and double-tapping works on the friend or empty space. Short landscape layouts scroll only
the detail panel.

Selection displays the same strong assignment highlights as the Picker: assigned
furniture has a 5 px solid colored silhouette with a wider soft-color halo and
surface glow. Other objects in the room remain unchanged. Floor and bare-ground
assignments show a circular occupation zone of radius 0.3 world units at their
saved position, clipped to the floor's cut geometry. Shared objects/zones retain
discrete assignment colors. Dashed lines connect each friend directly to assigned object centers or floor
zones. Friend-colored dots sit above each destination, including other occupants
sharing it. Closing selection restores
ordinary rendering. Missing locations add no outline, zone, or route.

Assignments store locations only. `assignment_behavior.dart` owns the initial
context rules: desks imply work, beds/twin beds/bed bases/pillows imply rest, and
chairs or open regions imply relaxing. These are deliberately small placeholder
rules; new furniture and region meanings can extend the policy later. There is no
separate activity toggle or override. Movement, crafting, statistics, and summary
icons resolve the current destination, including after moving/deleting furniture
or restoring a save. Night still means sleeping at residency.
The location button opens the reusable `WorldPicker<ActivityLocation>` with that
phase selected. The Picker uses the full world viewport and hides the other UI.
It preserves the existing 3D camera pitch, yaw, and projection; it does not switch
to a top-down or plan view.
A top status label sits between the X and green checkmark, with all three
vertically centered in a safe-area-aware row. A single world tap immediately selects what is
under the reticle, fading its assignment color in over 200 ms and updating the
ownership links. Single taps do not wait for the double-tap timeout.
Dragging navigates without changing that selection; another tap replaces it. The
checkmark or a double-tap accepts the selected location and returns to the card.
Before an explicit tap, these controls can still accept the valid reticle target.
A second tap within the double-tap window accepts the pre-gesture choice and
closes the Picker; it never pans. Without a valid
choice the checkmark is disabled and double-tapping leaves the Picker open.
Draft locations are presentation overrides, excluded from saves, history, and
simulation until acceptance creates one world change. X, Escape, and system Back
discard the draft and restore the previous UI without changing assignments. The split
panel stays mounted offstage during picking, preserving its UI state.

`WorldPicker<T>` owns only this shared interaction chrome: callers supply a typed
candidate (null when invalid), status, canvas, confirmation, and cancellation.
The component has no room/friend dependencies and can also host tile, craft, or
friend selection. Room/furniture hit testing and assignment validation remain in
the room builder. Partition walls and non-furniture entities cannot be assigned.
Indoor spots use floor-local coordinates, furniture uses stable entity
IDs, and outdoor spots use world ground coordinates. Furniture implies its current
room; spot membership is resolved from actual floor geometry. Moving furniture
moves the assignment; deleting it leaves a reference that must be reassigned.
Unset daytime plans fall back to residency, then to the existing home-floor
context when residency has not yet been assigned. The Cut action remains available in isolation, with a Plans
button to return from geometry editing.

Friends start with a home/sleep assignment and one full-day assignment. Reaching
progression level 2 automatically appends the second daytime slot; level 3 appends
the third. Each fresh slot copies the preceding slot's location into an independent
record, whose behavior follows that location. Existing assignments remain intact.
This uses saved `progressionLevel`, separate from encounter level and crafting
skill. Loading an older collapsed schedule exposes all unlocked slots while
preserving previously initialized plans.

New cards expand over 280 ms within the fixed daytime region. Residence and the
world viewport stay in place, and the row height accommodates wrapped names and
larger text. Reduced motion updates positions immediately. The underlying saved
schedule still supports one, two, or three equal daytime periods.

**Next phase** advances to the next daytime boundary required by any collected
friend, then to home/sleep, then the next day. Six integer daytime ticks represent
halves and thirds exactly; mixed schedules visit 0 → 2 → 3 → 4 → 6 (sleep).
Changing subdivisions during the day preserves elapsed time. Sleep always uses
residency and Rest, independently of the daytime activity slots.

Full-day relaxing adds 2 happiness. Full-duration Rest adds 6 in a bed/twin bed, 4 on a
pillow/bed base, 3 on indoor floor or ordinary furniture, and 1 outdoors, capped
at 100. Daytime effects scale by elapsed sixths. Integer XP, rent, and happiness
retain fractional remainders across slots and saves, so dividing time cannot
multiply rewards. Work runs the friend's pipeline or work area with the same
shared daily time budget. Legacy pipeline batches accumulate one full day of
valid work before consuming materials and producing a batch; partial time saves.
Paper crafting receives its normal daily work allowance proportional to elapsed
time and retains its existing partial-cut and assembly progress. Location assignment can
save a future plan even while access is blocked; settlement and walking still
require a safe route. Opening a doorway re-evaluates a waiting plan, while a
manual move remains paused until the next phase.

Indoor routes retain the shared doorway-component cache. Outdoor travel uses a
cached ground grid with the same solid-wall, doorway, furniture, and missing-floor
obstacles. Exterior doors connect to ground, and windows remain impassable.
Outdoor grid bounds include the world, friends, and planned locations, rounded
out to stable two-unit blocks. To avoid unbounded allocation, plans spanning more
than 250,000 navigation cells remain saved but wait for a supported route rather
than allocating that grid. Seated and lying poses are not implemented. Settlement
uses the schedule and reachability, not elapsed animation frames.

Skill is an explicit saved level (default 1), separate from the encounter unlock
level. It does not increase automatically. Levels 1/2/3/4 provide 3/6/9/16 module
squares and 9/18/27/48 total actions. Work-slot code buttons open that friend's
pipeline; multiple work slots reuse it. History in the pipeline and node editors
restores both the program and its action count.

Phase changes stage the whole world, persist it, and then expose the next phase
and inventory. Failed saves leave time, materials, and output unchanged. Completed
phases clear construction history so undo cannot replay a paid batch. Waiting,
backgrounding, and loading never advance the clock. `activities_test.dart`,
`activities_view_test.dart`, and `friend_pipeline_test.dart` cover these rules.

### Scissors effects and pencil ink

Successful scissors cuts emit a transient snapshot of the material actually
removed, clipped against the intact surface so existing holes stay empty.
The scrap keeps its paper texture and surface tint. **Pop** is the default:
it moves 0.24 world units perpendicular to the face toward the camera, twists
about 10 degrees around the face normal, and fades. **Fade fall** drops the
piece with acceleration along world-down while fading. **Fade static** fades
in place. Each defaults to **250 ms**; Devtools → World exposes the style and
an independent 0–1000 ms duration for each. These are included in the Devtools save. Zero
or reduced-motion mode skips the visual effect. A successful cut produces one
light haptic tap; rejected cuts, drawing, loading, and undo/redo do not.

Scraps share the existing polygon clipping and paper atlas, build geometry once,
and animate transforms and opacity in both Canvas and GPU renderers. They are
not pickable, do not cast shadows, and never enter saves or history. Multiple
cuts may animate concurrently. Undo, clear, and removing the supporting room
cancel affected scraps. An animation snapshots its settings when it starts.

Legacy decorative pencil strokes use 0.006 world-unit thickness, capped at 1.5 logical pixels
close up, with 42% maximum opacity. A smooth coverage fade suppresses strokes
as their projected width approaches 0.15 pixels; they no longer keep a thick
screen-space width while zooming out. The active pencil stroke uses the same
width and fade with a slightly brighter accent. Scissors guides retain their
existing visibility. Perspective and orthographic views share the appearance
rule; edge-on walls do not artificially thicken strokes.

Canvas and GPU share a cache of pencil segments clipped to intact surfaces.
Panning, zooming and effects do not repeat clipping. GPU zoom updates width and
coverage uniforms on the same endpoint geometry, including when distant ink
becomes invisible. Edits, cuts, undo and clear invalidate the relevant cached
content. Tests verify geometry identity and a single clipping build across 50
zoom changes, as well as haptics, cut timing/direction, holes, history, and
independent durations.

### Move and selection tools

The underlying Move tool remains available to internal callers. Press a collected
friend or furniture item, drag its lifted preview, then release to drop. The
preview carries the original appearance; a green/red footprint marks valid or
invalid support. Furniture brings its supported items (for example a pillow on
a bed). The cursor changes to a grabbing hand on desktop. Blank-space drags
still pan; Move does not activate the wall-hide shake gesture. While Move is
active, movable furniture (including supported items) stays opaque and pickable
regardless of proximity or temporary hide fades. Walls retain their fading;
switching tools restores the furniture's existing fade state.

Move validates the final placement again on release: intact support, overlap,
wall clearance and friend space all apply. It cannot move architecture or room
volumes, or collect an undiscovered friend. An invalid drop restores the original
presentation with no save/history/inventory change. Escape, pointer cancellation,
a second touch, switching tools, or a world change cancel pickup. Camera navigation
and friend animation do not displace the held object during the drag.

A valid move is one atomic undoable world change. Entity IDs, inventory and
supported-object relationships survive moves and save/load. A friend's new
floor determines its home room; dropping it cancels the current activity without
awarding XP or changing the clock. It chooses again next phase. Furniture moves
also reconcile activities that no longer have a usable destination.

Properties selects geometric entities without category filters. Friend hover
shows the name and combined thought/actions; tapping opens the split-view card.

### Friend-owned crafting

Work-area designations, surface overlays, letters, seating reservations,
physical connection lines, surface routing, and the spatial Program view have
been removed. The fourth toolset is **Crafting**: it shows today's planned craft
icons at assigned locations and lists the friend, phase, room, throughput, and
quality. Selecting an entry returns to that friend's Properties. Completed work
records retain actual quantities, quality, and any blocking error for the day.

Each friend owns a fixed grid sized by skill. Modules are Add Paper, Cut, Fold,
Move, Rotate, Unfold, and Craft. A game module records only its named operation.
An action is one recorded command, one added sheet, or one piece assigned to
assembly. The budget is shared across all nodes. Routing and editor camera
changes are configuration, not paid actions. An edit beyond the budget is rejected
without changing history. The standalone pipeline demo retains its existing
module menu, flexible setup gestures, examples, account, and saves.

Location balance is provisional and centralized in `workEnvironment`: a desk
produces 2 copies per output at quality 1.25, a bed produces 1 at quality 0.8, and
other supported furniture or floor produces 1 at quality 1.0. Each slot charges
materials once, so a desk's extra output has the same material cost. Standard
products enter room-building stock; variants remain in the shared crafting
account. Quality is retained per batch independently of quantity. Imports,
delivery jobs, and inter-pipeline material transport are deferred; no physical
connection drawing is required.

Version 6 saves include friend schedules/pipelines and a crafting ledger. Older
worlds are backed up before their first upgraded save. Version 5's material
account and earned stock are retained; obsolete work-area geometry, programs,
connections, and staffing assignments are discarded. The standalone demo is
stored separately. The data model, validation, location metrics, and phase
production run without rendering a scene.


### Selected furniture rotation and movement

The right-hand rotation action picks up furniture at the reticle and opens a
continuous rotation handle. Dragging the handle changes the angle; camera panning
translates the held preview. A world tap places it, while X or Escape cancels.
An invalid placement keeps the preview held so it can be repositioned. Supported
pieces, shadows and owner-relative cuts follow the rotation. Support, wall,
object and friend clearance are checked again on placement. The combined move
and rotation is one undo step and retains inventory and entity identities.
Furniture move actions keep the original grab offset and support height; they do
not use the friend pickup lift or snap immediately to the reticle. Dragging and
camera panning move the grounded preview continuously. After tapping Move,
confirmation taps place that preview using the reticle, preserving its grab offset
and support height regardless of the tap location. Friends keep their existing
pickup animation and reticle-centered carry preview.


### Residency and urgent friend alerts

Discovery collects a friend without choosing its permanent home. `FriendResidency`
saves one floor tile, a point on that tile, and an optional bed ID. This is separate
from `homeVolume` (the existing movement/room context) and the enabled daytime
slots. Assigning residency refreshes the fallback travel destination but does not move
the friend, change any saved daytime schedule, or alter
happiness. Residency-specific sleep benefits and penalties are deliberately deferred.
Older saves without residency load normally and request a home assignment.

The home action on a friend's properties or isolated plan controls opens the
unified assignment view with Residence selected. Panning an intact floor tile
or bed under the reticle and pressing the Picker checkmark commits that location.
A tile automatically uses an available bed or twin bed, otherwise records floor
sleeping. Beds have one resident; new beds can accommodate existing floor sleepers.
Removing or moving a bed away falls back to floor sleeping on the original tile.
Removing the home tile or cutting away its saved point requires a new residency.
Assignments, bed references, and invalidation participate in saves and undo/redo.

`RoomAlertSeverity` distinguishes info, warning and urgent notices. Missing
residency is urgent: its home thought bubble and the top notification icon pulse
between full and 40% opacity every 900 ms with 180 ms fades. Reduced motion keeps
them static. The notification icon opens a bounded, scrollable dropdown with
short uppercase descriptions; selecting an entry focuses that friend's residency
editor with Residence selected. Escape, Back or X exits; switching slots, panning,
and closing never change assignments. Each successful placement is saved
immediately and remains undoable.

Both direct and persisted phase advancement refuse to advance while any collected
friend needs residency. The day control opens the alert list instead; no time,
materials, income, schedule settlement, history or save callback is consumed by a
blocked attempt. Alert entries are derived from current state, so assignments,
undo, deletion and load cannot leave stale notifications behind.


### Unified friend assignment view

`FriendAssignmentTheme` defines pink Residence and samples a yellow-to-red
palette for daytime. One slot uses the midpoint orange; two use yellow and red;
three use yellow, orange, and red. The friend card presents Residence once,
followed by the active daytime slots. Slot labels are Daytime, 1/2–2/2, or
1/3–3/3. Assigned cards have colored backgrounds; unset or invalidated cards have
transparent backgrounds and half-opacity icons. Explicit assignments determine
this state, not the runtime home-floor fallback. Each card shows its destination
name and opens the full-canvas Picker at that saved location; unset slots open at
the friend. Confirmation or cancellation returns to the same card. There is no
separate assignment toolbar or activity toggle.

The Picker gently dims the world with exterior walls at 50% opacity. It highlights
only assigned furniture, using a full-object silhouette across all component
meshes, rather than outlining its top surface or tinting its room. Solid 5 px ink
and a wider halo are rendered at display resolution for both Canvas and GPU.
Shared objects divide the outline into distinct assignment-color sections.

Choosing a floor spot stores its floor-local coordinates and displays a circular
occupation zone at that point, without assigning the whole logical room. Bare
ground uses world coordinates. Zones have radius 0.3 world units and 25% opacity colored
fills without outlines or glow; floor holes and boundaries clip them. Different points in one room are
independent zones; identical assignments share discrete colored sections. An
explicit floor residency persists `floorOnly`, so adding a nearby bed cannot
silently turn it into a furniture assignment. Existing automatic-bed assignments
retain their legacy behavior.

`FriendAssignmentLinks` builds ownership groups independently of rendering and
travel feasibility. Thin continuous lines run from each friend's live 3D position
to the destination center, drawn over geometry in both renderers without a dark
outline. Small solid dots terminate both ends. Shared destinations use slim
parallel lines in the individual assignment colors. Room routes use the same
unoutlined line-and-dot treatment.
Each furniture occupant appears as a small solid dot in their friend color, with no portrait
or background disc. Dots default to 10 pixels across, slightly larger than the
8-pixel room graph nodes. Multiple occupants form one centered horizontal row
with 4-pixel gaps above their destination. Devtools → World → Occupant dot size
adjusts the diameter from 6 to 20 pixels.

Floor and outdoor-ground assignments instead show a circle on the supporting
plane at the assigned location, using the existing 0.3-world-unit occupation
radius. Floor-zone and occupancy fills share a local multipolygon
clip spanning connected, coplanar floor tiles. Internal tile seams do not crop
the circle; holes, exterior edges and local partition walls still do. Support
uses the existing spatial/room graphs and a cached floor lookup, refreshed after
geometry edits and undo. Shared areas divide the circle into friend-colored filled sectors at 25% opacity,
without perimeter or sector strokes. Selected assignment fills replace the
matching persistent occupation fill so opacity does not compound. These circles
follow camera perspective and zoom and clip to intact floor geometry. Both circles
and furniture dots are masked by visible foreground wall faces, preserving
openings, cuts, and cutaways in Canvas and GPU views. Masks reuse the existing surface-ink visibility code. They persist while the
camera, viewport and rendered wall state are unchanged; friend-only scene updates
do not rebuild occupancy widgets. Per-view wall bounds reject unrelated walls,
mask paths cover only the marker bounds, and projection matrices are shared.
Selected connection lines repaint separately from the static occupancy layer.

Occupancy markers remain available throughout the world view, across tool modes
and after dismissing friend selection. Devtools → World → Occupant dots toggles
them (on by default; retained with **Save**), without hiding selection links or changing
assignments. Dashed connections remain limited to selection and Picker context.
Each friend gets one marker per destination; multiple furniture dots form a
centered row above the object. Occupied
reticle targets expose their existing owners, including a bed that the active
friend cannot claim. Previewing this ownership does not change validation or
saved assignments. Missing objects and uncollected friends add no links.

Room/doorway routes remain in the headless assignment map for topology and
movement. The selection and Picker UI show direct ownership links instead of
travel arrows. Assignment colors and outlines continue to identify objects and
local floor zones.

Double-tapping an assigned card clears that slot. World taps in the Picker
preview the reticle target; checkmark or double-tap accepts it and X rolls it
back. Assignment colors, zones, and object outlines fade over 200 ms. Preview
changes never enter world saves, simulation, or undo history before acceptance.

The view suppresses contextual friend actions, drawing overlays, and proximity
wall fading. Its tint and opacity are presentation-only; closing restores normal
rendering and selects the friend. Furniture assignments retain stable object IDs,
and all assignments continue to use the existing save, undo, invalidation, and
residency validation paths. An occupied bed or missing floor cannot become a home.


### Room statistics heat maps

Statistics replaces the visible room-rate/Finances tool. Its icon submenu selects
Noise, Comfort or Quality; the default is Comfort. A 220 ms screen-only tint makes
the scene a dark, nearly monochrome purple in both renderers. A 200 ms transition
switches the projected floor heat maps. Pale floor and physical-wall outlines keep
structure legible. Each logical room gets one 0–100 score label in 15 px bold type.
Labels remain visible while panning, even near another score or the HUD; only
the viewport naturally clips them. The legend's endpoints use the room palette.
Coral means high noise or low comfort/quality, teal means quiet or high scores.
These are deliberate x-ray analysis overlays: furniture and walls remain dim
context beneath the room coloring. Camera pan/orbit/zoom still work and the world
viewport does not resize. Leaving Statistics restores the ordinary view without
changing cached materials, paper colors, rents, inventory or gameplay state.

`statistics.dart` contains provisional estimates, not simulation effects:

- Noise begins at 8, adds doors (3 each, plus 4 for exterior doors), glazing (up
  to 14), active work/play friends (12/10), desks (3), and resident density (6 per
  resident per floor-area unit). Up to three carpets subtract 3 each. Neighboring
  rooms transmit 12% of their local noise through doorway connections, capped at
  24 additional points. Closed walls do not transmit this neighbor component.
- Comfort begins at 58. Exterior glazing rises to a +20 daylight benefit at 18%
  of exterior wall area; above 30%, excess glass costs 70 points per full ratio.
  Extra doors beyond the first cost 7 each. The proportion of boundary adjoining
  other interior rooms costs up to 20, so a completely embedded room fares worse.
  Beds, chairs and carpets help; noise, excessive occupancy, clutter, damaged
  floors and uncovered/outdoor floor space reduce the result.
- Quality combines 40% of comfort with covered floor space, useful furniture
  variety and floor area per resident, then subtracts clutter and floor damage.
  All outputs are clamped to 0–100. Happiness, rent and turn settlement do not use
  these values yet.

Openings are measured from original wall material minus the current cut geometry,
using the existing polygon difference implementation. Only missing regions above
the floor count as windows; widening one down to the floor reclassifies it. Only
exterior windows provide daylight, including a wall adjoining an uncovered floor
tile. Interior windows do not. Traversable doors come from the existing doorway
graph, including multiple openings. Cuts and their shared borders are not counted
twice. The snapshot is invalidated by world changes and reused across camera
frames and metric switches; rendering only projects cached floor/wall geometry.
The former rate controls, badges and revenue tint are hidden. Their saved rates
and economy/controller APIs remain intact for later use.

### Subdivided schedule persistence

Version 9 saves `dayTick`, each friend’s `daytimeDivisions`, initialized-slot count, and integer reward
remainders. Older saves with stored schedules retain their saved slot contents. Versions 1–7 default to one daytime slot, retain all saved locations
and pipelines, and map their old clock to daytime start, halfway, or sleep. The
old morning/afternoon/evening enum keys remain storage identifiers for the three
daytime slots; they no longer dictate sleep. Version-7 files receive a backup
before upgraded autosaves. `daytime_test.dart` covers budgets, mixed boundaries,
residency sleep, migration, persistence, and level caps; `daytime_view_test.dart`
covers stacked-circle expansion, inheritance, double-tap removal, and centered
phone/landscape layouts throughout the animation.

Version 9 removes per-slot activity choices. Versions 1–8 retain all location
references, residency, division counts, and crafting data, while ignoring legacy
activity fields. Version-8 autosaves are backed up before replacement.
`contextual_assignments_test.dart` covers furniture meanings, automatic desk
production, deletion/undo/load, and migration of contradictory old overrides.

### Furniture floor clearance and action alerts

Furniture meshes receive a shared presentation lift above the rendered floor
slab and blob shadows, preserving bottom edges even for thin rugs. Batched and
colored meshes, previews, stacked items and owner-relative cuts use the same
transform; logical support geometry and saved placements are unchanged.

Rejected room actions show red, shadowed text above the open subtoolbar (or the
main toolbar when closed). The text briefly pulses and disappears after
three seconds. A new rejection replaces it and restarts that timeout. Reduced
motion keeps the text steady. Preview validation alone does not show an alert.

### Occupancy overlay performance

The wall-occlusion overlay previously rebuilt on every scene notification,
including friend animation. Each destination traversed every wall and repeated
camera-matrix construction per vertex, then built a full-viewport path difference.
The retained visibility cache now invalidates for projection/viewport changes,
wall visibility, geometry, transform, clipping or sidedness changes. Equivalent
mesh wrappers and unchanged wall colors preserve it. Marker bounds prune wall
work during panning; offscreen furniture markers are skipped. The path cache is
bounded to 128 entries while furniture moves through a stationary view.

`occupancy_performance_test.dart` provides a serial, paired markers-on/off CPU
benchmark. In the 2026-12-28 host/debug run with 16 visible wall meshes, 32
furniture destinations and 8 floor circles, median overlay update time fell from
42.289 ms to 4.079 ms while panning, and from 41.424 ms to 0.021 ms for scoped
friend animation updates. These are isolated Flutter widget-test CPU measurements,
not end-to-end frame times or device GPU/FPS claims. Raw before/after results are
in `docs/benchmarks/occupancy-overlay-2026-12-28.json`.

Run serially with `flutter test test/room_builder/occupancy_performance_test.dart
--concurrency=1 --dart-define=OCCUPANCY_BENCHMARK_OUTPUT=/tmp/occupancy.json`.
Visibility regression tests cover openings, cutaways, perspective/orthographic
projection, floor cuts, bounded-mask equivalence, and cache invalidation.

The broader Protoplane camera suite also reports an existing landscape pinch/orbit
failure at `room_camera_test.dart:147` (target drift of about 0.58019). The same
failure reproduces when restoring the previous per-vertex projection path;
occupancy and drawing-visibility regression checks pass.

## Furniture occupancy

Friends can occupy authored furniture surfaces, enter through bounded hop routes, and retain support-relative positions when furniture moves. See [Furniture occupancy and friend traversal](furniture-occupancy.md) for the metadata schema, importer hooks, collision rules, persistence and Devtools controls.

### Friend emotes and thought space

Emotes and desires now have separate presentation. `FriendEmoteSequence` supports
single (3 seconds), batch (1.5 seconds per particle, 0.85-second spacing), and
explicit auto playback. Particles pop from zero scale, float upward and fade in
the last third of their lifetime. Auto playback has at most two live particles;
removing its player stops its ticker. Reduced motion removes travel and scaling
and converts auto playback into a finite sequence.

Ambient screen-entry playback uses a finite batch and cycles through the current
desires once. `FriendSignalSessions` retains a 30-second per-friend cooldown across
overlay remounts and brief offscreen excursions. Staying on screen does not repeat
it. Selection deliberately starts the larger bubble sequence, then retains the
highest-ranked desire. These presentation clocks and cooldowns are not saved.

Desires use actual craft IDs: an unassigned or floor-sleeping friend wants a bed;
a home without a lamp or rug adds those lower-priority desires. Assigning a bed
or furnishing the home removes the matching desire. Desire lists are cached until a world edit rather than recomputed on every
animation frame. The room and residency data remain authoritative; merely viewing desires has no simulation side effects.
Urgent residency notifications and their turn gate remain available separately.

Desire bubbles fit the projected craft silhouette inside the existing maximum
size: narrow crafts shrink the cloud width and wide crafts shrink its height,
with consistent padding and thought dots. The preview camera (including top
views) supplies those proportions. Desire bubbles show two separated white thought dots. The
small dot appears first, followed by the larger dot and the cloud body. In the
split view the bubble is twice the ordinary size. Tapping it reveals a separate
full-screen `ThoughtSpace` with an expanding circular clip originating at the
cloud, and X, Escape or Back reverses that transition. Ranked craft previews form
a compact cloud, fit initially to the viewport, and support pan and pinch zoom.
Ambient and selected thought bubbles use a flat grey craft silhouette, with no
internal edges or ownership coloring. The enlarged desire space always uses
transparent wireframes, including back edges. Its objects are read-only: tapping
a craft neither selects it nor opens a store/crafting control.

The cloud drifts with weak position forces, mutual repulsion, damped velocities,
and soft circle separation, inspired by [D3 force bubbles](https://vallandingham.me/bubble_charts_with_d3v4.html).
A fixed 60 Hz simulation caps catch-up work after a delayed frame. Cached icon
paint layers move independently of the page and world; panning and zooming retain
their camera transform while the cloud moves. Reduced motion freezes the cloud,
and its ticker stops while hidden, backgrounded, closing, or disposed. Opening
and closing the cloud does not mutate saved gameplay state.

`CraftDefinition.iconView` declares an isometric or top camera. `CraftIconSize`
provides small and large ink treatments while sharing cached projected geometry.
Lamp is an assembly of one leg and two small panels; rug is a flat 50×40 pattern
with a top-view preview. Their Lighting and Rugs books cost 12 and 8 in-game
coins, respectively; holding the illustration learns the blueprint after purchase.
Both are placeable furniture
and round-trip through existing inventory and world saves.

### Friend card carousel

The split panel uses `RoomFriendCarousel`. Cards swipe in persisted collection
order, and the camera and assignment overlays follow the selected friend. A
centered bottom icon strip supports direct taps and faster multi-friend flings;
the selected icon grows 16% and gains a white ring. The card and icon sequences
are finite while all 52-pixel icon slots fit the available width, then wrap when
the roster exceeds it. Resizing preserves selection and recomputes this limit.

Only the active page mounts `RoomFriendCard` stats and assignment controls.
Adjacent pages are lightweight themed covers; both page and icon builders are
lazy. Card scroll positions are keyed by friend. The carousel hides scrollbars,
accepts touch and mouse drags, and honors reduced-motion settings.
`FriendCardTheme` supplies an opaque near-black default background for future
card themes. The shared split-panel gradient and dismiss tab remain intact.

`RoomFriend.discoveryOrder` is assigned at collection, survives departures and
returns, and participates in saves and undo/redo. Older saves fall back to
encounter order because historical collection timestamps were not recorded.
`friend_carousel_test.dart` checks discovery ordering, persistence, card/icon
selection, assignment return, finite/wrapping behavior, resizing, large text,
reduced motion, and lazy rendering with a 100-friend roster.


Carousel cards use a compact frame capped at 320 pixels, centered above the icon
strip with a 12-pixel minimum vertical inset. Neighbor covers are 90% of that
height and share its vertical center. The frame stays visible while contents
scroll internally on short screens or with enlarged text. Friend icons use bare
silhouettes; only the selected icon has a circular outline.

Card width and height interpolate directly from the fractional page position:
94% width / 90% height one page away, reaching 100% at the center. The transform
is centered and reverses immediately with a drag; changing the selected friend
does not trigger a separate size jump. Stats remain a cached child of the
position listener. The icon footer reserves at least 16 pixels of bottom padding,
or the device safe-area inset when larger.
