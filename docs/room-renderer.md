# Room builder GPU renderer

The room builder uses Flutter Scene 0.24.6 on Flutter 3.47 or newer. Other
`SceneView` callers still use the existing Canvas painter unless they explicitly
supply a `SceneRendererController`. The gameplay graph, save format, placement,
CPU picking, camera controls, and intentional wall-reveal policy are unchanged.

## Rendering and ownership

`GpuSceneAdapter` mirrors existing mesh IDs into persistent GPU nodes. Geometry
and UVs are uploaded when geometry identity or texture mapping changes; camera,
transform, selection, and fade updates change node state and material uniforms.
Concave planar faces use the existing ear-clipping triangulator after projection
to their face plane. Door, window, and tool cuts remain actual geometry holes.
The camera adapter preserves the app's projection and picking coordinates;
triangle winding is converted to match the GPU camera convention.

`assets/renderer/paper.fmat` uses the existing directional lighting and atlas,
with an opaque depth-writing material. Fades use a stable screen-pixel coverage
mask and discard uncovered fragments. This resolves intersecting surfaces per
pixel without sorting transparent polygons. It intentionally produces a fine
stipple during fades rather than translucent glass. Keep additional depth-prepass
effects and PBR postprocessing disabled unless their shaders use the same
coverage rule.

Devtools → Lighting enables optional sun shadows (off by default, session-only).
A directional light node uses a single shadow map, with a session-only resolution
selector offering 512, 1024 (default), 2048, and 4096 pixels per side. Changes apply
live without rebuilding geometry, and can be selected while shadows are off.
Doubling the edge resolution quadruples map pixels/storage; actual frame cost
depends on the scene and device. The existing rotated Poisson filter is retained.
Separate X/Y/Z
rotation sliders rotate the original paper key light around fixed world axes,
applied X then Y then Z; Reset sun restores its original direction. These controls
require the GPU backend. Rotations affect paper shading even with shadows off.
`paper_shadow.fmat` retains the original paper surface and uses Flutter Scene's
lighting hooks only for shadow visibility, without introducing specular lighting.
Its alpha-to-coverage depth variant applies the same discard rule to fading
casters. Hidden surfaces, ink, and placement previews do not cast shadows.
Both paper material variants must retain matching Surface implementations.
Lighting updates reuse geometry; shadow materials load lazily on first enable.

The paper atlas is shared across all mapped surfaces and uploaded once per image
revision. Surface drawings, tool strokes, cut previews, and zoom grid pips are
batched into depth-tested meshes by `RoomGpuInk`. Flutter still paints the menu,
reticle, focus border, and other HUD elements. Preview edges use instanced GPU
line segments. Drawings and active strokes also use persistent segment buffers;
zoom changes their width on the GPU, not their endpoints. Grid pip geometry
changes only with its position/spacing/size. Original geometry remains available
for CPU picking.

Removed nodes and atlas revisions release adapter references immediately. Scene
render targets are disposed on route/backend teardown; Flutter GPU buffers and
textures use native finalizers. SceneView does not tick continuously: scene
notifications coalesce synchronization and redraws. Background synchronization is
paused and refreshed on resume. Shader warm-up includes mesh and line prototypes
before presenting the GPU view, even when the world has no drawings yet. Dynamic resolution uses measured Flutter UI/raster costs, with hysteresis,
and is bounded to 75–100% with a 60 Hz target. Idle gaps are excluded. This is a
budget policy, not a guarantee of device frame rate.

## Mesh edges

Room surfaces, placed furniture, and friend bodies opt into crease outlines
through `Mesh.creaseEdges`. Devtools → Renderer → **Mesh edges** is the master
switch. **Edge category** selects Walls, Floors, Furniture, Friends, or Floor
seams. Each category independently retains its enabled state, thickness
(0.25–4 logical pixels, default 1), HSV/hex color (default dark grey `#444444`),
and **Line style**: Solid, Dotted, Dashed, Long dash, or Dash-dot. Floor seams
default to dotted; the other categories default to solid. These settings are
session-only and work with both GPU and Canvas. Friend bodies share cached
geometry while moving; animated eye shapes retain their existing fill-only
presentation. Placement previews, editing ink, and shadows are separate.

`RoomFloorEdges` uses cached volume adjacency and intersects each shared span
with both intact floor boundaries. It removes the overlapping solid top/bottom
edges from both tiles and assigns one top seam to a deterministic owner. Cutting
away one side exposes a normal floor border instead of leaving a floating seam;
undo restores the joint. The result is cached until floor surfaces or adjacency
change. A floor mesh can carry both Floors and Floor seams edge batches, so
hiding or restyling one category leaves the other alone.

