import 'package:flutter/material.dart';
import 'model.dart';
import '../ui/game/workspace_tab_icon.dart';

const _areaPalette = [
  Color(0xff34445b),
  Color(0xff4b3b57),
  Color(0xff3b5045),
  Color(0xff554739),
  Color(0xff345356),
  Color(0xff573f49),
];

Color craftAreaColor(String designator) {
  // Designators preserve creation order across removals and saved worlds.
  // P is personal; furniture lettering skips it before continuing through AA.
  var ordinal = 0;
  if (designator != 'P') {
    for (final letter in designator.codeUnits) {
      ordinal = ordinal * 26 + letter - 64;
    }
    if (ordinal > 16) ordinal--;
  }
  return _areaPalette[ordinal % _areaPalette.length];
}

/// Retains the rail's position while its world/workspace widgets swap places.
class CraftAreaTabScrollState {
  double offset = 0;
  bool _initialized = false;
}

/// A vertical, scrollable index with labels read from bottom to top.
class CraftAreaTabs extends StatefulWidget {
  const CraftAreaTabs({
    super.key,
    required this.spaces,
    required this.selected,
    required this.label,
    required this.onSelected,
    this.rightSide = false,
    this.colorFill = false,
    this.scrollState,
    this.onDismiss,
    this.showSelection = true,
  });

  final List<CraftSpace> spaces;
  final String selected;
  final bool rightSide, colorFill, showSelection;
  final CraftAreaTabScrollState? scrollState;
  final String Function(CraftSpace) label;
  final ValueChanged<String> onSelected;
  final VoidCallback? onDismiss;

  @override
  State<CraftAreaTabs> createState() => _CraftAreaTabsState();
}

class _CraftAreaTabsState extends State<CraftAreaTabs> {
  late final scroll = ScrollController(
    initialScrollOffset: widget.scrollState?.offset ?? 0,
    keepScrollOffset: widget.scrollState == null,
  )..addListener(rememberScroll);
  final keys = <String, GlobalKey>{};

  void rememberScroll() {
    if (widget.scrollState case final state?) state.offset = scroll.offset;
  }

  @override
  void initState() {
    super.initState();
    final position = widget.scrollState;
    if (position == null || !position._initialized) {
      if (position != null) position._initialized = true;
      revealSelection();
    }
  }

  @override
  void didUpdateWidget(CraftAreaTabs oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selected != widget.selected) revealSelection();
  }

  void revealSelection() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final target = keys[widget.selected]?.currentContext;
      if (target != null) {
        // Reveal a newly selected tab only if it is outside the rail. Keeping
        // an already-visible tab in place avoids a jump when opening/closing.
        Scrollable.ensureVisible(
          target,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart,
        );
        Scrollable.ensureVisible(
          target,
          alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd,
        );
      }
    });
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final radius = BorderRadius.horizontal(
      left: widget.rightSide ? const Radius.circular(10) : Radius.zero,
      right: widget.rightSide ? Radius.zero : const Radius.circular(10),
    );
    return Align(
      alignment: Alignment.topLeft,
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(scrollbars: false),
        child: SingleChildScrollView(
          key: const Key('craft-area-tabs'),
          controller: scroll,
          child: Column(
            children: [
              for (final space in widget.spaces)
                Builder(
                  key: keys.putIfAbsent(space.id, GlobalKey.new),
                  builder: (context) {
                    final active =
                        widget.showSelection && space.id == widget.selected;
                    void activate() {
                      if (active && widget.onDismiss != null) {
                        widget.onDismiss!();
                      } else {
                        widget.onSelected(space.id);
                      }
                    }

                    final accent = craftAreaColor(space.designator);
                    final label = widget.label(space);
                    return Padding(
                      padding: EdgeInsets.only(
                        bottom: space.automated ? 6 : 18,
                      ),
                      child: Semantics(
                        selected: active,
                        button: true,
                        onTap: activate,
                        label: active && widget.onDismiss != null
                            ? 'Close crafting'
                            : space.automated
                            ? label
                            : 'Personal crafting',
                        excludeSemantics: true,
                        child: Tooltip(
                          message: label,
                          child: AnimatedContainer(
                            duration: duration,
                            width: 48,
                            height: 64,
                            decoration: BoxDecoration(
                              color: !space.automated
                                  ? accent
                                  : active
                                  ? Colors.white
                                  : widget.colorFill
                                  ? accent
                                  : const Color(0xff23232e),
                              borderRadius: radius,
                            ),
                            foregroundDecoration: BoxDecoration(
                              borderRadius: radius,
                              border: !space.automated && active
                                  ? Border.all(color: Colors.white54)
                                  : null,
                            ),
                            child: Material(
                              color: Colors.transparent,
                              child: InkWell(
                                key: ValueKey('craft-area-tab-${space.id}'),
                                borderRadius: radius,
                                onTap: activate,
                                child: Row(
                                  textDirection: widget.rightSide
                                      ? TextDirection.rtl
                                      : TextDirection.ltr,
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    SizedBox(
                                      width: space.automated ? 7 : 0,
                                      child: ColoredBox(color: accent),
                                    ),
                                    Expanded(
                                      child: Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: !space.automated
                                            ? const Center(
                                                child: WorkspaceTabIcon(
                                                  symbol: WorkspaceTabSymbol
                                                      .crafting,
                                                ),
                                              )
                                            : RotatedBox(
                                                quarterTurns: 3,
                                                child: Center(
                                                  child:
                                                      AnimatedDefaultTextStyle(
                                                        duration: duration,
                                                        style: TextStyle(
                                                          fontFamily: 'Roboto',
                                                          color: active
                                                              ? Colors.black
                                                              : Colors.white,
                                                          fontSize: active
                                                              ? 16
                                                              : 13,
                                                          fontWeight: active
                                                              ? FontWeight.w700
                                                              : FontWeight.w500,
                                                          letterSpacing: .6,
                                                        ),
                                                        child: Text(
                                                          space.designator,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                        ),
                                                      ),
                                                ),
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
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}
