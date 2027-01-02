# Paper crafting and the room economy

Room Builder now uses physical paper, semantic components, shared work areas,
slot inventories, and daily rent. The standalone pipeline and unfold routes keep
their own behavior and state.

## Crafting blueprints

P is a free authoring workspace. Paper samples, cutting, folding, and assembly
consume no inventory or daily work. Finished components stay on the canvas;
finished assemblies stay in their 3D viewports with a full progress bar.
Authoring products cannot be stored, sold, or placed in the room. Actual products
come from friends executing saved crafting blueprints.

The room view’s scrollable work-area tabs on the right open inset panels with
rounded corners on all sides and the blurred 3D world visible around every edge.
They do not push a navigation route. Store and Library use the same panel
container, entering from the left; crafting enters from the right.
Devtools → UI theme → Crafting inset sets the margin as a percentage of the
shorter screen edge (3.5% by default), saved with the world's UI preferences.
Opening takes 560 ms and closing 440 ms, with blur and sliding synchronized.
The active tab, exposed background, Escape, or Back dismisses the panel with its
world camera preserved. There is no X. Reduced motion opens/closes immediately.
Panels keep their diagonal gradients and centered, full-width content beneath
floating tabs. Store is dark purple, Library dark green, and crafting retains
its workspace's dark pastel theme and configurable floating controls.
There is no bottom crafting button. Each right-side tab opens that specific
workspace; tabs use the workspace palette and display only its short designator.
The last viewed workspace is saved per world outside gameplay undo history.
The room and crafting rails share screen-space top/bottom anchors and a session
scroll position, so opening or closing crafting keeps visible tabs at the same
vertical positions, including on devices with safe-area insets. Selecting a tab
already in view does not recenter the rail.
Crafting has no top area/settings bar; workspace switching uses the side tabs.
Left-side tabs
scroll vertically and read bottom to top. The active tab is white with black
text; every tab has a rectangular strip along its left edge matching its canvas
background. Dark pastel themes cycle in creation order and stay stable across
removals and saved worlds. Crafting scroll regions hide scrollbars while keeping
wheel and touch scrolling. Personal is P; furniture workspaces receive stable
letter designators (A, B, …, skipping P, then AA, AB, …). Furniture names remain
in accessibility labels. Tabs retain each workspace's camera during the session and clear transient
piece selections when switching. A removed workspace falls back to P.

Each area initially fits its visible contents, including placed crafting blueprints
and papers outside the area. Empty areas start centered on the full crafting area.
Returning to a visited tab preserves its camera pose. Panning is
unrestricted in every direction; Fit remains available to frame existing work.
A small top-center minimap draws the area and a white outlined, translucent
camera rectangle, clipped to the area's bounds. It fades in over 50 ms while
panning or zooming, holds for 250 ms after release, then fades out over 150 ms.
It paints only these rectangles, not a second copy of the scene.

The toolbar provides Select, Marquee, Crafting blueprints, Paper, the existing
pattern/assembly catalog, and Canvas tools. Controls wrap on narrow screens.
Personal crafting and isolated blueprint editing have no inventory controls;
tangible personal stock remains accessible through Room Builder inventory.
Paper swatches provide free samples of every color without requiring stock.
Production work areas retain Inventory for their supplies and finished goods.
Their canvases accept saved crafting blueprints only; stock transfers continue
through inventories.

Sheets can overlap or extend beyond the crafting area. Invalid sheets glow red;
both sheets in an overlap update during dragging, including incoming paper
previews. Their positions survive drops and saves, and sheets outside the grid
remain draggable. Move them back into a valid layout before cutting on them or
saving a blueprint that uses them. Merely touching sheet edges remains valid.

Marquee offers Rectangle and Polygonal lasso. Rectangle captures intersecting
visible geometry. Lasso finishes by returning to its first point, double-tapping,
or using its check action. Escape cancels selection. Selected groups can move or
be saved. Saving includes the full upstream construction of the selected outputs,
including source sheets, cuts, folds, and nested assembly components. Relationships
are recorded by actually assembling things; no route drawing is needed.

