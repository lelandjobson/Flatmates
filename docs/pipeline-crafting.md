# Pipeline crafting

Open **pipeline_crafting → /pipeline-crafting** in Dev Routes. This is a separate
development experience with its own account, inventory, blueprints, and saves.
Its paper palette, contextual grid, scissors glyph, and blueprint outlines follow
the mixed-crafting experiment. Capitalism II is only a connection-mechanics reference.

## Playing

- The first visit opens a programmed desk workshop. The menu offers a blank
  pipeline, eleven example workshops (ten crafts plus a folded rug), and named save/load.
- Tap an empty square to place Add Paper, Cut, Fold, or Craft. Tap a module to edit
  it. The trash icon clears that module. Incoming pipes stay open, and Run remains
  blocked until they are reconnected or removed. The matrix has no undo/redo controls.
- Tap a pipe between squares to connect or disconnect modules. Each crossing
  cycles through A (\), B (/), both, and neither. Illegal states are skipped; existing
  directions are preserved, and new pipes choose a legal direction. Long-press a
  module for the Connections menu when you want an explicit direction.
- Pipes have two edges with a gap between them. Active pipes fade to orange fill
  and pale orange neon edges. Crossings overlap with an opaque background sleeve,
  keeping the two pipes visibly separate. Invisible 48-pixel pads receive taps.
- The matrix and workspace use icons and numeric counters. Tooltips, accessibility
  labels, and workspace help explain the controls; menus retain descriptive names.
- New connections take all currently unassigned pieces, leaving existing routes and
  assembly choices intact. You can connect toward an empty square: its unfinished
  pipe appears amber and blocks Run until a compatible module is placed or the pipe
  is removed. Removing a destination preserves its incoming pipes as unfinished ends.
- The module matrix centers and fits the window; it has no pan or zoom. Compact
  screens scroll vertically to keep controls and connection targets easy to tap.
- Operation views open onto the paper. Drag a piece to select and move it directly.
  Tap a piece to reveal its action menu; Rotate opens a contextual angle slider.
  Unfold appears in that menu for Fold modules. Paper size and color live in Paper
  settings; the workspace no longer shows a permanent transform toolbar.
- Select paper and tap Link in its action menu to reveal little edge/corner pips.
  Drag the paper to a pip, or drag a pip onto paper, to assign the selection. Inputs
  cannot receive outputs. A canceled drag changes nothing; Unlink removes the
  selected assignments without deleting the pipe. More tools → Paper pieces can
  select stacked pieces individually.
- Used input/output pips stay visible outside linking mode. Sparse dotted lines
  show paper routes: links being edited animate in orange; other routes are faded
  and stationary. The small pips have a 48-pixel-diameter drop target.
- Piece-level routing changes only the selection. Connecting from the matrix still
  assigns all currently unassigned pieces. Unrouted, unassembled paper is recycled.
- In Cut, enable Scissors and drag a line across the grid to cut. No prior selection
  is needed; a selection limits the affected pieces. Paper missed by the line is
  unchanged. In Fold, drag a crease, then tap the flap side. A second finger cancels
  an unfinished operation and controls the camera instead.
- Inside workspaces, pinch or use the mouse wheel to zoom. The grid subdivides or
  coarsens in powers of two, following the older crafting workstation. Snapping and
  the scale bar use that same spacing; the bar spans exactly one cell and labels
  its size in units. Snap, fit, and optional zoom buttons are in More tools.
- In Craft, dragging empty space measures distances, snapping first to nearby paper
  or blueprint vertices and otherwise to grid points. Measure also lets a ruler
  start over paper. Measurements are temporary and consume no turns. Blueprint
  zoom remains enabled; two fingers pan and zoom without altering pieces.
- Craft nodes show a selected blueprint. Arrange the pieces manually, then use
  Assemble to mark the pieces to consume. A single outward border connection
  exports the craft to the test inventory.
