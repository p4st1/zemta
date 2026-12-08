shader_type spatial;
// Земля всей карты одним шейдером: трава, тропы леса, линии, берега реки и каменные базы.
// Форма карты передаётся отрезками и кругами (их заполняет MapBuilder из MapLayout),
// поэтому края дорожек мягкие и неровные, а не резкие полигоны.
// Все цвета ниже — в sRGB, в конце переводятся в линейное пространство.

render_mode cull_back;

const int MAX_LANES = 24;
const int MAX_PATHS = 40;

uniform vec4 lane_segments[MAX_LANES];   // (ax, az, bx, bz)
uniform int lane_count = 0;
uniform vec4 path_segments[MAX_PATHS];
uniform int path_count = 0;
uniform vec4 river_segment = vec4(-80.0, -80.0, 80.0, 80.0);
// Круги баз: (x, z, радиус, команда: 0 — Заря, 1 — Мгла). Пол базы, площадка фонтана.
uniform vec4 base_circles[4];
// Дорожка от фонтана к трону: (ax, az, bx, bz), по одной на команду.
uniform vec4 base_paths[2];

uniform float lane_width = 7.0;
uniform float path_width = 4.5;
uniform float river_width = 8.0;
uniform float base_path_width = 8.0;
uniform float map_half = 80.0;
uniform float border_width = 4.0;

varying vec2 world_xz;
varying vec3 world_normal;
varying float world_y;

// --- Шум ---------------------------------------------------------------------------------

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

vec2 hash22(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * vec3(0.1031, 0.1030, 0.0973));
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.xx + p3.yz) * p3.zy);
}

float value_noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	float a = hash12(i);
	float b = hash12(i + vec2(1.0, 0.0));
	float c = hash12(i + vec2(0.0, 1.0));
	float d = hash12(i + vec2(1.0, 1.0));
	return mix(mix(a, b, u.x), mix(c, d, u.x), u.y);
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

// Ячеистый шум: x — расстояние до ближайшей точки, y — случайное число ячейки.
vec2 cells(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float best = 8.0;
	float id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = hash22(i + g);
			float d = length(g + o - f);
			if (d < best) {
				best = d;
				id = hash12(i + g + 0.5);
			}
		}
	}
	return vec2(best, id);
}

// Камни мостовой: x — расстояние до шва (F2 - F1), y — случайное число камня.
vec2 flagstones(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	float f1 = 8.0;
	float f2 = 8.0;
	float id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 g = vec2(float(x), float(y));
			vec2 o = 0.15 + 0.7 * hash22(i + g);
			float d = length(g + o - f);
			if (d < f1) {
				f2 = f1;
				f1 = d;
				id = hash12(i + g + 0.5);
			} else if (d < f2) {
				f2 = d;
			}
		}
	}
	return vec2(f2 - f1, id);
}

// --- Геометрия ---------------------------------------------------------------------------

float segment_distance(vec2 p, vec4 s) {
	vec2 a = s.xy;
	vec2 ba = s.zw - a;
	vec2 pa = p - a;
	float h = clamp(dot(pa, ba) / max(dot(ba, ba), 0.0001), 0.0, 1.0);
	return length(pa - ba * h);
}

float lanes_distance(vec2 p) {
	float d = 1e5;
	for (int i = 0; i < MAX_LANES; i++) {
		if (i >= lane_count) break;
		d = min(d, segment_distance(p, lane_segments[i]));
	}
	return d;
}

float paths_distance(vec2 p) {
	float d = 1e5;
	for (int i = 0; i < MAX_PATHS; i++) {
		if (i >= path_count) break;
		d = min(d, segment_distance(p, path_segments[i]));
	}
	return d;
}

// Маска «внутри» с мягким краем: 1 внутри, 0 снаружи, переход шириной soft.
float inside(float distance_to_edge, float soft) {
	return 1.0 - smoothstep(-soft, soft, distance_to_edge);
}

vec3 to_linear(vec3 c) {
	return pow(c, vec3(2.2));
}

// --- Слои --------------------------------------------------------------------------------

