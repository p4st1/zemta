// Туман войны поверх мира: прямоугольник на весь экран (FogOfWar._build_overlay).
// По глубине восстанавливаем точку мира под пикселем, берём плотность тумана из
// сглаженного буфера (fog_of_war_smooth.gdshader: мягкий край, плавное открытие и закрытие;
// альфа, 0 — видно) и кладём поверх полупрозрачную холодную тьму.
// Рисуется последним из прозрачного (render_priority), поэтому темнит и воду, и эффекты.
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, fog_disabled;

uniform sampler2D fog_smooth : filter_linear, repeat_disable;
uniform vec2 fog_origin = vec2(-104.0);
uniform float fog_size = 208.0;
uniform float darkness = 0.6;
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
	float density = smoothstep(0.0, 1.0, texture(fog_smooth, uv).a);

	ALBEDO = tint;
	ALPHA = density * darkness;
}
