# Paper crafting and the room economy

Room Builder now uses physical paper, semantic components, shared work areas,
slot inventories, and daily rent. The standalone pipeline and unfold routes keep
their own behavior and state.

## Crafting

The room view’s scrollable work-area tabs on the right open an inset, rounded workspace over the room, with a
blurred 3D view visible around its edges. It does not push a navigation route.
Devtools → UI theme → Crafting inset sets the margin as a percentage of the
shorter screen edge (3.5% by default), saved with the world's UI preferences.
The top-right X, Escape, or Back dismisses it and returns to the room with its
camera preserved. Reduced
motion opens/closes immediately. The canvas uses its workspace's dark pastel
theme, with the room UI's configurable floating panels and centered controls.
There is no bottom crafting button. Each right-side tab opens that specific
workspace; tabs use the workspace palette and display only its short designator.
The last viewed workspace is saved per world outside gameplay undo history.
The room and crafting rails share screen-space top/bottom anchors and a session
scroll position, so opening or closing crafting keeps visible tabs at the same
vertical positions, including on devices with safe-area insets. Selecting a tab
already in view does not recenter the rail.
Previous/next arrows inside crafting cycle through areas and wrap at either end.
Left-side tabs
scroll vertically and read bottom to top. The active tab is white with black
text; every tab has a rectangular strip along its left edge matching its canvas
background. Dark pastel themes cycle in creation order and stay stable across
removals and saved worlds. Crafting scroll regions hide scrollbars while keeping
wheel and touch scrolling. Personal is P; furniture workspaces receive stable
letter designators (A, B, …, skipping P, then AA, AB, …). Furniture names remain
in the selected workspace header and accessibility labels. Tabs retain each workspace's camera during the session and clear transient
piece selections when switching. A removed workspace falls back to P.

Select chooses and drags pieces. Its action menu starts with Move, selected by
default. Rotate switches to the shared rotation ring, snapped to 15 degrees;
Move switches back to dragging. There is no separate Transform tool or Rotate 15°
button. Dragging blank canvas pans the camera; there is no separate Pan tool.
Rapidly double-clicking or double-tapping a placed blueprint (within 220 ms)
toggles between Move and its rotation gizmo without changing its angle. A single
tap still selects immediately and preserves the selected blueprint's current
mode; dragging or switching tools clears the double-tap sequence.
Rotation and mirroring preserve the piece's center. The action panel includes
Punch/Fold, Mirror, Duplicate, Delete, and item storage or assembly orbit where
applicable. Duplicate copies blueprint geometry without cloning spent work or
ingredients; cutouts duplicate as reusable patterns, and finished item copies
withdraw matching inventory. Sheet copies consume new paper.

Blueprints opens a centered, searchable catalog. A small swipeable category strip
selects Components, Furniture, or Rugs; tapping a category centers and activates it.
The row above contains draggable items with 85%-opaque backgrounds and paging carets.
Returning a dragged blueprint to the catalog cancels placement. Search uses the device keyboard and ranks close
name matches, including minor misspellings. Tiles combine their unfolded outline (ingredient outlines for assemblies) with a
shaded corner-isometric preview of the finished object. Loose items and inventory
use the same finished-object view. Selecting a tile shows an outline at the square reticle. The browser
collapses to clear the canvas, retaining its search when reopened. Pan to aim,
then tap away from the reticle to place the preview. Tapping near the reticle
opens rotation/reflection actions; tapping away dismisses those actions first.
Craft definitions provide a full name and a stable short name shared by blueprints,
patterns, and finished items: for example, Small panel / PNL-SM. Search matches both;
tooltips use full names. Previews and placed parts show the same short label above their bounds. Names shrink to
fit the piece width, with opaque backing matching the current crafting canvas.
Canvas tools → Piece names toggles these labels; the preference is saved with
the world's UI settings.

