shader_type spatial;
// Flames over a burning tile (FireTrail): pixel tongues of fire that rise and break up. UV.x: distance along the ground in tiles;
// UV.y: 0 at the foot, 1 at the tallest tip. The noise is AreaCurtain.streak_texture's soft channel (b) and wide streaks (g).
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D noise : filter_nearest, repeat_enable;
uniform float alpha = 1.0;

const float PIXELS = 24.0;  // across a tile

void fragment() {
	vec2 uv = (floor(UV * vec2(PIXELS, PIXELS * 1.15)) + 0.5) / vec2(PIXELS, PIXELS * 1.15);
	float slow = texture(noise, vec2(uv.x * 0.55, uv.y * 0.5 - TIME * 0.75)).b;
	float fast = texture(noise, vec2(uv.x * 1.3 + 0.37, uv.y * 0.9 - TIME * 1.7)).b;
	float lick = texture(noise, vec2(uv.x * 0.9, uv.y * 0.6 - TIME * 1.1)).g;
	// the heat falls away with height; the noise tears the top into tongues
	float heat = 1.18 - uv.y * 1.25 + (slow - 0.5) * 0.75 + (fast - 0.5) * 0.55 + lick * 0.18;
	if (heat < 0.3) {
		discard;
	}
	vec3 col = vec3(0.55, 0.06, 0.02);
	if (heat > 0.48) {
		col = vec3(0.93, 0.22, 0.03);
	}
	if (heat > 0.68) {
		col = vec3(1.0, 0.52, 0.06);
	}
	if (heat > 0.9) {
		col = vec3(1.0, 0.85, 0.28);
	}
	if (heat > 1.12) {
		col = vec3(1.0, 0.97, 0.78);
	}
	ALBEDO = col * 1.25;
	ALPHA = (heat > 0.48 ? 0.93 : 0.6) * alpha;
}
