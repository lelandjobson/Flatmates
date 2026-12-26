import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../room_builder/controller.dart';
import '../room_builder/presentation.dart' show roomAccent;

class FinanceTools extends StatefulWidget {
  const FinanceTools({
    super.key,
    required this.world,
    this.selectedId,
    this.onSelected,
  });
  final RoomBuilderController world;
  final String? selectedId;
  final ValueChanged<String?>? onSelected;
  @override
  State<FinanceTools> createState() => _FinanceToolsState();
}

class _FinanceToolsState extends State<FinanceTools> {
  String? selected;
  @override
  void initState() {
    super.initState();
    selected = widget.selectedId;
  }

  @override
  void didUpdateWidget(FinanceTools old) {
    super.didUpdateWidget(old);
    if (widget.selectedId != old.selectedId) selected = widget.selectedId;
  }

  @override
  Widget build(BuildContext context) {
    final world = widget.world, e = world.paper!;
    final locations = <String, String>{
      for (final r in world.roomGraph.rooms.values)
        r.id: 'Room ${world.roomGraph.rooms.keys.toList().indexOf(r.id) + 1}',
      for (final entity in world.entities.values.where((e) => !e.item.isRoom))
        entity.id: entity.item.label,
    };
    if (!locations.containsKey(selected)) selected = locations.keys.firstOrNull;
    final reportDay = world.phase == DayPhase.morning
        ? math.max(1, world.day - 1)
        : world.day;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.toll, color: roomAccent),
            const SizedBox(width: 6),
            Text(
              '${e.coins}',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(width: 20),
            Text(
              'Day $reportDay · ${e.revenue.entries.where((r) => r.key.startsWith('$reportDay/')).fold(0, (n, r) => n + r.value)}',
            ),
          ],
        ),
        if (selected != null)
          Row(
            children: [
              Expanded(
                child: DropdownButton<String>(
                  isExpanded: true,
                  value: selected,
                  items: [
                    for (final l in locations.entries)
                      DropdownMenuItem(
                        value: l.key,
                        child: Text(l.value, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    setState(() => selected = v);
                    widget.onSelected?.call(v);
                  },
                ),
              ),
              const Icon(Icons.toll, size: 18),
              Text('${e.rents[selected] ?? 0}'),
              Expanded(
                child: Slider(
                  value: (e.rents[selected] ?? 0).toDouble(),
                  min: 0,
                  max: 20,
                  divisions: 20,
                  onChanged: (v) => world.setRent(selected!, v.round()),
                ),
              ),
            ],
          ),
        if (selected != null)
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.trending_up, size: 16, color: Color(0xff77b58c)),
              const SizedBox(width: 4),
              Text('${e.revenue['$reportDay/$selected'] ?? 0}'),
              const SizedBox(width: 16),
              const Icon(Icons.note_outlined, size: 16),
              const SizedBox(width: 4),
              Text('−${e.materialCosts['$reportDay/$selected'] ?? 0}'),
              const SizedBox(width: 16),
              const Icon(Icons.toll, size: 16),
              const SizedBox(width: 4),
              Text(
                '${(e.revenue['$reportDay/$selected'] ?? 0) - (e.materialCosts['$reportDay/$selected'] ?? 0)}',
              ),
            ],
          ),
        if (world.friends.values.any((f) => f.departedDay != null))
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final f in world.friends.values.where(
                  (f) => f.departedDay != null,
                ))
                  TextButton.icon(
                    icon: Text(f.emoji),
                    label: const Icon(Icons.person_add_alt_1),
                    onPressed:
                        world.day > (f.departedDay! + 1) &&
                            selected?.startsWith('room-') == true
                        ? () {
                            final issue = world.inviteFriend(f.id, selected!);
                            if (issue != null) {
                              ScaffoldMessenger.of(
                                context,
                              ).showSnackBar(SnackBar(content: Text(issue)));
                            }
                          }
                        : null,
                  ),
              ],
            ),
          ),
      ],
    );
  }
}