`meshEdges` caches topology by geometry identity using weak keys. It keeps open
boundaries and changes in face plane above 30°, dropping coplanar joins and
triangle diagonals. Collinear edges are grouped and split at their combined
endpoints before classifying adjacency. This handles duplicated face vertices
and T-junctions in cut-wall slab geometry; the outline follows the actual opening
without exposing the slabs. Flutter Scene 0.24.6 has `MeshData.extractEdges`, but
it uses shared vertex indices and does not resolve those partial joins, so the
application supplies this topology to its native `LineSegmentsGeometry`.

The GPU expands each segment into a camera-facing ribbon in the vertex shader.
Each outlined mesh adds one instanced draw per edge category, not one draw per
edge or dash. Endpoint buffers are retained across camera, transform, color,
thickness, pattern, enable/disable,
selection and fade changes. Geometry or adjacency changes rebuild affected topology;
the width uniform changes with zoom, and redundant width assignments are skipped
because Scene's setter recalculates bounds. Edge materials use the parent's
coverage-discard fade and selection flash, a small depth layer to prevent
z-fighting, and no shadow casting. Foreground surfaces still occlude them.
Canvas uses the same edge list within its existing face ordering. Retro
pixelation includes the outlines in the world pass; their endpoints retain
exact geometry coordinates rather than using the optional vertex-snap effect.

The reusable pattern API lives in `rendering/line_pattern.dart`, alongside the
Canvas `paintPatternedLine` helper. Any mesh opts in with `creaseEdges` and an
`edgeCategory`; an optional `edgeTopology` can assign categories per segment.
The renderer itself contains no floor-specific pattern logic. The shared GPU
`assets/renderer/mesh_edge.fmat` works with any `LineSegmentsGeometry` ribbon:
`line_style` carries the pattern enum index, logical width, and physical pixels
per logical pixel. UV derivatives measure distance along the line in pixels;
the fragment shader cuts the pattern without subdividing/uploading endpoints.
A finite pixel-footprint allowance keeps one-pixel round dots visible between
pixel centers. Cycles are endpoint-anchored, with spacing scaled by thickness.
The material is warmed with a line prototype during loading. Adding this shader
requires a native rebuild; hot reload alone does not compile its bundle.

The native raster fixture verifies all five patterns, default thin dots,
independent floor/seam visibility and color, occlusion, fading, and buffer reuse.
Unit tests cover creases, duplicated vertices, partial shared edges, floor cuts
and undo, friend bodies, compact category controls, and the Canvas fallback. Compare
the rendering cost at 1/4/16/64 furnished rooms with:

```sh
flutter drive --driver=test_driver/renderer_benchmark.dart \
  --target=integration_test/room_renderer_benchmark_test.dart -d macos --profile \
  --dart-define=ROOM_RENDER_BENCHMARK=true --dart-define=MESH_EDGE_BENCHMARK=true
```

[December 8 desktop comparison](benchmarks/room-mesh-edges-macos.json), captured
for the initial solid-edge implementation before categories/patterns, records
120 frames per scenario after 40 warm-up frames on Apple M5. At 1/4/16/64 rooms,
enabling edges changed draw counts from 16/46/88/94 to 24/70/132/138. All scenarios
reused geometry and the atlas; no measured Flutter UI or raster frame exceeded
16.667 ms. With edges enabled, UI p95 was 5.578/6.037/5.837/4.052 ms. The camera
follows a local zoom path, so the larger fixtures do not show all rooms at once.
This single desktop run measures Flutter thread work, not GPU execution time or
mobile/display FPS; timing variation does not imply that adding edges is faster.

## Build and fallback

`hook/build.dart` compiles the material and shader bundle. Generated files in
`flutter_scene_generated/` are ignored; keep its directory marker and asset
entry. Run `flutter pub get`, then build normally. iOS/macOS plist and Android
manifest enable Flutter GPU. A full native rebuild is necessary after installing
this change; hot reload cannot enable the engine or install build-hook shaders.

Room devtools uses Protoplane's compact 75% control scale, with World, Lighting,
Retro, Renderer, and Inventory tabs. The Renderer tab offers `auto`, `gpu`, and `canvas`, plus the active backend and any
initialization error. Auto and GPU attempt the native backend and fall back to
Canvas on a caught initialization/rendering failure. Headless widget tests use
that fallback. The adapter rejects legacy crop boxes, terrain occlusion, and
surface-texture materials rather than silently pretending to support them;
those views have not been migrated. Native process/driver failures cannot be
caught by a Dart fallback.

