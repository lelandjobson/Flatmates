# Pipeline crafting

Open **pipeline_crafting → /pipeline-crafting** in Dev Routes. This is a separate
development experience with its own account, inventory, blueprints, and saves.
Its paper palette, dot lattice, scissors glyph, and blueprint outlines follow
the mixed-crafting experiment. Capitalism II is only a connection-mechanics reference.

## Playing

- The first visit opens a programmed desk workshop. The menu offers a blank
  pipeline, eleven example workshops (ten crafts plus a folded rug), and named save/load.
- Tap an empty square to place Add Paper, Cut, Fold, or Craft. Tap a module to edit
  it. Long-press a module to remove it; matrix undo restores the module and links.
- Tap a side/corner socket to connect adjacent modules or disconnect a link.
  Diagonals are supported. Connections have one direction and cannot form loops.
- In a workspace, tap a connected output socket, then tap paper pieces to assign
  them. Tapping an input highlights its incoming pieces. The Layers button lists
  individual pieces when they are stacked. Paper not routed or assembled is recycled.
- Select pieces and drag to move. The rotation slider turns the selection. Grid
  snapping is optional. Pinch to zoom and drag empty space to pan.
- Scissors record a cut between two taps. Select the paper first. Fold records
  two crease endpoints, followed by a tap on the flap side. Unfold opens a fold
  on selected paper. Each node records multiple operations.
- Craft nodes show a selected blueprint. Arrange the pieces manually, then use
  Assemble to mark the pieces to consume. A single outward border connection
  exports the craft to the test inventory.
- Done or Back applies workspace changes. Undo/redo is available in both views.
  The operation list allows removing a broken step and clearing missing assignments.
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
flutter test test/pipeline_test.dart test/pipeline_widgets_test.dart
```

Regression coverage for the reused tooling includes `mixed_craft_test.dart`,
`blueprint_board_test.dart`, and `paper_fold_test.dart`.
