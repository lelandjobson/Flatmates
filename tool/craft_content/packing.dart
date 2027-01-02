import 'dart:convert';
import 'dart:io';
import 'package:flatmates/craft_content/definition.dart';
import 'package:flatmates/craft_content/packing.dart';

Future<void> main(List<String> args) async {
  final files = Directory(
    args.isEmpty ? 'assets/craft_content/compiled' : args[0],
  ).listSync().whereType<File>().where((f) => f.path.endsWith('.json'));
  final registry = ContentRegistry([
    for (final f in files)
      ContentDefinition(jsonDecode(f.readAsStringSync()), f.readAsStringSync),
  ]);
  final analyzer = PackingAnalyzer(registry);
  await for (final line
      in stdin.transform(utf8.decoder).transform(const LineSplitter())) {
    try {
      final request = jsonDecode(line),
          job = PackingJob.fromJson(request['job'], registry);
      stdout.writeln(
        jsonEncode(
          request['op'] == 'prepare'
              ? analyzer.prepare(job)
              : analyzer.verify(job, request['placements']),
        ),
      );
    } catch (e) {
      stdout.writeln(jsonEncode({'error': e.toString()}));
    }
  }
}
