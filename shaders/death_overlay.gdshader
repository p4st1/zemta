shader_type canvas_item;
// Свой герой мёртв: мир слегка серый и темнее, по краям экрана — кровь.
// Рисуется первым узлом HUD, поэтому под ним только мир, а интерфейс — поверх и цветной.

uniform float amount : hint_range(0.0, 1.0) = 0.0;
// Сколько цвета уходит (1 — совсем серый). «Чуть-чуть»: большая часть, но не весь.
uniform float desaturate = 0.5;
uniform float darken = 0.08;
uniform vec3 blood_color : source_color = vec3(0.42, 0.0, 0.02);
// Ширина кровавой кромки (доля меньшей стороны экрана).
uniform float blood_width = 0.13;
uniform sampler2D screen : hint_screen_texture, filter_linear_mipmap;

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	vec2 u = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), u.x),
			mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), u.x), u.y);
}

float fbm(vec2 p) {
	float value = 0.0;
	float scale = 0.5;
	for (int i = 0; i < 4; i++) {
		value += noise(p) * scale;
		p *= 2.1;
		scale *= 0.5;
	}
	return value;
}

void fragment() {
	vec3 world = texture(screen, SCREEN_UV).rgb;
	float grey = dot(world, vec3(0.299, 0.587, 0.114));
	vec3 color = mix(world, vec3(grey), desaturate * amount);
	color *= 1.0 - darken * amount;

	// Расстояние до ближайшего края в пикселях меньшей стороны — кромка одинаковая со всех сторон.
	vec2 size = 1.0 / SCREEN_PIXEL_SIZE;
	vec2 pixel = SCREEN_UV * size;
	float edge = min(min(pixel.x, size.x - pixel.x), min(pixel.y, size.y - pixel.y)) / min(size.x, size.y);
	// Рваный край: кровь заходит внутрь пятнами и потёками, медленно «дышит».
	// Пятна: в одних местах кровь почти у кромки, в других заходит далеко внутрь.
	float ragged = fbm(SCREEN_UV * vec2(5.0, 3.5) + vec2(0.0, TIME * 0.02));
	float spots = smoothstep(0.35, 0.75, ragged);
	// Потёки сверху вниз — узкие полосы.
	float drips = smoothstep(0.55, 0.85, fbm(vec2(SCREEN_UV.x * 30.0, 0.5))) * smoothstep(0.45, 0.0, SCREEN_UV.y);
	float pulse = 0.94 + 0.06 * sin(TIME * 2.2);
	float reach = blood_width * (0.25 + 1.6 * spots + 1.4 * drips) * pulse;
	float blood = 1.0 - smoothstep(reach * 0.45, reach, edge);
	// Мелкая крапинка — край не гладкий.
	blood *= 0.75 + 0.25 * noise(SCREEN_UV * size * 0.08);
	// В углах — гуще.
	vec2 corner = abs(SCREEN_UV - 0.5) * 2.0;
	blood = clamp(blood + smoothstep(0.75, 1.0, corner.x * corner.y) * 0.5, 0.0, 1.0);
	blood *= amount * 0.85;
	// Тёмная запёкшаяся середина пятен, светлее к краю.
	vec3 blood_tint = mix(blood_color * 1.6, blood_color * 0.45, smoothstep(0.3, 1.0, blood));
	color = mix(color, blood_tint, blood);

	COLOR = vec4(color, 1.0);
}
