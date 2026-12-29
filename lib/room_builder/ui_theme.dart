import 'package:flutter/material.dart';
import '../protoplane/stroke_color_picker.dart';
import '../ui/game/floating_game_content.dart';

enum RoomPanelKind {
  toolbar('Toolbar'),
  menu('Shop & dialogs'),
  build('Build menu'),
  edit('Edit menu'),
  properties('Properties menu'),
  work('Crafting menu'),
  inventory('Inventory menu'),
  finances('Statistics menu'),
  status('Status capsules'),
  card('Floating cards'),
  actions('3D action buttons');

  const RoomPanelKind(this.label);
  final String label;
  bool get isSubmenu => switch (this) {
    build || edit || properties || work || inventory || finances => true,
    _ => false,
  };
}

@immutable
class RoomPanelStyle {
  const RoomPanelStyle({
    this.color = const Color(0xff223039),
    this.foreground = const Color(0xff18252d),
    this.opacity = .94,
    this.radius = 18,
    this.padding = 10,
    this.bevel = .6,
    this.shadow = .45,
  });
  final Color color, foreground;
  final double opacity, radius, padding, bevel, shadow;
  RoomPanelStyle copyWith({
    Color? color,
    Color? foreground,
    double? opacity,
    double? radius,
    double? padding,
    double? bevel,
    double? shadow,
  }) => RoomPanelStyle(
    color: color ?? this.color,
    foreground: foreground ?? this.foreground,
    opacity: opacity ?? this.opacity,
    radius: radius ?? this.radius,
    padding: padding ?? this.padding,
    bevel: bevel ?? this.bevel,
    shadow: shadow ?? this.shadow,
  );
  Map<String, dynamic> toJson() => {
    'color': color.toARGB32(),
    'foreground': foreground.toARGB32(),
    'opacity': opacity,
    'radius': radius,
    'padding': padding,
    'bevel': bevel,
    'shadow': shadow,
  };
  static RoomPanelStyle decode(dynamic data, RoomPanelStyle fallback) {
    if (data is! Map) return fallback;
    double value(String key, double initial, double max) {
      final n = data[key];
      return n is num && n.isFinite ? n.toDouble().clamp(0, max) : initial;
    }

    return RoomPanelStyle(
      color: data['color'] is int
          ? Color(data['color'] as int)
          : fallback.color,
      foreground: data['foreground'] is int
          ? Color(data['foreground'] as int)
          : fallback.foreground,
      opacity: value('opacity', fallback.opacity, 1),
      radius: value('radius', fallback.radius, 32),
      padding: value('padding', fallback.padding, 16),
      bevel: value('bevel', fallback.bevel, 1),
      shadow: value('shadow', fallback.shadow, 1),
    );
  }
}

/// Visual preferences are saved with a world, separately from construction undo.
class RoomUiTheme extends ChangeNotifier {
  static const defaults = {
    RoomPanelKind.toolbar: RoomPanelStyle(radius: 26, padding: 4),
    RoomPanelKind.menu: RoomPanelStyle(),
    RoomPanelKind.build: RoomPanelStyle(),
    RoomPanelKind.edit: RoomPanelStyle(),
    RoomPanelKind.properties: RoomPanelStyle(),
    RoomPanelKind.work: RoomPanelStyle(),
    RoomPanelKind.inventory: RoomPanelStyle(),
    RoomPanelKind.finances: RoomPanelStyle(),
    RoomPanelKind.status: RoomPanelStyle(radius: 28, padding: 4, opacity: .86),
    RoomPanelKind.card: RoomPanelStyle(radius: 14, padding: 6, opacity: .92),
    RoomPanelKind.actions: RoomPanelStyle(
      color: Color(0xffeee8d9),
      opacity: 1,
      radius: 12,
    ),
  };
  final _styles = Map<RoomPanelKind, RoomPanelStyle>.of(defaults);
  static const defaultHighlightColor = Color(0xffffdb62);
  Color _highlightColor = defaultHighlightColor;
  Color get highlightColor => _highlightColor;
  set highlightColor(Color value) {
    final opaque = value.withValues(alpha: 1);
    if (_highlightColor == opaque) return;
    _highlightColor = opaque;
    notifyListeners();
  }

  bool _showCraftNames = true;
  bool get showCraftNames => _showCraftNames;
  set showCraftNames(bool value) {
    if (_showCraftNames == value) return;
    _showCraftNames = value;
    notifyListeners();
  }

  bool _showXpLowerLimit = false;
  bool get showXpLowerLimit => _showXpLowerLimit;
  set showXpLowerLimit(bool value) {
    if (_showXpLowerLimit == value) return;
    _showXpLowerLimit = value;
    notifyListeners();
  }

