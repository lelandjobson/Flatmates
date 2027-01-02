import '../paper_crafting/catalog.dart' show CraftIconStyle;
import 'dart:ui';
import '../rendering/gpu/renderer_controller.dart';
import 'controller.dart';
import 'cut_effect.dart';

/// Global developer preferences, independent of world geometry and undo.
class RoomDevSettings {
  static Map<String, dynamic> capture(
    RoomBuilderController world,
    SceneRendererController? renderer,
  ) => {
    'version': 1,
    'world': {
      'godMode': world.godMode,
      'wallAlignment': world.wallAlignment.value,
      'paperFlowVersion': 2,
      'paperFlowAngle': world.paperFlowAngle.value,
      'paperFlowRange': world.paperFlowRange.value,
      'showTraversal': world.showTraversal.value,
      'hopRise': world.hopRise.value,
      'hopDrop': world.hopDrop.value,
      'hopGap': world.hopGap.value,
      'happyHopThreshold': world.happyHopThreshold.value,
      'roomSnapTolerance': world.roomSnapTolerance.value,
      'shakeTravelFraction': world.shakeTravelFraction.value,
      'shakeDurationMs': world.shakeDurationMs.value,
      'fadeNearbyObjects': world.fadeNearbyObjects.value,
      'focusBackgroundOpacity': world.focusBackgroundOpacity.value,
      'focusBackgroundSaturation': world.focusBackgroundSaturation.value,
      'showRoomColors': world.showRoomColors.value,
      'showGraph': world.showGraph.value,
      'showAssignmentIcons': world.showAssignmentIcons.value,
      'assignmentIconSize': world.assignmentIconSize.value,
      'unownedCraftStyle': world.unownedCraftStyle.value.name,
      'showFriendWaypoints': world.showFriendWaypoints.value,
    },
    'cutEffects': {
      'style': world.cutEffects.style.name,
      'durations': {
        for (final style in CutEffectStyle.values)
          style.name: world.cutEffects.durationMs(style),
      },
    },
    'uiTheme': world.uiTheme.toJson(),
    if (world.paper != null) 'crafting': world.paper!.balance.toJson(),
    if (renderer != null) 'renderer': _captureRenderer(renderer),
  };

  static Map<String, dynamic> _captureRenderer(SceneRendererController r) => {
    'backend': r.requested.name,
    'shadows': r.shadows,
    'shadowResolution': r.shadowResolution,
    'sunAngles': [for (var axis = 0; axis < 3; axis++) r.sunAngle(axis)],
    'edgeCategory': r.edgeCategory.name,
    'meshEdges': _edges(r.meshEdges),
    'blobShadows': {
      'enabled': r.blobShadows.enabled,
      'blur': r.blobShadows.blur,
      'direction': r.blobShadows.direction,
      'offset': r.blobShadows.offset,
      'size': r.blobShadows.size,
    },
    'retro': {
      'pixelation': r.retro.pixelation,
      'pixelSize': r.retro.pixelSize,
      'smoothing': r.retro.smoothing,
      'coarseTextures': r.retro.coarseTextures,
      'texelStep': r.retro.texelStep,
      'reducedColors': r.retro.reducedColors,
      'colorBits': r.retro.colorBits,
      'dithering': r.retro.dithering,
      'ditherStrength': r.retro.ditherStrength,
      'vertexSnapping': r.retro.vertexSnapping,
      'snapStrength': r.retro.snapStrength,
      'textureWobble': r.retro.textureWobble,
      'wobbleStrength': r.retro.wobbleStrength,
    },
  };

  static Map<String, dynamic> _edges(MeshEdgeSettings e) => {
    'enabled': e.enabled,
    'width': e.width,
    'color': e.color.toARGB32(),
    'pattern': e.pattern.name,
    'categories': {
      for (final entry in e.categories.entries)
        entry.key.name: _edges(entry.value),
    },
  };

