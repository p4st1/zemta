class_name DuelView
extends Node2D
## Картинка мини-файтинга «Дуэль» на логическом холсте 320×180 (DESIGN.md 2.9).
##
## Рисует состояние DuelMatch: арену с параллаксом, бойцов, снаряды, эффекты, тряску
## и интерфейс (портреты, HP с остатком урона, таймер, объявления). Сам ничего не
## считает в бою — после каждого глобального тика окно вызывает observe(match), где
## подхватываются события тика (искры, пыль, тряска, звуки), затем queue_redraw().
##
## Масштабирование до экрана — у DuelWindow (SubViewport + nearest).

signal sound(kind: StringName)

const SIZE := Vector2i(320, 180)
const ROOT := "res://assets/duel/"
const FLOOR_Y := 164.0
const PIVOT := Vector2(64.0, 120.0)
const LAYERS := [["far", 0.35], ["architecture", 0.70], ["floor", 1.0]]

## Тряска (2.9): смещения по глобальным тикам.
const SHAKE_HEAVY: Array[Vector2] = [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1),
	Vector2(1, 0), Vector2(0, 0)]
const SHAKE_LIGHT: Array[Vector2] = [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 0)]

## Эффекты (fx/README.md): холст, опора; кадры 00–03 по 2/2/3/3 боевых тика.
const FX := {
	"hit": Vector2(12, 12), "hit_heavy": Vector2(20, 20), "block": Vector2(12, 12),
	"projectile_clash": Vector2(16, 16), "dust": Vector2(20, 37), "knockout": Vector2(32, 32),
}
const FX_TICKS: Array[int] = [2, 2, 3, 3]
## Попадание снаряда (pulse/hit) — холст 32×32, опора по центру.
const PULSE_HIT_PIVOT := Vector2(16, 16)
const PULSE_FLY_PIVOT := Vector2(12, 12)

## HP-полоски (2.9).
const HP_WIDTH := 104
const HP_TRAIL_WAIT := 12
const HP_TRAIL_SPEED := 2
const NAME_LIMIT := 17
const TIMER_WARN := Color("#E5AF65")
const NAME_COLOR := Color(0.93, 0.91, 0.84)

const LAYOUT := {
	"left": {"portrait": Rect2(4, 5, 24, 24), "frame": Vector2(3, 4), "hp_frame": Vector2(31, 7),
		"hp_fill": Vector2(33, 9), "name": Vector2(33, 22)},
	"right": {"portrait": Rect2(292, 5, 24, 24), "frame": Vector2(291, 4), "hp_frame": Vector2(181, 7),
		"hp_fill": Vector2(183, 9), "name": Vector2(183, 22)},
}
const TIMER_FRAME := Vector2(144, 4)
const TIMER_DIGITS := Vector2(149, 9)
const DIGIT_STEP := 12.0
const ANNOUNCE_CENTER := Vector2(160, 68)
const WINNER_NAME_Y := 92.0
const PERFECT_Y := 113.0
## Сколько тиков завершения показывать «ВРЕМЯ!» / «КО» перед «ПОБЕДА:».
const RESULT_LABEL_TICKS := 18

var duel: DuelMatch = null
## Перекраска бойцов: A, B ("tyler" — бордовый пиджак, "opponent" — синий).
var variants: Array[String] = ["tyler", "opponent"]
var names: Array[String] = ["Тайно Дернул", "Соперник"]
## Портреты 24×24 (null — пустая ячейка).
var portraits: Array[Texture2D] = [null, null]

## Эффекты: {kind, x, y, age, mirror}; age — в боевых тиках.
var _effects: Array[Dictionary] = []
var _shake: Array[Vector2] = []
var _shake_tick := 0
## Остаток урона на полосках: ширина и ожидание.
var _trail := [HP_WIDTH, HP_WIDTH]
var _trail_wait := [0, 0]
var _shown_width := [HP_WIDTH, HP_WIDTH]
var _was_airborne := [false, false]

static var _textures := {}
static var _font: Dictionary = {}


func setup(p_duel: DuelMatch) -> void:
	duel = p_duel
	_effects.clear()
	_shake.clear()
	for i in 2:
		_shown_width[i] = _hp_width(i)
		_trail[i] = _shown_width[i]
		_trail_wait[i] = 0
		_was_airborne[i] = false
	queue_redraw()


# =====================================================================================
# Ход времени: вызывается окном после каждого DuelMatch.step()
# =====================================================================================

