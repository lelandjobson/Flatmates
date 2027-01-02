# Modular crafting content

Craft content is authored in `assets/craft_content/source`, validated by `tool/craft_content/compile.dart`, and consumed through `lib/craft_content/generated.dart`. Adding a part or assembly does not require a new enum value, catalog branch, fold-animation branch, or furniture-rendering branch.

## Gameplay and dimensions

The standard paper remains 100 × 100 units, with a 5-unit placement grid. Double-tapping a pattern smoothly rotates it 90° clockwise. The Rotate control snaps to the nearest 5°, independently of grid snapping. Edge/vertex snapping still finds two independent contacts. Positioning and rearrangement remain free; production records cutting, hinges, and attachments.

Author the **entire cut outline**, including every side face, on a common lattice. A box's folded width is not its cutting width. Our six-face box template occupies `(w + 2d) × (2h + 2d)`. Its material area is `2(wh + wd + hd)`.

Prefer complementary envelopes and useful leftover strips over requiring every bounding dimension to divide the paper. A 65-unit envelope beside a 35-unit envelope is coherent; neither must tile the whole sheet by itself. Real polygon outlines, including their concavities and holes, determine overlap. Bounding boxes only describe envelopes, accelerate rejection, and flag possible near misses.

Existing content is frozen as revision 1. It retains the original sizes, appearance, slot identities, and material order. The published revision-2 modular family is the default for new legs, panels, desks, and chairs:

- Leg: 5 × 30 × 5; cutting envelope 15 × 70.
- Small panel: 25 × 30 × 5; cutting envelope 35 × 70.
- Wide panel: 55 × 30 × 5; cutting envelope 65 × 70.

Revision 2 was published on 2026-12-30. Existing saved objects and crafting blueprints remain pinned to their original revisions; other recipes retain their explicitly pinned references. The modular desk consumes 6,750 square units versus 6,368 previously; the modular chair consumes 6,700 versus 6,608. The improvement is coherent nesting, not a reduction in total material demand. Desk, chair, two-chair, desk-plus-chair, and screenshot-shaped jobs are included. Each job reports its own verified layout; an unresolved legacy search is not evidence that a one-sheet solution is impossible.

## Definitions and identity

Use `id` plus positive integer `revision` for every reference. IDs survive localization and label changes. Compiled published revisions cannot be overwritten or removed by the compiler. To change geometry, create a new revision, update the intended assembly references, inspect its reports, then explicitly set `published: true` and compile. Unpublished revisions remain visible in the developer preview but do not replace the player catalog.

The source schema is `tool/craft_content/content.schema.json`; the Dart compiler additionally validates geometry and graph relationships. Source records contain:

- Metadata: ID, revision, part/assembly kind, labels, publication state, work-area size, icon view, and reading cost.
- `net`: either the `box` / `rectangle` template with `[width, height, depth]`, or explicit `faces`, `hinges`, and `outline`.
- `slots`: stable slot IDs with pinned child references. Nested assemblies are supported.
- `presentation`: full component/assembly geometry as polygonal prisms or indexed 3D meshes, with explicit component bindings.
- `room`: footprint size, height, furniture/carpet category, optional occupancy profile, and optional behavior capabilities.

Flat points use paper units with x/right and y/down. Rings omit a repeated closing point. Polygons have an outer ring and zero or more holes. Curved boundaries are not supported in this version. New faces default to a 5-unit authoring lattice; legacy content is explicitly exempt. A different authoring lattice can be specified with `grid`.

A hinge has a stable ID, parent face, child face, two endpoints on their shared edge, and a signed angle in radians. The compiler rejects duplicate IDs, flat overlaps, invalid outlines, missing references, cycles, multiple parents, and non-shared hinges. Face order is not significant. Motion folds deeper descendants first and composes arbitrary-axis transforms through the tree.

The folded generic component is derived from its net, rather than inferred from the craft's name. `genericOrientation: "upright"` or `"flat"` may override the default presentation orientation. The existing slender leg defaults upright; panels default flat. Inspect the actual fold with the folding slider. Structural validation does not certify collision-free intermediate motion or all possible physical closure conditions.

Presentation coordinates are **room units**, `[x footprint, y footprint, z height]`. They deliberately need not be proportional to cutting dimensions. For a prism, provide `region`, `base`, and `height`. For another shape, provide `vertices` and indexed `faces`. A mesh's `component` identifies the leaf material path that owns it. Decorative meshes may share that path. Every leaf must have presentation geometry; unbound meshes are rejected.

An assembly can provide its presentation explicitly, as the legacy imports do. Alternatively, omit it and give each slot an optional column-major affine `transform` and optional replacement `presentation`. The compiler expands the nested meshes and prefixes their semantic paths. This is the explicit geometry substitution used when a generic folded piece occupies an assembly slot. Placement, selection, hover substitution, and material colors use those component paths, not mesh submission order.