A crafting blueprint has a stable ID, immutable numbered revisions, and a
1–5-letter uppercase designation. Designations need not be unique. Its tile is a
grid-backed horizontal strip of output icons with circular lower-corner counts.
Different color compositions stay distinct; consumed intermediate components do
not count as outputs. Incomplete drafts persist, but cannot publish until their
outputs and dependencies are complete.

Dropping a saved crafting blueprint into a work area previews and places its full
layout footprint. Placements must fit the area and cannot overlap. Double-tapping
one opens its isolated editor, hiding other placements. Save updates the shared
library definition and every linked placement. Save As creates an independent
definition. Cancel discards the draft. Closing the panel preserves an unfinished
draft. Dropping a blueprint into P opens a linked draft; subsequent blueprint
drops append graphs with fresh identities. New paper, cuts, and assemblies can
also be added to that draft.

Select moves parts. Double-tapping a pattern animates a clockwise quarter-turn
without opening rotation controls. Rotate exposes a handle linked to the center
pivot and snaps to the nearest 5 degrees, independently of grid snapping; Mirror preserves
the part's center. Source cut geometry is retained independently of a folded
part's current location. Moving sheets carries their cut geometry. Two-contact
snapping combines constraints from paper edges, cut boundaries, and other parts,
including corners formed by separate objects. Valid two-contact snaps take
precedence over vertex, single-edge, and grid snaps. Contact markers show both
matches; snap tolerance remains 16 screen pixels at every zoom.

### Folding and spatial assembly

A single tap selects a cutout. A pinch beginning over the selected cutout scrubs
its fold graph. If initial finger separation is d0 and current separation is d,
progress is `clamp(1.5 * (1 - d / d0), 0, 1)`. Leaving two-thirds of the starting
gap is 50%; leaving one-third is fully folded. Releasing above 50% completes the
sequence; at or below 50% it returns flat. Pointer cancellation also returns flat.
Double-tap and the Fold action perform the complete sequence.

Hinges fold sequentially, deepest leaves first, with parent transformations
carrying folded descendants. Collision-aware fold ordering is deliberately
reserved for a later geometry-analysis pass. Flat crafts have no hinge work.
Animation does not grant products or charge work independently of the engine.
Completed generic components use the shared corner view (or their configured
clearer default view).

Assembly blueprints are clipped 3D viewports with subdued empty-slot geometry.
They use Flutter Scene's GPU depth buffer for component occlusion, matching the
isolated unfolding view. Loading and failure never substitute the whole-face
Canvas sorter; an unavailable GPU exposes a retry icon. Headless widget tests
exercise controls and state, while native integration tests verify rendering.
Dragging a compatible component over one previews the nearest empty slot's
geometry, orientation, and size; leaving restores its generic appearance.
Dropping commits the component to that exact slot. Slot identities and nested
material paths preserve colors in assembly viewports, inventory icons, produced
items, and placed furniture, independently of mesh draw order.

Double-tapping an assembly grows it into an isolated 3D editor. Select, Orbit, Pan,
and Move use icon controls. A selected component can move to an empty compatible
slot; Remove or dragging it off the viewport detaches it into a free position
beside the assembly. If there is no space, removal is rejected atomically.
Nested assemblies retain their own attachments and can be opened separately.
Removing two differently colored table legs and attaching them in exchanged
positions changes the saved and produced color arrangement without extra work.
Reduced motion skips the focus/folding settling animations.

## Production, stock, and placement

Desks and carpets retain their work areas and inventory capacities. Small, medium,
and large areas are 2×2, 4×4, and 6×6 sheet-sized bounds with 3, 6, and 9 item slots.
P remains 10×10 sheets with 16 inventory slots. Paper counts have unlimited
quantity storage. Craft stacks hold 100 identical products; ordered component
colors and legacy variation signatures distinguish stacks.

Friend assignments retain their existing shared daily work allowance. Production
compiles a blueprint's final dependency graph, rather than replaying exploratory
pointer movements. A cut costs its newly required boundary length, excluding
existing paper and retained cut edges. Each hinge costs one work unit; each
attachment costs ten. Translation, camera movement, editing, removal, and
superseded operations add no production cost.

An instance reserves the source sheets for one batch when work begins, then
retains its current operation and partial progress across phases and saves.
Runnable instances share the area's budget in persisted round-robin order.
Outputs enter that area's inventory. Full inventory retains undelivered products
and blocks another batch, without consuming another set of sheets.

