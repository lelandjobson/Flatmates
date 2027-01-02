import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'engine.dart';
import 'model.dart';

class PipelineStore {
  PipelineStore(this.directory);
  final Directory directory;
  static Future<PipelineStore> open() async {
    final support = await getApplicationSupportDirectory();
    return PipelineStore(Directory('${support.path}/pipeline-crafting'));
  }

  Future<void> _write(File file, Map<String, dynamic> data) async {
    await directory.create(recursive: true);
    final pending = File('${file.path}.pending');
    await pending.writeAsString(
      const JsonEncoder.withIndent('  ').convert(data),
      flush: true,
    );
    await pending.rename(file.path);
  }

  Future<Map<String, dynamic>> _read(File file) async =>
      jsonDecode(await file.readAsString()) as Map<String, dynamic>;
  Future<void> save(PipelineDefinition d) async {
    final errors = validateGraph(d);
    if (errors.isNotEmpty) throw FormatException(errors.first);
    if (d.name.trim().isEmpty) {
      throw const FormatException('Give the pipeline a name.');
    }
    final key = base64Url.encode(utf8.encode(d.name.trim()));
    await _write(File('${directory.path}/setup-$key.json'), d.toJson());
  }

  Future<List<({String name, String path})>> list() async {
    if (!await directory.exists()) return [];
    final entries = <({String name, String path})>[];
    await for (final entity in directory.list()) {
      if (entity is! File || !entity.path.endsWith('.json')) continue;
      final name = entity.uri.pathSegments.last;
      if (!name.startsWith('setup-')) continue;
      final encoded = name.substring(6, name.length - 5);
      entries.add((
        name: utf8.decode(base64Url.decode(encoded)),
        path: entity.path,
      ));
    }
    entries.sort((a, b) => a.name.compareTo(b.name));
    return entries;
  }

  Future<PipelineDefinition> load(String path) async {
    final d = PipelineDefinition.fromJson(await _read(File(path)));
    final errors = validateGraph(d);
    if (errors.isNotEmpty) throw FormatException(errors.join(' '));
    return d;
  }

  Future<void> saveAccount(PipelineAccount account) =>
      _write(File('${directory.path}/account.json'), account.toJson());
  Future<PipelineAccount> loadAccount() async {
    final file = File('${directory.path}/account.json');
    return await file.exists()
        ? PipelineAccount.fromJson(await _read(file))
        : PipelineAccount();
  }

  Future<void> saveDraft(PipelineDefinition d) =>
      _write(File('${directory.path}/draft.json'), d.toJson());
  Future<PipelineDefinition?> loadDraft() async {
    final file = File('${directory.path}/draft.json');
    return await file.exists() ? load(file.path) : null;
  }
}