Paper and finished crafts share the same Inventory grid in the crafting workspace
and Room Builder. Only occupied rows and the last row's spare slots are shown;
there are no separate paper pages or side trays. Drag paper from Inventory onto
the canvas to preview the snapped 100×100 sheet: a 100 ms pause, an accelerating 180 ms outline expansion,
then a 400 ms fade to a translucent fill. The outline and fill turn red when
the snapped sheet overlaps another sheet or extends outside the crafting area,
using the same placement validation as the drop. All invalid-placement colors
fade in and out over 200 ms, independently of the reveal animation. The reveal runs independently of input;
quick drops commit immediately and reduced motion shows the full preview at once.
Moving back over Inventory or away from the canvas removes the preview; returning
to the canvas starts a fresh reveal. Dropped sheets have a more opaque fill. Moving an existing sheet uses the same
red validity feedback, excluding the sheet itself from overlap checks. Invalid
drops restore its original position without changing stock, cutouts, or undo
history; valid moves carry its cut boundaries along with it.
A successful personal drop consumes stock; rejected or canceled drops do not. Work-area
sheets remain reusable batch templates, and sheets cannot overlap. Grid and
vertex snapping default on and can be toggled separately under Canvas tools. Corner
matches take priority over single-axis alignment and the grid; snapping also
includes existing cut vertices.

Select a personal pattern and press Punch. It must fit actual remaining material,
including holes, and cannot overlap another uncut pattern. Outline intersections
are checked in the engine as well as the moving and stationary previews; touching
edges are allowed. Work cost is its new cut boundary length, excluding existing
sheet and cut edges. Selecting an already-selected pattern does not punch it.
The original sheet retains its scraps. Double-tap a cutout within 220 ms, or use
Fold, to animate its authored hinges and turn it into a square item icon. Fold
animations wait for renderer preparation and can fall back to Canvas; reduced
motion commits immediately. Animation completion does not independently grant
items or spend work.

Assembly cards show an orthographic model, remaining ingredient counts, and an
Orbit action. Drag a matching item onto the card or its requirements. Ingredients
are semantic: the same leg can appear differently in different recipes. Component
colors are retained in recipe order and applied to authored model parts. Recipes
can consume other recipes, demonstrated by bed bases feeding beds and twin beds.
Delete an unfinished assembly to return its ingredients in a non-overlapping
grid. Deletion is rejected if there is no room for those returns.

Canvas tools → Routes connects compatible pattern/assembly outputs to assemblies. Tap
a route midpoint to expose movable endpoints or remove it with Unlink. Cycles
are rejected. Routes follow objects and split delivery round-robin between
available compatible destinations. Personal routes move completed items but do
not perform unattended cutting. Route dots repaint independently of geometry.

Inventory uses one compact grid for crafts and paper, with opaque 48-pixel tiles
and bottom-right counts. Mouse users drag immediately from anywhere on a tile;
touch users hold to drag and swipe to scroll. The same grid serves Room Builder,
object inventories, and the crafting workspace. Empty paper colors do not reserve
space. Paper storage and craft-slot capacity retain their existing save rules.
Dropping a loose finished item anywhere on the crafting toolbar stores it in the
current inventory. A full inventory leaves the item in its original position;
storage remains undoable. The canvas can zoom from 0.2× through 5×.

## Production, stock, and placement

Every desk and carpet has an automatic work area. Small, medium, and large areas
have 2×2, 4×4, and 6×6 sheet-sized bounds with 3, 6, and 9 item slots. Personal
space is 10×10 sheets with 16 item slots. Paper counts have separate unlimited
storage. A slot holds 100 identical items; color composition and legacy variation
signatures distinguish stacks.

Assign friends to desks in their daytime schedules; the destination implies work
without an activity toggle. Chairs and open regions currently imply relaxing,
and beds imply rest; these initial meanings live in one contextual policy. Each friend has a shared
600-unit daily work allowance, divided proportionally among their enabled
assignments. At each time boundary workers pool the elapsed fraction in their
assigned area; adding slots never multiplies the allowance. A sheet batch consumes one sheet
from that area's stock, cuts its patterns in stable order, folds automatically,
and routes outputs. Unrouted outputs use inventory; full destinations retain
products and block subsequent batches. Partial cuts and assemblies survive phase
changes and saves. Scrap is discarded only after all planned outputs from a sheet
finish. Editing an active batch is blocked until it finishes.

