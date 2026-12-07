shader_type spatial;
// Листва, трава, цветы и камни (для MultiMesh).
//
// Цвет берётся из цвета экземпляра (sRGB). Каналы UV меша:
//   UV.x — освещённость точки: 0 — низ/глубина кроны (темнее), 1 — верх (светлее);
//   UV.y — 1: часть красится цветом экземпляра, 0: стебель (stem_color).
// Альфа цвета экземпляра < 1 — экземпляр светится (огоньки-цветы Мглы).
// Ветер раскачивает всё, что выше sway_start (в локальных координатах меша).

render_mode cull_disabled;

uniform float wind_strength = 0.06;
uniform float wind_speed = 1.2;
uniform float sway_start = 1.2;
uniform float shade_min = 0.55;
uniform float shade_max = 1.12;
uniform vec3 stem_color : source_color = vec3(0.30, 0.45, 0.18);
// Мох на верхних гранях (для камней).
uniform float moss_amount = 0.0;
uniform vec3 moss_color : source_color = vec3(0.32, 0.45, 0.18);
uniform float roughness_value = 0.85;
// Просвечивание листвы на солнце.
uniform float backlight = 0.25;

varying float shade;
varying float colored;
varying vec3 world_pos;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash12(i), hash12(i + vec2(1.0, 0.0)), u.x),
			mix(hash12(i + vec2(0.0, 1.0)), hash12(i + vec2(1.0, 1.0)), u.x), u.y);
}

void vertex() {
	vec3 origin = MODEL_MATRIX[3].xyz;
	float h = max(VERTEX.y - sway_start, 0.0);
	float phase = TIME * wind_speed + origin.x * 0.21 + origin.z * 0.17;
	// Порывы: медленная волна по карте плюс мелкое дрожание.
	float gust = 0.6 + 0.4 * sin(TIME * 0.35 + origin.x * 0.03 - origin.z * 0.02);
	float sway = (sin(phase) * 0.7 + sin(phase * 2.3 + 1.7) * 0.3) * gust;
	VERTEX.x += sway * wind_strength * h;
	VERTEX.z += cos(phase * 0.8 + 0.5) * wind_strength * 0.5 * h * gust;
	shade = UV.x;
	colored = UV.y;
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec3 instance_color = pow(COLOR.rgb, vec3(2.2));
	vec3 stem = stem_color;
	vec3 col = mix(stem, instance_color, colored);
	col *= mix(shade_min, shade_max, shade);
	// Лёгкая неравномерность цвета по миру.
	col *= 0.92 + 0.16 * value_noise(world_pos.xz * 0.6 + world_pos.y * 0.3);

	if (moss_amount > 0.0) {
		float up = (INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).y;
		float moss = smoothstep(0.45, 0.85, up) * smoothstep(0.35, 0.6, value_noise(world_pos.xz * 2.5));
		col = mix(col, moss_color, moss * moss_amount);
	}

	ALBEDO = col;
	ROUGHNESS = roughness_value;
	BACKLIGHT = col * backlight;
	float glow = 1.0 - COLOR.a;
	EMISSION = instance_color * glow * 3.0 * colored;
}
