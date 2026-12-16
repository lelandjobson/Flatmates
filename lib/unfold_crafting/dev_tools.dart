import 'package:flutter/material.dart';

import 'painter.dart' show unfoldAccent, ghostToneColor;
import 'settings.dart';

class UnfoldDevTools extends StatefulWidget {
  const UnfoldDevTools({
    super.key,
    required this.settings,
    required this.onChanged,
  });
  final UnfoldSettings settings;
  final VoidCallback onChanged;
  @override
  State<UnfoldDevTools> createState() => _UnfoldDevToolsState();
}

class _UnfoldDevToolsState extends State<UnfoldDevTools> {
  UnfoldSettings get settings => widget.settings;
  void change(VoidCallback action) {
    setState(action);
    widget.onChanged();
  }

  Widget colors(
    String label,
    GhostTone selected,
    ValueChanged<GhostTone> update,
  ) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    children: [
      Text(label),
      for (final tone in GhostTone.values)
        IconButton(
          tooltip: '${tone.name[0].toUpperCase()}${tone.name.substring(1)}',
          onPressed: () => change(() => update(tone)),
          style: IconButton.styleFrom(
            side: BorderSide(
              color: selected == tone ? unfoldAccent : Colors.transparent,
            ),
          ),
          icon: Icon(Icons.circle, color: ghostToneColor(tone), size: 20),
        ),
    ],
  );

  Widget slider(
    String label,
    double value,
    double min,
    double max,
    int divisions,
    ValueChanged<double> changed, {
    Key? key,
    String? valueLabel,
  }) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Row(
        children: [
          Expanded(child: Text(label)),
          Text(
            valueLabel ?? value.toStringAsFixed(0),
            style: const TextStyle(color: unfoldAccent),
          ),
        ],
      ),
      Slider(
        key: key,
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        activeColor: unfoldAccent,
        onChanged: (v) => change(() => changed(v)),
      ),
    ],
  );
  @override
  Widget build(BuildContext context) => SafeArea(
    child: SizedBox(
      height: MediaQuery.sizeOf(context).height * .8,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 4),
            child: Row(
              children: [
                const Expanded(
                  child: Text('Dev Tools', style: TextStyle(fontSize: 18)),
                ),
                IconButton(
                  tooltip: 'Reset settings',
                  onPressed: () => change(() => settings.restore({})),
                  icon: const Icon(Icons.restart_alt),
                ),
                IconButton(
                  tooltip: 'Close Dev Tools',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              children: [
                SwitchListTile(
                  key: const Key('unfold-perspective'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Perspective'),
                  value: settings.perspective,
                  onChanged: (v) => change(() => settings.perspective = v),
                ),
                SwitchListTile(
                  key: const Key('unfold-invert-orbit'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Invert 3D orbit'),
                  value: settings.invertOrbit,
                  onChanged: (v) => change(() => settings.invertOrbit = v),
                ),
                SwitchListTile(
                  key: const Key('unfold-invert-pan'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Invert 3D pan'),
                  value: settings.invertPan,
                  onChanged: (v) => change(() => settings.invertPan = v),
                ),
                slider(
                  'First-face fit zoom',
                  settings.firstFaceZoom,
                  .25,
                  1.5,
                  25,
                  (v) => settings.firstFaceZoom = v,
                  key: const Key('unfold-first-face-zoom'),
                  valueLabel: '${settings.firstFaceZoom.toStringAsFixed(2)}×',
                ),
                Row(
                  children: [
                    const Expanded(child: Text('Face targeting')),
                    DropdownButton<FaceTargeting>(
                      key: const Key('unfold-face-targeting'),
                      value: settings.faceTargeting,
                      items: const [
                        DropdownMenuItem(
                          value: FaceTargeting.reticle,
                          child: Text('Reticle'),
                        ),
                        DropdownMenuItem(
                          value: FaceTargeting.normals,
                          child: Text('Face normals'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) change(() => settings.faceTargeting = v);
                      },
                    ),
                  ],
                ),
                slider(
                  'Focus graph range',
                  settings.focusRange.toDouble(),
                  2,
                  12,
                  10,
                  (v) => settings.focusRange = v.round(),
                ),
                slider(
                  'Selection orbit speed',
                  settings.orbitSensitivity * 1000,
                  10,
                  40,
                  30,
                  (v) => settings.orbitSensitivity = v / 1000,
                ),
                slider(
                  'Nearby context opacity',
                  settings.contextOpacity,
                  0,
                  .75,
                  15,
                  (v) => settings.contextOpacity = v,
                  valueLabel: '${(settings.contextOpacity * 100).round()}%',
                ),
                slider(
                  'Face selection limit',
                  settings.maxFaces.toDouble(),
                  1,
                  64,
                  63,
                  (v) => settings.maxFaces = v.round(),
                  key: const Key('unfold-face-limit'),
                ),
                Row(
                  children: [
                    const Expanded(child: Text('Rotation step')),
                    DropdownButton<int>(
                      value: settings.rotationStep,
                      items: [
                        for (final n in [15, 30, 45, 90])
                          DropdownMenuItem(value: n, child: Text('$n°')),
                      ],
                      onChanged: (v) {
                        if (v != null) change(() => settings.rotationStep = v);
                      },
                    ),
                  ],
                ),
                slider(
                  'Grid spacing',
                  settings.gridSpacing,
                  .25,
                  4,
                  15,
                  (v) => settings.gridSpacing = v,
                  valueLabel: '${settings.gridSpacing.toStringAsFixed(2)} u',
                ),
                slider(
                  'Snap distance',
                  settings.snapPixels,
                  4,
                  32,
                  28,
                  (v) => settings.snapPixels = v,
                  valueLabel: '${settings.snapPixels.round()} px',
                ),
                slider(
                  'Animation duration',
                  settings.animationMs.toDouble(),
                  0,
                  1500,
                  30,
                  (v) => settings.animationMs = v.round(),
                  valueLabel: '${settings.animationMs} ms',
                ),
                SwitchListTile(
                  key: const Key('unfold-breakaway-push'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Push away on unload'),
                  value: settings.breakawayPush,
                  onChanged: (v) => change(() => settings.breakawayPush = v),
                ),
                SwitchListTile(
                  key: const Key('unfold-breakaway-unfold'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Unfold during breakaway'),
                  value: settings.breakawayUnfold,
                  onChanged: (v) => change(() => settings.breakawayUnfold = v),
                ),
                SwitchListTile(
                  key: const Key('unfold-ghost-vertices'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ghost vertices'),
                  value: settings.ghostVertices,
                  onChanged: (v) => change(() => settings.ghostVertices = v),
                ),
                slider(
                  'Vertex opacity',
                  settings.ghostOpacity,
                  0,
                  1,
                  20,
                  (v) => settings.ghostOpacity = v,
                  valueLabel: '${(settings.ghostOpacity * 100).round()}%',
                ),
                slider(
                  'Vertex size',
                  settings.ghostVertexSize,
                  1,
                  10,
                  45,
                  (v) => settings.ghostVertexSize = v,
                  valueLabel:
                      '${settings.ghostVertexSize.toStringAsFixed(1)} px',
                ),
                colors(
                  'Vertex color',
                  settings.ghostVertexTone,
                  (v) => settings.ghostVertexTone = v,
                ),
                const Divider(),
                SwitchListTile(
                  key: const Key('unfold-ghost-edges'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ghost edges'),
                  value: settings.ghostEdges,
                  onChanged: (v) => change(() => settings.ghostEdges = v),
                ),
                slider(
                  'Edge opacity',
                  settings.ghostEdgeOpacity,
                  0,
                  1,
                  20,
                  (v) => settings.ghostEdgeOpacity = v,
                  valueLabel: '${(settings.ghostEdgeOpacity * 100).round()}%',
                ),
                slider(
                  'Edge width',
                  settings.ghostEdgeWidth,
                  .5,
                  4,
                  35,
                  (v) => settings.ghostEdgeWidth = v,
                  valueLabel:
                      '${settings.ghostEdgeWidth.toStringAsFixed(1)} px',
                ),
                colors(
                  'Edge color',
                  settings.ghostEdgeTone,
                  (v) => settings.ghostEdgeTone = v,
                ),
                Row(
                  children: [
                    const Expanded(child: Text('Edge style')),
                    for (final style in GhostEdgeStyle.values)
                      IconButton(
                        tooltip: style == GhostEdgeStyle.solid
                            ? 'Solid edges'
                            : 'Dashed edges',
                        onPressed: () =>
                            change(() => settings.ghostEdgeStyle = style),
                        style: IconButton.styleFrom(
                          foregroundColor: settings.ghostEdgeStyle == style
                              ? unfoldAccent
                              : Colors.white38,
                        ),
                        icon: Icon(
                          style == GhostEdgeStyle.solid
                              ? Icons.horizontal_rule
                              : Icons.more_horiz,
                        ),
                      ),
                  ],
                ),
                const Divider(),
                SwitchListTile(
                  key: const Key('unfold-volumetric-combos'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Volumetric combos'),
                  value: settings.volumetricCombos,
                  onChanged: (v) => change(() => settings.volumetricCombos = v),
                ),
                SwitchListTile(
                  key: const Key('unfold-current-only'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('current_only'),
                  value: settings.currentOnlyPreview,
                  onChanged: (v) =>
                      change(() => settings.currentOnlyPreview = v),
                ),
                slider(
                  'Batch pause',
                  settings.isolatedPauseMs.toDouble(),
                  0,
                  3000,
                  30,
                  (v) => settings.isolatedPauseMs = v.round(),
                  key: const Key('unfold-isolated-pause'),
                  valueLabel: '${settings.isolatedPauseMs} ms',
                ),
                slider(
                  'Batch delay',
                  settings.isolatedDelayMs.toDouble(),
                  0,
                  1500,
                  50,
                  (v) => settings.isolatedDelayMs = v.round(),
                  key: const Key('unfold-isolated-delay'),
                  valueLabel: '${settings.isolatedDelayMs} ms',
                ),
                slider(
                  'Background blur',
                  settings.blur,
                  0,
                  10,
                  20,
                  (v) => settings.blur = v,
                  valueLabel: '${settings.blur.toStringAsFixed(1)} px',
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}
