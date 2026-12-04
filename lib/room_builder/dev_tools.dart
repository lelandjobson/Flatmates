import 'package:flutter/material.dart';
import 'controller.dart';
import 'model.dart';

/// Uses the same material, header and tab organization as protoplane devtools.
class RoomBuilderDevTools extends StatelessWidget {
  const RoomBuilderDevTools({
    super.key,
    required this.world,
    required this.onClose,
    required this.onClear,
  });
  final RoomBuilderController world;
  final VoidCallback onClose, onClear;
  @override
  Widget build(BuildContext context) => Material(
    elevation: 8,
    color: Theme.of(context).colorScheme.surface,
    borderRadius: BorderRadius.circular(12),
    clipBehavior: Clip.antiAlias,
    child: DefaultTabController(
      length: 2,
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
          const TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [
              Tab(text: 'World'),
              Tab(text: 'Inventory'),
            ],
          ),
          Expanded(
            child: ListenableBuilder(
              listenable: world,
              builder: (context, _) => TabBarView(
                children: [
                  ListView(
                    children: [
                      ListTile(
                        key: const Key('clear-world'),
                        title: const Text('Clear world'),
                        leading: const Icon(Icons.delete_outline),
                        onTap: onClear,
                      ),
                      ValueListenableBuilder<double>(
                        valueListenable: world.roomSnapTolerance,
                        builder: (context, value, _) => Column(
                          children: [
                            ListTile(
                              title: const Text('Volume snap distance'),
                              trailing: Text('${value.toStringAsFixed(2)} u'),
                            ),
                            Slider(
                              key: const Key('volume-snap-distance'),
                              value: value,
                              min: .25,
                              max: 3,
                              divisions: 55,
                              label: '${value.toStringAsFixed(2)} u',
                              onChanged: (next) =>
                                  world.roomSnapTolerance.value = next,
                            ),
                          ],
                        ),
                      ),
                      ListTile(
                        title: const Text('Level'),
                        trailing: Text('${world.level}'),
                      ),
                      ListTile(
                        title: const Text('Rooms'),
                        trailing: Text('${world.rooms.length}'),
                      ),
                      ListTile(
                        title: const Text('Connections'),
                        trailing: Text('${world.adjacency.length}'),
                      ),
                    ],
                  ),
                  ListView(
                    children: [
                      for (final item in RoomItem.values)
                        ListTile(
                          leading: Icon(item.icon),
                          title: Text(item.label),
                          trailing: Text(
                            '${world.stock[item]} / ${world.preset[item]}',
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );
}
