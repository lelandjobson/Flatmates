vec3 RetroSRGB(vec3 c) {
  return mix(12.92 * c, 1.055 * pow(max(c, vec3(0.0)), vec3(1.0 / 2.4)) - 0.055,
      step(vec3(0.0031308), c));
}
vec4 RetroTexture(vec2 uv) {
  vec2 texel = material_params.retro_viewport.zw;
  vec2 lo = material_params.retro_tile.xy;
  vec2 hi = material_params.retro_tile.zw;
  float coarse = material_params.retro_color.w;
  if (coarse > 0.0) {
    vec2 block = texel * coarse;
    uv = lo + (floor((uv - lo) / block) + 0.5) * block;
  }
  return texture(paper, clamp(uv, lo + texel * 0.5, hi - texel * 0.5));
}
vec3 RetroColor(vec3 linearColor) {
  float levels = material_params.retro_color.z;
  if (material_params.retro_color.x == 0.0 && material_params.retro_color.y == 0.0)
    return linearColor;
  vec3 color = RetroSRGB(linearColor);
  // Bayer 4x4, fixed to rendered pixels. Independent from opacity coverage.
  ivec2 p = ivec2(mod(floor(gl_FragCoord.xy), 4.0));
  int low = (p.x & 1) ^ (p.y & 1);
  int high = ((p.x >> 1) & 1) ^ ((p.y >> 1) & 1);
  float bayer = float(low * 8 + (p.y & 1) * 4 + high * 2 + ((p.y >> 1) & 1));
  color += ((bayer + 0.5) / 16.0 - 0.5) * material_params.retro_color.y / levels;
  color = clamp(color, 0.0, 1.0);
  if (material_params.retro_color.x > 0.0) color = floor(color * levels + 0.5) / levels;
  return SRGBToLinear(color);
}
