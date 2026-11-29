shader_type spatial;
// The turn clock as a thin ring on the ground under the running unit (ClockRing). The part already spent opens clockwise from the top of
// the screen. VERTEX is the quad's own x / z (the ring is never rotated, so these are board directions).
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 tint : source_color = vec4(1.0, 0.93, 0.74, 1.0);
uniform vec2 top = vec2(0.0, -1.0);  // the board direction that is "up" on screen
uniform float remaining = 1.0;  // 1 = the whole ring, 0 = gone
uniform float radius = 0.43;  // tiles
uniform float width = 0.045;
uniform float alpha = 1.0;

varying vec2 at;

void vertex() {
	at = VERTEX.xz;
}

void fragment() {
	vec2 right = vec2(-top.y, top.x);
	float clockwise = fract(atan(dot(at, right), dot(at, top)) / TAU);  // 0 at the top, growing clockwise
	float off = abs(length(at) - radius);
	float soft = max(fwidth(off), 0.002);
	float core = 1.0 - smoothstep(width * 0.5 - soft, width * 0.5 + soft, off);
	float rim = 1.0 - smoothstep(width * 0.5 + 0.018 - soft, width * 0.5 + 0.018 + soft, off);  // a dark edge, to read on pale ground
	float left_over = step(1.0 - remaining, clockwise) * step(0.0005, remaining);
	vec3 col = mix(vec3(0.02, 0.02, 0.04), tint.rgb, core);
	float a = left_over * max(core * 0.95, rim * 0.5);
	a = max(a, core * 0.12 * (1.0 - left_over));  // a faint trace of the spent part, so the whole circle can be judged
	ALBEDO = col;
	ALPHA = a * alpha;
}