func observe() -> void:
	if duel == null:
		return
	# Эффекты стоят в общем стопе: тик контакта показывает кадр 0, затем ждём стоп.
	var frozen := duel.stage == DuelMatch.Stage.FIGHT and duel.hitstop > 0
	if not frozen:
		for effect in _effects:
			effect["age"] += 1
		_effects.assign(_effects.filter(func(e: Dictionary) -> bool:
			return e["age"] < _effect_length(e["kind"])))
	_take_events()
	_track_landings()
	_advance_shake()
	_advance_hp()
	queue_redraw()


func _take_events() -> void:
	var knockout := false
	for event in duel.events:
		if event["type"] == "knockout":
			knockout = true
	var spark_used := false
	for event in duel.events:
		var kind: String = event["type"]
		var at := Vector2(event["x"], event["y"])
		match kind:
			"hit", "hit_heavy":
				# При KO эффект knockout заменяет обычную искру (fx/README).
				if knockout:
					if not spark_used:
						_add_effect("knockout", at)
						spark_used = true
				else:
					_add_effect(kind, at)
				_start_shake(SHAKE_HEAVY if kind == "hit_heavy" or knockout else SHAKE_LIGHT)
				sound.emit(&"hit_heavy" if kind == "hit_heavy" else &"hit")
			"block":
				_add_effect("block", at)
				sound.emit(&"block")
			"projectile_clash":
				_add_effect("projectile_clash", at)
				sound.emit(&"clash")
			"projectile_hit":
				_add_effect("pulse_hit", at)
			"knockout":
				sound.emit(&"knockout")
	if knockout and not spark_used:
		for event in duel.events:
			if event["type"] == "knockout":
				_add_effect("knockout", Vector2(event["x"], event["y"]))
				_start_shake(SHAKE_HEAVY)


## Пыль — при любом приземлении и на первом кадре knockdown.
func _track_landings() -> void:
	for i in 2:
		var f := duel.fighters[i]
		var airborne := f.is_airborne()
		if _was_airborne[i] and not airborne:
			_add_effect("dust", Vector2(f.x, FLOOR_Y))
			sound.emit(&"land")
		_was_airborne[i] = airborne


func _add_effect(kind: String, at: Vector2) -> void:
	_effects.append({"kind": kind, "x": at.x, "y": at.y, "age": 0})


func _effect_length(_kind: String) -> int:
	var total := 0
	for t in FX_TICKS:
		total += t
	return total


func _effect_frame(age: int) -> int:
	var passed := 0
	for i in FX_TICKS.size():
		passed += FX_TICKS[i]
		if age < passed:
			return i
	return FX_TICKS.size() - 1


func _start_shake(sequence: Array[Vector2]) -> void:
	_shake = sequence
	_shake_tick = 0


func _advance_shake() -> void:
	if _shake.is_empty():
		return
	_shake_tick += 1
	if _shake_tick >= _shake.size():
		_shake = []


func _shake_offset() -> Vector2:
	if _shake.is_empty():
		return Vector2.ZERO
	return _shake[mini(_shake_tick, _shake.size() - 1)]


## Остаток урона: держит старую длину 12 тиков, потом сходит на 2 px за тик.
func _advance_hp() -> void:
	for i in 2:
		var width := _hp_width(i)
		if width < _shown_width[i]:
			_trail_wait[i] = HP_TRAIL_WAIT
		_shown_width[i] = width
		if _trail[i] < width:
			_trail[i] = width
		if _trail_wait[i] > 0:
			_trail_wait[i] -= 1
		elif _trail[i] > width:
			_trail[i] = maxi(_trail[i] - HP_TRAIL_SPEED, width)


func _hp_width(i: int) -> int:
	var f := duel.fighters[i]
	if f.hp <= 0:
		return 0
	return ceili(float(HP_WIDTH) * f.hp / maxf(f.hp_max, 1.0))


# =====================================================================================
# Рисование
# =====================================================================================

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, SIZE), Color.BLACK)
	if duel == null:
		return
	var shake := _shake_offset()
	var camera := roundf(duel.camera_x)
	_draw_arena(shake)
	_draw_fighters(camera, shake)
	_draw_projectiles(camera, shake)
	_draw_effects(camera, shake)
	_draw_hud()


