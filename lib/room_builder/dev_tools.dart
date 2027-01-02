import '../craft_content/authoring_preview.dart';
import '../debug/frame_timing_stats.dart';
import '../rendering/gpu/renderer_controller.dart';
import 'package:flutter/material.dart';
import 'controller.dart';
import 'cut_effect.dart';
import 'model.dart';
import 'demos.dart';
import 'ui_theme.dart';
import 'dev_settings.dart';
import 'dev_settings_store.dart';
import 'dev_settings_save_button.dart';
import '../protoplane/stroke_color_picker.dart';

/// Shares Protoplane's 75% control scale, material shell and scrollable tabs.
class RoomBuilderDevTools extends StatelessWidget {
  const RoomBuilderDevTools({
    super.key,
    required this.world,
    this.renderer,
    required this.onClose,
    required this.onClear,
    this.onLoadDemo,
    this.onReturnToWorld,
    this.demo,
    this.savedWorlds,
    this.craftSettings,
    this.onSaveSettings,
  });
  final RoomBuilderController world;
  final SceneRendererController? renderer;
  final VoidCallback onClose, onClear;
  final ValueChanged<RoomDemo>? onLoadDemo;
  final VoidCallback? onReturnToWorld;
  final RoomDemo? demo;
  final Widget? savedWorlds, craftSettings;
  final Future<void> Function()? onSaveSettings;

  Widget _stat(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
    child: Row(
      children: [
        Expanded(child: Text(label)),
        Text(value),
      ],
    ),
  );

  Widget _slider(String label, String value, Slider slider) =>
      Column(children: [_stat(label, value), slider]);

  Widget _list(List<Widget> children) => ListView(
    padding: const EdgeInsets.symmetric(vertical: 8),
    children: children,
  );

