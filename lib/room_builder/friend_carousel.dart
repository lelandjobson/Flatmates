import 'dart:math' as math;
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../ui/game/friend_portrait.dart';
import 'assignment_theme.dart';
import 'controller.dart';
import 'friend_card.dart';
import 'friends.dart';

const _iconSlot = 52.0;
const _duration = Duration(milliseconds: 240);

/// One live stats card, with cheap neighboring covers and a faster icon rail.
class RoomFriendCarousel extends StatelessWidget {
  const RoomFriendCarousel({
    super.key,
    required this.world,
    required this.selectedId,
    required this.onSelected,
    required this.onAssignment,
    this.onClearAssignment,
    this.theme = const FriendCardTheme(),
  });
  final RoomBuilderController world;
  final String selectedId;
  final ValueChanged<RoomFriend> onSelected;
  final ValueChanged<AssignmentSlot> onAssignment;
  final ValueChanged<AssignmentSlot>? onClearAssignment;
  final FriendCardTheme theme;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: world,
    builder: (context, _) => LayoutBuilder(
      builder: (context, constraints) {
        final friends = world.discoveredFriends;
        if (friends.isEmpty) return const SizedBox.shrink();
        final loop = friends.length * _iconSlot > constraints.maxWidth - 24;
        final fraction = math.min(.86, 584 / constraints.maxWidth);
        return ScrollConfiguration(
          behavior: ScrollConfiguration.of(context).copyWith(
            scrollbars: false,
            dragDevices: {...PointerDeviceKind.values},
          ),
          child: _FriendPages(
            key: ValueKey(
              '${friends.map((f) => f.id).join(',')}/$loop/$fraction',
            ),
            owner: this,
            friends: friends,
            loop: loop,
            fraction: fraction,
          ),
        );
      },
    ),
  );
}

class _FriendPages extends StatefulWidget {
  const _FriendPages({
    super.key,
    required this.owner,
    required this.friends,
    required this.loop,
    required this.fraction,
  });
  final RoomFriendCarousel owner;
  final List<RoomFriend> friends;
  final bool loop;
  final double fraction;
  @override
  State<_FriendPages> createState() => _FriendPagesState();
}

class _FriendPagesState extends State<_FriendPages> {
  late final PageController _pages;
  int get _index => math.max(
    0,
    widget.friends.indexWhere((f) => f.id == widget.owner.selectedId),
  );
  int get _count => widget.friends.length;
  int get _base => widget.loop ? _count * 10000 : 0;
  Duration get _time =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : _duration;
  @override
  void initState() {
    super.initState();
    _pages = PageController(
      initialPage: _base + _index,
      viewportFraction: widget.fraction,
    );
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_FriendPages oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.owner.selectedId != widget.owner.selectedId) _show(_index);
  }

  void _show(int index) {
    if (!_pages.hasClients) return;
    final current = _pages.page ?? (_base + _index).toDouble();
    final target = widget.loop
        ? index + ((current - index) / _count).round() * _count
        : index;
    if (current.round() == target) return;
    // Rail jumps can skip many friends without instantiating intervening stats.
    if ((current - target).abs() > 1.5 || _time == Duration.zero) {
      _pages.jumpToPage(target);
    } else {
      _pages.animateToPage(target, duration: _time, curve: Curves.easeOutCubic);
    }
  }

  void _select(int index) {
    if (widget.friends[index].id != widget.owner.selectedId) {
      widget.owner.onSelected(widget.friends[index]);
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Expanded(
        child: PageView.builder(
          key: const Key('friend-card-pages'),
          controller: _pages,
          itemCount: widget.loop ? null : _count,
          allowImplicitScrolling: false,
          onPageChanged: (page) => _select(page % _count),
          itemBuilder: (context, page) => LayoutBuilder(
            builder: (context, box) {
              final height = math.min(320.0, math.max(0.0, box.maxHeight - 24));
              final friend = widget.friends[page % _count];
              final Widget card;
              if (friend.id == widget.owner.selectedId) {
                card = RoomFriendCard(
                  key: ValueKey('friend-page-${friend.id}'),
                  world: widget.owner.world,
                  friend: friend,
                  compact: true,
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  theme: widget.owner.theme,
                  onAssignment: widget.owner.onAssignment,
                  onClearAssignment: widget.owner.onClearAssignment,
                );
              } else {
                card = GestureDetector(
                  key: ValueKey('friend-preview-${friend.id}'),
                  onTap: () => _select(page % _count),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: DecoratedBox(
                      key: ValueKey('friend-preview-frame-${friend.id}'),
                      decoration: BoxDecoration(
                        color: widget.owner.theme.background,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(
                          color: friend.template.color.withValues(alpha: .4),
                          width: 2,
                        ),
                      ),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          FriendPortrait(
                            friend: friend.template,
                            silhouette: true,
                            showBackground: false,
                            size: 56,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            friend.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: Colors.white70,
                              fontSize: 18,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }
              return AnimatedBuilder(
                animation: _pages,
                child: SizedBox(
                  width: box.maxWidth,
                  height: height,
                  child: card,
                ),
                builder: (context, child) {
                  final position =
                      _pages.hasClients && _pages.position.hasContentDimensions
                      ? _pages.page!
                      : _pages.initialPage.toDouble();
                  final proximity = 1 - (position - page).abs().clamp(0.0, 1.0);
                  // Position owns the tween: reversing a drag immediately reverses
                  // the scale, with no selection-triggered jump or animation lag.
                  return Center(
                    child: Transform.scale(
                      key: ValueKey('friend-card-transform-${friend.id}'),
                      scaleX: .94 + .06 * proximity,
                      scaleY: .90 + .10 * proximity,
                      child: child,
                    ),
                  );
                },
              );
            },
          ),
        ),
      ),
      SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 16),
        child: SizedBox(
          height: 64,
          child: _FriendIconStrip(
            friends: widget.friends,
            selectedId: widget.owner.selectedId,
            loop: widget.loop,
            onSelected: _select,
          ),
        ),
      ),
    ],
  );
}