- Done or Back applies workspace changes. Undo/redo remains available inside workspaces.
  More tools → Recorded operations allows removing a broken step and clearing
  missing assignments.
- Run replays one batch. Cancel during animation spends nothing. Each successful
  run buys the source sheets, refunds scrap, and adds the completed crafts together.

## Geometry and validation

`PipelinePaper` owns unfolded material geometry and fold joints, plus a separate
rigid placement. Fold faces that remain physically connected cannot be routed
independently. Cuts through folded paper act on every selected layer. Connected
components are determined by unsevered shared edges in unfolded coordinates.

Paper area is conserved through operations. Recycling refunds half each physical
piece's material area, rounded down; holes subtract area and layers count separately.
The pipeline opts into sub-unit cutting precision and continuation of partial cuts.
Other callers retain their existing cutting defaults.

Craft matching integrates a polygon arrangement, including holes and disconnected
contours. Exact blueprint-part matches are standard crafts; alternative silhouettes
are variations. Overlap requires an authored allowance, including folded layers.
The rug permits two layers; other initial blueprints default to one. Variations
retain their assembly signatures but have no attribute bonuses yet.

Upstream changes replay downstream programs. Missing targets and assignments block
production rather than silently binding to a different piece. The editor displays
the valid prefix of an invalid program so it can be repaired.

## Turns

Timing is computed independently from animation and money. Each cut, fold, and
unfold takes one turn. Add Paper and Craft each take one turn per batch. Translation
and rotation share one setup turn per node: zero when neither is recorded, otherwise
one regardless of how many moves or rotations are recorded. Automatic recycling and transport are free.
The timing policy is isolated so these costs can change when time becomes an economy.

Independent branches run concurrently. A module starts when every upstream module
has finished; batch duration is the latest finishing time. The overview also shows
total work turns (the sum across all nodes). The desk takes five turns: one for paper,
three for cuts, and one for assembly. Timing is currently informational.

## Persistence and integration

Versioned JSON lives under the platform application-support directory in
`pipeline-crafting/`. The draft is saved after edits. Named setups and the account
are separate: loading a setup never rewinds money or inventory. Writes replace
files atomically; failed account writes do not publish in-memory rewards. Corrupt
files are not overwritten during loading. The explicit test-account reset preserves setups.

The evaluator is independent of widgets and exposes node results, routing origins,
errors, products, recycling, and timing. `PipelineEconomy` is the eventual integration
point; the prototype uses `PipelineAccount`. Board cells are coordinate sets rather
than a fixed nine-node representation.

Run the focused tests with:

```sh
flutter test test/pipeline_test.dart test/pipeline_widgets_test.dart test/pipeline_mobile_test.dart test/pipeline_gestures_test.dart test/pipeline_routing_test.dart
```

Regression coverage for the reused tooling includes `mixed_craft_test.dart`,
`blueprint_board_test.dart`, and `paper_fold_test.dart`.

## Friend crafting integration

The standalone demo keeps its existing grid, examples, account, saves, and
editing behavior. The room builder uses a separate friend-owned grid, opened
from a Work schedule card in Properties. Skill levels 1–4 provide 3, 6, 9, and
16 squares with 9, 18, 27, and 48 actions shared across all nodes.

Game boards use one operation type per module: Add Paper, Cut, Fold, Move,
Rotate, Unfold, or Craft. `limits.dart` validates module capacity, operation type,
and the aggregate action count. The node editor applies the same rules before
recording a change, and undo/redo restore the count. Module placement, paper
routing, and camera gestures do not consume actions; sheets, recorded commands,
and assembly selections do.

Work executes when a scheduled slot completes. The linked floor/furniture
location determines output quantity and quality. Room-builder settlement uses
its own ledger and atomic world save; it does not affect the demo account.
Physical work-area geometry and connection routing have been removed. See
`room-builder.md` for schedule, location, production, and migration rules.
