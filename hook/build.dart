import 'package:flutter_scene/build_hooks.dart';
import 'package:hooks/hooks.dart';

void main(List<String> args) => build(args, (input, output) async {
  await buildMaterials(
    buildInput: input,
    buildOutput: output,
    materials: [
      'assets/renderer/paper.fmat',
      'assets/renderer/paper_shadow.fmat',
    ],
  );
});