class _FriendIconStrip extends StatefulWidget {
  const _FriendIconStrip({
    required this.friends,
    required this.selectedId,
    required this.loop,
    required this.onSelected,
  });
  final List<RoomFriend> friends;
  final String selectedId;
  final bool loop;
  final ValueChanged<int> onSelected;
  @override
  State<_FriendIconStrip> createState() => _FriendIconStripState();
}

class _FriendIconStripState extends State<_FriendIconStrip> {
  late final ScrollController _scroll;
  bool _centering = false;
  int _animation = 0;
  int get _count => widget.friends.length;
  int get _index =>
      math.max(0, widget.friends.indexWhere((f) => f.id == widget.selectedId));
  @override
  void initState() {
    super.initState();
    _scroll = ScrollController(
      initialScrollOffset:
          ((widget.loop ? _count * 10000 : 0) + _index) * _iconSlot,
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(_FriendIconStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.selectedId != widget.selectedId) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _center();
      });
    }
  }

  Future<void> _center() async {
    if (!_scroll.hasClients) return;
    final current = _scroll.offset / _iconSlot;
    final target = widget.loop
        ? _index + ((current - _index) / _count).round() * _count
        : _index;
    final token = ++_animation;
    _centering = true;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : _duration;
    if (duration == Duration.zero) {
      _scroll.jumpTo(target * _iconSlot);
    } else {
      await _scroll.animateTo(
        target * _iconSlot,
        duration: duration,
        curve: Curves.easeOutCubic,
      );
    }
    if (mounted && token == _animation) _centering = false;
  }

  bool _notification(ScrollNotification notification) {
    if (notification is ScrollStartNotification &&
        notification.dragDetails != null) {
      _animation++;
      _centering = false;
    }
    if (notification is ScrollEndNotification && !_centering) {
      final slot = (_scroll.offset / _iconSlot).round();
      final index = widget.loop ? slot % _count : slot.clamp(0, _count - 1);
      widget.onSelected(index);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _center();
      });
    }
    return false;
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) => NotificationListener<ScrollNotification>(
      onNotification: _notification,
      child: ListView.builder(
        key: const Key('friend-icon-strip'),
        controller: _scroll,
        scrollDirection: Axis.horizontal,
        physics: const ClampingScrollPhysics(),
        itemExtent: _iconSlot,
        padding: EdgeInsets.symmetric(
          horizontal: math.max(0, (constraints.maxWidth - _iconSlot) / 2),
        ),
        itemCount: widget.loop ? null : _count,
        itemBuilder: (context, slot) {
          final index = slot % _count;
          final friend = widget.friends[index];
          final selected = friend.id == widget.selectedId;
          return Center(
            child: Semantics(
              label: friend.displayName,
              button: true,
              selected: selected,
              child: GestureDetector(
                key: ValueKey('friend-icon-$slot'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  if (index == _index) {
                    _center();
                  } else {
                    widget.onSelected(index);
                  }
                },
                child: SizedBox.square(
                  dimension: _iconSlot,
                  child: Center(
                    child: AnimatedScale(
                      scale: selected ? 1.16 : 1,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : _duration,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: selected ? Colors.white : Colors.transparent,
                            width: 2,
                          ),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(3),
                          child: FriendPortrait(
                            friend: friend.template,
                            silhouette: true,
                            showBackground: false,
                            size: 34,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
}
