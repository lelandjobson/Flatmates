# Unfold crafting

Open **unfold_crafting** in Dev Routes, or `/unfold-crafting`.
This is a separate game mode. Pipeline, craft room, grid puzzles, and the older
mixed crafting views keep their own code and state.

## Models and play

Chair is the default craft. Pillow, Table, Chair, and Bed use the current room-builder furniture parts and
dimensions. Table is the room builder's Desk. Coordinates are scaled by 100 into
craft units. Each named furniture part is an independent closed paper shell;
contact surfaces remain part of that shell. Touching different furniture parts
does not create a fold connection.

Toolbar and piece actions use icons with tooltips and accessible names. The 3D
view starts in perspective with Room Builder’s white square reticle. Orbit until
a face is under it, then tap anywhere in the 3D canvas to select that first face
and smoothly focus. The first selection uses the selected face's perspective
fit to the available canvas, multiplied by 0.8 by default. A multiplier of 1.0
fits the complete face to the screen around the neighborhood pivot. The fit
uses the final canvas size after the unload controls appear. Later face visits
retain the current zoom; manual pan and zoom remain available.
Marquee and the old Orbit/Select tool pair are disabled.

One-finger orbit increases yaw and elevation with right/down drag by default,
in both whole-model and selection modes. Dev Tools provides independent persistent
Invert 3D orbit and Invert 3D pan switches, both enabled by default; disabling
them restores the previous directions. Pitch can pass continuously through the poles, with no
vertical clamp; every confirmed face recenters the neighborhood pivot.
Two-finger panning moves the image opposite the drag by default.
With a current face, drag anywhere in the canvas to orbit its neighborhood.
The target is the mean of the on-surface centers of the current face and its
available edge-connected neighbors. These furniture faces are convex, so their
vertex means lie on the faces. The local orbit is faster (0.022 radians per
logical pixel by default, versus 0.009 for the whole model).

By default, the reticle ray tests only loaded faces sharing an edge with the
current face, including previously selected neighbors. The nearest candidate
receives an orange fill and animated yellow outline. All other geometry is
ignored by this ray, so contextual faces cannot block a candidate behind them.
Empty space and rays missing every candidate do not commit.
Dev Tools can switch targeting to Face normals: the outward normal best aligned
with inverse camera-forward wins, with a small hysteresis near a bisector.
Both algorithms retain the same connected-face rules and release gesture.
Hover never moves the confirmed face cursor or its 2D outline.
Release to commit the highlighted neighbor, then continue orbiting the next
neighborhood. The target and framing ease over 320 ms without changing the
player's yaw or elevation. Visiting an already selected neighbor moves the
current face without removing it, allowing branches. Tapping any previously
selected face also revisits it, including nonadjacent selected faces. This moves
the cursor without changing ownership, selected-face order, or fold connections.
Tapping an unselected face during selection does not add it. Two-finger gestures and pointer cancellation cannot commit
an orbit candidate.

Two fingers pan/zoom, and scroll zooms. Panning grabs the geometry depth under
the gesture (or the focus plane on empty space), with one-for-one translation
in the configured direction while retaining pinch zoom around the grab.
Adding or removing a finger rebases the grab without a camera jump.
During an active face selection, a single background tap does nothing;
a rapid background double tap switches to 2D while preserving the selection.
The Clear selection icon clears it and restores whole-model framing. A first
background single tap waits 220 ms before selecting the reticle face so a
double tap can switch views without accidentally starting a selection. Use the header's view icon to switch to 2D. The selection cap remains 16.

Only the current (most recently visited) selected face uses a white material;
earlier selected faces are lavender-purple. All selected faces stay opaque. Current neighbors stay
fully visible; the remaining context uses the greater graph proximity to the
current face or the starting face. Nearby disconnected parts also remain faintly
visible for orientation (up to 35% opacity, tapering over 55% of the model
diagonal from the starting face). They are context only, never selectable
neighbors. Visibility changes ease over 220 ms as the neighborhood changes.
Cancellation and unloading restore the full remaining model.

The centered green unload icon commits the selected faces. Each new face records
its parent: these connections become fold hinges. If a prescribed hinge would
overlap an existing flat face, it becomes a cut and starts a separate valid
pattern. No selected face is lost, and the game does not silently substitute a
different fold tree. Removed faces leave depth-tested ghost vertices and edges.

Selecting faces also stages an unfolded silhouette in the blurred sheet view.
The current selected face has a white fill and an 8 px white outline, including
its fold boundaries; earlier selected faces have translucent purple fills.
Revisiting a selected face moves this cursor outline. Hover candidates never
move the white preview cursor.
It occupies available space beside existing pieces, without changing ownership,
score, or undo history. Selection changes smoothly retarget the
background camera to the preview's padded bounds. Unload commits exactly this
placement. Staging checks the rectangular paper bounds of other layer counts.

