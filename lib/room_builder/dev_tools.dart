import '../debug/frame_timing_stats.dart';
import '../rendering/gpu/renderer_controller.dart';
import 'package:flutter/material.dart';
import 'controller.dart';
import 'model.dart';

/// Shares Protoplane's 75% control scale, material shell and scrollable tabs.
class RoomBuilderDevTools extends StatelessWidget {
  const RoomBuilderDevTools({
    super.key,
    required this.world,
    this.renderer,
    required this.onClose,
    required this.onClear,
  });
  final RoomBuilderController world;
  final SceneRendererController? renderer;
  final VoidCallback onClose, onClear;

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
              length: renderer == null ? 2 : 4,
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
                        const Tab(text: 'Renderer'),
                      ],
                      const Tab(text: 'Inventory'),
                    ],
                  ),
                  Expanded(
                    child: ListenableBuilder(
                      listenable: Listenable.merge([world, ?renderer]),
                      builder: (context, _) => TabBarView(
                        children: [
                          _list([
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
                            _stat('Level', '${world.level}'),
                            _stat('Rooms', '${world.rooms.length}'),
                            _stat('Connections', '${world.adjacency.length}'),
                          ]),
                          if (renderer case final control?) ...[
                            _list([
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
                                      _stat('Draws', '${stats.draws}'),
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
                            for (final item in RoomItem.values)
                              ListTile(
                                dense: true,
                                leading: Icon(item.icon, size: 20),
                                title: Text(item.label),
                                trailing: Text(
                                  '${world.stock[item]} / ${world.preset[item]}',
                                ),
                              ),
                          ]),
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