Diagnostics show mesh/triangle counts, cumulative geometry/atlas uploads, draw
calls, CPU synchronization/encoding, render resolution, and Flutter UI/raster
frame timings. Encoding is CPU work, **not** a GPU timer. Frame timing averages
are rolling activity samples, not an idle refresh-rate counter.

## Retro rendering

The Retro tab provides session-only, independent pixelation, edge smoothing,
coarse texture sampling, reduced colors, ordered dithering, vertex snapping,
and texture wobble. All effects default off; smoothing defaults on. Retro preset
enables the effects with 3-logical-pixel blocks, 2-texel texture steps, 5 bits per
channel, 0.5 dither strength, half-virtual-pixel snapping, and 0.5-texel wobble.
Reset restores the normal path without changing lighting or shadow settings.

Pixel size rounds to an integer number of physical pixels for the hosting
display. Flutter Scene renders directly into the reduced-size target, then
enlarges it with nearest-neighbor sampling. Automatic resolution changes pause
while pixelation is enabled. The Renderer tab reports the effective target
dimensions and separate guide draw count. Anti-aliasing can be controlled
independently. Texture sampling remains within each atlas tile.

`RetroRenderSettings` lives on the renderer controller, never in a saved world.
The build hook generates optional paper material variants from the original
paper surfaces and shared retro GLSL sources. The original shaders remain the
all-effects-off path. Color reduction is performed in display color space after
lighting/shadow attenuation; dithering is a fixed 4×4 Bayer pattern, separate
from fade coverage. Vertex snapping projects into the screen camera's virtual
pixel grid, preserves depth, and transforms back into world space in the shader.
Shadow passes use that same screen-camera transform. The orthographic camera
is unchanged: texture wobble is a bounded artistic approximation driven by
camera-dependent rounding residuals, not authentic affine perspective warping.
There is no animation clock, idle shimmer, geometry rewrite, or atlas re-upload.

HUD controls, reticle, text, and focus border remain at native resolution.
Permanent surface drawings are part of the world. When pixelation is enabled
and transient editing guides exist, a transparent full-resolution companion
scene draws the guides and shared world geometry as depth occluders. Occluders
write depth and transparent color, with matching fade coverage; they perform no
paper lighting or shadow pass. Guides use exact unsnapped positions matching CPU
picking/cutting. This intentionally preserves precision over the small visual
vertex displacement. The companion scene is released when it is no longer
needed. Its extra full-resolution depth work is an editing cost, not a free
effect. GPU fallback disables the controls but retains the chosen settings.

Native fixtures cover independent effects, stable idle images, exact reset,
buffer/atlas reuse, shadows, occluded guides, and guide resource teardown.
Run the profile comparison with:

```sh
flutter drive --driver=test_driver/renderer_benchmark.dart \
  --target=integration_test/room_renderer_benchmark_test.dart -d macos --profile \
  --dart-define=ROOM_RENDER_BENCHMARK=true --dart-define=RETRO_BENCHMARK=true
```

This compares modern, pixelated-only, and full-retro settings at 1/4/16/64 rooms,
plus 16-room editing with native-resolution guides, with and without shadows.
Reduced resolution cuts main-pass pixel work; it does not reduce geometry work
or shadow-map resolution. Treat frame timings as device-specific observations.

[December 4 retro comparison](benchmarks/room-retro-macos.json) records the
Apple M5 profile run. The 3-logical-pixel preset reduced the world target from
2560×1021 to 427×171 on this DPR-2 display (approximately 36 times fewer pixels).
At 64 rooms, average UI/raster times were 6.871/0.451 ms for modern rendering,
6.647/0.389 ms for pixelation alone, and 6.792/0.402 ms for the full preset.
The corresponding UI p95 values were 8.135, 8.976, and 8.866 ms: this is not a
uniform frame-time improvement or a proportional FPS gain. At 16 rooms,
precision editing averaged 4.582 ms UI in modern mode and 5.221 ms with the full
retro preset and companion guide pass, rising to 6.744 ms with shadows enabled.
All measured configurations reused geometry and uploaded the atlas once.

## Verification

```sh
flutter test test/rendering/gpu/adapter_test.dart test/room_builder
flutter test integration_test/gpu_renderer_test.dart -d macos \
  --dart-define=GPU_TEST=true
flutter test integration_test/room_gpu_test.dart -d macos
flutter drive --driver=test_driver/renderer_benchmark.dart \
  --target=integration_test/room_renderer_benchmark_test.dart \
  -d macos --profile --dart-define=ROOM_RENDER_BENCHMARK=true
```

