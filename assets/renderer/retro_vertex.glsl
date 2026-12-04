void Vertex(inout VertexInputs vertex) {
  // Use the screen camera even in a shadow pass, so both see the same shape.
  vec4 clip = material_params.retro_clip * vec4(vertex.world_position, 1.0);
  if (clip.w <= 0.00001) return;
  vec2 grid = max(material_params.retro_viewport.xy, vec2(1.0));
  vec2 pixel = (clip.xy / clip.w * 0.5 + 0.5) * grid;
  if (vertex.uv.x >= 0.0 && material_params.retro_motion.y > 0.0) {
    // A bounded, camera-dependent approximation for an orthographic view.
    // No clock/noise animation: an idle world remains completely still.
    vec2 residual = floor(pixel + 0.5) - pixel;
    vertex.uv += residual * 2.0 * material_params.retro_motion.y *
        material_params.retro_viewport.zw;
  }
  float stepSize = material_params.retro_motion.x;
  if (stepSize > 0.0) {
    vec2 snapped = floor(pixel / stepSize + 0.5) * stepSize;
    clip.xy = (snapped / grid * 2.0 - 1.0) * clip.w;
    vec4 world = material_params.retro_inverse_clip * clip;
    vertex.world_position = world.xyz / world.w;
  }
}
