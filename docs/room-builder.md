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
rotate the isometric camera. Orthographic zoom changes magnification while the
physical eye stays at least eight units from its target, outside the one-unit
walls. The zoom range remains 0.6–30; panning uses the projection scale rather
than physical eye distance, so close zoom does not clip through walls or jump
when panning. CPU rendering, GPU rendering and picking share that camera pose. A persistent centered row of bottom icons switches
between Build, Edit, Properties, and Crafting, preserving each set's selection and scroll
position. Panels slide horizontally in icon order over 240 ms: later icons enter
from the right and earlier icons from the left. Opening and closing slide vertically;
reduced motion switches immediately. Rapid taps settle on the latest choice. Tapping the active icon closes its panel. With no toolset open, the
world supports panning, zooming, and rotation without placement or editing. The
`devtools` button below the upper-left rotation control opens World and Inventory
tabs; Clear World lives there and restores the original inventory preset.
The World tab also has a Volume snap distance slider (0.25–3 units, default 0.85),
which updates previews live. This dev setting lasts for the current session
and does not create undo entries or save writes.

Build shows one full-width category row, with a small centered uppercase category
title above it. After a gap, the selected item name sits just above its icon. The visible column count is the largest odd number that fits at least
44 pixels per item, capped at seven. Scroll vertically between categories and
horizontally between items; tap an item to center/select it. Vertical scrolling
wraps when there is more than one category, updating the title and selecting the
incoming row's centered item. Each category remembers its own selected item.
Short rows have blank space and finite horizontal ends. With `n` visible columns,
horizontal wrapping starts only at `n + 1` items and updates on viewport resize.
Long press an item to open its interactive blueprint, with a growth pulse,
haptic feedback, fade, and world blur. X, Back, or Escape closes the overlay.
Blueprint edits are saved separately and never spend or produce world inventory.

In Edit mode, double tap in the world to enter **global focus**. Scissors target architecture: walls, partitions, and floors, rather than furniture.
Before focus, grid dots preview the architecture under mouse hover at any zoom;
on touch they preview the centered reticle. Entering focus pins that previewed
surface with persistent dots and 100% opacity. Without an architectural target,
these tools do not enter focus. The camera initially locks at its current pose.

Scissors focus isolates that exact surface, including all of its remaining
fragments. Other walls, floors, furniture, and friends fade to 15% opacity and
pass clicks through; ink, dots, and cut feedback remain on the key surface.
Graph/friend overlays stay hidden and background objects do not cast shadows.
Devtools → World provides **Focus background opacity** and **Focus background
saturation**, each from 0–100%. Defaults are 15% opacity and 100% saturation.
These session-only controls update live, independently of nearby-object fading.
Even at 100% opacity the background cannot intercept edits or focus picking;
0% opacity restores complete isolation and 0% saturation makes it grayscale.
The key surface keeps its original color and full opacity. Background meshes
retain their renderer resources; GPU saturation is a material parameter applied
to texture, vertex and edge colors, without geometry uploads. Canvas applies a
matching color filter. Friend animation pauses while focused. Exiting
restores the scene. Select another surface after leaving this isolated focus.
A centered square reticle expands into a glowing viewport border using
`easeInOutCubic` over 300 ms, with its stroke increasing from 2 to 6 pixels.
Leaving focus collapses the border back to the centered reticle over 150 ms.
Reduced motion switches immediately.

While globally focused, the tool reticle follows touch, drag or mouse hover.
Scissors drags stay on the key room face and connect its visible
grid dots, vertices and grid/boundary intersections; hovering and dragging do not
change the key. A dot captures the pointer only within a small screen-space
radius, with gaps between neighboring capture areas to suppress jitter. Straight
runs collapse to their endpoints and retracing removes the trailing path. Cuts
reject crossing segments and stop accepting points once the outline closes.
The dot targets and camera pose stay fixed for the duration of a stroke. Dots, ink, stroke and cut previews
sit just outside the camera-facing side of the rendered wall slab. Drawing picks
that visible surface and snaps on the same plane as the dots, so both sides are
editable without the wall covering its own guides. Marks use the same canonical
wall coordinates from either side. In the other focus-capable Edit tool (Trash),
double-tapping a faded object selects it despite click-through and pans
the camera to its center without changing zoom or rotation; the previous key
returns to its distance-mapped opacity. Furniture keys show dots on the picked
mesh face; scissors edits remain available on architectural surfaces. Closed scissors outlines make holes; outlines
ending on the outer boundary remove the smaller enclosed region, previewed in
orange. Trash taps or drags highlight objects; tapping a highlighted object
removes it. Undo/redo covers world changes within the session.

