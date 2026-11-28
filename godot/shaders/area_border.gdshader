shader_type spatial;
// The patterned border on the ground inside a damage area's outline (AreaCurtain). UV.x: distance along in tiles;
// UV.y: 0 on the outline, 1 inward. The marks drift along it.
render_mode unshaded, blend_mix, cull_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform vec4 tint : source_color = vec4(0.16, 0.56, 1.0, 1.0);
uniform sampler2D pattern : filter_nearest, repeat_enable;
uniform float height = 4.4;
uniform float alpha = 1.0;

void fragment() {
	float row = (floor(UV.y * 8.0) + 0.5) / 8.0;
	float drift = row < 0.75 ? TIME * 0.22 : -TIME * 0.35;  // the inner dashes run the other way
	float mark = texture(pattern, vec2(UV.x + drift, row)).r;
	float shine = 0.75 + 0.25 * sin(UV.x * 5.0 - TIME * 5.0);
	float under = 0.35 * (1.0 - UV.y);
	ALBEDO = mix(tint.rgb * 0.55, mix(tint.rgb, vec3(1.0), 0.7) * (1.2 + 0.5 * shine), mark);
	ALPHA = clamp(max(mark * 0.97, under), 0.0, 1.0) * alpha;
}
