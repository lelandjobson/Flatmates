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

## Build and fallback

`hook/build.dart` compiles the material and shader bundle. Generated files in
`flutter_scene_generated/` are ignored; keep its directory marker and asset
entry. Run `flutter pub get`, then build normally. iOS/macOS plist and Android
manifest enable Flutter GPU. A full native rebuild is necessary after installing
this change; hot reload cannot enable the engine or install build-hook shaders.

Room devtools uses Protoplane's compact 75% control scale, with World, Lighting,
Renderer, and Inventory tabs. The Renderer tab offers `auto`, `gpu`, and `canvas`, plus the active backend and any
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

Physical iPhone performance collection was interrupted after wireless runner
issues; no mobile frame-rate claim is made from the desktop benchmark.
