import 'package:flutter/material.dart';
import 'controller.dart';
import 'store.dart';

class RoomSavedWorldsTab extends StatefulWidget {
  const RoomSavedWorldsTab({
    super.key,
    required this.world,
    required this.store,
    required this.onLoad,
  });
  final RoomBuilderController world;
  final Future<RoomBuilderStore> Function() store;
  final void Function(RoomBuilderController) onLoad;
  @override
  State<RoomSavedWorldsTab> createState() => _RoomSavedWorldsTabState();
}

class _RoomSavedWorldsTabState extends State<RoomSavedWorldsTab>
    with AutomaticKeepAliveClientMixin {
  final name = TextEditingController();
  List<SavedRoomWorld> saves = [];
  SavedRoomWorld? selected;
  bool busy = true;
  String? error, status;
  @override
  bool get wantKeepAlive => true;
  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    name.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final loaded = await (await widget.store()).listSavedWorlds();
      if (!mounted) return;
      setState(() => saves = loaded);
    } catch (_) {
      if (mounted) {
        setState(() => error = 'Could not read saved worlds. Retry.');
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _save({bool update = false}) async {
    if (busy || widget.world.productionBusy) return;
    setState(() {
      busy = true;
      error = null;
      status = null;
    });
    try {
      final store = await widget.store();
      final saved = await store.saveNamedWorld(
        update ? selected!.name : name.text,
        widget.world,
        id: update ? selected!.id : null,
      );
      final loaded = await store.listSavedWorlds();
      if (!mounted) return;
      setState(() {
        saves = loaded;
        selected = saved;
        status = 'Saved';
      });
      if (!update) name.clear();
    } catch (e) {
      if (mounted) {
        setState(
          () => error = e is FormatException
              ? e.message
              : 'Could not save world. Retry.',
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> _load(SavedRoomWorld saved) async {
    if (busy || widget.world.productionBusy) return;
    setState(() {
      busy = true;
      error = null;
      status = null;
    });
    RoomBuilderController? loaded;
    try {
      loaded = await (await widget.store()).loadNamedWorld(saved.id);
      if (!mounted) return;
      widget.onLoad(loaded);
      if (mounted) {
        setState(() {
          selected = saved;
          status = 'Loaded';
        });
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => error =
              'Could not load this world. Retry or choose another save.',
        );
      }
    } finally {
      loaded?.dispose();
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final enabled = !busy && !widget.world.productionBusy;
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        TextField(
          key: const Key('saved-world-name'),
          controller: name,
          enabled: enabled,
          maxLength: 80,
          decoration: const InputDecoration(labelText: 'Name', counterText: ''),
          onChanged: (_) => setState(() {}),
          onSubmitted: (value) {
            if (value.trim().isNotEmpty) _save();
          },
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('saved-world-save'),
            onPressed: enabled && name.text.trim().isNotEmpty ? _save : null,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Save new'),
          ),
        ),
        const Divider(),
        // Navigator dropdown routes sit behind Dev Tools' custom overlay.
        // An anchored menu keeps the load dropdown above the panel.
        MenuAnchor(
          useRootOverlay: true,
          consumeOutsideTap: true,
          menuChildren: [
            for (final saved in saves)
              MenuItemButton(
                key: ValueKey('load-saved-world-${saved.id}'),
                onPressed: enabled ? () => _load(saved) : null,
                child: SizedBox(
                  width: 240,
                  child: Text(
                    saved.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
          ],
          builder: (context, menu, _) => TextButton(
            key: const Key('saved-world-load'),
            onPressed: enabled && saves.isNotEmpty
                ? () => menu.isOpen ? menu.close() : menu.open()
                : null,
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    selected?.name ?? 'Load world',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const Icon(Icons.arrow_drop_down),
              ],
            ),
          ),
        ),
        if (!busy && saves.isEmpty) const Text('No saved worlds'),
        if (selected != null)
          Text(selected!.savedAt.toLocal().toString().substring(0, 16)),
        Wrap(
          children: [
            TextButton.icon(
              key: const Key('saved-world-update'),
              onPressed: enabled && selected != null
                  ? () => _save(update: true)
                  : null,
              icon: const Icon(Icons.save),
              label: const Text('Update save'),
            ),
            IconButton(
              key: const Key('saved-world-refresh'),
              tooltip: 'Refresh saved worlds',
              onPressed: enabled ? _refresh : null,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (busy) const LinearProgressIndicator(key: Key('saved-world-busy')),
        if (status != null) Text(status!),
        if (error != null)
          Text(
            error!,
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}
