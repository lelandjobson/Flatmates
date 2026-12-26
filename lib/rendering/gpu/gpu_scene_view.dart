import 'dart:async';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_gpu/gpu.dart' as device;
import 'package:flutter_scene/scene.dart' as gpu;
import '../scene/scene.dart';
import '../mesh.dart';
import '../scene_loading_view.dart';
import 'camera_adapter.dart';
import 'renderer_controller.dart';
import 'scene_adapter.dart';

class GpuSceneView extends StatefulWidget {
  const GpuSceneView({
    super.key,
    required this.scene,
    required this.controller,
    required this.fallback,
    this.loading,
  });
  final Scene scene;
  final SceneRendererController controller;
  final Widget fallback;
  final Widget? loading;
  @override
  State<GpuSceneView> createState() => _GpuSceneViewState();
}

class _GpuSceneViewState extends State<GpuSceneView>
    with WidgetsBindingObserver {
  GpuSceneAdapter? _adapter;
  bool _failed = false, _syncing = false, _dirty = false, _active = true;
  int _slowWindows = 0, _fastWindows = 0;
  bool _fullSync = true, _queuedSync = false, _ready = false, _warming = false;
  final _pendingMeshes = <Mesh>{};
  void _quality() {
    final adapter = _adapter;
    if (!_active || _failed || adapter == null) return;
    if (widget.controller.retro.pixelation) {
      _slowWindows = _fastWindows = 0;
      return;
    }
    final timing = widget.controller.frameTimings.value;
    final cost = math.max(timing.uiMs, timing.rasterMs);
    _slowWindows = cost > 16.67 ? _slowWindows + 1 : 0;
    _fastWindows = cost < 12 ? _fastWindows + 1 : 0;
    final scale = adapter.scene.renderScale;
    final next = _slowWindows >= 3
        ? math.max(.75, scale - .05)
        : _fastWindows >= 8
        ? math.min(1.0, scale + .05)
        : scale;
    if (next != scale) {
      _slowWindows = _fastWindows = 0;
      adapter.scene.renderScale = next;
      _changed();
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.scene.addListener(_sceneChanged);
    widget.controller.frameTimings.addListener(_quality);
    widget.controller.addListener(_changed);
    unawaited(_initialize());
  }

  Future<void> _initialize() async {
    _fullSync = true;
    _ready = false;
    try {
      widget.controller.beginPreparing();
      // Fail before constructing a GPU Scene on unsupported engines/headless tests.
      device.gpuContext.defaultDepthStencilFormat;
      await Future.wait([
        gpu.Scene.initializeStaticResources(),
        ?widget.scene.preparation,
      ]);
      if (!mounted) return;
      _adapter = GpuSceneAdapter(widget.scene, widget.controller);
      await _synchronize();
      if (!mounted || _failed) return;
      // Let LayoutBuilder provide the real viewport/DPR before warm-up.
      await WidgetsBinding.instance.endOfFrame;
      if (!mounted || _failed) return;
      _warming = true;
      try {
        await _adapter!.warmUp();
      } finally {
        _warming = false;
      }
      if (!mounted || _failed) return;
      _ready = true;
      await _synchronize();
      if (!mounted || _failed) return;
      widget.controller.report(SceneBackend.gpu);
      setState(() {});
    } catch (error) {
      _fail(error);
    }
  }

  void _fail(Object error) {
    if (!mounted) return;
    _failed = true;
    _adapter?.dispose();
    _adapter = null;
    // Notifications can come from a shader-loading builder during build.
    scheduleMicrotask(() {
      if (!mounted) return;
      widget.controller.report(SceneBackend.canvas, reason: error.toString());
      setState(() {});
    });
  }

  void _sceneChanged() {
    final changes = widget.scene.meshChanges;
    if (changes == null) {
      _changed();
      return;
    }
    _pendingMeshes.addAll(changes);
    _dirty = true;
    if (_active) _queueSync();
  }

  void _changed() {
    _fullSync = true;
    _dirty = true;
    if (_active) _queueSync();
  }

  void _queueSync() {
    if (_queuedSync) return;
    _queuedSync = true;
    scheduleMicrotask(() {
      _queuedSync = false;
      if (mounted) unawaited(_synchronize());
    });
  }

  Future<void> _synchronize() async {
    if (_syncing || _warming || _adapter == null || _failed || !_active) return;
    _syncing = true;
    try {
      do {
        _dirty = false;
        final updates = _fullSync ? null : Set<Mesh>.of(_pendingMeshes);
        _fullSync = false;
        _pendingMeshes.clear();
        await _adapter!.sync(changedMeshes: updates);
      } while (mounted && _dirty && !_failed && _active);
      if (mounted && !_failed) setState(() {});
    } catch (error) {
      _fail(error);
    } finally {
      _syncing = false;
    }
  }

  @override
  void didUpdateWidget(GpuSceneView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.frameTimings.removeListener(_quality);
      oldWidget.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
      widget.controller.frameTimings.addListener(_quality);
    }
    if (oldWidget.scene != widget.scene ||
        oldWidget.controller != widget.controller) {
      oldWidget.scene.removeListener(_sceneChanged);
      widget.scene.addListener(_sceneChanged);
      _adapter?.dispose();
      _adapter = null;
      _failed = false;
      unawaited(_initialize());
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _active = state == AppLifecycleState.resumed;
    if (_active) _changed();
  }

  @override
  Widget build(BuildContext context) {
    final adapter = _adapter, camera = widget.scene.camera;
    if (_failed) return widget.fallback;
    if (adapter == null || camera == null) {
      return widget.loading ?? const SceneLoadingView();
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final dpr = View.of(context).devicePixelRatio;
        if (adapter.viewport != constraints.biggest ||
            adapter.pixelRatio != dpr) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _changed();
          });
        }
        adapter.viewport = constraints.biggest;
        adapter.pixelRatio = dpr;
        if (!_warming) adapter.configurePresentation();
        if (!_ready) return widget.loading ?? const SceneLoadingView();
        return IgnorePointer(
          child: Stack(
            fit: StackFit.expand,
            children: [
              gpu.SceneView(
                adapter.scene,
                camera: gpuCamera(camera),
                autoTick: false,
                maxFrameRate: 60,
                warmUp: false,
                loadingBuilder: (context, progress) =>
                    widget.loading ?? const SceneLoadingView(),
                errorBuilder: (context, error, retry) {
                  scheduleMicrotask(() => _fail(error));
                  return widget.fallback;
                },
              ),
              if (adapter.guideScene case final guides?)
                gpu.SceneView(
                  guides,
                  camera: gpuCamera(camera),
                  autoTick: false,
                  warmUp: false,
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.scene.removeListener(_sceneChanged);
    widget.controller.frameTimings.removeListener(_quality);
    widget.controller.removeListener(_changed);
    _adapter?.dispose();
    super.dispose();
  }
}