Run the two native correctness suites separately. Substitute a physical device
ID to validate mobile. Optional `GPU_SCREENSHOTS` writes native test images to a
writable directory on the target device. Do not enable GPU in headless tests:
their shader backend is different from the native Impeller runtime.

The native raster fixture checks intersecting surfaces in both submission orders,
coverage fades, cut openings, annotation occlusion, front/back culling, stable
geometry under camera/material changes, shadow enable/disable and sun rotation,
fading/hidden/non-casting objects, and node removal. The room fixture checks
paper atlas reuse, shadows and lighting controls, focus, switching backends, and route teardown. The profile
benchmark builds deterministic 1/4/16/64-room furnished scenes and compares Canvas
and GPU through the actual navigation path. Its timings exclude initial warm-up;
retain cold-start observations separately. Use physical Android and iOS results
before claiming a broad 60 fps mobile target.

## Recorded desktop profile

[December 4 benchmark data](benchmarks/room-renderer-macos.json) records the
native profile run on an Apple M5 Mac with Flutter 3.47.8, with shadows off. In the 64-room fixture,
median UI frame cost decreased from 18.890 to 9.829 ms; p95 decreased from
153.297 to 10.912 ms. GPU p95 raster cost was 0.973 ms. These are thread timings
for this fixture and machine, not end-to-end input latency or mobile FPS.
All four GPU fixtures stayed at full resolution, reused geometry through the
measurement, and uploaded the paper atlas once per scene instance.

The room regression suite and native macOS raster/room suites cover the migrated
path. Android device/build validation requires an Android SDK and device, neither
available on this workstation during implementation. An iOS profile build was
signed and installed. The room integration test also passed on the physical
iPhone 17 Pro (iOS 27.2.1): GPU activation, paper atlas, focus, buffer reuse through zoom/wall reveals,
backend switching, clear, and route teardown. Wireless test discovery needed
explicit `--device-vmservice-port=53100 --host-vmservice-port=53101` when using
`flutter drive`.

## Physical iPhone profile

[December 4 mobile results](benchmarks/room-mobile-iphone.json) record before/after
profile runs on the iPhone 17 Pro, iOS 27.2.1, Flutter 3.47.8. Reproduce with:

```sh
flutter drive --driver=test_driver/renderer_benchmark.dart \
  --target=integration_test/room_renderer_benchmark_test.dart \
  -d <device> --profile \
  --device-vmservice-port=53100 --host-vmservice-port=53101 \
  --dart-define=ROOM_RENDER_BENCHMARK=true \
  --dart-define=MOBILE_BENCHMARK=true
```

Each of 14 scenarios measures 120 frames after 40 warm-up frames. Worlds contain
1/4/16/64 volumes with a desk, chair, bed and ink stroke per volume. Scenarios
compare graph display on/off and the retro preset; 16 volumes also exercise
shadows and focused editing. The camera follows the same local zoom cycle in
both runs, so the larger worlds include offscreen entities. Modern rendering
stays at full resolution (1206×1466); retro uses 134×163.

Batching each opaque item's parts into one cached mesh reduced the 64-volume,
192-item scene from 1,184 to 288 meshes, with exactly the same 14,336 triangles.
With graphs enabled, mean UI frame work fell from 7.744 to 4.985 ms (p95 8.364 to
5.501 ms); renderer synchronization fell from 7.118 to 1.905 ms, and CPU command
encoding from 4.748 to 1.793 ms. The shadowed 16-volume fixture dropped from 247
to 83 draw calls and mean UI work from 8.927 to 6.207 ms. Translucent previews
retain separate parts for transparency sorting; selection and entity picking
retain their original object identity.

All 1,680 measured frames in each run stayed below 16.667 ms on both Flutter
threads. Navigation uploaded no new geometry, each scene uploaded its paper
atlas once, and graph caches retained their identities. Graph display remains
enabled by default: in the optimized 64-volume fixture its measured difference
was about 0.37 ms UI and 0.29 ms raster work.

These are CPU/thread measurements, not GPU execution time or measured display
FPS. They come from one before/after run on a recent iPhone, without a sustained
thermal/battery workload or Android/older-phone coverage. The fixture does not
show all 64 volumes simultaneously.

Pencil strokes additionally retain surface, placement and graph caches. Only
the ink changes; cuts and entity changes still invalidate geometry. Native room
regressions cover two-touch pinch without accidental placement or geometry
uploads, and a completed pencil stroke requiring just one ink upload. Unit
coverage compares every packed triangle, normal and UV before/after item
batching, including rotated furniture and vertical opening frames.