Personal work starts at 1,200 daily units, without rollover. One unit of new cut
length consumes one unit of work. Assembly costs ten units per ingredient;
folding and arrangement are free. Personal assemblies that run out of work remain
pending and complete when the next daily allowance is available. Work budgets and
route chevron count (default four) are in Dev Tools → Crafting and the workspace's
settings dialog, persisted with each world.

Inventory is the second Room Builder toolbar button, beside Build. Personal stock
sits directly above the toolbar. Object inventories start as 48-pixel inventory
icons at their projected anchors. Clicking an icon expands its compact stock
panel; X closes it. Only one object panel opens at a time, and leaving the visible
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
purchased Library books, independently of paper stock.
The Store icon lives on the world's left-side tab rail. It slides an inset page
in from the left over the blurred, unchanged 3D viewport; its top-left X, Escape,
Back, the exposed background, or its active right-edge Store tab dismiss it.
The active tab keeps the same vertical anchor and has a reserved rail, clear of
store items and controls. The paper browser's Buy button purchases the selected
10-sheet pack immediately; supply tiles also buy immediately.
Successful purchases deduct their price and add paper to the personal inventory
or grant book ownership. There is no basket, quantity
stepper, or checkout. Each purchase is one save notification and undo step.
Text tabs switch between Paper and Library, with Supplies available only when
emergency paper is eligible. The category, wallet, and occupied inventory slots
remain at the top (reading energy replaces occupied slots in Library).
A short purchase confirmation and haptic feedback acknowledge
success. Owned, unaffordable, busy, and full-inventory purchases are disabled;
the controller rechecks these conditions before changing any state.
Shop deliveries count both craft stacks (including migration overflow) and
nonempty paper colors against the personal inventory's 16 displayed slots.
A new color needs a free slot; an existing color can accept more sheets when
at capacity. An already overfull inventory must be reduced before buying paper.
Books and blueprint knowledge require no physical slot. Emergency paper
uses the same space check. Paper quantities within each color and existing saves
remain unchanged. Closing or reopening the store does not alter completed purchases.
`SideWorkspace` remains reusable for additional non-3D pages.

Paper browsing uses a vertical cover flow within three wrapping collections:
Basic colors, Pastel, and Patterned. Horizontal swipes or side chevrons change
collections; vertical drags, mouse-wheel scrolling, or tapping a swatch select
paper without purchasing. Each collection remembers its selection. The centered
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
settling. The paper name, pack quantity, and price remain below the flow, with
the collection name at the bottom. There are no scrollbars.

Devtools' Paper neighbor angle (25 degrees by default) and Paper fan range
(three positions beyond the nearest sheet) update the preview live and persist
through the universal settings Save button. The earlier center-angle setting
migrates to the new 25-degree neighbor default; saved new controls retain their
values. The [Cover Flow reference](https://addyosmani.com/blog/coverflow/) informed
the front-facing center, mirrored stacks, and depth-based transitions.
Stripes, dots, and gingham retain distinct material IDs in
inventory and saved pipelines. Their procedural patterns appear in the store
and unfolded crafting sheets; folded 3D materials currently use their base color.

### Library and reading

The Library shelf contains Bedroom (25 coins), Lighting (12), and Rugs (8).
Selection pulls a spine forward for 180 ms, then a separate closed book slides
in over 320 ms. Buying permits opening the book; it does not learn its recipes.
The reusable `BookWidget` retains the original demo's cover hinges, page turns,
portrait page focus, and back-cover flip. Edge taps and horizontal swipes
navigate; passing the final page closes the book. A desired locked craft routes
to its book and the relevant page when opened.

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
ownership, book membership, one active reader, and production/save locks without
requiring a renderer. Progress/energy checkpoints occur every 250 ms and on
interruption; each hold has one undo snapshot. Visual frames do not mutate the
world. Ownership, energy, and progress are persisted in `paperEconomy.library`.
Old saves preserve every unlock and gain the relevant book if its formerly paid
recipe was already known; new saves do not infer ownership from starter recipes.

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
