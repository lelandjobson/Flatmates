import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'model.dart';

class UnfoldStore {
  UnfoldStore(this.directory);
  final Directory directory;
  Future<void> _writes = Future.value();

  static Future<UnfoldStore>? _opened;
  static Future<UnfoldStore> open() => _opened ??= _open();

  static Future<UnfoldStore> _open() async {
    try {
      final support = await getApplicationSupportDirectory();
      return UnfoldStore(Directory('${support.path}/unfold-crafting'));
    } catch (_) {
      _opened = null;
      rethrow;
    }
  }

  Future<Map<String, dynamic>?> load(UnfoldCraft craft) async {
    return _read(craft.name);
  }

  Future<Map<String, dynamic>?> loadSettings() async {
    // A reopened view must see settings queued just before the previous close.
    await _writes.catchError((Object _) {});
    return _read('settings');
  }

  Future<void> saveSettings(Map<String, dynamic> settings) =>
      _write('settings', settings);

  Future<Map<String, dynamic>?> _read(String name) async {
    final file = File('${directory.path}/$name.json');
    return await file.exists()
        ? jsonDecode(await file.readAsString()) as Map<String, dynamic>
        : null;
  }

  Future<void> save(UnfoldCraft craft, Map<String, dynamic> snapshot) {
    return _write(craft.name, snapshot);
  }

  Future<void> _write(String name, Map<String, dynamic> snapshot) {
    // Capture immutable text before queuing; serialize renames for rapid edits.
    final text = jsonEncode(snapshot);
    final task = _writes.catchError((Object _) {}).then((_) async {
      await directory.create(recursive: true);
      final path = '${directory.path}/$name.json';
      final pending = File('$path.pending');
      await pending.writeAsString(text, flush: true);
      await pending.rename(path);
    });
    _writes = task;
    return task;
  }
}
