import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'controller.dart';

class RoomBuilderStore {
  RoomBuilderStore(this.directory);
  final Directory directory;
  Future<void> _pending = Future.value();
  static Future<RoomBuilderStore> open() async => RoomBuilderStore(
    Directory('${(await getApplicationSupportDirectory()).path}/room-builder'),
  );
  Future<RoomBuilderController> load() async {
    final file = File('${directory.path}/world.json');
    if (!await file.exists()) return RoomBuilderController();
    final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    final world = RoomBuilderController.fromJson(json);
    if (json['version'] == 1 || json['version'] == 2) {
      // Keep the original world before the next atomic upgraded save.
      final backup = File('${directory.path}/world.v${json['version']}.json');
      if (!await backup.exists()) await file.copy(backup.path);
    }
    return world;
  }

  Future<void> save(RoomBuilderController controller) {
    final snapshot = controller.encode();
    final next = _pending.catchError((Object _) {}).then((_) async {
      await directory.create(recursive: true);
      final file = File('${directory.path}/world.json.pending');
      await file.writeAsString(snapshot, flush: true);
      await file.rename('${directory.path}/world.json');
    });
    _pending = next;
    return next;
  }
}