func _draw_arena(shake: Vector2) -> void:
	for layer in LAYERS:
		var texture := _texture("arena/%s.png" % layer[0])
		var at := Vector2(-roundf(duel.camera_x * layer[1]), 0.0) + shake
		draw_texture(texture, at)
		# Дальний слой непрозрачен: при тряске продлеваем крайние пиксели, без чёрной щели.
		if layer[0] == "far" and shake != Vector2.ZERO:
			var size := texture.get_size()
			if shake.x > 0:
				draw_texture_rect_region(texture, Rect2(at.x - 1, at.y, 1, size.y), Rect2(0, 0, 1, size.y))
			if shake.y > 0:
				draw_texture_rect_region(texture, Rect2(at.x, at.y - 1, size.x, 1), Rect2(0, 0, size.x, 1))
			if shake.y < 0:
				draw_texture_rect_region(texture, Rect2(at.x, at.y + size.y, size.x, 1),
					Rect2(0, size.y - 1, size.x, 1))


func _draw_fighters(camera: float, shake: Vector2) -> void:
	# Атакующий поверх получающего удар; при равенстве — A поверх B.
	var order := [1, 0]
	var b := duel.fighters[1]
	if b.state in ["attack", "air_attack"] and not duel.fighters[0].state in ["attack", "air_attack"]:
		order = [0, 1]
	for i in order:
		var f := duel.fighters[i]
		var texture := _texture("fighters/%s/%s/%02d.png" % [variants[i], f.anim, f.frame])
		if texture == null:
			continue
		var lift := 8.0 if f.state == "thrown" and f.state_tick >= 6 and f.state_tick < 12 else 0.0
		var at := Vector2(roundf(f.x) - camera, roundf(f.y) - lift) + shake
		draw_set_transform(at, 0.0, Vector2(f.facing, 1.0))
		draw_texture(texture, -PIVOT)
	draw_set_transform(Vector2.ZERO)


func _draw_projectiles(camera: float, shake: Vector2) -> void:
	for p in duel.projectiles:
		var owner_variant := variants[int(p["owner"])]
		var texture := _texture("fighters/%s/projectiles/pulse/fly/%02d.png" % [owner_variant, int(p["frame"])])
		if texture == null:
			continue
		var at := Vector2(roundf(p["x"]) - camera, roundf(p["y"])) + shake
		draw_set_transform(at, 0.0, Vector2(float(p["dir"]), 1.0))
		draw_texture(texture, -PULSE_FLY_PIVOT)
	draw_set_transform(Vector2.ZERO)


func _draw_effects(camera: float, shake: Vector2) -> void:
	for effect in _effects:
		var kind: String = effect["kind"]
		var frame := _effect_frame(effect["age"])
		var texture: Texture2D
		var pivot: Vector2
		if kind == "pulse_hit":
			texture = _texture("fighters/%s/projectiles/pulse/hit/%02d.png" % [variants[0], frame])
			pivot = PULSE_HIT_PIVOT
		else:
			texture = _texture("fx/%s/%02d.png" % [kind, frame])
			pivot = FX[kind]
		if texture == null:
			continue
		var at := Vector2(roundf(effect["x"]) - camera, roundf(effect["y"])) + shake
		draw_texture(texture, at - pivot)


# --- Интерфейс (неподвижен при тряске) --------------------------------------------------

func _draw_hud() -> void:
	_draw_nine_slice(_texture("ui/window_9slice.png"), Rect2(Vector2.ZERO, SIZE), 4)
	for i in 2:
		var side: Dictionary = LAYOUT["left" if i == 0 else "right"]
		var portrait_rect: Rect2 = side["portrait"]
		if portraits[i] != null:
			draw_texture_rect(portraits[i], portrait_rect, false)
		draw_texture(_texture("ui/portrait_frame.png"), side["frame"])
		draw_texture(_texture("ui/hp_frame.png"), side["hp_frame"])
		_draw_hp_fill(_texture("ui/hp_damage.png"), side["hp_fill"], _trail[i], i == 1)
		_draw_hp_fill(_texture("ui/hp_fill.png"), side["hp_fill"], _shown_width[i], i == 1)
		draw_text_5x7(names[i].left(NAME_LIMIT), side["name"], NAME_COLOR)
	_draw_timer()
	_draw_announcements()


## Левая заливка убывает справа, правая — слева (обрезка с левого края).
func _draw_hp_fill(texture: Texture2D, at: Vector2, width: int, from_right: bool) -> void:
	if width <= 0:
		return
	var height := texture.get_height()
	var source_x := HP_WIDTH - width if from_right else 0
	draw_texture_rect_region(texture, Rect2(at.x + source_x, at.y, width, height),
		Rect2(source_x, 0, width, height))


