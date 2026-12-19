import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart' show listEquals, mapEquals;
import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:vector_math/vector_math_64.dart' show Vector3;

import '../ui/fm_screen.dart';
import '../ui/rotation_gizmo.dart';
import '../unfold_crafting/dev_tools.dart';
import '../unfold_crafting/model.dart';
import '../unfold_crafting/model_scene.dart';
import '../unfold_crafting/reticle.dart';
import '../unfold_crafting/painter.dart';
import '../unfold_crafting/session.dart';
import '../unfold_crafting/settings.dart';
import '../unfold_crafting/selection_hud.dart';
import '../unfold_crafting/breakaway.dart';
import '../unfold_crafting/peel.dart';
import '../unfold_crafting/store.dart';

class UnfoldCraftingView extends StatefulWidget {
  const UnfoldCraftingView({
    super.key,
    this.session,
    this.sceneBuilder,
    this.persistSettings = true,
    this.settingsStore,
  });
  final UnfoldSession? session;
  final UnfoldSceneBuilder? sceneBuilder;
  final bool persistSettings;
  final UnfoldStore? settingsStore;
  @override
  State<UnfoldCraftingView> createState() => _UnfoldCraftingViewState();
}

class _UnfoldCraftingViewState extends State<UnfoldCraftingView>
    with TickerProviderStateMixin {
  final _sessions = <UnfoldCraft, UnfoldSession>{};
  final _models = <UnfoldCraft, ModelCamera>{};
  final _sheets = <UnfoldCraft, SheetCamera>{};
  final _callbacks = <UnfoldSession, VoidCallback>{};
  UnfoldCraft _craft = UnfoldCraft.fusedChair;
  UnfoldSession get session => _sessions[_craft]!;
  ModelCamera get camera => _models[_craft]!;
  SheetCamera get sheet => _sheets[_craft]!;
  late final AnimationController _focus, _flight, _sheetMotion, _placementFade;
  late final AnimationController _spin, _stockMotion;
  int? _spinPiece;
  Map<int, Offset> _shiftFrom = {};
  bool _scissors = false;
  bool _spinningCommit = false;
  Map<int, Rect> _stockFrom = {}, _stockTo = {};
  Map<int, double> _invalidFrom = {};
  Set<int> _invalidTargets = {};
  final _paperBounds = <UnfoldCraft, Rect?>{};
  Timer? _wheelEnd;
  VoidCallback? _sheetTick;
  double? _wheelZoom;
  Offset? _rawPan;
  int _fitRequest = 0;
  late final UnfoldSettings _settings;
  int _settingsRevision = 0;
  late double _appliedFirstFaceZoom;
  String? _settingsError;
  bool _settingsLoadFailed = false;
  Future<void> _settingsLoaded = Future.value();
  Future<UnfoldStore> get _settingsStore => widget.settingsStore != null
      ? Future.value(widget.settingsStore!)
      : UnfoldStore.open();
  bool _flat = false, _rotate = false;
  late final AnimationController _orbitMotion, _lensMotion, _hoverMotion;
  VoidCallback? _orbitTick, _lensTick;
  String? _candidate;
  bool _navigateDrag = false;
  final _orbitPointers = <int>{};
  bool _orbitSelectionBlocked = false;
  bool _orbitHadMultiple = false;
  late final AnimationController _peelAnimation;
  PeelMotion? _peelMotion;
  String _peelKey = '';
  PeelFrame get _peelFrame =>
      _peelMotion?.frame(Curves.easeOutCubic.transform(_peelAnimation.value)) ??
      const PeelFrame();
  late final AnimationController _contextFade;
  Map<String, double> _contextFrom = {}, _contextTo = {};
  Size _size = Size.zero;
  List<UnfoldPattern> _preview = [];
  List<PaperPiece> _previewPieces = [], _previewSource = [];
  Rect? _sheetFocusBounds;
  bool _unloading = false;
  List<BreakawayPiece> _breakaways = [];
  String _previewKey = '';
  List<FlyingFace> _flying = [];
  StackCandidate? _stack;
  Offset? _down, _last, _pieceStart, _dragStart;
  int? _moving;
  bool _multi = false;
  Vector3? _modelPanAnchor;
  Offset? _modelPanPoint;
  int _panPointers = 0;
  double _startZoom = 1;
  Offset? _backgroundTap;
  Timer? _backgroundTapTimer;
  Timer? _pieceTapTimer;
  int? _tappedPiece;
  Offset? _pieceTapPoint;
  Timer? _autoTimer, _faceTapTimer;
  int _autoRevision = 0;
  bool _toolsOpen = false, _batchActive = false;
  Set<String>? _batchFaces;
  Timer? _batchTimer;
  Completer<bool>? _batchWait;
  String? _tappedFace, _departingCursor;
  Offset? _faceTapPoint;
  List<PaperPiece> _departingPreview = [];
  late final AnimationController _reveal;
  List<int> _revealIds = [];
  bool get _busy => _batchActive || _flight.isAnimating || _spin.isAnimating;

  @override
  void initState() {
    super.initState();
    _settings = widget.session?.settings ?? UnfoldSettings();
    _appliedFirstFaceZoom = _settings.firstFaceZoom;
    _peelAnimation = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 280),
      value: 1,
    );
    _reveal = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: 1,
    );
    _contextFade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1,
    );
    _orbitMotion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
    );
    _lensMotion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _hoverMotion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 180),
    );
    _stockMotion = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 200),
      value: 1,
    );
    _spin =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 200),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && mounted) {
            setState(() {
              _spinPiece = null;
              _shiftFrom = {};
            });
          }
        });
    _sheetMotion = AnimationController.unbounded(vsync: this);
    _placementFade = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
      value: 1,
    );
    _focus = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 360),
    );
    _flight =
        AnimationController(
          vsync: this,
          duration: const Duration(milliseconds: 700),
        )..addStatusListener((status) {
          if (status == AnimationStatus.completed && mounted) {
            setState(() {
              _flying = [];
              _breakaways = [];
            });
            _finishUnload();
          }
        });
    for (final craft in UnfoldCraft.values) {
      final s = widget.session?.model.craft == craft
          ? widget.session!
          : UnfoldSession(craft, settings: _settings);
      _sessions[craft] = s;
      _models[craft] = ModelCamera()..lens = _settings.perspective ? 50 : 1000;
      _sheets[craft] = SheetCamera();
      _paperBounds[craft] = SheetCamera.paperBounds(s.pieces);
      void listener() => _changed(s);
      _callbacks[s] = listener;
      s.addListener(listener);
    }
    if (widget.session != null) _craft = widget.session!.model.craft;
    _updateContext(animate: false);
    _updatePeel(animate: false);
    _updatePlacementFeedback();
    _preview = session.preview();
    _previewPieces = session.previewPlacement(_preview);
    _sheetFocusBounds = SheetCamera.paperBounds(_previewPieces);
    _stockFrom = _stockTo = {
      for (final stock in paperStocks(session.pieces))
        stock.count: stock.bounds,
    };
    if (widget.persistSettings) _settingsLoaded = _loadSettings();
    _queueAuto();
  }

  void _animateLens() {
    _lensMotion.stop();
    if (_lensTick != null) _lensMotion.removeListener(_lensTick!);
    final starts = {
      for (final entry in _models.entries) entry.key: entry.value.lens,
    };
    final end = _settings.perspective ? 50.0 : 1000.0;
    _lensTick = () {
      final t = Curves.easeInOutCubic.transform(_lensMotion.value);
      for (final entry in _models.entries) {
        entry.value.lens = math.exp(
          ui.lerpDouble(math.log(starts[entry.key]!), math.log(end), t)!,
        );
      }
    };
    _lensMotion.addListener(_lensTick!);
    _lensMotion.forward(from: 0);
  }

  Map<String, double> get _displayContext => {
    for (final f in session.model.faces)
      f.id: ui.lerpDouble(
        _contextFrom[f.id] ?? 1,
        _contextTo[f.id] ?? 1,
        Curves.easeOutCubic.transform(_contextFade.value),
      )!,
  };

  void _updatePeel({bool animate = true}) {
    final key =
        '${_craft.name}:${session.currentFace}:${session.pinnedFace}:${session.selectionParents}';
    if (key == _peelKey) return;
    _peelKey = key;
    final before = animate ? _peelFrame : const PeelFrame();
    _peelMotion = PeelMotion(session, before);
    if (animate &&
        _settings.animationMs > 0 &&
        !MediaQuery.disableAnimationsOf(context)) {
      _peelAnimation.forward(from: 0);
    } else {
      _peelAnimation.value = 1;
    }
  }

  void _updateCandidate() {
    final next = camera.targetNeighbor(
      session,
      _size,
      previous: _candidate,
      useReticle: _multi,
    );
    if (next == _candidate) return;
    _candidate = next;
    _hoverMotion.forward(from: 0);
    if (next != null) HapticFeedback.selectionClick();
  }

  void _updateContext({bool animate = true}) {
    final batch = _batchFaces;
    final next = batch == null
        ? session.faceOpacities
        : {
            for (final face in session.model.faces)
              face.id: batch.contains(face.id) ? 1.0 : 0.0,
          };
    if (animate && mapEquals(next, _contextTo)) return;
    _contextFrom = animate ? _displayContext : next;
    _contextTo = next;
    if (animate) {
      _contextFade.forward(from: 0);
    } else {
      _contextFade.value = 1;
    }
  }

  TickerFuture _moveCamera({
    required Vector3 target,
    required double zoom,
    Offset pan = Offset.zero,
  }) {
    _orbitMotion.stop();
    if (_orbitTick != null) _orbitMotion.removeListener(_orbitTick!);
    final cam = camera, start = (camera.focus ?? session.model.center).clone();
    final startZoom = cam.zoom, startPan = cam.pan;
    _orbitTick = () {
      final t = Curves.easeOutCubic.transform(_orbitMotion.value);
      cam.focus = start + (target - start) * t;
      cam.zoom = ui.lerpDouble(startZoom, zoom, t)!;
      cam.pan = Offset.lerp(startPan, pan, t)!;
      // Orientation stays under the player's control during a target shift.
    };
    _orbitMotion.addListener(_orbitTick!);
    return _orbitMotion.forward(from: 0);
  }

  double get _modelMaxZoom {
    final face = session.model.byId[session.currentFace];
    return face == null
        ? 8
        : math.max(
            8,
            camera.faceFitZoom(
                  session.model,
                  _size,
                  face,
                  session.navigationTarget,
                ) *
                2,
          );
  }

  void _focusNeighborhood({bool fitFace = false}) {
    if (!fitFace) {
      _moveCamera(target: session.navigationTarget, zoom: camera.zoom);
      return;
    }
    final selectedSession = session, selectedFace = session.currentFace;
    // Fit after layout so portrait/landscape framing uses the final canvas.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          !identical(session, selectedSession) ||
          session.currentFace != selectedFace ||
          selectedFace == null) {
        return;
      }
      final target = session.navigationTarget;
      final fit = camera.faceFitZoom(
        session.model,
        _size,
        session.model.byId[selectedFace]!,
        target,
      );
      _moveCamera(target: target, zoom: fit * _settings.firstFaceZoom);
    });
  }

  void _cancelAuto() {
    _autoRevision++;
    _autoTimer?.cancel();
    _autoTimer = null;
  }

  void _queueAuto() {
    if (_batchActive) return;
    _cancelAuto();
    final revision = _autoRevision;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          revision != _autoRevision ||
          _flat ||
          _busy ||
          _toolsOpen ||
          _orbitPointers.isNotEmpty ||
          session.completed) {
        return;
      }
      if (session.remainingFaces == 0) {
        _switchView();
        return;
      }
      if (session.selectedFaces.isNotEmpty) {
        if (session.shouldAutoUnload) {
          // Let the final number land before the chain departs.
          _autoTimer = Timer(const Duration(milliseconds: 200), () {
            if (mounted && revision == _autoRevision) _unload();
          });
        }
        return;
      }
      final isolated = session.isolatedFaces;
      if (isolated.isNotEmpty) {
        unawaited(
          _runBatch([
            for (final id in isolated) {id},
          ]),
        );
      }
    });
  }

  Future<bool> _batchDelay(int milliseconds) {
    final wait = Completer<bool>();
    _batchWait = wait;
    _batchTimer = Timer(Duration(milliseconds: milliseconds), () {
      if (!wait.isCompleted) wait.complete(true);
    });
    return wait.future;
  }

  Future<void> _runBatch(
    List<Set<String>> groups, {
    bool selectedFirst = false,
    Map<String, List<UnfoldPattern>> layouts = const {},
  }) async {
    if (_busy || groups.isEmpty || _flat) return;
    _cancelAuto();
    _faceTapTimer?.cancel();
    _candidate = null;
    final savedFocus = camera.focus?.clone(),
        savedZoom = camera.zoom,
        savedPan = camera.pan;
    final ids = groups.expand((g) => g).toSet();
    final vertices = [
      for (final id in ids) ...session.model.byId[id]!.vertices,
    ];
    final target =
        vertices.reduce((a, b) => a + b) / vertices.length.toDouble();
    final zoom =
        camera.pointsFitZoom(session.model, _size, vertices, target) * .8;
    final animate =
        !MediaQuery.disableAnimationsOf(context) && _settings.animationMs != 0;
    setState(() {
      _batchActive = true;
      _batchFaces = ids;
    });
    _updateContext(animate: animate);
    try {
      if (animate) {
        await _moveCamera(target: target, zoom: zoom).orCancel;
      } else {
        _orbitMotion.stop();
        camera
          ..focus = target
          ..zoom = zoom
          ..pan = Offset.zero;
      }
      if (!mounted || !await _batchDelay(_settings.isolatedPauseMs)) return;
      for (var i = 0; i < groups.length; i++) {
        if (!mounted) return;
        final flight = _commitUnload(
          ids: selectedFirst && i == 0 ? null : groups[i],
          layout: layouts[groups[i].first],
        );
        if (flight != null) await flight.orCancel;
        if (!mounted) return;
        if (i + 1 < groups.length &&
            !await _batchDelay(_settings.isolatedDelayMs)) {
          return;
        }
      }
      _batchFaces = null;
      _updateContext(animate: animate);
      if (session.remainingFaces > 0) {
        if (animate) {
          await _moveCamera(
            target: savedFocus ?? session.model.center,
            zoom: savedZoom,
            pan: savedPan,
          ).orCancel;
        } else {
          camera
            ..focus = savedFocus
            ..zoom = savedZoom
            ..pan = savedPan;
        }
      }
    } on TickerCanceled {
      // View disposal cancels all in-flight camera/departure animations.
    } finally {
      _batchTimer?.cancel();
      _batchWait = null;
      if (mounted) {
        setState(() {
          _batchActive = false;
          _batchFaces = null;
        });
        _updateContext();
        if (session.remainingFaces == 0 && !_flat) {
          HapticFeedback.heavyImpact();
          _switchView();
        } else {
          _queueAuto();
        }
      }
    }
  }

  void _startReveal() {
    _revealIds = session.pieces.map((p) => p.id).toList();
    _reveal.duration = Duration(
      milliseconds: 200 + math.max(0, _revealIds.length - 1) * 60,
    );
    if (MediaQuery.disableAnimationsOf(context) || _settings.animationMs == 0) {
      _reveal.value = 1;
    } else {
      _reveal.forward(from: 0);
    }
  }

  Map<int, double> get _revealAmounts => {
    for (var i = 0; i < _revealIds.length; i++)
      _revealIds[i]: Curves.easeOut.transform(
        ((_reveal.value * _reveal.duration!.inMilliseconds - i * 60) / 200)
            .clamp(0.0, 1.0),
      ),
  };

  void _finishUnload() {
    if (_departingPreview.isNotEmpty) {
      setState(() {
        _departingPreview = [];
        _departingCursor = null;
      });
      if (!_batchActive && session.remainingFaces == 0 && !_flat) {
        HapticFeedback.heavyImpact();
        _switchView();
      }
    }
    _queueAuto();
  }

  void _confirmFace(String? next) {
    if (next == session.currentFace) return;
    final first = session.currentFace == null;
    if (next != null && session.visitFace(next)) {
      _candidate = null;
      _focusNeighborhood(fitFace: first);
      HapticFeedback.selectionClick();
      if (!first) HapticFeedback.lightImpact();
    }
  }

  void _tapModel(Offset point) {
    final hit = camera.hit(
      session,
      _size,
      point,
      faceVertices: _peelFrame.vertices(session.model),
    );
    if (hit == null) {
      _faceTapTimer?.cancel();
      if (_backgroundTapTimer?.isActive == true &&
          _backgroundTap != null &&
          (point - _backgroundTap!).distance < 24) {
        _switchView();
        return;
      }
      _backgroundTap = point;
      _backgroundTapTimer?.cancel();
      final tappedSession = session;
      final first = session.currentFace == null
          ? camera.hit(session, _size, _size.center(Offset.zero))
          : null;
      // Resolve background double-taps before starting tap-anywhere selection.
      _backgroundTapTimer = Timer(const Duration(milliseconds: 220), () {
        _backgroundTap = null;
        if (mounted &&
            !_flat &&
            !_busy &&
            identical(session, tappedSession) &&
            session.currentFace == null) {
          _confirmFace(first);
        }
      });
      return;
    }
    _backgroundTapTimer?.cancel();
    _backgroundTap = null;
    if (session.currentFace == null) {
      _confirmFace(camera.hit(session, _size, _size.center(Offset.zero)));
    }
    if (session.selectedFaces.contains(hit)) {
      if (_faceTapTimer?.isActive == true &&
          _tappedFace == hit &&
          _faceTapPoint != null &&
          (point - _faceTapPoint!).distance < 24) {
        _faceTapTimer?.cancel();
        _unload();
        return;
      }
      _confirmFace(hit);
      _faceTapTimer?.cancel();
      _tappedFace = hit;
      _faceTapPoint = point;
      _faceTapTimer = Timer(
        const Duration(milliseconds: 220),
        () => _tappedFace = null,
      );
    }
  }

  void _applySettings() {
    _animateLens();
    if (_appliedFirstFaceZoom != _settings.firstFaceZoom) {
      _appliedFirstFaceZoom = _settings.firstFaceZoom;
      if (session.currentFace != null) _focusNeighborhood(fitFace: true);
    }
    for (final s in _sessions.values) {
      if (s.selectedFaces.length > _settings.maxFaces) s.applySelectionLimit();
    }
    _updateContext();
    _queueAuto();
    setState(() {});
  }

  Future<void> _loadSettings() async {
    final revision = _settingsRevision;
    try {
      final data = await (await _settingsStore).loadSettings();
      if (!mounted || revision != _settingsRevision) return;
      if (data != null) _settings.restore(data);
      _settingsError = null;
      _applySettings();
    } catch (_) {
      if (mounted && revision == _settingsRevision) {
        setState(() {
          _settingsLoadFailed = true;
          _settingsError = 'Could not load Dev Tools settings.';
        });
      }
    }
  }

  Future<void> _saveSettings() async {
    if (!widget.persistSettings) return;
    final snapshot = _settings.toJson();
    try {
      await (await _settingsStore).saveSettings(snapshot);
      if (mounted && _settingsError != null) {
        setState(() => _settingsError = null);
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _settingsLoadFailed = false;
          _settingsError = 'Could not save Dev Tools settings.';
        });
      }
    }
  }

  void _changed(UnfoldSession s) {
    if (!mounted) return;
    if (identical(s, session)) {
      _updatePeel();
      _updateContext();
      if (s.currentFace == null ||
          (_candidate != null && !s.candidateFaces.contains(_candidate))) {
        _candidate = null;
      }
      _updatePlacementFeedback();
      if (!_spinningCommit) _updateStockBounds(animate: !s.editing);
      if (!s.editing) {
        final before = _paperBounds[_craft];
        final after = SheetCamera.paperBounds(s.pieces);
        _paperBounds[_craft] = after;
        if (before != after &&
            (before == null || sheet.containsBounds(before, _size))) {
          _queueSheetFit();
        }
      }
      final key = '${_craft.name}:${s.selectedFaces.join(',')}';
      final selectionChanged = key != _previewKey;
      if (selectionChanged) {
        _previewKey = key;
        _preview = s.preview();
      }
      if (selectionChanged || !listEquals(_previewSource, s.pieces)) {
        _previewSource = s.pieces;
        _previewPieces = s.previewPlacement(_preview);
        if (!_unloading) {
          _sheetFocusBounds = SheetCamera.paperBounds(_previewPieces);
        }
        if (!_flat && selectionChanged) _queueSheetFit();
      }
      setState(() {});
      _queueAuto();
    } else if (!s.editing) {
      _paperBounds[s.model.craft] = SheetCamera.paperBounds(s.pieces);
    }
  }

  @override
  void dispose() {
    _cancelAuto();
    _batchTimer?.cancel();
    if (_batchWait case final wait?) {
      if (!wait.isCompleted) wait.complete(false);
    }
    _faceTapTimer?.cancel();
    _reveal.dispose();
    _peelAnimation.dispose();
    _contextFade.dispose();
    _orbitMotion.dispose();
    _lensMotion.dispose();
    _hoverMotion.dispose();
    _backgroundTapTimer?.cancel();
    _pieceTapTimer?.cancel();
    _wheelEnd?.cancel();
    _sheetMotion.dispose();
    _placementFade.dispose();
    _spin.dispose();
    _stockMotion.dispose();
    _focus.dispose();
    _flight.dispose();
    for (final entry in _callbacks.entries) {
      entry.key.removeListener(entry.value);
      if (!identical(entry.key, widget.session)) entry.key.dispose();
    }
    super.dispose();
  }

  void _switchView() {
    if (_busy || (_flat && session.remainingFaces == 0 && !session.completed)) {
      return;
    }
    _cancelAuto();
    _faceTapTimer?.cancel();
    _backgroundTapTimer?.cancel();
    _pieceTapTimer?.cancel();
    _backgroundTap = null;
    _closeRotation();
    setState(() {
      _flat = !_flat;
      _stack = null;
    });
    if (_flat) _startReveal();
    _queueSheetFit();
    _queueAuto();
    if (MediaQuery.disableAnimationsOf(context) || _settings.animationMs == 0) {
      _focus.value = _flat ? 1 : 0;
    } else {
      _focus.duration = Duration(
        milliseconds: (_settings.animationMs * .5).round(),
      );
      _focus.animateTo(_flat ? 1 : 0, curve: Curves.easeInOutCubic);
    }
  }

  void _chooseCraft(UnfoldCraft craft) {
    if (_busy || craft == _craft) return;
    _cancelAuto();
    _faceTapTimer?.cancel();
    _departingPreview = [];
    _backgroundTapTimer?.cancel();
    _backgroundTap = null;
    _orbitMotion.stop();
    _candidate = null;
    _pieceTapTimer?.cancel();
    _closeRotation();
    session.cancelEdit();
    _stopSheetMotion();
    _invalidFrom = {};
    _invalidTargets = {};
    _placementFade.value = 1;
    setState(() {
      _craft = craft;
      _previewKey = '';
      _preview = [];
      _previewPieces = [];
      _previewSource = [];
      _sheetFocusBounds = null;
      _stack = null;
      _moving = null;
    });
    _updateContext(animate: false);
    _updatePeel(animate: false);
    _updatePlacementFeedback();
    if (session.pieces.isNotEmpty && sheet.pan == Offset.zero) {
      sheet.fit(session.pieces, _size);
    }
    _stockMotion.stop();
    _stockFrom = _stockTo = {
      for (final stock in paperStocks(session.pieces))
        stock.count: stock.bounds,
    };
    _stockMotion.value = 1;
    if (_flat) _startReveal();
    _queueAuto();
  }

  void _fit() {
    if (_flat) {
      _closeRotation();
      _fitSheet();
      return;
    }
    _moveCamera(target: session.model.center, zoom: 1);
  }

  Map<int, double> get _invalidAmounts => {
    for (final piece in session.pieces)
      piece.id: ui.lerpDouble(
        _invalidFrom[piece.id] ?? 0,
        _invalidTargets.contains(piece.id) ? 1 : 0,
        _placementFade.value,
      )!,
  };

  Map<int, Rect> get _displayStockBounds => {
    for (final entry in _stockTo.entries)
      entry.key: Rect.lerp(
        _stockFrom[entry.key] ??
            Rect.fromCenter(center: entry.value.center, width: 0, height: 0),
        entry.value,
        Curves.easeOutCubic.transform(_stockMotion.value),
      )!,
  };

  Map<int, double> get _turnOffsets {
    final id = _spinPiece;
    return id == null
        ? const {}
        : {id: -6 * (1 - Curves.easeOutCubic.transform(_spin.value))};
  }

  void _updateStockBounds({bool animate = true}) {
    final next = {
      for (final stock in paperStocks(session.pieces))
        stock.count: stock.bounds,
    };
    if (mapEquals(next, _stockTo)) return;
    _stockFrom = _displayStockBounds;
    _stockTo = next;
    if (animate &&
        !MediaQuery.disableAnimationsOf(context) &&
        _settings.animationMs != 0) {
      _stockMotion.forward(from: 0);
    } else {
      _stockMotion.value = 1;
    }
  }

  void _quarterTurn(int piece) {
    _closeRotation();
    session.selectPiece(piece);
    _spinningCommit = true;
    try {
      session.rotate(6);
    } finally {
      _spinningCommit = false;
    }
    _updateStockBounds();
    if (!MediaQuery.disableAnimationsOf(context) &&
        _settings.animationMs != 0) {
      setState(() => _spinPiece = piece);
      _spin.forward(from: 0);
    }
    HapticFeedback.selectionClick();
  }

  void _cutFold(FoldHit hit) {
    _closeRotation();
    _pieceTapTimer?.cancel();
    _spinningCommit = true;
    FoldSeparation? cut;
    try {
      cut = session.cutFold(hit, separation: 12 / sheet.scale);
    } finally {
      _spinningCommit = false;
    }
    if (cut == null) return;
    _updateStockBounds();
    if (!MediaQuery.disableAnimationsOf(context) &&
        _settings.animationMs != 0) {
      setState(() => _shiftFrom = {cut!.movedId: -cut.displacement});
      _spin.forward(from: 0);
    }
    HapticFeedback.selectionClick();
  }

  void _updatePlacementFeedback() {
    final next = session.invalidPieceIds;
    if (next.length == _invalidTargets.length &&
        next.containsAll(_invalidTargets)) {
      return;
    }
    _invalidFrom = _invalidAmounts;
    _invalidTargets = next;
    _placementFade.forward(from: 0);
  }

  void _stopSheetMotion() {
    _fitRequest++;
    _sheetMotion.stop();
    if (_sheetTick case final tick?) _sheetMotion.removeListener(tick);
    _sheetTick = null;
    _wheelEnd?.cancel();
    _wheelZoom = null;
  }

  void _queueSheetFit() {
    final request = ++_fitRequest;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted &&
          request == _fitRequest &&
          !session.editing &&
          _last == null) {
        _fitSheet();
      }
    });
  }

  void _animateSheet(double zoom, Offset pan, {bool gentle = false}) {
    _stopSheetMotion();
    final target = sheet;
    final fromZoom = target.scale;
    final fromCenter = -target.pan / fromZoom, toCenter = -pan / zoom;
    if (MediaQuery.disableAnimationsOf(context) || _settings.animationMs == 0) {
      setState(() {
        target.scale = zoom;
        target.pan = pan;
      });
      return;
    }
    void tick() {
      if (!mounted) return;
      final t = _sheetMotion.value;
      setState(() {
        target.scale = math.exp(
          ui.lerpDouble(math.log(fromZoom), math.log(zoom), t)!,
        );
        target.pan = -Offset.lerp(fromCenter, toCenter, t)! * target.scale;
      });
    }

    _sheetMotion.value = 0;
    _sheetTick = tick;
    _sheetMotion.addListener(tick);
    if (gentle) {
      _sheetMotion.animateTo(
        1,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
      );
    } else {
      _sheetMotion.animateWith(
        SpringSimulation(
          const SpringDescription(mass: 1, stiffness: 240, damping: 28),
          0,
          1,
          0,
        ),
      );
    }
  }

  void _fitSheet() {
    final focus = !_flat ? _sheetFocusBounds : null;
    final bounds = focus ?? SheetCamera.paperBounds(session.pieces);
    if (bounds == null || _size.isEmpty) return;
    final zoom = sheet.fitScale(bounds, _size);
    _animateSheet(zoom, -bounds.center * zoom, gentle: focus != null);
  }

  void _settleSheet() {
    final bounds = SheetCamera.paperBounds(session.pieces);
    if (bounds == null || _size.isEmpty) return;
    final zoom = math.max(sheet.scale, sheet.fitScale(bounds, _size));
    final pan = sheet.constrainedPan(bounds, _size, zoom, sheet.pan);
    if ((zoom - sheet.scale).abs() > .0001 || (pan - sheet.pan).distance > .1) {
      _animateSheet(zoom, pan);
    }
  }

  void _startFlight(List<FlyingFace> faces, {bool stacking = false}) {
    if (faces.isEmpty ||
        MediaQuery.disableAnimationsOf(context) ||
        _settings.animationMs == 0) {
      return;
    }
    setState(() => _flying = faces);
    _flight.duration = Duration(
      milliseconds: stacking
          ? (_settings.animationMs * .27).round()
          : _settings.animationMs,
    );
    _flight.forward(from: 0);
  }

  void _unload() {
    if (_busy || session.selectedFaces.isEmpty) return;
    final matches = session.volumeMatches(session.selectedFaces);
    if (matches.isNotEmpty) {
      final sourceLayout = session.preview();
      unawaited(
        _runBatch(
          [
            Set.of(session.selectedFaces),
            for (final match in matches) match.targetIds,
          ],
          selectedFirst: true,
          layouts: {
            for (final match in matches)
              match.targetIds.first: match.copyLayout(sourceLayout),
          },
        ),
      );
      return;
    }
    _commitUnload();
  }

  TickerFuture? _commitUnload({Set<String>? ids, List<UnfoldPattern>? layout}) {
    final departingPose = _peelFrame;
    final departingVertices = departingPose.vertices(session.model);
    final departingOpacities = _displayContext;
    _cancelAuto();
    _faceTapTimer?.cancel();
    _candidate = null;
    _departingCursor = ids == null ? session.cursorFace : null;
    _unloading = true;
    late final List<PaperPiece> pieces;
    try {
      pieces = ids == null
          ? session.unload()
          : session.unloadFaces(ids, layout: layout);
    } finally {
      _unloading = false;
    }
    if (pieces.isEmpty) return null;
    _departingPreview = pieces;
    HapticFeedback.mediumImpact();
    _sheetFocusBounds = SheetCamera.paperBounds(pieces);
    _queueSheetFit();
    if (MediaQuery.disableAnimationsOf(context) || _settings.animationMs == 0) {
      _finishUnload();
      return null;
    }
    setState(() {
      _flying = [];
      _breakaways = [
        for (final piece in pieces)
          BreakawayPiece(
            session.model,
            piece.layers.first,
            camera.right,
            camera.up,
            unfold: _settings.breakawayUnfold,
            pushAway: _settings.breakawayPush,
            initialVertices: departingVertices,
            initialPose: departingPose,
            initialOpacities: departingOpacities,
          ),
      ];
    });
    _flight.duration = Duration(
      milliseconds: (_settings.animationMs * .5).round(),
    );
    return _flight.forward(from: 0);
  }

  void _return(Set<String> ids) {
    _closeRotation();
    final flights = <FlyingFace>[];
    for (final p in session.pieces) {
      for (final layer in p.layers) {
        for (final f in layer.faces.where((f) => ids.contains(f.id))) {
          flights.add(
            FlyingFace(
              f.id,
              (size) => [
                for (final v in f.ring) sheet.screen(p.transform(v), size),
              ],
              (size) => [
                for (final v in session.model.byId[f.id]!.vertices)
                  camera.project(v, session.model, size),
              ],
              flights.length,
            ),
          );
        }
      }
    }
    session.returnFaces(ids);
    _startFlight(flights);
  }

  void _returnSelected() {
    final piece = session.selection;
    if (piece != null) {
      _return({
        for (final l in piece.layers)
          for (final f in l.faces) f.id,
      });
    }
  }

  Future<void> _returnSome() async {
    final piece = session.selection;
    if (piece == null) return;
    _closeRotation();
    final chosen = <String>{};
    final result = await showModalBottomSheet<Set<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: unfoldBackground,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * .65,
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Return faces',
                          style: TextStyle(fontSize: 18),
                        ),
                      ),
                      Text(
                        '${chosen.length}',
                        style: const TextStyle(color: unfoldAccent),
                      ),
                      IconButton(
                        tooltip: 'Return selected faces',
                        onPressed: chosen.isEmpty
                            ? null
                            : () => Navigator.pop(context, chosen),
                        icon: const Icon(Icons.publish),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (var i = 0; i < piece.layers.length; i++) ...[
                        if (piece.count > 1)
                          ListTile(
                            title: Text('Layer ${i + 1}'),
                            trailing: IconButton(
                              tooltip: 'Select layer ${i + 1}',
                              onPressed: () => update(
                                () => chosen.addAll(
                                  piece.layers[i].faces.map((f) => f.id),
                                ),
                              ),
                              icon: const Icon(Icons.select_all),
                            ),
                          ),
                        for (final f in piece.layers[i].faces)
                          CheckboxListTile(
                            value: chosen.contains(f.id),
                            title: Text(f.id.replaceAll('/', ' · ')),
                            onChanged: (on) => update(() {
                              if (on == true) {
                                chosen.add(f.id);
                              } else {
                                chosen.remove(f.id);
                              }
                            }),
                          ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    if (result != null && mounted) _return(result);
  }

  void _closeRotation() {
    if (_rotate) {
      if (session.editing) session.finishEdit();
      _rotate = false;
    }
  }

  void _tap(Offset point) {
    if (_busy) return;
    if (!_flat) {
      _tapModel(point);
      return;
    }
    final piece = _flat ? session.hitPiece(sheet.world(point, _size)) : null;
    final face = _flat ? null : camera.hit(session, _size, point);
    if (_flat && _scissors) {
      final fold = session.hitFold(sheet.world(point, _size), 12 / sheet.scale);
      if (fold != null) {
        _cutFold(fold);
        return;
      }
      if (piece != null) {
        session.selectPiece(piece);
        return;
      }
    }
    if (piece != null) {
      if (_pieceTapTimer?.isActive == true &&
          _tappedPiece == piece &&
          _pieceTapPoint != null &&
          (point - _pieceTapPoint!).distance < 24) {
        _pieceTapTimer?.cancel();
        _quarterTurn(piece);
        return;
      }
      _pieceTapTimer?.cancel();
      _tappedPiece = piece;
      _pieceTapPoint = point;
      _pieceTapTimer = Timer(
        const Duration(milliseconds: 220),
        () => _tappedPiece = null,
      );
    } else {
      _pieceTapTimer?.cancel();
    }
    if (piece == null && face == null) {
      if (_backgroundTapTimer?.isActive == true &&
          _backgroundTap != null &&
          (point - _backgroundTap!).distance < 24) {
        _switchView();
        return;
      }
      _backgroundTap = point;
      _backgroundTapTimer?.cancel();
      _backgroundTapTimer = Timer(
        kDoubleTapTimeout,
        () => _backgroundTap = null,
      );
    } else {
      _backgroundTapTimer?.cancel();
      _backgroundTap = null;
    }
    if (_flat) {
      _closeRotation();
      session.selectPiece(piece);
    }
  }

  void _scaleStart(ScaleStartDetails details) {
    if (_busy) return;
    _pieceTapTimer?.cancel();
    _faceTapTimer?.cancel();
    _stopSheetMotion();
    _rawPan = sheet.pan;
    _backgroundTapTimer?.cancel();
    _backgroundTap = null;
    _last = details.localFocalPoint;
    _dragStart = _down ?? details.localFocalPoint;
    _startZoom = _flat ? sheet.scale : camera.zoom;
    _multi = details.pointerCount > 1 || (!_flat && _orbitHadMultiple);
    if (!_flat && !_multi && !_orbitSelectionBlocked) _last = _dragStart;
    _panPointers = details.pointerCount;
    _modelPanAnchor = null;
    _modelPanPoint = details.localFocalPoint;
    if (!_flat) {
      if (_multi) {
        _modelPanAnchor = camera.panAnchor(
          session,
          _size,
          details.localFocalPoint,
        );
      }
      _orbitMotion.stop();
      _navigateDrag = !_orbitSelectionBlocked && session.currentFace != null;
      if (!_navigateDrag) _candidate = null;
    }
    if (_flat && !_multi && !_scissors) {
      _closeRotation();
      _moving = session.hitPiece(sheet.world(_dragStart!, _size));
      if (_moving != null) {
        session.selectPiece(_moving);
        _pieceStart = session.selection!.position;
        session.beginEdit();
      }
    }
  }

  void _scaleUpdate(ScaleUpdateDetails details) {
    if (_busy || _last == null) return;
    final point = details.localFocalPoint, delta = point - _last!;
    if (details.pointerCount > 1 && !_multi) {
      _multi = true;
      _orbitMotion.stop();
      if (_moving != null) {
        session.cancelEdit();
        _moving = null;
        _stack = null;
      }

      _startZoom = (_flat ? sheet.scale : camera.zoom) / details.scale;
    }
    final rebasePan = details.pointerCount != _panPointers;
    if (!_flat && _multi && rebasePan) {
      // Adding/removing a finger changes the centroid, not the intended pan.
      _modelPanAnchor = camera.panAnchor(session, _size, point);
      _modelPanPoint = point;
      _startZoom = camera.zoom / details.scale;
    }
    _panPointers = details.pointerCount;
    setState(() {
      if (_multi) {
        if (_flat) {
          final anchor = sheet.world(_last!, _size);
          sheet.scale = sheet.resistedScale(
            _startZoom * details.scale,
            SheetCamera.paperBounds(session.pieces),
            _size,
          );
          sheet.pan = point - _size.center(Offset.zero) - anchor * sheet.scale;
          _rawPan = sheet.pan;
        } else {
          _modelPanAnchor ??= camera.panAnchor(session, _size, _last!);
          // Reverse translation about the grab while preserving pinch scaling.
          // Rebase when the pointer count changes to avoid centroid jumps.
          if (!rebasePan) {
            _modelPanPoint =
                (_modelPanPoint ?? _last!) +
                delta * (_settings.invertPan ? -1 : 1);
          }
          if (_modelPanAnchor case final anchor?) {
            camera.panTo(
              session.model,
              _size,
              anchor,
              _modelPanPoint ?? point,
              (_startZoom * details.scale).clamp(.3, _modelMaxZoom),
            );
          }
        }
      } else if (_flat) {
        if (_moving != null && session.selection != null) {
          final desired = _pieceStart! + (point - _dragStart!) / sheet.scale;
          final p = session.selection!;
          final raw = p.copyWith(position: desired);
          _stack = session.stackCandidate(
            raw,
            _settings.snapPixels * 2.2 / sheet.scale,
          );
          final next = _stack != null
              ? desired
              : session.snappedPosition(
                  p,
                  desired,
                  _settings.snapPixels * 1.5 / sheet.scale,
                );
          session.place(_moving!, position: next);
        } else {
          _rawPan = (_rawPan ?? sheet.pan) + delta;
          sheet.pan = sheet.resistedPan(
            SheetCamera.paperBounds(session.pieces),
            _size,
            _rawPan!,
          );
        }
      } else {
        final speed = _navigateDrag ? _settings.orbitSensitivity : .009;
        final direction = _settings.invertOrbit ? -1 : 1;
        camera.yaw -= delta.dx * speed * direction;
        camera.elevation -= delta.dy * speed * direction;
      }
      if (!_flat && _navigateDrag && !rebasePan) _updateCandidate();
    });
    _last = point;
  }

  void _scaleEnd(ScaleEndDetails details) {
    if (_busy) return;
    if (!_flat && details.pointerCount > 0) return;
    final cameraGesture = _flat && _moving == null;
    if (!_flat &&
        _navigateDrag &&
        !_orbitSelectionBlocked &&
        details.pointerCount == 0) {
      _finishNavigation();
    }
    _navigateDrag = false;
    if (_moving != null) {
      final candidate = _stack;
      final moving = session.selection;
      session.finishEdit(stack: candidate);
      if (candidate != null && moving != null && session.error == null) {
        HapticFeedback.selectionClick();
        final destination = moving.copyWith(position: candidate.position);
        _startFlight([
          for (final face in moving.layers.first.faces)
            FlyingFace(
              face.id,
              (size) => [
                for (final p in face.ring)
                  sheet.screen(moving.transform(p), size),
              ],
              (size) => [
                for (final p in face.ring)
                  sheet.screen(destination.transform(p), size),
              ],
              0,
              stacking: true,
            ),
        ], stacking: true);
      }
    }
    setState(() {
      _moving = null;
      _stack = null;

      _last = null;
      _down = null;
      _multi = false;
      _modelPanAnchor = null;
      _modelPanPoint = null;
    });
    if (cameraGesture) _settleSheet();
    _queueAuto();
  }

  void _finishNavigation() {
    if (!_navigateDrag || _orbitSelectionBlocked) return;
    final next = _candidate;
    setState(() {
      _navigateDrag = false;
      _candidate = null;
    });
    _confirmFace(next);
  }

  void _scroll(PointerScrollEvent event) {
    if (_busy || session.editing) return;
    final factor = math.exp(-event.scrollDelta.dy * .0015);
    if (_flat) {
      final requested = ((_wheelZoom ?? sheet.scale) * factor).clamp(
        .000001,
        SheetCamera.maxScale,
      );
      _stopSheetMotion();
      _wheelZoom = requested;
      _wheelEnd?.cancel();
      _wheelEnd = Timer(const Duration(milliseconds: 160), () {
        _wheelZoom = null;
        if (mounted && _flat) _settleSheet();
      });
    }
    setState(() {
      if (_flat) {
        final anchor = sheet.world(event.localPosition, _size);
        sheet.scale = sheet.resistedScale(
          _wheelZoom!,
          SheetCamera.paperBounds(session.pieces),
          _size,
        );
        sheet.pan =
            event.localPosition -
            _size.center(Offset.zero) -
            anchor * sheet.scale;
      } else {
        _orbitMotion.stop();
        camera.zoom = (camera.zoom * factor).clamp(.3, _modelMaxZoom);
      }
    });
  }

  Widget _button(
    String label,
    IconData icon,
    VoidCallback? action, {
    bool active = false,
    Key? key,
  }) => IconButton(
    key: key,
    tooltip: label,
    onPressed: _busy ? null : action,
    style: IconButton.styleFrom(
      foregroundColor: active ? unfoldBackground : unfoldAccent,
      backgroundColor: active ? unfoldAccent : null,
      minimumSize: const Size(44, 44),
      padding: const EdgeInsets.all(12),
    ),
    icon: Icon(icon, size: 19),
  );
  void _history(bool redo) {
    _closeRotation();
    if (redo) {
      session.redo();
    } else {
      session.undo();
    }
  }

  Future<void> _devTools() async {
    await _settingsLoaded;
    if (!mounted || _busy) return;
    _cancelAuto();
    _toolsOpen = true;
    _closeRotation();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: unfoldBackground,
      builder: (_) => UnfoldDevTools(
        settings: _settings,
        onChanged: () {
          _settingsRevision++;
          _applySettings();
          unawaited(_saveSettings());
        },
      ),
    );
    _toolsOpen = false;
    if (mounted) _queueAuto();
  }

  Future<void> _snaps() async {
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: unfoldBackground,
      builder: (context) => StatefulBuilder(
        builder: (context, update) => SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final entry in [
                ('Grid', session.gridSnap),
                ('Edges & vertices', session.geometrySnap),
                ('Stacks', session.stackSnap),
              ])
                SwitchListTile(
                  title: Text(entry.$1),
                  value: entry.$2,
                  onChanged: (value) {
                    setState(() {
                      switch (entry.$1) {
                        case 'Grid':
                          session.gridSnap = value;
                        case 'Stacks':
                          session.stackSnap = value;
                        default:
                          session.geometrySnap = value;
                      }
                    });
                    update(() {});
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _craftObject() {
    final faces = <FlyingFace>[];
    for (final p in session.pieces) {
      for (final layer in p.layers) {
        for (final f in layer.faces) {
          faces.add(
            FlyingFace(
              f.id,
              (size) => [
                for (final v in f.ring) sheet.screen(p.transform(v), size),
              ],
              (size) => [
                for (final v in session.model.byId[f.id]!.vertices)
                  camera.project(v, session.model, size),
              ],
              faces.length,
            ),
          );
        }
      }
    }
    _closeRotation();
    session.craft();
    setState(() => _flat = false);
    if (MediaQuery.disableAnimationsOf(context) || _settings.animationMs == 0) {
      _focus.value = 0;
    } else {
      _focus.duration = Duration(
        milliseconds: (_settings.animationMs * .5).round(),
      );
      _focus.reverse();
    }
    _startFlight(faces);
  }

  @override
  Widget build(BuildContext context) {
    final score = session.score;
    final selected = session.selection;
    final error = session.error ?? _settingsError;
    return FmScreen(
      backgroundColor: unfoldBackground,
      minimum: EdgeInsets.zero,
      background: AnimatedContainer(
        key: const Key('unfold-heat'),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        color: _flat || session.selectedFaces.isEmpty
            ? unfoldBackground
            : Color.lerp(
                unfoldBackground,
                selectionHeat(session.selectedFaces.length, _settings.maxFaces),
                .23,
              ),
      ),
      content: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Dev routes',
                  onPressed: () => context.goNamed('dev_routes'),
                  icon: const Icon(
                    Icons.arrow_back,
                    size: 20,
                    color: Colors.white70,
                  ),
                ),
                Expanded(
                  child: DropdownButtonHideUnderline(
                    child: DropdownButton<UnfoldCraft>(
                      key: const Key('unfold-craft'),
                      value: _craft,
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 15,
                      ),
                      iconEnabledColor: unfoldAccent,
                      isExpanded: true,
                      dropdownColor: unfoldBackground,
                      items: [
                        for (final craft in UnfoldCraft.values)
                          DropdownMenuItem(
                            value: craft,
                            child: Text(craft.label),
                          ),
                      ],
                      onChanged: _busy
                          ? null
                          : (v) {
                              if (v != null) _chooseCraft(v);
                            },
                    ),
                  ),
                ),
                if (session.remainingFaces > 0 || session.completed)
                  _button(
                    _flat ? '3D' : '2D',
                    _flat ? Icons.view_in_ar : Icons.dashboard_outlined,
                    _switchView,
                    key: const Key('unfold-switch'),
                  ),
                if (!_flat)
                  IconButton(
                    tooltip: 'Fit',
                    onPressed: _busy ? null : _fit,
                    icon: const Icon(
                      Icons.crop_free,
                      size: 21,
                      color: Colors.white70,
                    ),
                  ),
                IconButton(
                  key: const Key('unfold-dev-tools'),
                  tooltip: 'Dev Tools',
                  onPressed: _busy ? null : () => unawaited(_devTools()),
                  icon: const Icon(Icons.tune, size: 21, color: Colors.white70),
                ),
              ],
            ),
          ),
          if (!_flat)
            SelectionHud(
              key: const Key('unfold-selection-hud'),
              count: session.selectedFaces.length,
              maximum: _settings.maxFaces,
              points: session.joinPoints,
              pending: session.pendingPoints,
              remaining: session.remainingFaces,
            ),
          if (_flat)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
              child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 16,
                runSpacing: 5,
                children: [
                  _metric('Points', '${session.joinPoints}'),
                  _metric('Cost', score.cost.toStringAsFixed(1)),
                  _metric('Paper', '${score.paper.toStringAsFixed(1)} u²'),
                  _metric(
                    'Cuts',
                    '${score.straightCuts} · ${score.cutLength.toStringAsFixed(1)} u',
                  ),
                  _metric('Pieces', '${score.pieces}'),
                  _metric(
                    'Faces',
                    '${session.unloaded.length}/${session.model.faces.length}',
                  ),
                  if (session.bestCost != null)
                    _metric('Best', session.bestCost!.toStringAsFixed(1)),
                ],
              ),
            ),
          if (error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      error,
                      style: const TextStyle(
                        color: Colors.orangeAccent,
                        fontSize: 12,
                      ),
                    ),
                  ),
                  if (_settingsError != null)
                    IconButton(
                      tooltip: 'Retry settings',
                      icon: const Icon(Icons.refresh),
                      onPressed: () => unawaited(
                        _settingsLoadFailed ? _loadSettings() : _saveSettings(),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            key: const ValueKey('unfold-canvas-slot'),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final nextSize = constraints.biggest;
                final bounds =
                    (!_flat ? _sheetFocusBounds : null) ??
                    SheetCamera.paperBounds(session.pieces);
                if (nextSize != _size &&
                    bounds != null &&
                    (_size.isEmpty || sheet.containsBounds(bounds, _size))) {
                  _queueSheetFit();
                }
                _size = nextSize;
                final hidden = _flying.map((f) => f.id).toSet();
                return ClipRect(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Listener(
                        onPointerDown: (e) {
                          _cancelAuto();
                          _down = e.localPosition;
                          if (_orbitPointers.isEmpty) {
                            _orbitSelectionBlocked = false;
                            _orbitHadMultiple = false;
                          }
                          _orbitPointers.add(e.pointer);
                          if (_orbitPointers.length > 1) {
                            _orbitHadMultiple = true;
                          }
                        },
                        onPointerUp: (e) {
                          _orbitPointers.remove(e.pointer);
                          // Scale recognizers can end at the first finger-up
                          // and never restart if the remaining finger stays put.
                          if (_orbitPointers.isEmpty && !_flat && !_busy) {
                            _finishNavigation();
                          }
                          _queueAuto();
                        },
                        onPointerCancel: (e) {
                          _orbitPointers.remove(e.pointer);
                          _orbitSelectionBlocked = true;
                          _navigateDrag = false;
                          _candidate = null;
                          session.cancelEdit();
                          setState(() {
                            _moving = null;

                            _stack = null;
                            _last = null;
                          });
                          if (_flat) _settleSheet();
                          _queueAuto();
                        },
                        onPointerSignal: (e) {
                          if (e is PointerScrollEvent) {
                            GestureBinding.instance.pointerSignalResolver
                                .register(
                                  e,
                                  (event) =>
                                      _scroll(event as PointerScrollEvent),
                                );
                          }
                        },
                        child: GestureDetector(
                          key: const Key('unfold-workspace'),
                          dragStartBehavior: DragStartBehavior.down,
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (d) => _tap(d.localPosition),
                          onScaleStart: _scaleStart,
                          onScaleUpdate: _scaleUpdate,
                          onScaleEnd: _scaleEnd,
                          child: AnimatedBuilder(
                            animation: Listenable.merge([
                              _focus,
                              _flight,
                              _placementFade,
                              _spin,
                              _stockMotion,
                              _orbitMotion,
                              _lensMotion,
                              _hoverMotion,
                              _peelAnimation,
                              _contextFade,
                              _reveal,
                            ]),
                            builder: (context, child) {
                              final t = _focus.value;
                              Widget model() =>
                                  session.remainingFaces == 0 &&
                                      !_flight.isAnimating &&
                                      !session.completed
                                  ? const SizedBox.shrink()
                                  : IgnorePointer(
                                      key: const ValueKey('unfold-model-layer'),
                                      child: Opacity(
                                        opacity: 1 - .88 * t,
                                        child: ImageFiltered(
                                          imageFilter: ui.ImageFilter.blur(
                                            sigmaX: _settings.blur * t,
                                            sigmaY: _settings.blur * t,
                                          ),
                                          child: UnfoldModelView(
                                            session: session,
                                            camera: camera,
                                            faceOpacities: _displayContext,
                                            peelFrame: _peelFrame,
                                            hoveredFace: _flat || _batchActive
                                                ? null
                                                : _candidate ??
                                                      (session.currentFace ==
                                                              null
                                                          ? camera.hit(
                                                              session,
                                                              _size,
                                                              _size.center(
                                                                Offset.zero,
                                                              ),
                                                            )
                                                          : null),
                                            hoverAmount: _candidate == null
                                                ? 1
                                                : Curves.easeOutCubic.transform(
                                                    _hoverMotion.value,
                                                  ),
                                            hidden: hidden,
                                            showComplete: session.completed,
                                            breakaways: _breakaways,
                                            breakawayProgress: _flight.value,
                                            sceneBuilder: widget.sceneBuilder,
                                          ),
                                        ),
                                      ),
                                    );
                              Widget paper() => IgnorePointer(
                                key: const ValueKey('unfold-paper-layer'),
                                child: Opacity(
                                  opacity: ui.lerpDouble(
                                    _previewPieces.isNotEmpty ? .35 : .15,
                                    1,
                                    t,
                                  )!,
                                  child: ImageFiltered(
                                    imageFilter: ui.ImageFilter.blur(
                                      sigmaX: _settings.blur * .75 * (1 - t),
                                      sigmaY: _settings.blur * .75 * (1 - t),
                                    ),
                                    child: CustomPaint(
                                      painter: SheetPainter(
                                        session,
                                        sheet,
                                        hidden: hidden,
                                        showPlaced:
                                            _flat ||
                                            !_settings.currentOnlyPreview,
                                        pieceOpacities: _flat
                                            ? _revealAmounts
                                            : const {},
                                        previewCursor: _departingCursor,
                                        previewOpacity:
                                            _departingPreview.isEmpty
                                            ? 1
                                            : (1 -
                                                  ((_flight.value - .5) * 2)
                                                      .clamp(0.0, 1.0)),
                                        stack: _stack,
                                        invalidAmounts: _invalidAmounts,
                                        previews: !_flat
                                            ? (_departingPreview.isNotEmpty
                                                  ? _departingPreview
                                                  : _previewPieces)
                                            : const [],
                                        turnOffsets: _turnOffsets,
                                        positionOffsets: {
                                          for (final entry
                                              in _shiftFrom.entries)
                                            entry.key:
                                                entry.value *
                                                (1 -
                                                    Curves.easeOutCubic
                                                        .transform(
                                                          _spin.value,
                                                        )),
                                        },
                                        scissors: _scissors,
                                        stockBounds: _spin.isAnimating
                                            ? null
                                            : _displayStockBounds,
                                      ),
                                    ),
                                  ),
                                ),
                              );
                              return Stack(
                                fit: StackFit.expand,
                                children: [
                                  if (t < .5) ...[
                                    paper(),
                                    model(),
                                  ] else ...[
                                    model(),
                                    paper(),
                                  ],
                                  if (!_flat && !_batchActive)
                                    IgnorePointer(
                                      child: CustomPaint(
                                        key: const Key('unfold-reticle'),
                                        painter: ReticlePainter(
                                          session,
                                          camera,
                                          _candidate,
                                          Curves.easeOutCubic.transform(
                                            _hoverMotion.value,
                                          ),
                                          faceVertices: _peelFrame.vertices(
                                            session.model,
                                          ),
                                        ),
                                      ),
                                    ),
                                  if (_flying.isNotEmpty)
                                    IgnorePointer(
                                      child: CustomPaint(
                                        painter: FlightPainter(
                                          _flying,
                                          _flight.value,
                                        ),
                                      ),
                                    ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                      if (_rotate && selected != null && _flat)
                        RotationGizmo(
                          center: sheet.screen(selected.position, _size),
                          rotationDeg: (selected.turns % 24) * 15,
                          objectName: '',
                          screenRefAngle: 0,
                          rotationSign: 1,
                          ringRadius: math.min(
                            85,
                            math.min(_size.width, _size.height) / 3,
                          ),
                          snapDegrees: _settings.rotationStep.toDouble(),
                          tickCount: 360 ~/ _settings.rotationStep,
                          onRotationChanged: (angle) {
                            session.place(
                              selected.id,
                              turns: (angle / 15).round(),
                            );
                          },
                          onDismiss: () => setState(_closeRotation),
                        ),
                      if (!_flat &&
                          session.currentFace != null &&
                          !_batchActive)
                        Positioned(
                          top: 8,
                          right: 8,
                          child: IconButton.filledTonal(
                            key: const Key('unfold-pin'),
                            tooltip: session.pinnedFace == null
                                ? 'Pin face'
                                : 'Release pin',
                            isSelected: session.pinnedFace != null,
                            onPressed: _busy
                                ? null
                                : () {
                                    session.togglePin();
                                    HapticFeedback.mediumImpact();
                                  },
                            icon: const Icon(Icons.push_pin_outlined),
                            selectedIcon: const Icon(Icons.push_pin),
                          ),
                        ),
                      if (session.completed && !_flight.isAnimating)
                        const Positioned(
                          top: 16,
                          left: 0,
                          right: 0,
                          child: Center(
                            child: Text(
                              'Crafted',
                              style: TextStyle(
                                color: unfoldAccent,
                                fontSize: 20,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
          ),
          if (!_flat)
            Center(
              child: SizedBox(
                height: 48,
                child: session.selectedFaces.isEmpty
                    ? null
                    : IconButton.filled(
                        key: const Key('unfold-unload'),
                        tooltip: 'Unload',
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xff9ccbb4),
                          foregroundColor: unfoldBackground,
                          minimumSize: const Size(54, 48),
                        ),
                        onPressed: _busy
                            ? null
                            : () {
                                _candidate = null;
                                _unload();
                              },
                        icon: const Icon(Icons.layers_outlined),
                      ),
              ),
            ),
          if (_flat && selected != null)
            Wrap(
              alignment: WrapAlignment.center,
              children: [
                _button(
                  'Rotate',
                  Icons.rotate_right,
                  () => setState(() {
                    if (_rotate) {
                      _closeRotation();
                    } else {
                      _scissors = false;
                      _rotate = true;
                      session.beginEdit();
                    }
                  }),
                  active: _rotate,
                ),
                _button('Mirror', Icons.flip, () {
                  _closeRotation();
                  session.mirror();
                }),
                _button(
                  'Return to 3D',
                  Icons.delete_outline,
                  _returnSelected,
                  key: const Key('unfold-return'),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Piece actions',
                  enabled: !_busy,
                  icon: const Icon(Icons.more_horiz, color: unfoldAccent),
                  onSelected: (action) {
                    _closeRotation();
                    switch (action) {
                      case 'faces':
                        unawaited(_returnSome());
                      case 'unstack':
                        session.unstack();
                      case 'split':
                        session.split();
                    }
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'faces',
                      child: Text('Return faces…'),
                    ),
                    if (selected.count > 1)
                      const PopupMenuItem(
                        value: 'unstack',
                        child: Text('Unstack'),
                      ),
                    if (selected.count == 1 &&
                        selected.layers.first.faces.length > 1)
                      const PopupMenuItem(
                        value: 'split',
                        child: Text('Split faces'),
                      ),
                  ],
                ),
              ],
            ),
          Container(
            decoration: const BoxDecoration(
              border: Border(top: BorderSide(color: Colors.white12)),
            ),
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
            child: Wrap(
              alignment: WrapAlignment.center,
              children: [
                if (!_flat && session.selectedFaces.isNotEmpty)
                  _button('Clear selection', Icons.deselect, () {
                    _backgroundTapTimer?.cancel();
                    _candidate = null;
                    session.selectFace(null);
                    _moveCamera(target: session.model.center, zoom: 1);
                  }),
                if (_flat) ...[
                  _button(
                    'Scissors',
                    Icons.content_cut,
                    () => setState(() {
                      _closeRotation();
                      _pieceTapTimer?.cancel();
                      _scissors = !_scissors;
                    }),
                    active: _scissors,
                    key: const Key('unfold-scissors'),
                  ),
                  _button('Snaps', Icons.grid_4x4, () => unawaited(_snaps())),
                  _button(
                    'Zoom to fit',
                    Icons.crop_free,
                    _fit,
                    key: const Key('unfold-fit'),
                  ),
                ],
                IconButton(
                  tooltip: 'Undo',
                  onPressed: _busy || !session.canUndo
                      ? null
                      : () => _history(false),
                  icon: const Icon(Icons.undo),
                ),
                IconButton(
                  tooltip: 'Redo',
                  onPressed: _busy || !session.canRedo
                      ? null
                      : () => _history(true),
                  icon: const Icon(Icons.redo),
                ),
                _button(
                  'Craft',
                  Icons.check,
                  session.canCraft && !session.completed ? _craftObject : null,
                  key: const Key('unfold-finish'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _metric(String label, String value) => Text.rich(
    TextSpan(
      children: [
        TextSpan(
          text: '$label ',
          style: const TextStyle(color: Colors.white54),
        ),
        TextSpan(
          text: value,
          style: const TextStyle(color: unfoldPaper),
        ),
      ],
    ),
    style: const TextStyle(fontSize: 11),
  );
}