Use the 2D/3D icon or double-tap empty background to change focus in either
direction. Switching views preserves the current face selection. The inactive view is
blurred and ignores input. Cameras retain their own pan and zoom. Unload no
longer flies polygons onto the sheet. Unloaded geometry fades out in place by
default over half the configured animation duration (350 ms by default).
Push-away and local unfolding are independent optional components, both off by
default. When enabled, they run alongside the fade on the same timeline.
Push-away follows the vector from the original craft centroid to the selected
group's centroid, decelerates into a float, and travels at most 13.5% of the model
diagonal. A centered group uses its root face normal as a fallback. Turning off
push-away keeps translation at zero even if unfolding is enabled. Flutter Scene
renders the departing geometry with depth testing. Return still flies faces back
from the sheet. Reduced motion skips craft transitions.

In 2D, drag paper to translate it; drag background to pan. Rotate opens the
existing ring gizmo at 15-degree increments. Mirror flips the pattern. Snaps
independently controls grid (half-unit vertices), edges/vertices, and stacking.
Rapid double-clicks or double-taps on the same piece (within 220 ms and 24 px)
rotate it 90° clockwise as one undoable action. Slower taps only select.
The quarter-turn spins for 200 ms with an ease-out curve. Paper bounding boxes
follow the rotating geometry continuously; other discrete layout changes tween
their paper bounds over 200 ms. Continuous dragging tracks the pointer directly.
Pieces land in a spaced, compact staging layout;
there is no automatic puzzle solver.

The four-corner toolbar button animates to paper extents with 32 px padding.
Pinch and wheel zoom allow a small resisted excursion below fit, then spring
back on release (160 ms idle for wheel input). Background panning has elastic
limits. When the previous paper bounds were fully visible, a committed layout
change animates to the new bounds center and fit scale. Active piece drags and
rotation edits do not move the camera underneath the pointer. Cropped, zoomed-in
views are preserved. Reduced motion disables the camera transition.

Geometry snapping acquires within 1.5 times the configured screen-pixel reach
and releases at 1.8 times that acquisition distance. Candidate positions favor
valid multi-edge contact and shared cutting length. A single edge can slide
along its tangent; a corner holds both axes until deliberately pulled away.
Simultaneous nonparallel constraints use a Cartesian two-line solve, including
rotated pieces. Contact requires actual finite edge/vertex contact, not merely
alignment with an extended supporting line.

Return restores the selected pattern or stack. The piece menu also offers
Return faces, Unstack, and Split faces. Return faces can select a whole stack
layer or individual model faces. Partial returns preserve surviving flat face
positions and split the remaining hinge graph into connected pieces. Changed
layers leave their stacks. Split faces removes hinges without changing the face
positions. Split fragments rotate about their own centers.

The scissors toolbar tool highlights fold edges. Tapping within 12 screen pixels
of a fold cuts that connection and pushes the side with fewer faces 12 pixels
away, perpendicular to the edge. Equal-size sides deterministically move the
second side. The larger side's world-space vertices stay fixed. The movement
eases out over 200 ms and is one undoable action. Stacks cut together when every
layer has the same fold and compatible resulting shapes; otherwise the tool
asks to unstack. Ordinary cut edges are not cuttable again.

## Stacking and scoring

Matching cut geometry can stack after translation, rotation, or reflection.
The complete cut arrangement must match, not just the outer bounding box.
Fold markings can differ. Dragging near a match previews the new layer count;
release magnetically settles the piece into the stack. The limit is four layers.
Partial overlaps remain where placed. Both affected pieces fade red over 300 ms
and return to their normal colors over 300 ms when valid again. These layouts
can be undone, but cannot be crafted until valid. A fifth layer stays
separate and overlapping rather than joining a full stack. Shared edge contact
and layers inside a proper stack remain valid.

All pieces with the same layer count share one axis-aligned stock rectangle.
Singles, doubles, triples, and quadruples use separate mint, dusty blue,
lavender, and sand stock colors. Distinct stock rectangles cannot intersect,
including their empty interior space; intersections mark both groups invalid.
Pieces within the same stock can share cutting edges. Different layer counts
cannot share cuts. The relative positions of separate stock rectangles do not change their cost.
The stock rectangle is accounting, not a free cut along its outside edges.

The HUD shows:

- **Paper:** sum of stock rectangle area times its layer count.
- **Cuts:** number of maximal continuous straight cutting segments, and their
  unique total length. Collinear overlapping intervals merge, including partial
  edge contacts. Interior boundaries between separate pieces still need one cut.
  Fold hinges need none. Shared cuts within each layer count are highlighted on the sheet.
- **Pieces:** connected physical patterns across every layer. A stack of four
  still counts as four pieces.
- **Faces:** unloaded faces / required model faces.
- **Cost:** `cutLength + 2 * straightCuts + .05 * paper + 12 * pieces`.

The weights are initial balance settings, not an external economy integration.
There is no move, time, or material budget. Craft becomes available only when
all source faces occur exactly once on valid paper. Completion folds the paper
back into the model and records the best total cost. Continuing edits remains
possible. Undo/redo covers unload, transforms, stacking, splitting, and returns;
an interrupted move is cancelled without adding a history entry.

## Dev Tools

The tune icon in the header opens the same Dev Tools in either 2D or 3D.
Settings apply immediately, are shared by all crafts, and persist across visits
and app restarts. Each Dev Tools change, including Reset settings, saves the
settings independently of craft progress:

