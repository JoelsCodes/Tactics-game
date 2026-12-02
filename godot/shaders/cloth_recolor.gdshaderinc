// The chassis recolour (Dec 2026, ChassisLook): cloth colours of a sheet (hue bands from data/chassis_cloth.json) take the hue of the
// chassis worn; their light and dark stay, so the drawing's shading is kept. Off unless cloth_on.
uniform bool cloth_on = false;
uniform vec3 cloth_target = vec3(0.0, 0.5, 0.6);  // the chassis colour as hue, saturation, value
uniform vec4 cloth_band0 = vec4(0.0, 0.0, 2.0, 0.0);  // hue from, hue to (may wrap past 1), least saturation, least value
uniform vec4 cloth_band1 = vec4(0.0, 0.0, 2.0, 0.0);
uniform float cloth_vmax0 = 1.0;
uniform float cloth_vmax1 = -1.0;

vec3 cloth_rgb2hsv(vec3 c) {
	vec4 K = vec4(0.0, -1.0 / 3.0, 2.0 / 3.0, -1.0);
	vec4 p = mix(vec4(c.bg, K.wz), vec4(c.gb, K.xy), step(c.b, c.g));
	vec4 q = mix(vec4(p.xyw, c.r), vec4(c.r, p.yzx), step(p.x, c.r));
	float d = q.x - min(q.w, q.y);
	return vec3(abs(q.z + (q.w - q.y) / (6.0 * d + 1e-10)), d / (q.x + 1e-10), q.x);
}

vec3 cloth_hsv2rgb(vec3 c) {
	vec3 p = abs(fract(c.xxx + vec3(1.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0);
	return c.z * mix(vec3(1.0), clamp(p - 1.0, 0.0, 1.0), c.y);
}

bool cloth_in(vec3 h, vec4 b, float vmax) {
	if (vmax < 0.0) return false;
	bool hue = b.x <= b.y ? (h.x >= b.x && h.x <= b.y) : (h.x >= b.x || h.x <= b.y);
	return hue && h.y >= b.z && h.z >= b.w && h.z <= vmax;
}

vec3 cloth_recolor(vec3 rgb) {
	if (!cloth_on) return rgb;
	vec3 h = cloth_rgb2hsv(rgb);
	if (!(cloth_in(h, cloth_band0, cloth_vmax0) || cloth_in(h, cloth_band1, cloth_vmax1))) return rgb;
	float s = clamp(h.y * 0.35 + cloth_target.y * 0.75, 0.0, 1.0);
	float v = min(1.0, h.z * (0.82 + 0.3 * cloth_target.z));
	return cloth_hsv2rgb(vec3(cloth_target.x, s, v));
}
