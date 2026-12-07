shader_type spatial;
// Каменная кладка зданий: кирпичи рядами по кругу (вокруг центра здания),
// на верхних гранях — плиты. Неоднородный цвет камня, тёмные швы, копоть у земли и мох.
// Координаты считаются от origin (центра здания в мире), поэтому кладка непрерывна
// на всех деталях одного здания.

uniform vec3 stone_color : source_color = vec3(0.7, 0.64, 0.52);
uniform vec3 mortar_color : source_color = vec3(0.3, 0.27, 0.22);
uniform vec3 moss_color : source_color = vec3(0.32, 0.42, 0.18);
uniform vec3 origin = vec3(0.0);
uniform float brick_height = 0.42;
uniform float brick_length = 0.95;
uniform float moss_amount = 0.6;
// 0 — обычный камень, 1 — гладкий (без кирпичей), для мелких деталей.
uniform float smooth_stone = 0.0;

varying vec3 local_pos;
varying vec3 world_normal;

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
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	local_pos = world - origin;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 uv;
	float bh = brick_height;
	float bl = brick_length;
	if (abs(world_normal.y) > 0.7) {
		// Верхние грани — квадратные плиты.
		uv = local_pos.xz;
		bh = 0.8;
		bl = 0.8;
	} else {
		float r = max(length(local_pos.xz), 0.4);
		uv = vec2(atan(local_pos.z, local_pos.x) * r, local_pos.y);
	}
	float row = floor(uv.y / bh);
	float u = uv.x / bl + mod(row, 2.0) * 0.5;
	vec2 cell = vec2(floor(u), row);
	vec2 f = vec2(fract(u), fract(uv.y / bh));
	float edge = min(min(f.x, 1.0 - f.x) * bl, min(f.y, 1.0 - f.y) * bh);
	float mortar = (1.0 - smoothstep(0.015, 0.045, edge)) * (1.0 - smooth_stone);

	float variation = hash12(cell + floor(origin.xz));
	vec3 col = stone_color * mix(0.8 + 0.32 * variation, 1.0, smooth_stone);
	col *= 0.9 + 0.18 * value_noise(local_pos.xz * 2.7 + local_pos.y * 3.1);
	// Скол по краю кирпича чуть светлее.
	col *= 1.0 + (1.0 - smoothstep(0.04, 0.09, edge)) * 0.08 * (1.0 - smooth_stone);
	col = mix(col, mortar_color, mortar);

	// Копоть у земли и мох пятнами снизу.
	col *= mix(0.72, 1.0, smoothstep(0.0, 1.6, local_pos.y));
	float moss = (1.0 - smoothstep(0.2, 1.8, local_pos.y)) * smoothstep(0.45, 0.7, value_noise(local_pos.xz * 1.7 + local_pos.y));
	col = mix(col, moss_color, moss * moss_amount);

	ALBEDO = pow(col, vec3(2.2));
	ROUGHNESS = 0.88;
	AO = 1.0 - mortar * 0.6;
	AO_LIGHT_AFFECT = 0.4;
}