  double _coverFlowOpacityStep = .05;
  double get coverFlowOpacityStep => _coverFlowOpacityStep;
  set coverFlowOpacityStep(double value) {
    if (!value.isFinite) return;
    final next = value.clamp(0.0, 1.0);
    if (next == _coverFlowOpacityStep) return;
    _coverFlowOpacityStep = next;
    notifyListeners();
  }

  double _craftingInset = .035;
  double get craftingInset => _craftingInset;
  set craftingInset(double value) {
    if (!value.isFinite) return;
    _craftingInset = value.clamp(.01, .1);
    notifyListeners();
  }

  RoomPanelStyle operator [](RoomPanelKind kind) => _styles[kind]!;
  void update(RoomPanelKind kind, RoomPanelStyle style) {
    _styles[kind] = style;
    notifyListeners();
  }

  void reset(RoomPanelKind kind) => update(kind, defaults[kind]!);
  Map<String, dynamic> toJson() => {
    'highlightColor': highlightColor.toARGB32(),
    'craftingInset': craftingInset,
    'coverFlowOpacityStep': coverFlowOpacityStep,
    'showCraftNames': showCraftNames,
    'showXpLowerLimit': showXpLowerLimit,
    for (final kind in RoomPanelKind.values) kind.name: this[kind].toJson(),
  };
  void restore(dynamic data) {
    _highlightColor = data is Map && data['highlightColor'] is int
        ? Color(data['highlightColor'] as int).withValues(alpha: 1)
        : defaultHighlightColor;
    _showCraftNames = data is Map && data['showCraftNames'] is bool
        ? data['showCraftNames'] as bool
        : true;
    _showXpLowerLimit = data is Map && data['showXpLowerLimit'] is bool
        ? data['showXpLowerLimit'] as bool
        : false;
    final fade = data is Map ? data['coverFlowOpacityStep'] : null;
    _coverFlowOpacityStep = fade is num && fade.isFinite
        ? fade.toDouble().clamp(0.0, 1.0)
        : .05;
    final inset = data is Map ? data['craftingInset'] : null;
    _craftingInset = inset is num && inset.isFinite
        ? inset.toDouble().clamp(.01, .1)
        : .035;
    for (final kind in RoomPanelKind.values) {
      _styles[kind] = RoomPanelStyle.decode(
        data is Map ? data[kind.name] : null,
        defaults[kind]!,
      );
    }
    notifyListeners();
  }
}

class RoomUiPanel extends StatelessWidget {
  const RoomUiPanel({
    super.key,
    required this.theme,
    required this.kind,
    required this.child,
    this.decorated,
  });
  final RoomUiTheme theme;
  final RoomPanelKind kind;
  final Widget child;
  final bool? decorated;
  bool get hasDecoration => decorated ?? !kind.isSubmenu;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: theme,
    builder: (context, _) {
      final s = theme[kind], radius = BorderRadius.circular(theme[kind].radius);
      return DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            if (hasDecoration && s.shadow > 0)
              BoxShadow(
                color: Colors.black.withValues(alpha: s.shadow * .5),
                blurRadius: 20 * s.shadow,
                offset: Offset(0, 6 * s.shadow),
              ),
          ],
        ),
        child: Material(
          color: Colors.transparent,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: radius,
              gradient: !hasDecoration
                  ? null
                  : LinearGradient(
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                      colors: [
                        Color.lerp(
                          s.color,
                          Colors.white,
                          .12 * s.bevel,
                        )!.withValues(alpha: s.opacity),
                        Color.lerp(
                          s.color,
                          Colors.black,
                          .12 * s.bevel,
                        )!.withValues(alpha: s.opacity),
                      ],
                    ),
              border: !hasDecoration
                  ? null
                  : Border.all(
                      color: Colors.white.withValues(alpha: .24 * s.bevel),
                    ),
            ),
            child: Padding(
              padding: EdgeInsets.all(s.padding),
              child: hasDecoration ? child : FloatingGameContent(child: child),
            ),
          ),
        ),
      );
    },
  );
}

class RoomUiThemeControls extends StatefulWidget {
  const RoomUiThemeControls({super.key, required this.theme});
  final RoomUiTheme theme;
  @override
  State<RoomUiThemeControls> createState() => _RoomUiThemeControlsState();
}

