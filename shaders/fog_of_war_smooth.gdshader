// Сглаживание тумана войны (FogOfWar._build_smoothing): один пиксель — одна клетка сетки 1×1 м.
// Каждый кадр плотность тумана тянется к цели — размытой сетке видимости:
//   • размытие по гауссу (7×7 клеток) — мягкий край ~4 м вместо ступенек и острых клиньев;
//   • изменение за кадр ограничено: область открывается за open_time, затягивается за close_time.
// Плотность хранится в альфе (0 — видно, 1 — туман) во float-буфере (use_hdr_2d, иначе медленное
// закрытие на высокой частоте кадров застревает на 8 битах). Прошлый кадр — второй буфер (пинг-понг).
shader_type canvas_item;
render_mode blend_disabled, unshaded;

// Сетка видимости: прошлый и текущий расчёт, смешиваются по blend (как раньше в fog_of_war).
uniform sampler2D fog_now : filter_nearest, repeat_disable;
uniform sampler2D fog_prev : filter_nearest, repeat_disable;
uniform float blend = 1.0;
// Альфа клетки в тумане (FOG_ALPHA / 255): по ней плотность приводится к 0..1.
uniform float fog_alpha = 0.59;
// Сглаженная плотность прошлого кадра.
uniform sampler2D history : filter_nearest, repeat_disable;
// На сколько плотность может упасть / вырасти за этот кадр (delta / время перехода).
uniform float open_step = 1.0;
uniform float close_step = 1.0;
uniform float blur_sigma = 1.5;

const int RADIUS = 3;

float raw_fog(vec2 uv) {
	float now = texture(fog_now, uv).a;
	float before = texture(fog_prev, uv).a;
	return clamp(mix(before, now, blend) / fog_alpha, 0.0, 1.0);
}

void fragment() {
	vec2 texel = 1.0 / vec2(textureSize(fog_now, 0));
	float total = 0.0;
	float weight_sum = 0.0;
	float k = -0.5 / (blur_sigma * blur_sigma);
	for (int y = -RADIUS; y <= RADIUS; y++) {
		for (int x = -RADIUS; x <= RADIUS; x++) {
			float w = exp(float(x * x + y * y) * k);
			total += raw_fog(UV + vec2(float(x), float(y)) * texel) * w;
			weight_sum += w;
		}
	}
	float target = total / weight_sum;
	float current = texture(history, UV).a;
	float fog = current + clamp(target - current, -open_step, close_step);
	COLOR = vec4(0.0, 0.0, 0.0, fog);
}