func _draw_timer() -> void:
	draw_texture(_texture("ui/timer_frame.png"), TIMER_FRAME)
	var seconds := clampi(duel.timer_seconds(), 0, 99)
	var warn := duel.stage == DuelMatch.Stage.FIGHT and seconds <= 5
	var color := TIMER_WARN if warn else Color.WHITE
	var text := "%02d" % seconds
	for i in 2:
		draw_texture(_texture("ui/digits/%s.png" % text[i]), TIMER_DIGITS + Vector2(DIGIT_STEP * i, 0), color)


func _draw_announcements() -> void:
	if duel.is_announcing():
		_draw_label("fight")
		return
	if duel.stage != DuelMatch.Stage.OUTRO and duel.stage != DuelMatch.Stage.DONE:
		return
	var tick := duel.outro_tick
	var cause: String = duel.result.get("cause", "")
	var winner: int = duel.result.get("winner", -1)
	if tick < RESULT_LABEL_TICKS:
		_draw_label("time" if cause.ends_with("timeout") else "ko")
		if cause == "knockout":
			_draw_winner_name(winner)
	else:
		if winner < 0:
			_draw_label("draw")
		else:
			_draw_label("victory")
			_draw_winner_name(winner)
		if duel.result.get("perfect", false):
			var perfect := _texture("ui/labels/perfect.png")
			draw_texture(perfect, Vector2(roundf(ANNOUNCE_CENTER.x - perfect.get_width() * 0.5), PERFECT_Y))


func _draw_label(id: String) -> void:
	var texture := _texture("ui/labels/%s.png" % id)
	if texture == null:
		return
	var at := ANNOUNCE_CENTER - texture.get_size() * 0.5
	draw_texture(texture, at.round())


func _draw_winner_name(winner: int) -> void:
	if winner < 0:
		return
	var text := names[winner].left(NAME_LIMIT)
	var width := text_width_5x7(text) * 2
	draw_text_5x7(text, Vector2(roundf(ANNOUNCE_CENTER.x - width * 0.5), WINNER_NAME_Y), NAME_COLOR, 2)


func _draw_nine_slice(texture: Texture2D, rect: Rect2, corner: float) -> void:
	if texture == null:
		return
	var src := texture.get_size()
	var xs := [0.0, corner, src.x - corner, src.x]
	var ys := [0.0, corner, src.y - corner, src.y]
	var dx := [rect.position.x, rect.position.x + corner, rect.end.x - corner, rect.end.x]
	var dy := [rect.position.y, rect.position.y + corner, rect.end.y - corner, rect.end.y]
	for row in 3:
		for col in 3:
			var source := Rect2(xs[col], ys[row], xs[col + 1] - xs[col], ys[row + 1] - ys[row])
			var target := Rect2(dx[col], dy[row], dx[col + 1] - dx[col], dy[row + 1] - dy[row])
			if source.has_area() and target.has_area():
				draw_texture_rect_region(texture, target, source)


# --- Шрифт 5×7 (fonts/duel_5x7.json) ----------------------------------------------------

func draw_text_5x7(text: String, at: Vector2, color: Color, scale := 1) -> void:
	var font := _get_font()
	var texture: Texture2D = font["texture"]
	var glyphs: Dictionary = font["glyphs"]
	var x := at.x
	for ch in text:
		var glyph: Dictionary = glyphs.get(ch, {})
		if glyph.is_empty():
			x += 6 * scale
			continue
		var source := Rect2(glyph["x"], glyph["y"], glyph["width"], glyph["height"])
		draw_texture_rect_region(texture, Rect2(Vector2(x, at.y), source.size * scale), source, color)
		x += float(glyph["advance"]) * scale


static func text_width_5x7(text: String) -> int:
	var glyphs: Dictionary = _get_font()["glyphs"]
	var width := 0
	for ch in text:
		width += int(glyphs.get(ch, {}).get("advance", 6))
	return width


static func _get_font() -> Dictionary:
	if _font.is_empty():
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ROOT + "fonts/duel_5x7.json"))
		_font = {"texture": load(ROOT + "fonts/duel_5x7.png"), "glyphs": data["glyphs"]}
	return _font


static func _texture(path: String) -> Texture2D:
	if not _textures.has(path):
		var full := ROOT + path
		_textures[path] = load(full) if ResourceLoader.exists(full) else null
	return _textures[path]