class _RoomUiThemeControlsState extends State<RoomUiThemeControls> {
  RoomPanelKind selected = RoomPanelKind.build;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.theme,
    builder: (context, _) {
      final style = widget.theme[selected];
      Widget slider(
        String label,
        String key,
        double value,
        double max,
        RoomPanelStyle Function(double) change,
      ) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Expanded(child: Text(label)),
                Text(
                  max == 1
                      ? '${(value * 100).round()}%'
                      : '${value.round()} px',
                ),
              ],
            ),
          ),
          Slider(
            key: ValueKey('ui-theme-$key'),
            value: value,
            max: max,
            divisions: max == 1 ? 20 : max.round(),
            onChanged: (v) => widget.theme.update(selected, change(v)),
          ),
        ],
      );
      return ListView(
        padding: const EdgeInsets.all(12),
        children: [
          ListTile(
            key: const Key('selection-highlight-color'),
            title: const Text('Selection highlight'),
            trailing: Container(
              width: 24,
              height: 24,
              color: widget.theme.highlightColor,
            ),
            onTap: () => showStrokeColorPicker(
              context,
              widget.theme.highlightColor,
              (color) => widget.theme.highlightColor = color,
              title: 'Selection highlight',
            ),
          ),
          SwitchListTile(
            key: const Key('ui-theme-xp-lower-limit'),
            title: const Text('XP lower-limit label'),
            value: widget.theme.showXpLowerLimit,
            onChanged: (value) => widget.theme.showXpLowerLimit = value,
          ),
          DropdownButtonFormField<RoomPanelKind>(
            key: const Key('ui-theme-group'),
            initialValue: selected,
            decoration: const InputDecoration(labelText: 'Panel'),
            items: [
              for (final kind in RoomPanelKind.values)
                DropdownMenuItem(value: kind, child: Text(kind.label)),
            ],
            onChanged: (v) {
              if (v != null) setState(() => selected = v);
            },
          ),
          const SizedBox(height: 12),
          RoomUiPanel(
            theme: widget.theme,
            kind: selected,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.layers_outlined,
                  color: selected == RoomPanelKind.actions
                      ? style.foreground
                      : null,
                ),
                const SizedBox(width: 8),
                Text(
                  'Preview',
                  style: selected == RoomPanelKind.actions
                      ? TextStyle(color: style.foreground)
                      : null,
                ),
              ],
            ),
          ),
          ListTile(
            title: const Text('Color'),
            trailing: Container(width: 24, height: 24, color: style.color),
            onTap: () => showStrokeColorPicker(
              context,
              style.color,
              (color) => widget.theme.update(
                selected,
                widget.theme[selected].copyWith(color: color),
              ),
              title: 'Panel color',
            ),
          ),
          if (selected == RoomPanelKind.actions)
            ListTile(
              title: const Text('Icon color'),
              trailing: Container(
                width: 24,
                height: 24,
                color: style.foreground,
              ),
              onTap: () => showStrokeColorPicker(
                context,
                style.foreground,
                (color) => widget.theme.update(
                  selected,
                  widget.theme[selected].copyWith(foreground: color),
                ),
                title: 'Icon color',
              ),
            ),
          slider(
            'Opacity',
            'opacity',
            style.opacity,
            1,
            (v) => style.copyWith(opacity: v),
          ),
          slider(
            'Corner radius',
            'radius',
            style.radius,
            32,
            (v) => style.copyWith(radius: v),
          ),
          slider(
            'Padding',
            'padding',
            style.padding,
            16,
            (v) => style.copyWith(padding: v),
          ),
          slider(
            'Bevel',
            'bevel',
            style.bevel,
            1,
            (v) => style.copyWith(bevel: v),
          ),
          slider(
            'Shadow',
            'shadow',
            style.shadow,
            1,
            (v) => style.copyWith(shadow: v),
          ),
          IconButton(
            tooltip: 'Reset panel style',
            onPressed: () => widget.theme.reset(selected),
            icon: const Icon(Icons.restore),
          ),
          ListTile(
            title: const Text('Cover flow fade'),
            trailing: Text(
              '${(widget.theme.coverFlowOpacityStep * 100).round()}%',
            ),
          ),
          Slider(
            key: const Key('ui-theme-cover-flow-fade'),
            value: widget.theme.coverFlowOpacityStep,
            divisions: 20,
            onChanged: (v) => widget.theme.coverFlowOpacityStep = v,
          ),
          ListTile(
            title: const Text('Crafting inset'),
            trailing: Text(
              '${(widget.theme.craftingInset * 100).toStringAsFixed(1)}%',
            ),
          ),
          Slider(
            key: const Key('ui-theme-crafting-inset'),
            value: widget.theme.craftingInset,
            min: .01,
            max: .1,
            divisions: 18,
            onChanged: (v) => widget.theme.craftingInset = v,
          ),
        ],
      );
    },
  );
}
