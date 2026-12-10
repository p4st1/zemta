shader_type spatial;
render_mode blend_add, unshaded, cull_disabled, depth_draw_never, shadows_disabled;

uniform vec4 tint : source_color = vec4(1.0);

void fragment() {
	float soft_band = smoothstep(0.0, 0.64, UV.y) * (1.0 - smoothstep(0.80, 1.0, UV.y));
	float rim = smoothstep(0.77, 0.95, UV.y) * (1.0 - smoothstep(0.965, 1.0, UV.y));
	float ripple = 0.8 + 0.2 * sin(UV.x * TAU * 8.0 - TIME * 1.7);
	ALBEDO = tint.rgb * 1.35;
	ALPHA = (soft_band * 0.13 + rim * 0.55) * ripple;
}
