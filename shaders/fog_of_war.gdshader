// Туман войны поверх мира: прямоугольник на весь экран (FogOfWar._build_overlay).
// По глубине восстанавливаем точку мира под пикселем, берём плотность тумана из
// текстуры (альфа; 0 — видно) и кладём поверх полупрозрачную холодную тьму.
// Рисуется последним из прозрачного (render_priority), поэтому темнит и воду, и эффекты.
// Две текстуры (прошлый и текущий расчёт) смешиваются по blend — край тумана плывёт плавно.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D fog_now : filter_linear, repeat_disable;
uniform sampler2D fog_prev : filter_linear, repeat_disable;
uniform float blend = 1.0;
uniform vec2 fog_origin = vec2(-104.0);
uniform float fog_size = 208.0;
// Альфа клетки в тумане (FOG_ALPHA / 255): по ней плотность приводится к 0..1.
uniform float fog_alpha = 0.59;
uniform float darkness = 0.72;
uniform vec3 tint = vec3(0.015, 0.022, 0.05);

uniform sampler2D depth_tex : hint_depth_texture, filter_nearest;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

void fragment() {
	float depth = texture(depth_tex, SCREEN_UV).x;
	vec4 view = INV_PROJECTION_MATRIX * vec4(SCREEN_UV * 2.0 - 1.0, depth, 1.0);
	view.xyz /= view.w;
	vec3 world = (INV_VIEW_MATRIX * vec4(view.xyz, 1.0)).xyz;
	vec2 uv = (world.xz - fog_origin) / fog_size;
	float now = texture(fog_now, uv).a;
	float before = texture(fog_prev, uv).a;
	float fog = clamp(mix(before, now, blend) / fog_alpha, 0.0, 1.0);
	fog = smoothstep(0.0, 1.0, fog);

	ALBEDO = tint;
	ALPHA = fog * darkness;
}