- Perspective: on by default; off uses a 1000 mm near-parallel lens rather than
  a projection-type jump. The 50–1000 mm lens and camera distance interpolate
  together over 360 ms, preserving target-plane framing.
- Focus graph range: 2–12 hops, default 5, measured from both the current and
  starting face; selected faces and immediate neighbors remain fully visible.
- First-face fit zoom: 0.25×–1.50×, default 0.80×. 1.00× is full fit; higher
  values crop in. Changing it reframes the current selection smoothly and persists.
- Face targeting: Reticle (default) or Face normals, persisted between visits.
- Invert 3D orbit / Invert 3D pan: independent direction switches, both on by default.
- Selection orbit speed: 0.010–0.040 radians/pixel, default 0.022.
- Nearby context opacity: 0–75%, default 35%.
- Face selection limit: 1–64, default 16. Lowering it trims the current selection;
  it never removes already unloaded faces.
- Rotation step: 15°, 30°, 45°, or 90°, default 15°.
- Grid spacing: .25–4 craft units, default .5.
- Snap distance: 4–32 screen pixels, default 10; geometry uses 1.5 times this
  reach, its release threshold uses 2.7 times, and stacking uses 2.2 times.
- Animation duration: 0–1500 ms, default 700. Zero skips craft transitions; system
  reduced motion takes precedence for those transitions. Lens changes always
  interpolate to avoid a projection jump.
- Push away on unload: off by default. Enables translation during the fade,
  independently of unfolding. Both animation toggles persist with Dev Tools.
- Unfold during breakaway: off by default. This affects only the departing 3D
  piece; the live flat preview stays available independently.
- Ghost vertices: independent visibility toggle (on by default), opacity
  0–100% (default 38%), diameter 1–10 px (default 3.6), and color.
- Ghost edges: independent visibility toggle (on by default), opacity
  0–100% (default 28%), width .5–4 px (default 1.1), solid/dashed style,
  and color. Both ghost layers offer mint, ivory, dusty blue, and amber.
- Inactive background blur: 0–10 px, default 4.

The visible dot grid uses coarse 1/2/5 multiples of the snap grid, maintaining
32–80 screen pixels between dots. Model dimensions, cutting scores, and the
configured snapping precision are unchanged by this display simplification.

Reset settings restores these defaults. The four-layer stack limit and scoring
rules remain game rules rather than interaction preferences.

## Implementation

`lib/unfold_crafting/` owns the source adapter, immutable patterns and placements,
hinge search, interval-based cutting metrics, transactional session, painters,
and snapshot serialization. `lib/screens/unfold_crafting_view.dart` owns gestures, animation,
toolbars, and the two cameras. Source face identity and vertex correspondence
are retained through every layer transformation. Animation never owns state.

The model uses Flutter Scene through the GPU renderer, with double-sided materials,
back-face picking, persistent face
geometry and depth-tested ghost vertices and edge wireframes. Rendering, face-flight
endpoints, and picking share one perspective camera. A 24 mm sensor-height analog maps lens length
to vertical field of view. Picking compares actual
ray-plane depths rather than face centers. An unavailable GPU presents a retry
control; this view does not fall back to the previous painted 3D renderer.

The geometry implementation reuses the existing Region overlap predicates.
Cut accounting follows the Boost.Geometry cartesian segment distinction between
collinearity and crossings, then unions projected intervals. Crossings alone do
not merge two straight cuts. No Boost dependency is added.

Every visit starts with a fresh Chair and the saved Dev Tools settings. Layouts,
transforms, stacks, snap toggles, best cost, and undo history are held only in memory.
Only `unfold-crafting/settings.json` is loaded and saved; older craft saves are
ignored. Switching
between 2D/3D or crafts within the same visit retains the current in-memory work.
The new view adds one route and one dev-menu entry; existing crafting modules
are not modified.

## Verification

Run:

```sh
flutter test test/unfold_crafting_test.dart test/unfold_crafting_view_test.dart test/unfold_rendering_test.dart test/unfold_snapping_test.dart
flutter test integration_test/unfold_gpu_test.dart -d macos
```

Coverage includes all pillow selections, every furniture model, rigid face
dimensions, stack membership, partial returns, collinear and partial shared
cuts, persistent invalid overlaps and timed color recovery, exact undo/redo, save round-trips, actual touch dragging
and stacking, pinch cancellation, normal-based orbit selection on release, context fading, gesture cancellation,
chosen hinge paths with safe splitting, smooth lens changes, matching GPU/picking
projections, depth-aware picking, spring camera limits, rapid quarter-turns,
multi-edge locks at arbitrary rotations, and portrait/landscape controls. Coverage
also includes pure preview staging, centroid-based breakaway motion,
200 ms spins and scissor nudges, preserving the larger side after cutting,
revisiting selected faces without changing their fold tree, a current-only preview
outline, and independent fade/push-away/unfold animation components.
The native integration test checks real Flutter Scene rendering, mesh submission-order
independence, selection, unloading, and switching between the views.
