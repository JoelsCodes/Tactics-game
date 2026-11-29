shader_type spatial;
// The wall of light round a skill's damage area (AreaCurtain). UV.x: distance along the board in tiles; UV.y: 0 at the
// foot, 1 at the top. Pixel streaks rise at two speeds; the top is ragged and fades; stepped shades keep it pixel art.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color = vec4(0.16, 0.56, 1.0, 1.0);
uniform sampler2D pattern : filter_nearest, repeat_enable;
uniform float height = 4.4;
uniform float alpha = 1.0;
uniform float pixels = 24.0;  // art pixels per tile

void fragment() {
	float along = floor(UV.x * pixels) / pixels;
	float up = floor(UV.y * height * pixels) / pixels;  // tiles above the ground
	float h = up / height;
	float thin = texture(pattern, vec2(along * pixels / 64.0, (up * pixels - TIME * 52.0) / 128.0)).r;
	float wide = texture(pattern, vec2(along * pixels / 64.0 + 0.31, (up * pixels - TIME * 26.0) / 128.0)).g;
	float wisp = texture(pattern, vec2(along * 0.42 + TIME * 0.05, up * 0.16 - TIME * 0.22)).b;
	float reach = 0.56 + 0.5 * wisp;  // how high the light stands here
	float fade = 1.0 - smoothstep(reach - 0.36, reach, h);
	float foot = exp(-up * 3.2);
	float veil = 0.38 * (1.0 - h * 0.55);
	float glow = (veil + foot * 0.85 + thin * 1.15 * (1.0 - h * 0.55) + wide * 0.55 * (1.0 - h)) * fade;
	glow = floor(glow * 6.0 + 0.5) / 6.0;
	float hot = smoothstep(0.62, 1.2, glow);
	ALBEDO = mix(tint.rgb, vec3(1.0), hot * 0.8) * (1.0 + hot * 0.7);
	float edge_on = 1.0 - abs(dot(NORMAL, VIEW));  // a wall seen nearly edge-on (a line running away from the camera) is made more solid
	ALPHA = clamp(glow * (1.0 + 0.7 * edge_on * edge_on), 0.0, 0.95) * alpha;
}
