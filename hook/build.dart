import 'package:flutter_scene/build_hooks.dart';
import 'package:hooks/hooks.dart';
import 'retro_materials.dart';

void main(List<String> args) => build(args, (input, output) async {
  final retro = await buildRetroSources(input.packageRoot);
  output.dependencies.addAll([
    for (final path in [
      'hook/retro_materials.dart',
      'assets/renderer/retro_vertex.glsl',
      'assets/renderer/retro_fragment.glsl',
      'assets/renderer/paper.fmat',
      'assets/renderer/paper_shadow.fmat',
    ])
      input.packageRoot.resolve(path),
  ]);
  await buildMaterials(
    buildInput: input,
    buildOutput: output,
    materials: [
      'assets/renderer/paper.fmat',
      'assets/renderer/paper_shadow.fmat',
      'assets/renderer/guide_occluder.fmat',
      'assets/renderer/blob_shadow.fmat',
      'assets/renderer/mesh_edge.fmat',
      ...retro,
    ],
  );
});
