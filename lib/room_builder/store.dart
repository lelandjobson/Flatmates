import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:path_provider/path_provider.dart';
import 'controller.dart';

class SavedRoomWorld {
  const SavedRoomWorld(this.id, this.name, this.savedAt);
  final String id, name;
  final DateTime savedAt;
}

class RoomBuilderStore {
  RoomBuilderStore(this.directory);
  final Directory directory;
  Future<void> _pending = Future.value();
  static Future<RoomBuilderStore> open() async => RoomBuilderStore(
    Directory('${(await getApplicationSupportDirectory()).path}/room-builder'),
  );
  Future<RoomBuilderController> load() async {
    await _pending;
    final file = File('${directory.path}/world.json');
    if (!await file.exists()) return RoomBuilderController(paperGame: true);
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final world = _decodeWorld(json);
    if ([1, 2, 3, 4, 5, 6, 7, 8, 9].contains(json['version'])) {
      // Keep the original world before the next atomic upgraded save.
      final backup = File('${directory.path}/world.v${json['version']}.json');
      if (!await backup.exists()) await file.copy(backup.path);
    }
    return world;
  }

  Future<void> save(RoomBuilderController controller) {
    final snapshot = _encodeWorld(controller);
    return _queue(() async {
      await directory.create(recursive: true);
      final file = File('${directory.path}/world.json.pending');
      await file.writeAsString(snapshot, flush: true);
      await file.rename('${directory.path}/world.json');
    });
  }

  static String _encodeWorld(RoomBuilderController world) => jsonEncode({
    ...world.toJson(),
    if (world.preset.values.any((count) => count > 10))
      'expandedInventory': true,
  });

  static RoomBuilderController _decodeWorld(Map<String, dynamic> data) =>
      RoomBuilderController.fromJson(
        data,
        expandedDemoInventory: data['expandedInventory'] == true,
      );

  Future<T> _queue<T>(Future<T> Function() operation) {
    final next = _pending.then((_) => operation());
    // Keep later writes usable after an error; the caller still receives it.
    _pending = next.then<void>((_) {}, onError: (Object _) {});
    return next;
  }

  Directory get _savedDirectory => Directory('${directory.path}/saved-worlds');
  File _savedFile(String id) {
    if (!RegExp(r'^\d+-[0-9a-f]+$').hasMatch(id)) {
      throw const FormatException('Invalid saved world ID');
    }
    return File('${_savedDirectory.path}/$id.json');
  }

  Future<List<SavedRoomWorld>> listSavedWorlds() async {
    await _pending;
    return _listSavedWorlds();
  }

  Future<List<SavedRoomWorld>> _listSavedWorlds() async {
    if (!await _savedDirectory.exists()) return [];
    final result = <SavedRoomWorld>[];
    await for (final entry in _savedDirectory.list(followLinks: false)) {
      if (entry is! File || !entry.path.endsWith('.json')) continue;
      final filename = entry.uri.pathSegments.last;
      final id = filename.substring(0, filename.length - 5);
      if (!RegExp(r'^\d+-[0-9a-f]+$').hasMatch(id)) continue;
      try {
        final data =
            jsonDecode(await entry.readAsString()) as Map<String, dynamic>;
        result.add(
          SavedRoomWorld(
            id,
            data['name'] as String,
            DateTime.parse(data['savedAt'] as String),
          ),
        );
      } on Object {
        // A damaged save remains visible and reports an error when loaded;
        // it must not hide the other valid worlds in the library.
        result.add(
          SavedRoomWorld(
            id,
            'Unreadable save',
            DateTime.fromMillisecondsSinceEpoch(0),
          ),
        );
      }
    }
    result.sort((a, b) => b.savedAt.compareTo(a.savedAt));
    return result;
  }

  Future<SavedRoomWorld> saveNamedWorld(
    String name,
    RoomBuilderController world, {
    String? id,
  }) {
    final title = name.trim(), snapshot = _encodeWorld(world);
    return _queue(() async {
      if (title.isEmpty || title.length > 80) {
        throw const FormatException('Enter a name of 1–80 characters.');
      }
      final existing = await _listSavedWorlds();
      if (existing.any(
        (s) => s.id != id && s.name.toLowerCase() == title.toLowerCase(),
      )) {
        throw const FormatException(
          'Name already exists. Choose another name or update the saved world.',
        );
      }
      if (id != null && !await _savedFile(id).exists()) {
        throw const FormatException('Saved world no longer exists.');
      }
      final now = DateTime.now().toUtc();
      final key =
          id ??
          '${now.microsecondsSinceEpoch}-${math.Random.secure().nextInt(0x100000000).toRadixString(16)}';
      final file = _savedFile(key);
      await _savedDirectory.create(recursive: true);
      final pending = File('${file.path}.pending');
      await pending.writeAsString(
        jsonEncode({
          'version': 1,
          'name': title,
          'savedAt': now.toIso8601String(),
          'world': jsonDecode(snapshot),
        }),
        flush: true,
      );
      await pending.rename(file.path);
      return SavedRoomWorld(key, title, now);
    });
  }

  Future<RoomBuilderController> loadNamedWorld(String id) async {
    await _pending;
    final data =
        jsonDecode(await _savedFile(id).readAsString()) as Map<String, dynamic>;
    if (data['version'] != 1) {
      throw const FormatException('Unsupported saved world.');
    }
    return _decodeWorld(Map<String, dynamic>.from(data['world'] as Map));
  }
}
