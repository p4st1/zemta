class_name GameCursor
extends RefCounted
## Курсоры игры, нарисованные в коде, нужного размера (Settings.cursor_size).
##
##   стрелка — обычный курсор (CURSOR_ARROW);
##   прицел  — выбор цели атаки или способности (CURSOR_CROSS).
##
## Размер 0 — системные курсоры, как в ОС. Остальные — SIZES[i] пикселей.
## Картинки рисуются по формам (контур + заливка) со сглаживанием 4×4.

const SIZE_NAMES: Array[String] = ["Системный", "Обычный", "Большой", "Очень большой"]
const SIZES: Array[int] = [0, 32, 48, 64]

const FILL := Color(0.96, 0.90, 0.74)
const FILL_DARK := Color(0.80, 0.66, 0.40)
const OUTLINE := Color(0.07, 0.05, 0.03)
const TARGET := Color(0.95, 0.30, 0.24)

## Стрелка в единицах 32×32: остриё в (1, 1).
const ARROW := [
	Vector2(1, 1), Vector2(1, 24), Vector2(6.5, 18.5), Vector2(11, 28.5),
	Vector2(15, 26.6), Vector2(10.6, 17.4), Vector2(18.5, 17.4),
]
const SUPERSAMPLE := 4


## Ставит курсоры выбранного размера (0 — системные).
static func apply(size_index: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var pixels: int = SIZES[clampi(size_index, 0, SIZES.size() - 1)]
	if pixels <= 0:
		Input.set_custom_mouse_cursor(null, Input.CURSOR_ARROW)
		Input.set_custom_mouse_cursor(null, Input.CURSOR_CROSS)
		return
	var scale := pixels / 32.0
	Input.set_custom_mouse_cursor(make_arrow(pixels), Input.CURSOR_ARROW, Vector2(1, 1) * scale)
	Input.set_custom_mouse_cursor(make_target(pixels), Input.CURSOR_CROSS, Vector2(pixels, pixels) * 0.5)


## Стрелка: светлая заливка с тёплым низом и тёмный контур.
static func make_arrow(pixels: int) -> Image:
	var scale := pixels / 32.0
	var polygon := PackedVector2Array()
	for point: Vector2 in ARROW:
		polygon.append(point * scale)
	var border := 1.6 * scale
	return _render(pixels, func(p: Vector2) -> Color:
		var inside := Geometry2D.is_point_in_polygon(p, polygon)
		var edge := _distance_to_outline(p, polygon)
		if inside and edge > border:
			return FILL.lerp(FILL_DARK, clampf(p.y / (28.0 * scale), 0.0, 1.0) * 0.8)
		if inside or edge < border * 0.6:
			return OUTLINE
		return Color(0, 0, 0, 0))


## Прицел: красное кольцо с четырьмя чёрточками и точкой в центре, всё в тёмной обводке.
static func make_target(pixels: int) -> Image:
	var scale := pixels / 32.0
	var center := Vector2(pixels, pixels) * 0.5
	var radius := 9.0 * scale
	var stroke := 1.4 * scale
	var outline := stroke + 1.3 * scale
	var ticks: Array[PackedVector2Array] = []
	for direction: Vector2 in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		ticks.append(PackedVector2Array([center + direction * 5.0 * scale, center + direction * 14.0 * scale]))
	return _render(pixels, func(p: Vector2) -> Color:
		var d := absf(p.distance_to(center) - radius)
		for tick in ticks:
			d = minf(d, p.distance_to(Geometry2D.get_closest_point_to_segment(p, tick[0], tick[1])))
		d = minf(d, maxf(0.0, p.distance_to(center) - 0.6 * scale))
		if d < stroke:
			return TARGET
		if d < outline:
			return OUTLINE
		return Color(0, 0, 0, 0))


## Рисует картинку pixels×pixels: shade(точка) → цвет, сглаживание усреднением.
static func _render(pixels: int, shade: Callable) -> Image:
	var image := Image.create(pixels, pixels, false, Image.FORMAT_RGBA8)
	var samples := SUPERSAMPLE * SUPERSAMPLE
	for y in pixels:
		for x in pixels:
			var sum := Color(0, 0, 0, 0)
			for sy in SUPERSAMPLE:
				for sx in SUPERSAMPLE:
					var p := Vector2(x + (sx + 0.5) / SUPERSAMPLE, y + (sy + 0.5) / SUPERSAMPLE)
					var c: Color = shade.call(p)
					# Складываем с учётом прозрачности, чтобы края не темнели.
					sum += Color(c.r * c.a, c.g * c.a, c.b * c.a, c.a)
			if sum.a > 0.0:
				image.set_pixel(x, y, Color(sum.r / sum.a, sum.g / sum.a, sum.b / sum.a, sum.a / samples))
	return image


static func _distance_to_outline(p: Vector2, polygon: PackedVector2Array) -> float:
	var best := INF
	for i in polygon.size():
		var a := polygon[i]
		var b := polygon[(i + 1) % polygon.size()]
		best = minf(best, p.distance_to(Geometry2D.get_closest_point_to_segment(p, a, b)))
	return best
