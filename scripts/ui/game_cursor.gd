class_name GameCursor
extends RefCounted
## Курсоры игры нужного размера (Settings.cursor_size).
##
##   жёлтая латная перчатка  — обычный курсор (CURSOR_ARROW);
##   красная латная перчатка — выбор цели атаки (ATTACK_SHAPE, см. attack_shape());
##   прицел                  — выбор цели способности или предмета (CURSOR_CROSS).
##
## Размер 0 — системные курсоры, как в ОС. Остальные — SIZES[i] пикселей.
## Перчатки — картинки 256×256 из assets/ui/cursors, уменьшаются под размер;
## прицел рисуется по формам (контур + заливка) со сглаживанием 4×4.

const SIZE_NAMES: Array[String] = ["Системный", "Обычный", "Большой", "Очень большой"]
const SIZES: Array[int] = [0, 32, 48, 64]

const HAND_DEFAULT := "res://assets/ui/cursors/cursor_default.png"
const HAND_ATTACK := "res://assets/ui/cursors/cursor_attack.png"
## Кончик пальца перчатки — доля стороны картинки (в 256×256 это ~(6, 6)).
const HAND_HOTSPOT := Vector2(6.0, 6.0) / 256.0
## Форма курсора под атаку. Своей формы для атаки в Godot нет, берём ту, что больше
## нигде не используется; в системном режиме атака показывается прицелом.
const ATTACK_SHAPE := Input.CURSOR_HELP

const OUTLINE := Color(0.07, 0.05, 0.03)
const TARGET := Color(0.95, 0.30, 0.24)

const SUPERSAMPLE := 4


## Ставит курсоры выбранного размера (0 — системные).
static func apply(size_index: int) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var pixels: int = SIZES[clampi(size_index, 0, SIZES.size() - 1)]
	if pixels <= 0:
		Input.set_custom_mouse_cursor(null, Input.CURSOR_ARROW)
		Input.set_custom_mouse_cursor(null, ATTACK_SHAPE)
		Input.set_custom_mouse_cursor(null, Input.CURSOR_CROSS)
		return
	var hotspot := (HAND_HOTSPOT * pixels).round()
	Input.set_custom_mouse_cursor(make_hand(HAND_DEFAULT, pixels), Input.CURSOR_ARROW, hotspot)
	Input.set_custom_mouse_cursor(make_hand(HAND_ATTACK, pixels), ATTACK_SHAPE, hotspot)
	Input.set_custom_mouse_cursor(make_target(pixels), Input.CURSOR_CROSS, Vector2(pixels, pixels) * 0.5)


## Форма курсора для выбора цели атаки: красная перчатка, а у системных — прицел.
static func attack_shape() -> Input.CursorShape:
	return Input.CURSOR_CROSS if Settings.cursor_size <= 0 else ATTACK_SHAPE


## Перчатка из файла path, уменьшенная до pixels×pixels.
static func make_hand(path: String, pixels: int) -> Image:
	var image: Image = (load(path) as Texture2D).get_image()
	image.decompress()
	image.convert(Image.FORMAT_RGBA8)
	image.resize(pixels, pixels, Image.INTERPOLATE_LANCZOS)
	return image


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