Running batches pin their starting revision. Idle placements adopt valid shared
edits immediately; active placements adopt them between batches. A larger revision
that does not fit pauses that placement after its current batch, with an actionable
placement error. Moving it to sufficient space allows the update. Draft edits do
not alter production state. Blueprint mutations use the existing world save and
undo transaction path.

Existing saves retain a lossless snapshot of their old crafting layouts. Old desk
programs are wrapped as imported blueprint placements with a compatibility runtime,
keeping their paid materials and partial work. An ambiguous in-progress import
waits for its existing work to finish before switching to a revised recipe.
Personal completed items, cutouts, and supplied ingredients are credited once to
inventory (including overflow when necessary); identifiable uncut sheets are
refunded. Remaining layouts become free drafts. Previously spent work and cut
sheets are not refunded. Old saves without construction provenance must complete
that construction in the editor before publishing a new reproducible revision.

Inventory is the second Room Builder toolbar button, beside Build. Personal stock
sits directly above the toolbar. Object inventories start as 48-pixel inventory
icons at their projected anchors. Clicking an icon expands its compact stock
panel; tapping the icon again closes it. Inventories show only square item slots
and counts, with no headings or selected-item title rows. Only one object panel
opens at a time, and leaving the visible
world area collapses it without reopening it when the object returns. Icons and
open panels accept stock drops without requiring the destination to be opened.
Transfers with one available item happen immediately; larger transfers use the
quantity picker. Capacity and stock are revalidated at commit. Trash still asks
for confirmation.

Dragging a craft out over the world shrinks its inventory icon into a springy
3D hologram beneath the pointer. Its footprint and color indicate validity.
Release commits at that location without moving the camera; invalid drops,
returns to the source inventory, pointer cancellation, and Escape preserve stock.
Reduced motion skips the pop. Clicking or tapping a craft instead keeps Inventory
open and selects reticle placement. Its full name floats above the slots with the
shared dark halo and shadow; tapping the world commits the valid reticle preview.
Stock is consumed only after successful placement. The Build catalog contains
architecture; components and furniture come from Inventory.

## Property and economy

Square floor tiles expand property, support objects, and collect/house friends
without walls. The floor/volume distinction controls generated walls, logical
rooms, and doorway connectivity. Place a square volume over an existing square
floor to enclose it without duplicating its floor or occupants. Architecture uses
white paper: one sheet per floor or wall, five for a square volume, four for a
triangular volume, and four to enclose an existing square floor. Recorded payments
determine demolition refunds. Nonempty work-area hosts cannot be removed.

The shop sells 10-sheet packs: white paper for one coin, solid colored paper for
two, and patterned paper for three. Blueprint knowledge comes from reading
freely readable Library books, independently of paper stock.
The Store icon lives on the world's left-side tab rail. Its gradient panel
is inset over the blurred, unchanged 3D viewport; Escape, Back, the exposed
background, or its active right-edge Store tab dismiss it. The active tab keeps
the same vertical anchor and floats over the full-width content. Tapping the centered paper once purchases a
10-sheet pack after its departure animation; supply tiles buy immediately.
Successful purchases deduct their price and add paper to the personal inventory. There is no basket, quantity
stepper, or checkout. Each purchase is one save notification and undo step.
The Library has its own left-side room tab below Store. Store category icons
appear only when emergency Supplies are available, to switch between Paper and
Supplies. The wallet is centered at the top; there is no
inventory counter. Unaffordable price tags use a red amount and coin icon instead
of a separate insufficient-coins message. Other actionable purchase errors remain.
A short purchase confirmation and haptic feedback acknowledge
success. Unaffordable, busy, and full-inventory purchases are disabled;
the controller rechecks these conditions before changing any state.
Shop deliveries count both craft stacks (including migration overflow) and
nonempty paper colors against the personal inventory's 16 displayed slots.
A new color needs a free slot; an existing color can accept more sheets when
at capacity. An already overfull inventory must be reduced before buying paper.
Books and learned blueprint knowledge use no inventory slots. Emergency paper
uses the same space check. Paper quantities within each color and existing saves
remain unchanged. Closing or reopening the store does not alter completed purchases.
`SideWorkspace` remains reusable for additional non-3D pages.