vec3 grass_color(vec2 p, float dawn_side) {
	// Заря — сочная тёплая трава, Мгла — сумрачная, сине-зелёная.
	vec3 dawn_a = vec3(0.30, 0.47, 0.17);
	vec3 dawn_b = vec3(0.45, 0.58, 0.22);
	vec3 dusk_a = vec3(0.17, 0.30, 0.21);
	vec3 dusk_b = vec3(0.26, 0.38, 0.25);
	vec3 a = mix(dusk_a, dawn_a, dawn_side);
	vec3 b = mix(dusk_b, dawn_b, dawn_side);

	float big = fbm(p * 0.045);
	float mid = fbm(p * 0.22 + 3.0);
	vec3 col = mix(a, b, smoothstep(0.3, 0.7, big));
	col *= 0.88 + 0.24 * mid;
	// Сухие желтоватые проплешины.
	float dry = smoothstep(0.62, 0.75, fbm(p * 0.09 + 11.0));
	col = mix(col, mix(vec3(0.55, 0.52, 0.28), vec3(0.36, 0.38, 0.30), 1.0 - dawn_side), dry * 0.45);
	// Мелкая «травяная» зернистость.
	float blades = value_noise(p * 3.1) * 0.6 + value_noise(p * 7.3) * 0.4;
	col *= 0.9 + 0.2 * blades;
	// Цветочки — редкие светлые точки (на стороне Мглы — бледно-голубые).
	vec2 c = cells(p * 1.3);
	float flower = (1.0 - smoothstep(0.05, 0.11, c.x)) * step(0.93, c.y) * step(0.45, fbm(p * 0.12 + 7.0));
	vec3 flower_col = mix(vec3(0.70, 0.80, 0.95), c.y > 0.965 ? vec3(0.98, 0.92, 0.55) : vec3(0.95, 0.75, 0.85), dawn_side);
	col = mix(col, flower_col, flower);
	return col;
}

vec3 dirt_color(vec2 p, float dawn_side) {
	vec3 a = mix(vec3(0.36, 0.31, 0.27), vec3(0.50, 0.39, 0.25), dawn_side);
	vec3 b = mix(vec3(0.44, 0.39, 0.34), vec3(0.62, 0.50, 0.33), dawn_side);
	vec3 col = mix(a, b, fbm(p * 0.35));
	col *= 0.9 + 0.15 * value_noise(p * 5.0);
	// Камешки.
	vec2 c = cells(p * 2.2);
	float pebble = 1.0 - smoothstep(0.12, 0.2, c.x);
	pebble *= step(0.55, c.y);
	col = mix(col, col * (0.75 + 0.6 * c.y), pebble);
	return col;
}

// Мостовая базы из неровных плит. В seam кладёт силу шва (для затемнения).
vec3 stone_color(vec2 p, float team, out float seam) {
	vec2 st = flagstones(p * 0.55);
	seam = 1.0 - smoothstep(0.015, 0.075, st.x);
	float tile = st.y;
	vec3 dawn = mix(vec3(0.56, 0.50, 0.40), vec3(0.68, 0.61, 0.48), tile);
	vec3 dusk = mix(vec3(0.24, 0.22, 0.28), vec3(0.34, 0.31, 0.38), tile);
	vec3 col = mix(dawn, dusk, team);
	// Камень неоднородный: пятна, зернистость, потёртости.
	col *= 0.85 + 0.25 * fbm(p * 0.7 + tile * 13.0);
	col *= 0.93 + 0.1 * value_noise(p * 6.0);
	// Мох и трава в швах и пятнами.
	float moss = smoothstep(0.55, 0.75, fbm(p * 0.25 + 5.0));
	vec3 moss_col = mix(vec3(0.36, 0.45, 0.20), vec3(0.20, 0.30, 0.27), team);
	col = mix(col, moss_col, max(moss * 0.35, seam * moss * 0.8));
	return col;
}

// --- Шейдер ------------------------------------------------------------------------------

