part of 'protoplane_concept_view.dart';

extension _RoomCamera on _ProtoplaneConceptViewState {
  void _scheduleRoomFrame({bool force = false}) {
    if (loading ||
        _opening ||
        viewport.isEmpty ||
        _surfaceFocus.isNotEmpty ||
        (!force && _currentRoom != null) ||
        _roomFrameScheduled) {
      return;
    }
    final room =
        model.objects[_currentRoom] ??
        model.objects.values.where((o) => o.kind == CraftKind.room).firstOrNull;
    if (room == null) return;
    _roomFrameScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _roomFrameScheduled = false;
      if (mounted && model.objects.containsKey(room.id)) {
        _frameRoom(room, animate: false);
      }
    });
  }

  void _frameRoom(CraftObject room, {bool animate = true}) {
    transition.stop();
    focusZoom.stop();
    worldPose = null;
    from = to = null;
    _surfaceTransition.stop();
    _surfaceFocus.clear();
    _isolateNavigation = false;
    _currentRoom = room.id;
    final center = model.objectPlane(room).point(room.region.bounds.center);
    final distance = _roomZoomDistance(room, _roomZoomLevel);
    _cancelSurfaceGesture();
    _cancelFocusStroke();
    model.constructionTool = null;
    model.activePlaneId = null;
    _selection.clear();
    _selectedPaths.clear();
    _selecting = false;
    _pinnedSurface = null;
    _roomFocus = null;
    _roomReveal.value = 0;
    _setCloseReveal();
    camera.setUp(Vector3(0, 0, -1));
    if (animate && !MediaQuery.disableAnimationsOf(context)) {
      mapCamera.animateLookAt(center);
      mapCamera.animateDistance(distance);
    } else {
      mapCamera.restorePose(
        lookAt: center,
        distance: distance,
        yaw: mapCamera.yaw,
      );
    }
    _constructionPreviewKey = null;
    _targetCacheKey = null;
    _refreshScene();
    _updateFocusUi(() {});
  }

  double _roomZoomDistance(CraftObject room, int level) {
    final frame = model.objectPlane(room);
    final right = camera.right;
    final up = right.cross(camera.forward).normalized();
    final points = room.region.outer.map(frame.point).toList();
    final xs = points.map((p) => p.dot(right));
    final ys = points.map((p) => p.dot(up));
    final span = math.max(
      xs.reduce(math.max) - xs.reduce(math.min),
      ys.reduce(math.max) - ys.reduce(math.min),
    );
    final medium =
        span *
        viewport.height /
        (2 *
            math.tan(camera.fovDegrees * math.pi / 360) *
            viewport.shortestSide *
            .75);
    final outer = math.max(
      medium * 2,
      (devSettings.parcelZoomNear + devSettings.parcelZoomFar) / 2,
    );
    return switch (level) {
      0 => medium / 2,
      1 => medium,
      2 => medium + (outer - medium) / 3,
      _ => outer,
    };
  }

  void _setCloseReveal() {
    if (_roomZoomLevel == 0) {
      _closeReveal.forward();
    } else {
      _closeReveal.reverse();
    }
  }

  void _stepRoomZoom(double scale) {
    if (_roomZoomConsumed || _surfaceFocus.isNotEmpty || _currentRoom == null) {
      return;
    }
    if (scale > .85 && scale < 1.18) return;
    final next = (_roomZoomLevel + (scale < 1 ? 1 : -1)).clamp(0, 3);
    _roomZoomConsumed = true;
    if (next == _roomZoomLevel) return;
    _roomZoomLevel = next;
    _setCloseReveal();
    // Zoom around the current reticle; framing a room is a separate action.
    mapCamera.animateDistance(
      _roomZoomDistance(model.objects[_currentRoom]!, next),
    );
    _refreshScene();
    _updateFocusUi(() {});
  }

  void _rotateIsometric(bool clockwise) {
    _discardSurfaceTap();
    _deferredSurfaceDown = null;
    if (MediaQuery.disableAnimationsOf(context)) {
      mapCamera.restorePose(
        lookAt: mapCamera.lookAt,
        distance: mapCamera.distance,
        yaw: mapLookNextCornerYaw(
          mapCamera.yaw,
          clockwise ? -1 : 1,
          rest: mapCamera.cornerYaw,
        ),
      );
    } else if (clockwise) {
      mapCamera.rotateClockwise();
    } else {
      mapCamera.rotateCounterClockwise();
    }
  }

  void _rotateCorner(Offset swipe) {
    if (_roomZoomConsumed || swipe.distance < 1) return;
    _roomZoomConsumed = true;
    final delta = swipe.dx.abs() >= swipe.dy.abs() ? swipe.dx : swipe.dy;
    _rotateIsometric(delta > 0);
  }
}
