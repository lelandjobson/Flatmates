import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';

/// One atomic JSON commit for every Devtools tab, shared across room worlds.
class RoomDevSettingsStore {
  RoomDevSettingsStore(this.file);
  final File file;
  Future<void> _pending = Future.value();

  static Future<RoomDevSettingsStore> open() async => RoomDevSettingsStore(
    File(
      '${(await getApplicationSupportDirectory()).path}/room-builder/devtools.json',
    ),
  );

  Future<Map<String, dynamic>?> load() async {
    await _pending;
    return _read();
  }

  Future<Map<String, dynamic>?> _read() async {
    if (!await file.exists()) return null;
    final data = jsonDecode(await file.readAsString());
    if (data is! Map<String, dynamic> || data['version'] != 1) {
      throw const FormatException('Unsupported Devtools settings');
    }
    return data;
  }

  Future<void> save(Map<String, dynamic> settings) {
    // Freeze the click-time values while earlier writes finish.
    final snapshot = jsonDecode(jsonEncode(settings)) as Map<String, dynamic>;
    final next = _pending.then((_) async {
      Map<String, dynamic>? previous;
      try {
        previous = await _read();
      } on FormatException {
        /* Save repairs an unreadable settings file. */
      }
      await file.parent.create(recursive: true);
      final temporary = File('${file.path}.pending');
      // A non-crafting world must not erase the saved Crafting tab.
      await temporary.writeAsString(
        const JsonEncoder.withIndent('  ').convert({...?previous, ...snapshot}),
        flush: true,
      );
      await temporary.rename(file.path);
    });
    _pending = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }
}
