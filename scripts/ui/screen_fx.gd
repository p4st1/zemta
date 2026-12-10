class_name ScreenFx
extends Node
## Эффекты на весь экран:
##   - начало матча: экран плавно проявляется из чёрного;
##   - смерть своего героя: мир слегка теряет цвет, по краям экрана — кровь.
##     Интерфейс (HUD) остаётся цветным. После возрождения эффект плавно уходит.
##
## Использование: var fx := ScreenFx.new(); add_child(fx); fx.setup(hud_layer) — экран сразу чёрный;
##                когда карта и герои готовы — fx.start(player_hero): проявление и слежка за смертью.
##                Подготовка (Pregame) идёт до героев — тогда сначала fx.reveal(), позже start.

## Сколько длится проявление из чёрного.
const FADE_IN_TIME := 1.6
## Короткая пауза в полной темноте, пока прогреваются шейдеры и тени.
const FADE_IN_DELAY := 0.25
## Как быстро наступает и уходит эффект смерти.
const DEATH_IN_TIME := 0.8
const DEATH_OUT_TIME := 0.6

const DEATH_SHADER := preload("res://shaders/death_overlay.gdshader")

var hero: Hero = null
## Сила эффекта смерти сейчас (0..1), для тестов.
var death_amount := 0.0

var _black: ColorRect = null
var _death: ColorRect = null
var _death_tween: Tween = null
var _revealing := false


func setup(hud_layer: CanvasLayer) -> void:
	# Смерть — самым первым узлом HUD: весь интерфейс рисуется поверх, а шейдер видит
	# под собой только мир.
	_death = ColorRect.new()
	_death.name = "DeathOverlay"
	_death.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_death.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var material := ShaderMaterial.new()
	material.shader = DEATH_SHADER
	_death.material = material
	_death.visible = false
	hud_layer.add_child(_death)
	hud_layer.move_child(_death, 0)
	_set_death_amount(0.0)

	# Чёрный экран — над всем, на своём слое.
	var top := CanvasLayer.new()
	top.name = "FadeLayer"
	top.layer = 100
	add_child(top)
	_black = ColorRect.new()
	_black.name = "FadeFromBlack"
	_black.color = Color.BLACK
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_black.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	top.add_child(_black)


## Карта и герои готовы: экран проявляется, эффект смерти следит за героем.
## instant — без проявления (снимки экрана для отладки).
func start(p_hero: Hero, instant := false) -> void:
	hero = p_hero
	if hero != null:
		hero.died.connect(_on_hero_died)
		hero.respawned.connect(_on_hero_respawned)
	reveal(instant)


## Проявление из чёрного (один раз; повторный вызов ничего не делает).
func reveal(instant := false) -> void:
	if not is_instance_valid(_black) or _revealing:
		return
	_revealing = true
	var top := _black.get_parent()
	if instant:
		top.queue_free()
		return
	var tween := _black.create_tween()
	tween.tween_interval(FADE_IN_DELAY)
	tween.tween_property(_black, "color:a", 0.0, FADE_IN_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_callback(top.queue_free)


## Проявление из чёрного ещё идёт (0 — уже всё видно).
func get_black_alpha() -> float:
	return _black.color.a if is_instance_valid(_black) else 0.0


func _on_hero_died(_unit: Unit, _killer: Unit) -> void:
	_animate_death(1.0, DEATH_IN_TIME)


func _on_hero_respawned(_hero: Hero) -> void:
	_animate_death(0.0, DEATH_OUT_TIME)


func _animate_death(target: float, time: float) -> void:
	if _death_tween != null:
		_death_tween.kill()
	_death.visible = true
	_death_tween = _death.create_tween()
	_death_tween.tween_method(_set_death_amount, death_amount, target, time) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	if target <= 0.0:
		_death_tween.tween_callback(func() -> void: _death.visible = false)


func _set_death_amount(value: float) -> void:
	death_amount = value
	(_death.material as ShaderMaterial).set_shader_parameter("amount", value)
