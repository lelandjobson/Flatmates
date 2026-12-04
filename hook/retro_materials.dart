import 'dart:io';

String replaceShaderPart(String source, String part, String replacement) {
  if (!source.contains(part)) {
    throw FormatException(
      'Paper shader changed: retro generation cannot find $part',
    );
  }
  return source.replaceFirst(part, replacement);
}

/// Generate both variants from the original paper surface and shared effects.
/// The original all-off shaders stay untouched and remain the default path.
Future<List<String>> buildRetroSources(Uri root) async {
  final vertex = await File.fromUri(
    root.resolve('assets/renderer/retro_vertex.glsl'),
  ).readAsString();
  final fragment = await File.fromUri(
    root.resolve('assets/renderer/retro_fragment.glsl'),
  ).readAsString();
  final output = <String>[];
  for (final shadow in [false, true]) {
    final suffix = shadow ? '_shadow' : '';
    var source = await File.fromUri(
      root.resolve('assets/renderer/paper$suffix.fmat'),
    ).readAsString();
    source = replaceShaderPart(
      source,
      'name: "FlatmatesPaper',
      'name: "FlatmatesRetroPaper',
    );
    source = replaceShaderPart(source, 'parameters: [', '''parameters: [
    { type: vec4, name: retro_color, default: [0, 0, 31, 0] },
    { type: vec4, name: retro_motion, default: [0, 0, 0, 0] },
    { type: vec4, name: retro_viewport, default: [1, 1, 1, 1] },
    { type: vec4, name: retro_tile, default: [0, 0, 1, 1] },
    { type: mat4, name: retro_clip },
    { type: mat4, name: retro_inverse_clip },''');
    source = replaceShaderPart(
      source,
      'fragment {',
      'vertex {\n$vertex\n}\nfragment {\n$fragment',
    );
    source = replaceShaderPart(
      source,
      'texture(paper, uv)',
      'RetroTexture(uv)',
    );
    if (shadow) {
      source = replaceShaderPart(
        source,
        'material.base_color.rgb * mix(0.62, 1.0, visibility)',
        'RetroColor(material.base_color.rgb * mix(0.62, 1.0, visibility))',
      );
    } else {
      source = replaceShaderPart(
        source,
        'PrepareMaterial(material);',
        'material.base_color.rgb = RetroColor(material.base_color.rgb);\n    PrepareMaterial(material);',
      );
    }
    final path = 'flutter_scene_generated/retro/paper$suffix.fmat';
    final file = File.fromUri(root.resolve(path));
    await file.parent.create(recursive: true);
    if (!await file.exists() || await file.readAsString() != source) {
      await file.writeAsString(source);
    }
    output.add(path);
  }
  return output;
}
