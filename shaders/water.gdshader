shader_type spatial;
// Вода реки: глубокая в середине, светлая и прозрачная у берега, пена по кромке,
// бегущая вдоль русла рябь с бликами солнца.
// Кромка повторяет неровность берега из ground.gdshader (тот же шум wobble).

render_mode blend_mix, cull_back, depth_draw_opaque;

uniform vec4 river_segment = vec4(-80.0, -80.0, 80.0, 80.0);
uniform float river_width = 8.0;
uniform float flow_speed = 0.6;

varying vec2 world_xz;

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

float fbm(vec2 p) {
	float sum = 0.0;
	float amp = 0.5;
	for (int i = 0; i < 4; i++) {
		sum += value_noise(p) * amp;
		p = p * 2.03 + vec2(17.1, 9.2);
		amp *= 0.5;
	}
	return sum;
}

float segment_distance(vec2 p, vec4 s) {
	vec2 a = s.xy;
	vec2 ba = s.zw - a;
	vec2 pa = p - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
	return length(pa - ba * h);
}

vec3 to_linear(vec3 c) {
	return pow(c, vec3(2.2));
}

// Высота ряби: две сетки шума, плывущие вдоль русла с разной скоростью.
float ripples(vec2 p, vec2 flow, float t) {
	return value_noise(p * 0.9 - flow * t * 1.0) * 0.6
			+ value_noise(p * 2.1 + vec2(4.0, 1.0) - flow * t * 1.7) * 0.3
			+ value_noise(p * 4.3 + vec2(9.0, 3.0) - flow * t * 2.6) * 0.1;
}

void vertex() {
	world_xz = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz;
}

void fragment() {
	vec2 p = world_xz;
	vec2 flow = normalize(river_segment.zw - river_segment.xy) * flow_speed;
	float t = TIME;

	float half_width = river_width * 0.5;
	float wobble = (fbm(p * 0.25) - 0.5) * 1.6;
	// Расстояние до кромки воды (< 0 — вода).
	float edge = segment_distance(p, river_segment) - half_width + wobble * 0.5;
	if (edge > 0.0) {
		discard;
	}
	float depth = clamp(-edge / (half_width * 0.8), 0.0, 1.0);

	vec3 shallow = vec3(0.30, 0.56, 0.52);
	vec3 deep = vec3(0.08, 0.25, 0.34);
	vec3 col = mix(shallow, deep, smoothstep(0.0, 1.0, depth));

	// Пена у кромки — рваная полоса, бегущая по течению.
	float foam_noise = value_noise(p * 1.8 - flow * t * 1.5) * 0.65 + value_noise(p * 4.5 - flow * t) * 0.35;
	float foam = (1.0 - smoothstep(0.0, 0.7, -edge)) * smoothstep(0.35, 0.6, foam_noise);
	// Редкие белые барашки посередине.
	foam += smoothstep(0.78, 0.86, ripples(p * 0.7, flow, t)) * 0.35 * depth;
	col = mix(col, vec3(0.92, 0.96, 0.95), clamp(foam, 0.0, 1.0));

	// Нормаль из ряби (конечные разности).
	float e = 0.08;
	float h = ripples(p, flow, t);
	float hx = ripples(p + vec2(e, 0.0), flow, t);
	float hz = ripples(p + vec2(0.0, e), flow, t);
	float strength = 0.35;
	vec3 n = normalize(vec3(-(hx - h) / e * strength, 1.0, -(hz - h) / e * strength));
	NORMAL = normalize((VIEW_MATRIX * vec4(n, 0.0)).xyz);

	ALBEDO = to_linear(col);
	ALPHA = mix(0.55, 0.92, depth) + foam * 0.3;
	ALPHA = clamp(ALPHA * smoothstep(0.0, 0.25, -edge), 0.0, 1.0);
	ROUGHNESS = mix(0.06, 0.5, clamp(foam, 0.0, 1.0));
	SPECULAR = 0.7;
	METALLIC = 0.0;
}
