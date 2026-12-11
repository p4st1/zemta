shader_type spatial;
// Деревья-модели с запечённой текстурой (assets/environment/trees/*.glb), для MultiMesh.
//
// Как foliage.gdshader, но цвет — из текстуры, а не из цвета экземпляра:
//   albedo_gain — во сколько раз осветлить текстуру (генерация тёмная рядом с лесом карты);
//   tint        — сдвиг оттенка, чтобы дерево совпало с остальным лесом;
//   каждое дерево чуть светлее или темнее и чуть другого оттенка (по положению на карте).
// Ветер раскачивает всё, что выше sway_start (в локальных координатах меша), сильнее к макушке.
// Обе стороны граней: у генерированных моделей бывают незамкнутые куски (кора, корни).
// Карта нормалей необязательна: без неё — ровная поверхность.

render_mode cull_disabled;

uniform sampler2D albedo_texture : source_color, filter_linear_mipmap_anisotropic;
uniform sampler2D normal_texture : hint_normal, filter_linear_mipmap_anisotropic;
uniform float normal_strength = 0.6;
uniform float albedo_gain = 2.2;
uniform vec3 tint : source_color = vec3(1.0, 1.0, 1.0);
// Разброс яркости и оттенка между деревьями.
uniform float variation = 0.12;
uniform float roughness_value = 0.9;
uniform float backlight = 0.2;

uniform float wind_strength = 0.045;
uniform float wind_speed = 1.2;
uniform float sway_start = 0.8;

varying vec3 instance_shift;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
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

	float a = hash12(origin.xz * 0.37) * 2.0 - 1.0;
	float b = hash12(origin.zx * 0.53 + 7.1) * 2.0 - 1.0;
	// Светлее/темнее целиком и немного в жёлтый или в синий.
	instance_shift = vec3(1.0 + a * variation) * vec3(1.0 + b * variation * 0.6, 1.0, 1.0 - b * variation * 0.6);
}

void fragment() {
	vec3 col = texture(albedo_texture, UV).rgb * albedo_gain * tint * instance_shift;
	ALBEDO = clamp(col, 0.0, 1.0);
	NORMAL_MAP = texture(normal_texture, UV).rgb;
	NORMAL_MAP_DEPTH = normal_strength;
	ROUGHNESS = roughness_value;
	BACKLIGHT = ALBEDO * backlight;
}