Double tap the current key or empty space, pinch to zoom out, or scroll outward
to leave global focus.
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
architecture and furniture are removed with their support and refunded. Window
pieces cut exterior walls. Removing a window restores its own opening without
erasing independently drawn cuts. Doorways are floor-level wall cuts. Full shared edges have no wall
on either room: joined volumes form one open interior. These openings are derived
from adjacency for rendering, picking and tool/attachment validation, including
existing saves. Deleting a neighbor restores the exposed wall and its saved cuts
and drawings. Window frames on a shared edge are hidden while the wall is
absent and reappear when it becomes exterior again. Cuts cannot remove an entire face or undermine
an existing attachment. Drawings clip to intact material after a cut.

Rooms stay flat for this iteration. Columns, desks, chairs and beds attach to
floors; pillows also attach to furniture tops. Windows attach to exterior walls
or partitions. Devtools → World has **Fade nearby objects**, enabled by default.
Walls and furniture fade linearly from 5% at zero distance to 100% at 1.5 volume
widths, measured from the virtual zoom eye to the nearest object surface. This
keeps fading tied to zoom even though the physical orthographic eye stays back.
Floors remain solid placement surfaces. Faded objects pass ordinary placement,
selection and trash clicks through; Properties and Move keep furniture opaque
and pickable at every zoom level. Scissors bypass proximity and
manual hiding for all objects outside their isolated focus, independently of
this toggle; switching tools restores the other tool's visibility policy.
Trash focus double-taps can select faded objects. The key
face (or whole furniture object) stays opaque. Attached objects inherit their
support's fade. This setting is session-only and does not change saves/history.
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
and **Shake duration** (250–1500 ms). Changes apply to the next gesture and remain
session-only, outside saves and undo history. One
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
maps those opcodes to feedback. Reason strings are available to accessibility
without visible toast text. Preview checks are silent. Events never enter saved
state or undo history, and repeated rejections restart the pulse. Successful
room placement emits `volumeCreated` with the room ID: the view fades white
geometry in over 80 ms, then blends it to its material over 500 ms. Loading and
undo/redo do not replay creation; reduced motion skips the animation.

The view reuses SceneView, MapLookCameraController, SceneHitTester, room panel
geometry and polygon operations. Intersections and boundary interval clipping
use the repository's Boost-derived geometry primitives. Global focus pauses free camera navigation; each stroke uses its pinned supporting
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

`RoomItem.placementActions` declares the available commands. Desks, chairs, beds, and pillows currently offer a 90-degree rotation button beside the footprint, with a 48-pixel touch target and viewport clamping. Windows, columns, and partitions have no rotation command. The selected orientation is remembered per item during the session; placed entities save `quarterTurns`, defaulting to zero in older saves. The same rotation drives support containment, collision, rendered furniture details, preview caching, and history. Tapping an action does not place an item.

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

Devtools → World has independent **Room colors** and **Graph display** switches, both on by default and session-only. Amber links show volume adjacency; coral dashed links mark partition barriers; teal links show nearby objects; faint dotted lines show support relationships. The overlay is diagnostic, visible through geometry, and never intercepts gestures. Devtools distinguishes volume count from logical room count.

A host widget-test debug run with 256 volumes and 512 objects tested 494 proximity candidates instead of 130,816 all-pairs combinations, rebuilding all three graphs in approximately 22.5 ms. This is an edit-time CPU measurement, not a mobile frame-rate claim. See `docs/benchmarks/room-graphs-host.json` for that run.


### Doorways cut into walls

The Door architecture piece is absent from Build and Inventory. Use the existing
scissors tool to cut a contour down to the wall's bottom edge. A passage needs an
uninterrupted upright opening at least **0.3 units wide × 0.7 units high**. The
wall and floor share the renderer's 0.002-unit lift; detection uses that actual
floor threshold. Windows, low gaps, narrow slots and thin necks do not qualify.
Overlapping cuts can combine into one opening. Irregular outlines are checked
against the remaining solid wall over the entire clearance height, rather than
using a cut's bounding box. Disconnected gaps do not add their widths together.