Paper browsing uses a vertical cover flow within three wrapping collections:
Basic colors, Pastel, and Patterned. Horizontal swipes or adjacent collection names change
collections; vertical drags, mouse-wheel scrolling, or tapping a neighboring swatch select
paper without purchasing. Tapping the centered pack purchases it. Each collection remembers its selection. The centered
sheet faces the viewer squarely at 90 degrees. Papers are two-thirds their
previous side length. The neighboring sheets start at 25 degrees from edge-on,
with opposite X rotations above and below center. More distant sheets flatten
into the stacks. Continuous rotation and depth recession pull the next sheet
forward while retracting the previous one. Larger center gaps use projected
bounds, including the visible 3–5 pixel cut edges; short landscape views adapt
the gap to retain the nearest sheets. Stable layer keys and center-out painting insert each incoming/outgoing sheet
beneath its stack. Farther sheets paint above it so all of their edges remain
visible, including during transitions; the next sheet may be partially covered.
Motion follows drag position and settles over 320 ms; reduced motion skips
settling. Packs have neutral transparent plastic wrap, including sealed seams,
corner folds, and a diagonal reflection. The paper name appears at the top right
of the pack, with coin price and quantity along its lower edge. These labels
are only instantiated as a sheet approaches the center, fading with proximity.
Black or white ink is selected by contrast against the paper color; translucent
matching backings keep the print readable over patterns.

A single tap on the settled center pack slides it offscreen to the left over
360 ms. Funds and capacity are checked before departure and again before the
atomic inventory/coin change. A pack underneath starts at 90% size, then grows
to full size over 180 ms after delivery. Repeated taps cannot queue duplicate
purchases. Navigating away or disposing before departure completes cancels the
undelivered pack; a late validation failure brings it back without a charge.
Reduced motion skips both animations. Accessibility activation performs the
same purchase. The raised footer contains only the current collection and its
two neighbors. Name size (76–100%) and opacity (70–100%) follow the fractional
horizontal page position continuously, like the friend carousel. There are no
scrollbars.