  List<Widget> _edgeControls(
    BuildContext context,
    SceneRendererController control,
  ) {
    final category = control.edgeCategory;
    final style = control.meshEdges.category(category);
    void update(MeshEdgeSettings value) => control.updateMeshEdges(
      control.meshEdges.withCategory(category, value),
    );
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: DropdownButtonFormField<MeshEdgeCategory>(
          key: const Key('mesh-edges-category'),
          initialValue: category,
          decoration: const InputDecoration(labelText: 'Edge category'),
          items: [
            for (final c in MeshEdgeCategory.values)
              DropdownMenuItem(value: c, child: Text(c.label)),
          ],
          onChanged: (value) {
            if (value != null) control.selectEdgeCategory(value);
          },
        ),
      ),
      SwitchListTile(
        key: const Key('mesh-edges-category-enabled'),
        dense: true,
        title: Text('${category.label} edges'),
        value: style.enabled,
        onChanged: (value) => update(style.copyWith(enabled: value)),
      ),
      _slider(
        'Edge thickness',
        '${style.width.toStringAsFixed(2)} px',
        Slider(
          key: const Key('mesh-edges-width'),
          value: style.width,
          min: .25,
          max: 4,
          divisions: 15,
          onChanged: (value) => update(style.copyWith(width: value)),
        ),
      ),
      ListTile(
        key: const Key('mesh-edges-color'),
        dense: true,
        title: const Text('Edge color'),
        trailing: Container(
          width: 24,
          height: 24,
          decoration: BoxDecoration(
            color: style.color,
            border: Border.all(color: Colors.white38),
            borderRadius: BorderRadius.circular(4),
          ),
        ),
        onTap: () => showStrokeColorPicker(
          context,
          style.color,
          (color) => update(
            control.meshEdges.category(category).copyWith(color: color),
          ),
          title: 'Edge color',
        ),
      ),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: DropdownButtonFormField<LinePattern>(
          key: ValueKey('mesh-edges-pattern-${category.name}'),
          initialValue: style.pattern,
          decoration: const InputDecoration(labelText: 'Line style'),
          items: [
            for (final p in LinePattern.values)
              DropdownMenuItem(value: p, child: Text(p.label)),
          ],
          onChanged: (value) {
            if (value != null) update(style.copyWith(pattern: value));
          },
        ),
      ),
    ];
  }

  Widget _retroControls(SceneRendererController control) {
    final r = control.retro, enabled = control.active == SceneBackend.gpu;
    Widget toggle(
      String id,
      String title,
      bool value,
      ValueChanged<bool> change,
    ) => SwitchListTile(
      key: Key('retro-$id'),
      dense: true,
      title: Text(title),
      value: value,
      onChanged: enabled ? change : null,
    );
    Widget choice(
      String id,
      String title,
      int value,
      List<int> values,
      ValueChanged<int> change,
    ) => Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Expanded(child: Text(title)),
          _choice<int>(
            key: Key('retro-$id'),
            value: value,
            values: values,
            label: (v) => '$v',
            onChanged: enabled ? change : null,
          ),
        ],
      ),
    );
    Widget strength(
      String id,
      double value,
      double max,
      ValueChanged<double> change,
    ) => _slider(
      'Strength',
      value.toStringAsFixed(2),
      Slider(
        key: Key('retro-$id'),
        value: value,
        max: max,
        divisions: (max * 20).round(),
        onChanged: enabled ? change : null,
      ),
    );
    return _list([
      Wrap(
        children: [
          TextButton(
            key: const Key('retro-preset'),
            onPressed: enabled ? control.applyRetroPreset : null,
            child: const Text('Retro preset'),
          ),
          TextButton(
            key: const Key('retro-reset'),
            onPressed: enabled ? control.resetRetro : null,
            child: const Text('Reset'),
          ),
        ],
      ),
      toggle(
        'pixelation',
        'Pixelation',
        r.pixelation,
        (v) => control.updateRetro(r.copyWith(pixelation: v)),
      ),
      if (r.pixelation)
        choice('pixel-size', 'Pixel size', r.pixelSize, [
          2,
          3,
          4,
          6,
        ], (v) => control.updateRetro(r.copyWith(pixelSize: v))),
      toggle(
        'smoothing',
        'Edge smoothing',
        r.smoothing,
        (v) => control.updateRetro(r.copyWith(smoothing: v)),
      ),
      toggle(
        'textures',
        'Coarse textures',
        r.coarseTextures,
        (v) => control.updateRetro(r.copyWith(coarseTextures: v)),
      ),
      if (r.coarseTextures)
        choice('texel-step', 'Texel step', r.texelStep, [
          1,
          2,
          4,
          8,
        ], (v) => control.updateRetro(r.copyWith(texelStep: v))),
      toggle(
        'colors',
        'Reduced colors',
        r.reducedColors,
        (v) => control.updateRetro(r.copyWith(reducedColors: v)),
      ),
      if (r.reducedColors)
        choice('color-bits', 'Bits per channel', r.colorBits, [
          4,
          5,
          6,
        ], (v) => control.updateRetro(r.copyWith(colorBits: v))),
      toggle(
        'dither',
        'Dithering',
        r.dithering,
        (v) => control.updateRetro(r.copyWith(dithering: v)),
      ),
      if (r.dithering)
        strength(
          'dither-strength',
          r.ditherStrength,
          1,
          (v) => control.updateRetro(r.copyWith(ditherStrength: v)),
        ),
      toggle(
        'vertices',
        'Vertex snapping',
        r.vertexSnapping,
        (v) => control.updateRetro(r.copyWith(vertexSnapping: v)),
      ),
      if (r.vertexSnapping)
        strength(
          'snap-strength',
          r.snapStrength,
          1,
          (v) => control.updateRetro(r.copyWith(snapStrength: v)),
        ),
      toggle(
        'wobble',
        'Texture wobble',
        r.textureWobble,
        (v) => control.updateRetro(r.copyWith(textureWobble: v)),
      ),
      if (r.textureWobble)
        strength(
          'wobble-strength',
          r.wobbleStrength,
          2,
          (v) => control.updateRetro(r.copyWith(wobbleStrength: v)),
        ),
    ]);
  }

  List<Widget> _blobControls(SceneRendererController control) {
    final b = control.blobShadows;
    Widget slider(
      String name,
      String value,
      double current,
      double min,
      double max,
      ValueChanged<double> change,
    ) => _slider(
      name,
      value,
      Slider(
        key: Key('blob-${name.toLowerCase()}'),
        value: current,
        min: min,
        max: max,
        onChanged: b.enabled ? change : null,
      ),
    );
    return [
      SwitchListTile(
        key: const Key('blob-shadows'),
        dense: true,
        title: const Text('Blob shadows'),
        value: b.enabled,
        onChanged: (v) => control.updateBlobShadows(b.copyWith(enabled: v)),
      ),
      slider(
        'Blur',
        '${(b.blur * 100).round()}%',
        b.blur,
        0,
        1,
        (v) => control.updateBlobShadows(b.copyWith(blur: v)),
      ),
      slider(
        'Direction',
        '${b.direction.round()}°',
        b.direction,
        -180,
        180,
        (v) => control.updateBlobShadows(b.copyWith(direction: v)),
      ),
      slider(
        'Offset',
        '${b.offset.toStringAsFixed(2)} u',
        b.offset,
        0,
        1,
        (v) => control.updateBlobShadows(b.copyWith(offset: v)),
      ),
      slider(
        'Size',
        '${b.size.toStringAsFixed(2)}×',
        b.size,
        .5,
        3,
        (v) => control.updateBlobShadows(b.copyWith(size: v)),
      ),
      const Divider(),
    ];
  }

  // DropdownButton pushes a Navigator route underneath this panel's custom
  // OverlayEntry. Anchored menus paint above their owning entry instead.
  Widget _choice<T>({
    required Key key,
    required T value,
    required List<T> values,
    required String Function(T) label,
    required ValueChanged<T>? onChanged,
  }) => MenuAnchor(
    useRootOverlay: true,
    consumeOutsideTap: true,
    menuChildren: [
      for (final option in values)
        MenuItemButton(
          onPressed: onChanged == null ? null : () => onChanged(option),
          child: Text(label(option)),
        ),
    ],
    builder: (context, menu, _) => TextButton(
      key: key,
      onPressed: onChanged == null
          ? null
          : () => menu.isOpen ? menu.close() : menu.open(),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [Text(label(value)), const Icon(Icons.arrow_drop_down)],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Material(
    elevation: 8,
    color: Theme.of(context).colorScheme.surface,
    borderRadius: BorderRadius.circular(12),
    clipBehavior: Clip.antiAlias,
    child: RepaintBoundary(
      child: LayoutBuilder(
        builder: (context, constraints) => FittedBox(
          fit: BoxFit.fill,
          child: SizedBox(
            width: constraints.maxWidth / .75,
            height: constraints.maxHeight / .75,
            child: DefaultTabController(
              length:
                  (renderer == null ? 5 : 8) + (craftSettings == null ? 0 : 1),
              child: Column(
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('Devtools'),
                        ),
                      ),
                      DevSettingsSaveButton(
                        onSave:
                            onSaveSettings ??
                            () async {
                              final snapshot = RoomDevSettings.capture(
                                world,
                                renderer,
                              );
                              final store = await RoomDevSettingsStore.open();
                              await store.save(snapshot);
                            },
                      ),
                      IconButton(
                        tooltip: 'Close devtools',
                        onPressed: onClose,
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  TabBar(
                    isScrollable: true,
                    tabAlignment: TabAlignment.start,
                    labelPadding: const EdgeInsets.symmetric(horizontal: 6),
                    labelStyle: const TextStyle(fontSize: 14),
                    tabs: [
                      const Tab(text: 'World'),
                      if (renderer != null) ...[
                        const Tab(text: 'Lighting'),
                        const Tab(text: 'Retro'),
                        const Tab(text: 'Renderer'),
                      ],
                      const Tab(text: 'Inventory'),
                      if (craftSettings != null) const Tab(text: 'Crafting'),
                      const Tab(text: 'Content'),
                      const Tab(text: 'UI theme'),
                      const Tab(text: 'Saved worlds'),
                    ],
                  ),
                  Expanded(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([world, ?renderer]),
                      builder: (context, _) => TabBarView(
                        children: [
                          _list([
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                              ),
                              child: Row(
                                children: [
                                  if (onLoadDemo != null)
                                    MenuAnchor(
                                      useRootOverlay: true,
                                      consumeOutsideTap: true,
                                      menuChildren: [
                                        for (final option in RoomDemo.values)
                                          MenuItemButton(
                                            key: Key(
                                              'load-demo-${option.name}',
                                            ),
                                            onPressed: () =>
                                                onLoadDemo!(option),
                                            child: Text(option.label),
                                          ),
                                      ],
                                      builder: (context, menu, _) =>
                                          TextButton.icon(
                                            key: const Key('load-demo'),
                                            onPressed: () => menu.isOpen
                                                ? menu.close()
                                                : menu.open(),
                                            icon: const Icon(
                                              Icons.arrow_drop_down,
                                            ),
                                            label: const Text('Load demo'),
                                          ),
                                    ),
                                  const Spacer(),
                                  const Text('God mode'),
                                  Switch.adaptive(
                                    key: const Key('god-mode'),
                                    value: world.godMode,
                                    onChanged: world.setGodMode,
                                  ),
                                ],
                              ),
                            ),
                            if (demo != null) _stat('Demo', demo!.label),
                            if (onReturnToWorld != null)
                              TextButton.icon(
                                key: const Key('return-to-world'),
                                onPressed: onReturnToWorld,
                                icon: const Icon(Icons.arrow_back, size: 18),
                                label: const Text('Return to world'),
                              ),
                            Align(
                              alignment: Alignment.centerLeft,
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                ),
                                child: TextButton.icon(
                                  key: const Key('clear-world'),
                                  onPressed: onClear,
                                  icon: const Icon(
                                    Icons.delete_outline,
                                    size: 18,
                                  ),
                                  label: const Text('Clear world'),
                                ),
                              ),
                            ),
                            ValueListenableBuilder<bool>(
                              valueListenable: world.wallAlignment,
                              builder: (context, value, _) => SwitchListTile(
                                key: const Key('wall-alignment'),
                                dense: true,
                                title: const Text('Wall alignment'),
                                value: value,
                                onChanged: (v) => world.wallAlignment.value = v,
                              ),
                            ),
                            ValueListenableBuilder<double>(
                              valueListenable: world.roomSnapTolerance,
                              builder: (context, value, _) => _slider(
                                'Volume snap distance',
                                '${value.toStringAsFixed(2)} u',
                                Slider(
                                  key: const Key('volume-snap-distance'),
                                  value: value,
                                  min: .25,
                                  max: 3,
                                  divisions: 55,
                                  label: '${value.toStringAsFixed(2)} u',
                                  onChanged: (v) =>
                                      world.roomSnapTolerance.value = v,
                                ),
                              ),
                            ),
                            ValueListenableBuilder<bool>(
                              valueListenable: world.showFriendWaypoints,
                              builder: (context, value, _) => SwitchListTile(
                                key: const Key('show-friend-waypoints'),
                                dense: true,
                                title: const Text('Friend waypoints'),
                                value: value,
                                onChanged: (v) =>
                                    world.showFriendWaypoints.value = v,
                              ),
                            ),
                            ValueListenableBuilder<bool>(
                              valueListenable: world.fadeNearbyObjects,
                              builder: (context, value, _) => SwitchListTile(
                                key: const Key('fade-nearby-objects'),
                                dense: true,
                                title: const Text('Fade nearby objects'),
                                value: value,
                                onChanged: (v) =>
                                    world.fadeNearbyObjects.value = v,
                              ),
                            ),
                            for (final setting in [
                              (
                                world.focusBackgroundOpacity,
                                'Focus background opacity',
                                'focus-background-opacity',
                              ),
                              (
                                world.focusBackgroundSaturation,
                                'Focus background saturation',
                                'focus-background-saturation',
                              ),
                            ])
                              ValueListenableBuilder<double>(
                                valueListenable: setting.$1,
                                builder: (context, value, _) => _slider(
                                  setting.$2,
                                  '${(value * 100).round()}%',
                                  Slider(
                                    key: Key(setting.$3),
                                    value: value,
                                    min: 0,
                                    max: 1,
                                    divisions: 100,
                                    onChanged: (v) => setting.$1.value = v,
                                  ),
                                ),
                              ),
                            ValueListenableBuilder<double>(
                              valueListenable: world.shakeTravelFraction,
                              builder: (context, value, _) => _slider(
                                'Shake travel',
                                '${(value * 100).round()}% width',
                                Slider(
                                  key: const Key('shake-travel'),
                                  value: value,
                                  min: .05,
                                  max: .5,
                                  divisions: 45,
                                  onChanged: (v) =>
                                      world.shakeTravelFraction.value = v,
                                ),
                              ),
                            ),
                            ValueListenableBuilder<int>(
                              valueListenable: world.shakeDurationMs,
                              builder: (context, value, _) => _slider(
                                'Shake duration',
                                '$value ms',
                                Slider(
                                  key: const Key('shake-duration'),
                                  value: value.toDouble(),
                                  min: 250,
                                  max: 1500,
                                  divisions: 25,
                                  onChanged: (v) =>
                                      world.shakeDurationMs.value = v.round(),
                                ),
                              ),
                            ),
                            ValueListenableBuilder<bool>(
                              valueListenable: world.showRoomColors,
                              builder: (context, value, _) => SwitchListTile(
                                key: const Key('room-colors'),
                                dense: true,
                                title: const Text('Room colors'),
                                value: value,
                                onChanged: (v) =>
                                    world.showRoomColors.value = v,
                              ),
                            ),
                            ValueListenableBuilder<bool>(
                              valueListenable: world.showAssignmentIcons,
                              builder: (context, value, _) => SwitchListTile(
                                key: const Key('room-occupant-icons'),
                                dense: true,
                                title: const Text('Occupant dots'),
                                value: value,
                                onChanged: (v) =>
                                    world.showAssignmentIcons.value = v,
                              ),
                            ),
                            ValueListenableBuilder<double>(
                              valueListenable: world.assignmentIconSize,
                              builder: (context, value, _) => _slider(
                                'Occupant dot size',
                                '${value.round()} px',
                                Slider(
                                  key: const Key('room-occupant-icon-size'),
                                  value: value,
                                  min: 6,
                                  max: 20,
                                  divisions: 14,
                                  onChanged: (v) =>
                                      world.assignmentIconSize.value = v,
                                ),
                              ),
                            ),
                            ValueListenableBuilder<bool>(
                              valueListenable: world.showGraph,
                              builder: (context, value, _) => SwitchListTile(
                                key: const Key('room-graph-display'),
                                dense: true,
                                title: const Text('Graph display'),
                                value: value,
                                onChanged: (v) => world.showGraph.value = v,
                              ),
                            ),
                            ListenableBuilder(
                              listenable: world.cutEffects,
                              builder: (context, _) => Column(
                                children: [
                                  Padding(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                    ),
                                    child: Row(
                                      children: [
                                        const Expanded(
                                          child: Text('Cut animation'),
                                        ),
                                        _choice<CutEffectStyle>(
                                          key: const Key('cut-animation-style'),
                                          value: world.cutEffects.style,
                                          values: CutEffectStyle.values,
                                          label: (style) => style.label,
                                          onChanged: (style) =>
                                              world.cutEffects.style = style,
                                        ),
                                      ],
                                    ),
                                  ),
                                  for (final style in CutEffectStyle.values)
                                    _slider(
                                      '${style.label} duration',
                                      '${world.cutEffects.durationMs(style)} ms',
                                      Slider(
                                        key: Key('cut-duration-${style.name}'),
                                        value: world.cutEffects
                                            .durationMs(style)
                                            .toDouble(),
                                        max: 1000,
                                        divisions: 40,
                                        onChanged: (value) =>
                                            world.cutEffects.setDurationMs(
                                              style,
                                              value.round(),
                                            ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            _stat('Level', '${world.level}'),
                            _stat('Volumes', '${world.volumes.length}'),
                            _stat('Rooms', '${world.roomGraph.rooms.length}'),
                            _stat(
                              'Nearby links',
                              '${world.objectGraph.proximity.length}',
                            ),
                            _stat('Connections', '${world.adjacency.length}'),
                            for (final setting in [
                              (
                                'Paper neighbor angle',
                                world.paperFlowAngle,
                                2.0,
                                85.0,
                              ),
                              (
                                'Paper fan range',
                                world.paperFlowRange,
                                1.0,
                                5.0,
                              ),
                            ])
                              ValueListenableBuilder<double>(
                                valueListenable: setting.$2,
                                builder: (context, value, _) => _slider(
                                  setting.$1,
                                  value.toStringAsFixed(1),
                                  Slider(
                                    key: ValueKey(setting.$1),
                                    value: value,
                                    min: setting.$3,
                                    max: setting.$4,
                                    onChanged: (v) => setting.$2.value = v,
                                  ),
                                ),
                              ),
                            ValueListenableBuilder<bool>(
                              valueListenable: world.showTraversal,
                              builder: (context, value, _) => SwitchListTile(
                                key: const Key('occupancy-debug-toggle'),
                                dense: true,
                                title: const Text('Friend traversal'),
                                value: value,
                                onChanged: (v) => world.showTraversal.value = v,
                              ),
                            ),
                            for (final setting in [
                              ('Hop rise', world.hopRise, 1.0),
                              ('Hop drop', world.hopDrop, 2.0),
                              ('Hop gap', world.hopGap, 1.0),
                            ])
                              ValueListenableBuilder<double>(
                                valueListenable: setting.$2,
                                builder: (context, value, _) => _slider(
                                  setting.$1,
                                  '${value.toStringAsFixed(2)} u',
                                  Slider(
                                    value: value,
                                    min: .05,
                                    max: setting.$3,
                                    divisions: (setting.$3 * 20 - 1).round(),
                                    onChanged: (v) => setting.$2.value = v,
                                  ),
                                ),
                              ),
                            ValueListenableBuilder<int>(
                              valueListenable: world.happyHopThreshold,
                              builder: (context, value, _) => _slider(
                                'Happy hopping',
                                '$value',
                                Slider(
                                  value: value.toDouble(),
                                  min: 0,
                                  max: 100,
                                  divisions: 100,
                                  onChanged: (v) =>
                                      world.happyHopThreshold.value = v.round(),
                                ),
                              ),
                            ),
                          ]),
                          if (renderer case final control?) ...[
                            _list([
                              ..._blobControls(control),
                              SwitchListTile(
                                dense: true,
                                key: const Key('room-shadows'),
                                title: const Text('Sun shadows'),
                                value: control.shadows,
                                onChanged: control.active == SceneBackend.gpu
                                    ? control.setShadows
                                    : null,
                              ),
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Row(
                                  children: [
                                    const Expanded(
                                      child: Text('Shadow resolution'),
                                    ),
                                    _choice<int>(
                                      key: const Key('shadow-resolution'),
                                      value: control.shadowResolution,
                                      values: SceneRendererController
                                          .shadowResolutions,
                                      label: (size) => '$size',
                                      onChanged:
                                          control.active == SceneBackend.gpu
                                          ? control.setShadowResolution
                                          : null,
                                    ),
                                  ],
                                ),
                              ),
                              for (var axis = 0; axis < 3; axis++)
                                _slider(
                                  'Sun ${['X', 'Y', 'Z'][axis]}',
                                  '${control.sunAngle(axis).round()}°',
                                  Slider(
                                    key: Key('sun-rotation-$axis'),
                                    value: control.sunAngle(axis),
                                    min: -180,
                                    max: 180,
                                    divisions: 360,
                                    label: '${control.sunAngle(axis).round()}°',
                                    onChanged:
                                        control.active == SceneBackend.gpu
                                        ? (v) => control.setSunAngle(axis, v)
                                        : null,
                                  ),
                                ),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: control.active == SceneBackend.gpu
                                      ? control.resetSun
                                      : null,
                                  icon: const Icon(Icons.restart_alt, size: 18),
                                  label: const Text('Reset sun'),
                                ),
                              ),
                            ]),
                            _retroControls(control),
                            _list([
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                ),
                                child: Row(
                                  children: [
                                    const Expanded(child: Text('Renderer')),
                                    _choice<SceneBackend>(
                                      key: const Key('renderer-backend'),
                                      value: control.requested,
                                      values: SceneBackend.values,
                                      label: (mode) => mode.name,
                                      onChanged: control.select,
                                    ),
                                  ],
                                ),
                              ),
                              _stat('Active', control.active.name),
                              SwitchListTile(
                                key: const Key('mesh-edges-enabled'),
                                dense: true,
                                title: const Text('Mesh edges'),
                                value: control.meshEdges.enabled,
                                onChanged: (value) => control.updateMeshEdges(
                                  control.meshEdges.copyWith(enabled: value),
                                ),
                              ),
                              ..._edgeControls(context, control),
                              if (control.failure != null)
                                Padding(
                                  padding: const EdgeInsets.all(12),
                                  child: Text(control.failure!),
                                ),
                              if (control.active == SceneBackend.gpu)
                                ValueListenableBuilder<GpuRenderStats>(
                                  valueListenable: control.stats,
                                  builder: (context, stats, _) => Column(
                                    children: [
                                      _stat(
                                        'Meshes / triangles',
                                        '${stats.nodes} / ${stats.triangles}',
                                      ),
                                      _stat(
                                        'Geometry / atlas uploads',
                                        '${stats.geometryUploads} / ${stats.textureUploads}',
                                      ),
                                      _stat('World draws', '${stats.draws}'),
                                      _stat(
                                        'Guide draws',
                                        '${stats.guideDraws}',
                                      ),
                                      _stat(
                                        'Render pixels',
                                        '${stats.renderWidth} × ${stats.renderHeight}',
                                      ),
                                      _stat(
                                        'CPU encode',
                                        '${stats.encodeMs.toStringAsFixed(2)} ms',
                                      ),
                                      _stat(
                                        'CPU sync',
                                        '${stats.syncMs.toStringAsFixed(2)} ms',
                                      ),
                                      _stat(
                                        'Resolution',
                                        '${(stats.renderScale * 100).round()}%',
                                      ),
                                    ],
                                  ),
                                ),
                              ValueListenableBuilder<FrameTimingSnapshot>(
                                valueListenable: control.frameTimings,
                                builder: (context, timing, _) => Column(
                                  children: [
                                    _stat(
                                      'UI / raster',
                                      timing.hasData
                                          ? '${timing.uiMs.toStringAsFixed(2)} / ${timing.rasterMs.toStringAsFixed(2)} ms'
                                          : '—',
                                    ),
                                    _stat(
                                      'Frames over budget',
                                      '${timing.jankCount} / ${timing.sampleCount}',
                                    ),
                                  ],
                                ),
                              ),
                            ]),
                          ],
                          _list([
                            for (final item in RoomItem.buildable)
                              ListTile(
                                dense: true,
                                leading: Icon(item.icon, size: 20),
                                title: Text(item.label),
                                trailing: Text(
                                  '${world.stock[item]} / ${world.preset[item]}',
                                ),
                              ),
                          ]),
                          ?craftSettings,
                          const ContentAuthoringPreview(),
                          RoomUiThemeControls(theme: world.uiTheme),
                          savedWorlds ?? const SizedBox.shrink(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
