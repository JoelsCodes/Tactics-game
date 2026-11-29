shader_type spatial;
// The scorched, glowing ground of a burning tile (FireTrail): it marks exactly which tiles are shut, even where flames hide each other.
// UV: 0 .. 1 across the tile.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D noise : filter_nearest, repeat_enable;
uniform float alpha = 1.0;

void fragment() {
	vec2 uv = (floor(UV * 24.0) + 0.5) / 24.0;
	float n = texture(noise, uv * 0.8 + vec2(TIME * 0.09, -TIME * 0.06)).b;
	float edge = max(abs(uv.x - 0.5), abs(uv.y - 0.5)) * 2.0;
	vec3 col = mix(vec3(0.16, 0.03, 0.01), vec3(1.0, 0.42, 0.04), smoothstep(0.45, 0.8, n));
	if (edge > 0.86) {
		col = vec3(1.0, 0.55, 0.1);  // a bright rim: the tile's edge
	}
	ALBEDO = col;
	ALPHA = 0.86 * alpha;
}
