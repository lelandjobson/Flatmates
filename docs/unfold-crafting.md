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

Toolbar and piece actions use icons with tooltips and accessible names. In 3D,
Orbit drags the camera and Select supports immediate individual face taps and
dragging a marquee. Left-to-right drags use a solid outline and require the
entire projected face to fit inside the rectangle. Right-to-left drags use a
dotted outline and include any projected face intersecting the rectangle,
including enclosed faces and edge contact. Tapping a selected face deselects it. Selection defaults to
16 faces; marquee adds only as many faces as the remaining allowance permits.
Marquees always select through the model, including occluded faces. Individual
taps select the visible face under the pointer. Two fingers pan and zoom. Scroll zooms.
Unload converts the selection's connected components into flat patterns. The
hinge search first tries a non-overlapping net for each component, with at most
six faces per current furniture part. If a connected component cannot be
flattened together within the search budget, it splits into valid connected
subnets; every selected face still unloads exactly once. This bounded search
does not promise the global minimum number of patterns. The 3D fold-edge preview
is currently disabled; Alternate changes the preferred root. The selection
status previews the resulting pattern count. Removed faces leave deduplicated
ghost vertices and edge wireframes, depth-tested against remaining geometry.

Selecting faces also stages an unfolded silhouette in the blurred sheet view.
It occupies available space beside existing pieces, without changing ownership,
score, or undo history. Selection and Alternate changes smoothly retarget the
background camera to the preview's padded bounds. Unload commits exactly this
placement. Staging checks the rectangular paper bounds of other layer counts.

Double-tap empty background, or use 2D/3D, to change focus. The inactive view is
blurred and ignores input. Cameras retain their own pan and zoom. Unload no
longer flies polygons onto the sheet. Each connected piece breaks away along
the vector from the original craft centroid to the selected group's centroid,
decelerates into a float, and fades away while keeping its original shape.
Breakaway uses half the configured animation duration (350 ms by default),
with travel capped at 13.5% of the model diagonal. A centered
group uses its root face normal as the fallback direction. Flutter Scene renders
the departing geometry with depth testing. Optional local unfolding can be
enabled in Dev Tools, but is disabled by default. Return still flies faces back from
the sheet. Reduced motion skips transitions.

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

- Face selection limit: 1–64, default 16. Lowering it trims the current selection;
  it never removes already unloaded faces.
- Rotation step: 15°, 30°, 45°, or 90°, default 15°.
- Grid spacing: .25–4 craft units, default .5.
- Snap distance: 4–32 screen pixels, default 10; geometry uses 1.5 times this
  reach, its release threshold uses 2.7 times, and stacking uses 2.2 times.
- Animation duration: 0–1500 ms, default 700. Zero skips transitions; system
  reduced motion takes precedence.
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
endpoints, and picking share one orthographic camera. Picking compares actual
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
and stacking, pinch cancellation, directional marquees, matching GPU/picking
projections, depth-aware picking, spring camera limits, rapid quarter-turns,
multi-edge locks at arbitrary rotations, and portrait/landscape controls. Coverage
also includes pure preview staging, centroid-based breakaway motion,
200 ms spins and scissor nudges, and preserving the larger side after cutting.
The native integration test checks real Flutter Scene rendering, mesh submission-order
independence, selection, unloading, and switching between the views.