Devtools' Paper neighbor angle (25 degrees by default) and Paper fan range
(three positions beyond the nearest sheet) update the preview live and persist
through the universal settings Save button. The earlier center-angle setting
migrates to the new 25-degree neighbor default; saved new controls retain their
values. The [Cover Flow reference](https://addyosmani.com/blog/coverflow/) informed
the front-facing center, mirrored stacks, and depth-based transitions.
Stripes, dots, and gingham use grey ink on white paper and retain distinct
material IDs in inventory and saved pipelines. Their procedural patterns appear in the store
and unfolded crafting sheets; folded 3D materials currently use their base color.

### Store inventory and exchanges

Paper purchases give one medium haptic on success and animate into the bottom
inventory tray. The tray shows two 48-pixel rows, snaps scrolling to whole rows,
and uses a two-pixel scrollbar. Buying a new stack requires free space; existing
paper stacks can grow at capacity. Store and Library have separate tabs on the
left edge of the main room UI, also accessible from crafting. The store contains
paper purchases, emergency supplies when available, and the inventory tray; books
open in the standalone Library without store controls. Reading energy appears in
the reader header.

Drag inventory stock onto the store tab in the room or crafting view, or onto the
store's product area, to open a sale exchange. Outside taps and Cancel dismiss
without mutations. Paper sales and inventory transfers use ten-sheet increments;
All leaves any remainder. The exchange displays the total refund before Sell.
Paper refunds 100% of its catalog purchase price. Crafts use their
recursive sheet-area material value and paper colors, rounded up to a whole coin
(minimum one). Books are not purchased, held in stock, or sold.
Sales use the same atomic save/undo path as purchases and revalidate stock.

Both paper packs and book volumes fade by five percentage points per position
away from center (100%, 95%, 90%, ...), interpolating during movement. The shared
`RoomUiTheme.coverFlowOpacityStep` preference is saved with the world and exposed
as Cover flow fade in UI settings. Purchase and exchange price tags use
`ShopPriceTag`: black background with gold text/icon when affordable and red
text/icon when unaffordable; sale quotes remain gold.

### Library and reading

All current catalog books (Bedroom, Lighting, and Rugs) are freely readable,
regardless of coins, inventory space, or legacy ownership. Opening is not a
purchase and does not learn recipes. Retired `book/...` shop IDs cannot charge
coins; future book discovery can be added separately.

The Library uses horizontal, cyclic overlapping stacks. It shares the paper
neighbor-angle and fan-range settings, smooth recession, and center-out painter
order: each arriving book slides beneath the farther books. The centered cover
is face-on, with a wider gap (double the previous preferred gap, constrained on
small screens) before the adjacent stack. Side-stack spacing accounts for the
projected cover and slab thickness, leaving the next cover visible and tappable
while farther books still overlap it. `BookVolume` uses a consistent camera
convention: positive Z faces the viewer and negative Z recedes. Front/back covers
and page edges form a closed slab instead of an inverted extrusion. Faces paint
directly through their perspective transforms; raster image filtering drops
steeply angled cover regions and must not be applied to these transforms. Distinct
vector cover illustrations show a bedroom scene, a lamp, and a woven rug, with
decorative print lines, with no text on the covers.

Tapping the centered book zooms it from its actual cover-flow bounds into the
reader over 420 ms while darkening the background, then opens its front cover.
The hidden flow retains its library frame while the reader is open. Returning
lands in the current flow bounds with no extra cover-scale animation, so restoring
the library header does not shift the book.
Pinch zoom ranges from 1× (the default view) to 3× (`BookWidget.maxZoom`). At 1×,
swipes navigate; above 1× they pan, bounded to the enlarged viewport. Double taps
on a left or right page turn in that direction at any zoom. Turning past either
inside cover closes the book and returns to the flow; the X also returns. Inside
covers use the outer cover color lightened by 16%. Reading gestures and energy
remain unchanged. Reduced motion skips entrance and turn animations. A desired
craft routes to the relevant page directly.

Authored book pages hold one, two, or four craft illustrations. Bedroom has two
pages of two crafts; Lighting has one Lamp; Rugs has four rug/carpet patterns.
Known starter recipes remain available and appear with green outlines. Page
ornaments are deterministic pixel marks rather than readable placeholder text.

A stationary touch or primary mouse hold starts after 200 ms. Reading outlines
fade in over 150 ms; a five-second scan descends through the illustration and
leaves animated pixel noise behind. Release, leaving the illustration, pointer
cancellation, app backgrounding, or leaving the reader pauses reading. The scan
line retracts over 200 ms while earned progress remains. Resuming returns the
line to the saved position over 200 ms for free. Completion learns only that
craft, wipes the noise downward over 200 ms, and leaves a permanent green outline.
The completion wipe no longer requires holding. Reduced motion removes animated
noise and decorative travel but preserves the reading duration.

`CraftDefinition.readingEnergyCost` is per-craft metadata, initially 25. The
player has a shared 0–100 reading-energy pool, distinct from crafting work,
refilled only on the night-to-new-day transition. Energy drains proportionally
to newly earned progress; zero energy pauses the hold. Reading known recipes is
free and has no effect. `beginReading`, `advanceReading`, and `endReading` enforce
book membership, one active reader, energy, and production/save locks without
requiring a renderer. Progress/energy checkpoints occur every 250 ms and on
interruption; each hold has one undo snapshot. Visual frames do not mutate the
world. Energy and progress are persisted in `paperEconomy.library`. The legacy
owned-book field is retained for lossless save compatibility, but no longer
gates reading or occupies inventory slots. Existing unlocks remain intact.

Fresh worlds receive 20 coins, 36 white sheets, two sage and two rose sheets,
one desk, and two beds, with the
basic recipes unlocked. Furniture starts in the personal inventory, ready to place.
Loading or converting an existing world preserves its supplies without granting
the starter supplies again.
A stranded world with no paying resident, coins, or white paper can refill one
emergency sheet; repeated claims cannot accumulate stock.

Friends receive up to 10 XP for successful daytime activities, proportional to
time spent, and another 10 for successful home/sleep. Fractional XP persists
until a whole point accrues. Working must advance
production to qualify. The next progression level costs 50 × current level XP.
Progression level is separate from encounter unlock level and archived pipeline
skill. Reaching levels 2 and 3 appends a daytime assignment card directly on the
friend card, copying the preceding location into an independent slot. Each card
opens the world Picker. Spending capacity is:

`floor((3 + 2 × (progression level − 1)) × (0.5 + happiness / 100))`

Room and object rents add together, each configurable from zero to 20. A refused
visit costs five happiness per full period and gives no location income, XP, or
work. Accepted rent above 75% of capacity costs two happiness per full period,
alongside contextual relaxing/rest gains. Daytime rents and happiness effects also scale
with elapsed time, retaining integer remainders across subdivisions and saves.
Housed friends pay five coins overnight, with one additional coin at happiness
70–89 or two at 90+. Three consecutive nights below 20 cause departure. Identity
and XP persist; after a full day away, invite the friend into an affordable home
through the existing invitation controller. Returning happiness is 40; the legacy
Finances UI is currently hidden.

The main toolbar now exposes Statistics in place of the room-rate UI: Noise,
Comfort and Quality appear as world heat maps. Rate controls, financial badges
and the old revenue tint are hidden; existing saved rates and accounting remain
unchanged. Consumed paper's catalog value remains an expense for reporting,
never a second wallet debit.
Phase settlement stages the entire world and persists before publishing any
money, XP, production, happiness, or time changes. Loading and animation never
advance the clock. Phase boundaries clear undo history.

## Persistence and compatibility

World JSON version 9 includes `paperEconomy`: spaces, sheets/cuts, routes,
ingredients, pending outputs, inventories, paper, balance settings, rents,
placement provenance, income, costs, and settlement records. Friend progression, daytime subdivision count, fractional reward remainders,
and departure state accompany identity and schedules; `dayTick` stores exact
sixths of daytime and a separate sleep boundary. Named Saved worlds
snapshots use the same serialization.

Versions 1–6 upgrade after existing geometry migrations. Preserve placed objects,
friends, wallet, drafts, and earned inventory. Archive friend programs without
running them. Convert unplaced architecture stock to white-paper credit and move
furniture into item slots. Migration overflow is withdrawal-only, preserving all
items beyond the normal slot limit. Save-file backups precede upgraded autosaves;
named snapshots remain independently readable. Versions 7–9 do not repeat economy migration rewards. Version-7 schedules upgrade
to one active daytime assignment while retaining inactive slots for expansion.
Home/sleep uses residency. See [Room builder](room-builder.md#friend-schedules-and-day-phases).

`RoomBuilderController(paperGame: true)` creates a fresh paper world. The default
constructor remains a sandbox fixture for the existing renderer/geometry demos;
the main room store creates paper worlds and older persisted worlds upgrade.
Opening paper controls in a sandbox converts its current stock explicitly.

## Verification

Focused coverage lives in `test/paper_crafting/`: net area and hinge structure,
edge savings, holes, semantic/color assembly, ingredient returns, nested routing,
partial production, capacity, transfers, migration, bare-floor housing, rent,
XP, departures, and failed-save atomicity. Widget tests cover 320- and 390-wide
phones and landscape, shop/paper paging, and opening the integrated workspace.
`integration_test/paper_crafting_test.dart` checks native GPU previews, punching,
folding, and save restoration after the fold-to-icon transition. Room-builder
regressions continue to cover partitions, doorways, furniture supports, movement,
friend schedules, and Saved worlds.

`integration_test/crafting_assembly_gpu_test.dart` checks that the tabletop
occludes the colored leg caps and that reversing mesh submission order leaves
the image unchanged. Run with `flutter test
integration_test/crafting_assembly_gpu_test.dart -d macos`; optionally set
`--dart-define=ASSEMBLY_GPU_SCREENSHOTS=/tmp/assembly` for native captures.

## Content authoring

Parts, fold graphs, stable assembly slots, and furniture presentation now come from versioned JSON. See [Modular crafting content](craft-content.md) for compilation, packing analysis, bounded dimension experiments, revision migration, and the Content developer preview. The modular leg, panels, desk, and chair use published revision 2 for new crafting; saved content keeps its pinned revision. Double-tap turns patterns 90° clockwise; fine rotation snaps to 5°.