void vertex() {
	vec3 world = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_xz = world.xz;
	world_y = world.y;
	world_normal = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec2 p = world_xz;
	// Сторона Зари — ниже диагонали (z > x). Мягкий переход у реки.
	float dawn_side = smoothstep(-14.0, 14.0, p.y - p.x);
	// Неровность краёв: один шум на все слои.
	float wobble = (fbm(p * 0.25) - 0.5) * 1.6;

	vec3 col = grass_color(p, dawn_side);
	float roughness = 0.92;
	float ao = 1.0;

	// Тропы в лесу — притоптанная трава.
	float dp = paths_distance(p) - path_width * 0.5 + wobble * 0.6;
	float path_mask = inside(dp, 0.7);
	vec3 path_col = mix(col * 0.8, dirt_color(p, dawn_side) * 0.9, 0.55);
	col = mix(col, path_col, path_mask);

	// Линии — утоптанная земля, по краю тёмная кайма примятой травы.
	float dl = lanes_distance(p) - lane_width * 0.5 + wobble;
	float lane_mask = inside(dl, 0.5);
	float rim = inside(abs(dl + 0.2) - 0.6, 0.5) * (1.0 - lane_mask * 0.6);
	col *= 1.0 - rim * 0.18;
	col = mix(col, dirt_color(p, dawn_side), lane_mask);
	roughness = mix(roughness, 0.97, lane_mask);

	// Берег реки — песок, к воде — мокрый и тёмный, под водой — дно.
	float dr = segment_distance(p, river_segment);
	float bank = inside(dr - river_width * 0.5 - 1.6 + wobble * 0.7, 0.6);
	vec3 sand = mix(vec3(0.58, 0.51, 0.36), vec3(0.70, 0.63, 0.45), fbm(p * 0.6));
	sand *= 0.92 + 0.12 * value_noise(p * 6.0);
	vec2 sc = cells(p * 2.5);
	sand = mix(sand, sand * (0.7 + 0.5 * sc.y), (1.0 - smoothstep(0.08, 0.15, sc.x)) * step(0.6, sc.y));
	float wet = inside(dr - river_width * 0.5 + 0.3, 0.8);
	sand = mix(sand, sand * 0.6, wet);
	vec3 riverbed = mix(vec3(0.25, 0.30, 0.26), vec3(0.42, 0.40, 0.30), fbm(p * 0.4));
	vec2 rc = cells(p * 1.1);
	riverbed = mix(riverbed, riverbed * 1.35, (1.0 - smoothstep(0.15, 0.3, rc.x)) * step(0.4, rc.y));
	sand = mix(sand, riverbed, inside(dr - river_width * 0.5 + 1.2, 1.0));
	col = mix(col, sand, bank);
	roughness = mix(roughness, mix(0.85, 0.35, wet), bank);

	// Базы — каменная мостовая поверх всего, бордюр — только по внешнему краю.
	float base_edge = 1e5;  // расстояние до края объединения всех площадок (< 0 — внутри)
	float team = 0.0;
	float team_edge = 1e5;
	for (int i = 0; i < 4; i++) {
		vec4 c = base_circles[i];
		if (c.z <= 0.0) continue;
		float d = length(p - c.xy) - c.z;
		if (d < team_edge) {
			team_edge = d;
			team = c.w;
		}
		base_edge = min(base_edge, d);
	}
	for (int i = 0; i < 2; i++) {
		float d = segment_distance(p, base_paths[i]) - base_path_width * 0.5;
		if (d < team_edge) {
			team_edge = d;
			team = float(i);
		}
		base_edge = min(base_edge, d);
	}
	float base_mask = inside(base_edge, 0.2);
	float seam;
	vec3 stone = stone_color(p, team, seam);
	stone *= 1.0 - seam * 0.42;
	// Линии внутри базы — дорожка из потёртого, более тёмного камня.
	float worn = inside(dl, 0.8);
	stone = mix(stone, stone * mix(vec3(0.78, 0.72, 0.64), vec3(1.25, 1.2, 1.32), team), worn * 0.8);
	// Бордюр: золотистый у Зари, тёмный у Мглы.
	float border = inside(abs(base_edge + 0.55) - 0.4, 0.1);
	vec3 border_col = mix(vec3(0.62, 0.49, 0.26), vec3(0.16, 0.14, 0.20), team);
	stone = mix(stone, border_col * (0.85 + 0.3 * value_noise(p * 4.0)), border);
	// Тень на траве вдоль бордюра.
	col *= 1.0 - inside(abs(base_edge - 0.3) - 0.3, 0.3) * 0.25;
	col = mix(col, stone, base_mask);
	roughness = mix(roughness, 0.8, base_mask);
	ao *= 1.0 - seam * base_mask * 0.5;

	// Обрывы ярусов — слоистый камень: у баз — камень плато своей команды, у реки — бурый.
	float steep = smoothstep(0.18, 0.38, 1.0 - world_normal.y);
	float strata = fbm(vec2(p.x + p.y, world_y * 6.0) * 0.9);
	vec3 earth_rock = mix(vec3(0.36, 0.31, 0.25), vec3(0.52, 0.46, 0.36), strata);
	vec3 base_rock = mix(vec3(0.55, 0.47, 0.36), vec3(0.24, 0.22, 0.30), team) * (0.75 + 0.4 * strata);
	vec3 rock = mix(earth_rock, base_rock, base_mask);
	rock *= 0.82 + 0.18 * sin(world_y * 18.0 + strata * 4.0);
	col = mix(col, rock, steep);
	roughness = mix(roughness, 0.9, steep);
	// Верхняя кромка обрыва чуть светлее, подножие — в тени.
	ao *= mix(1.0, 0.75, steep * (1.0 - smoothstep(-0.9, 1.6, world_y)));

	// Край карты — густая тень под стеной леса.
	float edge = max(abs(p.x), abs(p.y)) - (map_half - border_width);
	col *= 1.0 - smoothstep(-6.0, 2.0, edge) * 0.45;

	ALBEDO = to_linear(col);
	ROUGHNESS = roughness;
	SPECULAR = 0.3;
	AO = ao;
	AO_LIGHT_AFFECT = 0.5;
}
