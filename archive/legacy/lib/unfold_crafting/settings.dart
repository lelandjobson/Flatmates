/// Shared by the two views and all four crafts. Game rules (four stack layers
/// and physical piece accounting) stay fixed; these tune interaction and display.
enum FaceTargeting { reticle, normals }

enum GhostTone { mint, ivory, blue, amber }

enum GhostEdgeStyle { solid, dashed }

class UnfoldSettings {
  int maxFaces = 16;
  bool perspective = true;
  FaceTargeting faceTargeting = FaceTargeting.reticle;
  int focusRange = 5;
  double orbitSensitivity = .022;
  bool invertOrbit = true;
  bool invertPan = true;
  double firstFaceZoom = .8;
  double contextOpacity = .35;
  int rotationStep = 15;
  double gridSpacing = .5;
  double snapPixels = 10;
  int animationMs = 700;
  int isolatedPauseMs = 600;
  int isolatedDelayMs = 180;
  bool currentOnlyPreview = true;
  bool volumetricCombos = false;
  bool breakawayUnfold = false;
  bool breakawayPush = false;
  double ghostOpacity = .38;
  bool ghostVertices = true;
  double ghostVertexSize = 3.6;
  GhostTone ghostVertexTone = GhostTone.mint;
  bool ghostEdges = true;
  double ghostEdgeOpacity = .28;
  double ghostEdgeWidth = 1.1;
  GhostTone ghostEdgeTone = GhostTone.mint;
  GhostEdgeStyle ghostEdgeStyle = GhostEdgeStyle.solid;
  double blur = 4;

  Map<String, dynamic> toJson() => {
    'maxFaces': maxFaces,
    'perspective': perspective,
    'faceTargeting': faceTargeting.name,
    'focusRange': focusRange,
    'orbitSensitivity': orbitSensitivity,
    'invertOrbit': invertOrbit,
    'invertPan': invertPan,
    'firstFaceZoom': firstFaceZoom,
    'contextOpacity': contextOpacity,
    'rotationStep': rotationStep,
    'gridSpacing': gridSpacing,
    'snapPixels': snapPixels,
    'animationMs': animationMs,
    'isolatedPauseMs': isolatedPauseMs,
    'isolatedDelayMs': isolatedDelayMs,
    'volumetricCombos': volumetricCombos,
    'backgroundPreview': currentOnlyPreview ? 'current_only' : 'all',
    'breakawayUnfold': breakawayUnfold,
    'breakawayPush': breakawayPush,
    'ghostOpacity': ghostOpacity,
    'ghostVertices': ghostVertices,
    'ghostVertexSize': ghostVertexSize,
    'ghostVertexTone': ghostVertexTone.index,
    'ghostEdges': ghostEdges,
    'ghostEdgeOpacity': ghostEdgeOpacity,
    'ghostEdgeWidth': ghostEdgeWidth,
    'ghostEdgeTone': ghostEdgeTone.index,
    'ghostEdgeStyle': ghostEdgeStyle.index,
    'blur': blur,
  };

  void restore(Map<String, dynamic> data) {
    double number(String key, double fallback, double low, double high) {
      final value = data[key];
      return value is num && value.isFinite
          ? value.toDouble().clamp(low, high)
          : fallback;
    }

    perspective = data['perspective'] != false;
    faceTargeting =
        FaceTargeting.values
            .where((mode) => mode.name == data['faceTargeting'])
            .firstOrNull ??
        FaceTargeting.reticle;
    focusRange = number('focusRange', 5, 2, 12).round();
    orbitSensitivity = number('orbitSensitivity', .022, .01, .04);
    invertOrbit = data['invertOrbit'] != false;
    invertPan = data['invertPan'] != false;
    firstFaceZoom = number('firstFaceZoom', .8, .25, 1.5);
    contextOpacity = number('contextOpacity', .35, 0, .75);
    maxFaces = number('maxFaces', 16, 1, 64).round();
    final step = number('rotationStep', 15, 15, 90).round();
    rotationStep = [15, 30, 45, 90].contains(step) ? step : 15;
    gridSpacing = number('gridSpacing', .5, .25, 4);
    snapPixels = number('snapPixels', 10, 4, 32);
    animationMs = number('animationMs', 700, 0, 1500).round();
    isolatedPauseMs = number('isolatedPauseMs', 600, 0, 3000).round();
    isolatedDelayMs = number('isolatedDelayMs', 180, 0, 1500).round();
    currentOnlyPreview = data['backgroundPreview'] != 'all';
    volumetricCombos = data['volumetricCombos'] == true;
    breakawayUnfold = data['breakawayUnfold'] == true;
    breakawayPush = data['breakawayPush'] == true;
    ghostOpacity = number('ghostOpacity', .38, 0, 1);
    bool flag(String key) => data[key] is bool ? data[key] as bool : true;
    T choice<T>(String key, List<T> values) {
      final value = data[key];
      return value is int && value >= 0 && value < values.length
          ? values[value]
          : values.first;
    }

    ghostVertices = flag('ghostVertices');
    ghostVertexSize = number('ghostVertexSize', 3.6, 1, 10);
    ghostVertexTone = choice('ghostVertexTone', GhostTone.values);
    ghostEdges = flag('ghostEdges');
    ghostEdgeOpacity = number('ghostEdgeOpacity', .28, 0, 1);
    ghostEdgeWidth = number('ghostEdgeWidth', 1.1, .5, 4);
    ghostEdgeTone = choice('ghostEdgeTone', GhostTone.values);
    ghostEdgeStyle = choice('ghostEdgeStyle', GhostEdgeStyle.values);
    blur = number('blur', 4, 0, 10);
  }
}