Optional room capabilities are `roles` (`work`, `rest`, `bed`, `seat`, `cushion`, `light`, `catalog`), `activity`, `catalog`, `collisionHeight`, `restBenefit`, `throughput`, and `quality`. These control assignments, resting, residency, stacking, catalog visibility, and work behavior. Existing IDs have a centralized compatibility mapping; new furniture supplies capabilities in data. Occupancy remains explicit and supports anchored/roaming surfaces. Arbitrary mesh surfaces are not automatically converted into occupancy profiles.

## Saves and runtime

Craft nodes, produced inventory items, placed furniture, and blueprint snapshots retain content revisions. Missing revision fields in older saves mean revision 1. Revision-1 inventory keys retain their old encoding; later revisions cannot merge into old stacks. Attachment/supply checks require the slot's pinned revision. Blueprint production progress remains attached to the original serialized layout.

The generated registry eagerly indexes small metadata, with lazy JSON body decoding and cached net geometry on first use. It does not instantiate every mesh or run packing while dragging, painting, or simulating friends. The flat workspace and the offline validator share the pure Dart polygon core; the Flutter `Region` API delegates material operations to it. Rendering uses native GPU depth buffering for interactive folding and assembly views. Small inventory icons remain cached 2D projections.

## Authoring workflow

From the repository root, with Flutter's Dart SDK on PATH:

```sh
dart run tool/craft_content/compile.dart
dart run tool/craft_content/compile.dart --check
python3 -m venv .dart_tool/craft_content_venv
.dart_tool/craft_content_venv/bin/pip install -r tool/craft_content/requirements.txt
.dart_tool/craft_content_venv/bin/python tool/craft_content/analyze.py tool/craft_content/jobs/*.json --dart /path/to/flutter/bin/dart --seconds 20
```

`--check` validates the source and rejects stale generated files without writing. Published revisions are checked against their existing compiled definitions; retain these artifacts in version control. This guard is not a substitute for reviewing deletion of both source and compiled history.

Open **Room Builder → Devtools → Content** to inspect any revision, including unpublished versions. The controls provide flat paper, a fold-progress slider, GPU 3D presentation, and stored packing reports. Status, dimensions, material area, fold count, paper use, utilization, baseline paper count, and cut length are shown without tutorial prose.

Packing job JSON describes a bounded set of demands, each with a pinned craft reference, count, and paper color. Assemblies recursively expand into leaf pieces. Optional `colors` overrides use expanded paths such as `0/0/leg-0-0`; colors are separate paper resources. Optional paper dimensions/grid let authors compare other sheet formats offline; the live game's standard sheet remains 100 × 100. Jobs are limited to 32 leaf parts and configurable sheet bounds. Test realistic recipes and selected batches, not every combination of the entire catalog.

The analyzer uses a simple bounding-box placement baseline and OR-Tools CP-SAT for nesting. Grid-aligned rectilinear material uses exact occupied-cell constraints. For diagonals or off-grid legacy dimensions, only fully covered cells constrain the initial model; exact shared-Dart polygon checks reject false candidates and add pairwise conflict constraints. Every delivered witness is revalidated for containment, overlap, counts, grid translations, and color separation.

`proven_minimum_grid` means the smallest feasible sheet count was certified within the stated quarter-turn/grid search domain. `feasible_unresolved` means a valid layout exists but the search did not settle the minimum. Time limits never mean impossible. The model-building and exact-verification overhead is additional to the solver's time budget. Optimality does not extend to arbitrary continuous translations, rotations, mirroring, or resizing.

Reports include exact placements, sheet counts by color, utilization, shared-boundary-aware cut length, leftover polygons/fragment sizes, baseline comparison, and bbox-only near-miss diagnostics. Bbox near misses are not geometric infeasibility proofs. Content-reference dependencies and tool versions key the report cache; unchanged jobs reuse their reports. Runtime does not run Python or OR-Tools. Only reports and the compiled registry are bundled; source and solver tooling stay outside the application asset list.

For bounded dimension experiments, first copy the intended published sources to a new unpublished revision, update their assembly references, and adjust `tuning.example.json` and its jobs to those revisions. The example references the now-published revision 2 and must not be run against it unchanged:

```sh
.dart_tool/craft_content_venv/bin/python tool/craft_content/suggest.py tool/craft_content/tuning.example.json --dart /path/to/flutter/bin/dart --output /tmp/craft-suggestions.json
```

This enumerates a capped set of allowed changes to unpublished template dimensions, compiles temporary catalogs, and evaluates the selected jobs. The default per-part material floor is 100% of the experiment's starting area. Valid suggestions rank by sheet count, then dimensional deviation; material minimization is not the objective. Suggestions are advisory and never modify or publish source. Reports are evidence for author judgment, not a difficulty score: also inspect how many alternatives exist, useful offcuts, repeated batches, color constraints, and whether the solution is readable on a phone.

## Scope and verification