  static void apply(
    Map<String, dynamic> data,
    RoomBuilderController world,
    SceneRendererController? renderer,
  ) {
    if (data['version'] != 1) {
      throw const FormatException('Unsupported Devtools settings version');
    }
    final w = _Values(data['world']);
    world.setGodMode(w.boolean('godMode') ?? world.godMode);
    // The previous angle controlled the center sheet, not the next sheet.
    world.paperFlowAngle.value = w.number('paperFlowVersion') == 2
        ? (w.number('paperFlowAngle') ?? 25).clamp(2.0, 85.0)
        : 25;
    final previewStyle = w.enumeration(
      'unownedCraftStyle',
      CraftIconStyle.values,
    );
    if (previewStyle != null && previewStyle != CraftIconStyle.colored) {
      world.unownedCraftStyle.value = previewStyle;
    }
    for (final entry in {
      'wallAlignment': world.wallAlignment,
      'showTraversal': world.showTraversal,
      'fadeNearbyObjects': world.fadeNearbyObjects,
      'showRoomColors': world.showRoomColors,
      'showGraph': world.showGraph,
      'showAssignmentIcons': world.showAssignmentIcons,
      'showFriendWaypoints': world.showFriendWaypoints,
    }.entries) {
      entry.value.value = w.boolean(entry.key) ?? entry.value.value;
    }
    for (final setting in [
      ('paperFlowRange', world.paperFlowRange, 1.0, 5.0),
      ('roomSnapTolerance', world.roomSnapTolerance, .25, 3.0),
      ('hopRise', world.hopRise, .05, 1.0),
      ('hopDrop', world.hopDrop, .05, 2.0),
      ('hopGap', world.hopGap, .05, 1.0),
      ('shakeTravelFraction', world.shakeTravelFraction, .05, .5),
      ('focusBackgroundOpacity', world.focusBackgroundOpacity, 0.0, 1.0),
      ('focusBackgroundSaturation', world.focusBackgroundSaturation, 0.0, 1.0),
      ('assignmentIconSize', world.assignmentIconSize, 6.0, 20.0),
    ]) {
      final value = w.number(setting.$1);
      if (value != null) setting.$2.value = value.clamp(setting.$3, setting.$4);
    }
    if (w.number('happyHopThreshold') case final value?) {
      world.happyHopThreshold.value = value.round().clamp(0, 100);
    }
    final duration = w.number('shakeDurationMs');
    if (duration != null) {
      world.shakeDurationMs.value = duration.round().clamp(250, 1500);
    }
    final cuts = _Values(data['cutEffects']);
    world.cutEffects.style =
        cuts.enumeration('style', CutEffectStyle.values) ??
        world.cutEffects.style;
    final durations = _Values(cuts.data['durations']);
    for (final style in CutEffectStyle.values) {
      final value = durations.number(style.name);
      if (value != null) world.cutEffects.setDurationMs(style, value.round());
    }
    if (data['uiTheme'] is Map) world.uiTheme.restore(data['uiTheme']);
    final crafting = _Values(data['crafting']);
    final balance = world.paper?.balance;
    if (balance != null) {
      if (crafting.number('personalWork') case final value?) {
        balance.personalWork = value.clamp(200, 4000);
      }
      if (crafting.number('friendWork') case final value?) {
        balance.friendWork = value.clamp(100, 2000);
      }
      if (crafting.number('chevrons') case final value?) {
        balance.chevrons = value.round().clamp(0, 12);
      }
    }
    if (renderer != null && data['renderer'] is Map) {
      _restoreRenderer(_Values(data['renderer']), renderer);
    }
  }

  static void _restoreRenderer(_Values data, SceneRendererController r) {
    r.select(data.enumeration('backend', SceneBackend.values) ?? r.requested);
    r.setShadows(data.boolean('shadows') ?? r.shadows);
    r.setShadowResolution(
      data.number('shadowResolution')?.round() ?? r.shadowResolution,
    );
    final angles = data.data['sunAngles'];
    if (angles is List) {
      for (var axis = 0; axis < 3 && axis < angles.length; axis++) {
        final value = angles[axis];
        if (value is num && value.isFinite) {
          r.setSunAngle(axis, value.toDouble());
        }
      }
    }
    r.selectEdgeCategory(
      data.enumeration('edgeCategory', MeshEdgeCategory.values) ??
          r.edgeCategory,
    );
    r.updateMeshEdges(_restoreEdges(data.data['meshEdges'], r.meshEdges));
    final blob = _Values(data.data['blobShadows']);
    r.updateBlobShadows(
      r.blobShadows.copyWith(
        enabled: blob.boolean('enabled'),
        blur: blob.number('blur'),
        direction: blob.number('direction'),
        offset: blob.number('offset'),
        size: blob.number('size'),
      ),
    );
    final retro = _Values(data.data['retro']);
    r.updateRetro(
      r.retro.copyWith(
        pixelation: retro.boolean('pixelation'),
        pixelSize: retro.number('pixelSize')?.round(),
        smoothing: retro.boolean('smoothing'),
        coarseTextures: retro.boolean('coarseTextures'),
        texelStep: retro.number('texelStep')?.round(),
        reducedColors: retro.boolean('reducedColors'),
        colorBits: retro.number('colorBits')?.round(),
        dithering: retro.boolean('dithering'),
        ditherStrength: retro.number('ditherStrength'),
        vertexSnapping: retro.boolean('vertexSnapping'),
        snapStrength: retro.number('snapStrength'),
        textureWobble: retro.boolean('textureWobble'),
        wobbleStrength: retro.number('wobbleStrength'),
      ),
    );
  }

  static MeshEdgeSettings _restoreEdges(
    dynamic data,
    MeshEdgeSettings fallback, {
    bool categories = true,
  }) {
    final values = _Values(data);
    final color = values.data['color'];
    var result = fallback.copyWith(
      enabled: values.boolean('enabled'),
      width: values.number('width'),
      color: color is int ? Color(color) : null,
      pattern: values.enumeration('pattern', LinePattern.values),
    );
    final styles = _Values(values.data['categories']);
    if (categories) {
      for (final category in MeshEdgeCategory.values) {
        if (styles.data[category.name] is Map) {
          result = result.withCategory(
            category,
            _restoreEdges(
              styles.data[category.name],
              result.category(category),
              categories: false,
            ),
          );
        }
      }
    }
    return result;
  }
}

class _Values {
  _Values(dynamic value) : data = value is Map ? value : const {};
  final Map data;
  bool? boolean(String key) => data[key] is bool ? data[key] as bool : null;
  double? number(String key) {
    final value = data[key];
    return value is num && value.isFinite ? value.toDouble() : null;
  }

  T? enumeration<T extends Enum>(String key, List<T> values) =>
      values.where((v) => v.name == data[key]).firstOrNull;
}
