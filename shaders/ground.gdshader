shader_type spatial;
// Земля всей карты одним шейдером: трава, тропы леса, линии, берега реки и каменные базы.
// Трава, земля, плиты баз и кладка обрывов — рисованные текстуры; берег, дно реки
// и бордюр баз — процедурные.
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

// Текстуры земли (assets/environment/ground/, заданы в материале). Без source_color:
// цвета в шейдере считаются в sRGB и переводятся в линейные в конце.
uniform sampler2D grass_texture : filter_linear_mipmap_anisotropic, repeat_enable;       // трава Зари
uniform sampler2D dusk_grass_texture : filter_linear_mipmap_anisotropic, repeat_enable;  // трава Мглы
uniform sampler2D dirt_texture : filter_linear_mipmap_anisotropic, repeat_enable;        // линии и тропы
uniform sampler2D dawn_stone_texture : filter_linear_mipmap_anisotropic, repeat_enable;  // пол базы Зари
uniform sampler2D dusk_stone_texture : filter_linear_mipmap_anisotropic, repeat_enable;  // пол базы Мглы
uniform sampler2D cliff_texture : filter_linear_mipmap_anisotropic, repeat_enable;       // обрывы ярусов
// Сколько метров на один повтор каждой текстуры.
uniform float grass_tile = 12.0;
uniform float dirt_tile = 10.0;
uniform float stone_tile = 8.0;
uniform float cliff_tile = 4.0;
// Трава Зари: насыщенность текстуры (1 — как в файле) и оттенок (умножается на неё).
// Текстура ярче крон деревьев — приглушаем, чтобы деревья читались на фоне травы.
uniform float dawn_grass_saturation = 0.72;
uniform vec3 dawn_grass_tint = vec3(0.86, 0.84, 0.9);
// Оттенки (умножаются на текстуру; 1 — как в файле).
uniform vec3 dusk_grass_tint = vec3(0.6, 0.68, 0.74);
// Земля Зари: текстура очень рыжая — приглушаем насыщенность и яркость.
uniform float dawn_dirt_saturation = 0.62;
uniform vec3 dawn_dirt_tint = vec3(0.9, 0.86, 0.82);
// Земля Мглы — та же текстура, но выцветшая (dusk_dirt_saturation) и холоднее.
uniform float dusk_dirt_saturation = 0.35;
uniform vec3 dusk_dirt_tint = vec3(0.6, 0.6, 0.74);
// Плиты Зари в файле очень светлые — на солнце пересвечиваются.
uniform vec3 dawn_stone_tint = vec3(0.7, 0.68, 0.66);
uniform vec3 dusk_stone_tint = vec3(1.0, 1.0, 1.0);
// Обрывы: у реки и в лесу — бурый камень, у баз — в цвет плато своей команды.
uniform vec3 earth_cliff_tint = vec3(0.95, 0.88, 0.78);
uniform vec3 dawn_cliff_tint = vec3(1.12, 1.0, 0.82);
uniform vec3 dusk_cliff_tint = vec3(0.62, 0.56, 0.78);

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

// Природная текстура без заметного повтора: две выборки разного масштаба и поворота,
// смешанные крупным шумом (seed — чтобы у разных слоёв пятна не совпадали).
vec3 sample_organic(sampler2D tex, vec2 p, float tile, float seed) {
	float angle = 0.6;
	mat2 turn = mat2(vec2(cos(angle), sin(angle)), vec2(-sin(angle), cos(angle)));
	vec3 a = texture(tex, p / tile).rgb;
	vec3 b = texture(tex, turn * p / (tile * 1.37) + vec2(0.37, 0.71)).rgb;
	return mix(a, b, smoothstep(0.35, 0.65, fbm(p * 0.06 + seed)));
}

float luma(vec3 c) {
	return dot(c, vec3(0.299, 0.587, 0.114));
}

// Трава: Заря — grass_texture (приглушённая), Мгла — dusk_grass_texture.
// Сверху — крупные пятна оттенка и сухие проплешины.
vec3 grass_color(vec2 p, float dawn_side) {
	vec3 dawn_tex = sample_organic(grass_texture, p, grass_tile, 21.0);
	vec3 dawn = mix(vec3(luma(dawn_tex)), dawn_tex, dawn_grass_saturation) * dawn_grass_tint;
	vec3 dusk = sample_organic(dusk_grass_texture, p, grass_tile, 21.0) * dusk_grass_tint;
	vec3 col = mix(dusk, dawn, dawn_side);

	col *= 0.86 + 0.24 * fbm(p * 0.045);
	// Сухие желтоватые проплешины (рисунок травы остаётся).
	float dry = smoothstep(0.62, 0.75, fbm(p * 0.09 + 11.0));
	vec3 dry_col = mix(vec3(0.36, 0.38, 0.30), vec3(0.58, 0.55, 0.28), dawn_side) * luma(col) * 2.2;
	col = mix(col, dry_col, dry * 0.4);
	return col;
}

// Утоптанная земля линий и троп: у Мглы — выцветшая и холоднее.
vec3 dirt_color(vec2 p, float dawn_side) {
	vec3 tex = sample_organic(dirt_texture, p, dirt_tile, 4.0);
	vec3 dawn = mix(vec3(luma(tex)), tex, dawn_dirt_saturation) * dawn_dirt_tint;
	vec3 dusk = mix(vec3(luma(tex)), tex, dusk_dirt_saturation) * dusk_dirt_tint;
	vec3 col = mix(dusk, dawn, dawn_side);
	col *= 0.9 + 0.18 * fbm(p * 0.35);
	return col;
}

// Мостовая базы: плиты своей команды и редкие пятна мха.
vec3 stone_color(vec2 p, float team) {
	vec2 uv = p / stone_tile;
	vec3 dawn = texture(dawn_stone_texture, uv).rgb * dawn_stone_tint;
	vec3 dusk = texture(dusk_stone_texture, uv).rgb * dusk_stone_tint;
	vec3 col = mix(dawn, dusk, team);
	// Камень неоднородный: крупные пятна потёртости.
	col *= 0.9 + 0.16 * fbm(p * 0.3);
	float moss = smoothstep(0.6, 0.8, fbm(p * 0.25 + 5.0));
	vec3 moss_col = mix(vec3(0.36, 0.45, 0.20), vec3(0.20, 0.30, 0.27), team) * luma(col) * 2.0;
	col = mix(col, moss_col, moss * 0.3);
	return col;
}

// Обрыв — кладка cliff_texture, спроецированная на стенку сбоку (по X или по Z — смотря
// куда смотрит склон), чтобы ряды камней шли горизонтально.
vec3 cliff_color(vec2 p, float y) {
	float wx = abs(world_normal.x);
	float wz = abs(world_normal.z);
	float w = wx / max(wx + wz, 0.0001);
	vec3 side_x = texture(cliff_texture, vec2(p.y, -y) / cliff_tile).rgb;
	vec3 side_z = texture(cliff_texture, vec2(p.x, -y) / cliff_tile).rgb;
	return mix(side_z, side_x, w);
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
	vec3 stone = stone_color(p, team);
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

	// Обрывы ярусов — слоистый камень: у баз — камень плато своей команды, у реки — бурый.
	float steep = smoothstep(0.18, 0.38, 1.0 - world_normal.y);
	vec3 cliff = cliff_color(p, world_y);
	vec3 rock = cliff * mix(earth_cliff_tint, mix(dawn_cliff_tint, dusk_cliff_tint, team), base_mask);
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