`test/craft_content` checks legacy dimensions, compilation, invalid graphs, exact polygon behavior, arbitrary hinge axes, nested mesh transforms, revision persistence, 2,000-entry lazy loading, authoring UI sizes, report witnesses, and a new JSON-only diagonal part/assembly through the real cutting/folding/saving/rendering pipeline. `integration_test/crafting_assembly_gpu_test.dart` verifies depth occlusion and draw-order independence on native GPU.

There is no player auto-arranger, scrap inventory, visual net editor, curve format, or collision-aware fold scheduler in this change. The old application modes and their exclusive assets/tests live under `archive/legacy`; its README and inventory describe restoration. The active application starts at `/room-builder`, with shared legacy dependencies retained for geometry, UI, and save compatibility.

## Publication — 2026-12-30

Revision 2 of leg, small panel, wide panel, desk, and chair is published in the generated player catalog. All 14 revision-1 compiled definitions remain byte-for-byte unchanged. Existing demo layouts retain their authored revision-1 furniture stock.

The five modular packing reports were regenerated: desk, chair, and screenshot jobs each use one sheet; two chairs and desk-plus-chair use two. Each report certifies the minimum within its grid search domain. Compiler freshness and Dart analysis pass. Content, migration, engine, blueprint, world, and inventory checks pass (51 tests). A broader crafting run also exposed existing camera, paper-pack, store, and obsolete personal-inventory UI assertions; those are outside this publication change.

## Validation record — 2026-12-29

- Compiler: 19 definitions validated; `--check` reports generated content current.
- Changed runtime code, authoring tooling, and content tests: Dart analysis clean.
- Active test suite: 921 passed, 1 skipped, 19 failures. Every remaining failure was reproduced in the preserved pre-change checkout.
- Save revision migration, inventory, placement, and named-save checks: 20 passed, including publishing a later revision without reinterpreting legacy stock.
- Native macOS assembly GPU test: passed. Tabletop occlusion and reversed mesh submission produce the expected result. Physical iOS/Android devices were not tested in this session.
- All 10 packing witnesses pass shared-Dart geometry validation; a repeated run reuses all 10 cached reports.
- Bounded tuning smoke test: passed using a temporary catalog; source files unchanged.
- Active import audit and the archive inventory pass. The archive retains 971 files with restoration information.

Remaining baseline failures:

- `test/paper_crafting/interaction_test.dart: room stays mounted behind inset crafting and restores its camera on close`
- `test/paper_crafting/paper_pack_test.dart: leaving before delivery cancels; late insufficient funds returns the pack`
- `test/paper_crafting/store_exchange_test.dart: room and crafting inventories can sell through the store tab`
- `test/room_builder/architecture_focus_test.dart: Scissors previews reticle architecture, isolates it and restores the scene`
- `test/room_builder/assignment_view_test.dart: assignment colors fade in the panel and world on double-tap removal`
- `test/room_builder/build_tools_test.dart: Build contains materials and selection owns isolation at Size(320.0, 568.0)`
- `test/room_builder/build_tools_test.dart: Build contains materials and selection owns isolation at Size(390.0, 844.0)`
- `test/room_builder/build_tools_test.dart: Build contains materials and selection owns isolation at Size(844.0, 390.0)`
- `test/room_builder/daytime_view_test.dart: direct cards append on level-up, preserve Home and copy the last plan at Size(320.0, 568.0) with PointerDeviceKind.mouse`
- `test/room_builder/daytime_view_test.dart: direct cards append on level-up, preserve Home and copy the last plan at Size(320.0, 568.0) with PointerDeviceKind.touch`
- `test/room_builder/daytime_view_test.dart: direct cards append on level-up, preserve Home and copy the last plan at Size(390.0, 844.0) with PointerDeviceKind.mouse`
- `test/room_builder/daytime_view_test.dart: direct cards append on level-up, preserve Home and copy the last plan at Size(390.0, 844.0) with PointerDeviceKind.touch`
- `test/room_builder/daytime_view_test.dart: direct cards append on level-up, preserve Home and copy the last plan at Size(844.0, 390.0) with PointerDeviceKind.mouse`
- `test/room_builder/daytime_view_test.dart: direct cards append on level-up, preserve Home and copy the last plan at Size(844.0, 390.0) with PointerDeviceKind.touch`
- `test/room_builder/demos_test.dart: Load demo menu is above Devtools and returns intact world at Size(390.0, 844.0)`
- `test/room_builder/demos_test.dart: Load demo menu is above Devtools and returns intact world at Size(844.0, 390.0)`
- `test/room_builder/move_test.dart: Move places furniture and friends at Size(320.0, 568.0)`
- `test/room_builder/proximity_focus_test.dart: Properties, Trash and Move keep beds opaque and pickable at close zoom`
- `test/room_builder/proximity_focus_test.dart: Properties, Trash and Move keep supported pillows opaque and pickable at close zoom`