`DoorwayGraph` derives passages from the rendered wall regions after all cuts.
An internal passage also needs uninterrupted floor across its threshold and
approach strips on both sides. Doorways connect logical rooms without merging
room IDs or floor colors. The graph overlay shows these volume connections in
teal. Exterior openings never create walkable ground outside the house.

Navigation combines the connected rooms' floors, leaves obstacles on the solid
parts of partitions, and keeps existing body/furniture clearance checks. Furniture
can block a doorway even while the opening exists. Clearance-tested links across
the threshold keep minimum-width openings walkable between navigation grid lines
without increasing grid density everywhere. Floor cuts, construction,
undo/redo and loading invalidate the relevant navigation snapshot; camera motion
and pencil strokes reuse it. Activities can choose nodes across these connections,
but destination points must still belong to their intended room or furniture.

Version 4 saves replace old placed Door entities with equivalent wall-cut marks,
preserving their holes without a frame. Retired door stock is refunded internally;
its enum/save key remains only for compatibility and legacy fixtures. Versions
1–3 are backed up as `world.v1.json`, `world.v2.json`, or `world.v3.json` before the
upgraded world is saved. Repeated loading does not duplicate the converted cuts.

### Collectible friends and Properties

The third control set, **Properties**, hovers the friend or object under the
center reticle. Hover and selection show a white projected bounding rectangle
with the entity name in uppercase inside its top-left corner. Boxes reserve
space for the name above the entity; thought bubbles sit above or beside the box. Hover leaves the
material unchanged. Tapping selects the target and flashes its mesh to white and
back over 200 ms (100 ms in, 100 ms out), then retains its original material.
Reduced motion skips the flash. Selecting opens its properties in the bottom tool area. Selection stays pinned until
released or replaced. The camera eases to the selected object's full 3D center;
moving friends remain centered, including their animated height. Zoom and orbit
retain tracking. Panning, the close button, or leaving Properties releases it.

Following uses cached bounds and camera/projection updates, retaining scene
meshes and geometry. Ordinary picking excludes volumes and logical rooms; the
filter offers All, Friends, and Objects. **Assign** pauses following and targets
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
eye expressions, facing behavior, hop style, and thought system. Small rounded
white emoji bubbles and edge waypoints expose their current state.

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

Devtools → Lighting has an independent **Blob shadows** toggle, enabled by
default. **Blur** controls the soft edge (0–100%), **Direction** is a world-space
angle, **Offset** is a horizontal distance in units, and **Size** scales the
object footprint (0.5–3×). Defaults are 70%, 45°, 0.06 u, and 1.3×. These are
session settings, like the sun controls; they do not change saves or history.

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

**Properties** shows three schedule cards for a hovered or selected collected
friend: Morning, Afternoon, Evening. Each activity icon cycles Play → Work → Rest,
with purple, orange, and blue card backgrounds. The location control enters map
picking for furniture or an intact floor point; cancel returns to the friend.
Each slot retains its own location when its activity changes. Furniture is linked
by entity ID, while floor points are stored in their volume's local coordinates.
Moving furniture moves the assignment; deleting it leaves an invalid reference
that can be repaired by picking another location. Unspecified locations default
to the friend's current home floor. Home assignment remains a separate control.

**Next phase** completes the current slot and advances Morning → Afternoon →
Evening → next day. Play adds 2 happiness and Rest adds 3, capped at 100. Work runs
the friend's pipeline once for that slot. Navigation still requires floor-reachable
locations; animation walks to a safe approach point near furniture. Seated and
lying poses are not implemented. Settlement depends on the schedule and reachable
location, not how many animation frames have elapsed. Schedules replace weighted
autonomous activity choice and the Encourage control.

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
an independent 0–1000 ms duration for each. These are session settings. Zero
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

### Move and target filters

Edit includes **Move** beside scissors and trash. Press a collected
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

Properties and Edit use compact, independently toggleable category icons instead
of a dropdown. Friends, furniture and rooms can be included/excluded; Edit shows
the categories relevant to the active tool. Housing assignment temporarily locks
the Properties filter to rooms. Disabling the selected category stops following
that target. Tool and filter controls have accessible labels and 44-pixel or
larger touch targets.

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
