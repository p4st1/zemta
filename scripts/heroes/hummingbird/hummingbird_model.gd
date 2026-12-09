class_name HummingbirdModel
extends HeroModel
## Внешний вид Колибри: модель assets/heroes/hummingbird/hummingbird.glb (собирает
## tools/blender/hummingbird.py по заданию tasks/gpt_model_hummingbird.md) со скелетом,
## клипами idle, fly, attack_1/2, cast, dash, death и shape key Blink.
## Только картинка: что происходит в игре, решает Hummingbird.

const MODEL := preload("res://assets/heroes/hummingbird/hummingbird.glb")
## Сверху птица должна читаться не мельче других героев.
const VISUAL_SCALE := 1.35
## Кадр укола в клипах attack_1/attack_2 (9-й из 30 в секунду).
const STRIKE_TIME := 0.3

var _second_strike := false


func _init(p_hero: Hummingbird) -> void:
	super(p_hero)
	blend_time = 0.12
	move_clip = &"fly"
	move_reference_speed = 3.15


func build() -> Node3D:
	var root := Node3D.new()
	root.add_child(_load_body(MODEL, "Model", [&"idle", &"fly"]))
	_body.scale = Vector3.ONE * VISUAL_SCALE
	for instance: MeshInstance3D in _body.find_children("*", "MeshInstance3D", true, false):
		use_vertex_colors(instance)
		# Веера крыльев полупрозрачные: тень от них была бы сплошной.
		if instance.name.begins_with("WingBlur"):
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_setup_blink(_body.find_child("Hummingbird", true, false) as MeshInstance3D)
	return root


## Точка кончика клюва в мире (для эффектов удара).
func get_beak_tip() -> Vector3:
	var skeleton := _skeleton()
	var bone := skeleton.find_bone("beak_tip")
	return skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin


# --- Анимация -----------------------------------------------------------------------

func animate(delta: float) -> void:
	if _animation == null or hero.is_dead:
		return
	var clip := _animation.current_animation
	if clip != &"attack_1" and clip != &"attack_2" and clip != &"cast" and clip != &"dash":
		_play_locomotion()
	_update_blink(delta)


## Укол клювом: два клипа по очереди, кадр укола совпадает с концом игрового замаха.
func play_attack(_target: Unit) -> void:
	if _animation == null or hero.is_dead:
		return
	var clip := &"attack_2" if _second_strike else &"attack_1"
	_second_strike = not _second_strike
	_play_strike(clip, STRIKE_TIME)


func play_cast(ability: Ability) -> void:
	# У рывка свой клип (play_dash), его не перебиваем.
	if _animation != null and not hero.is_dead and not ability is Hummingbird.SwiftDash:
		_play_visual(&"cast", 1.0, true)


## Рывок (W): короткий клип «стрелой».
func play_dash() -> void:
	if _animation != null and not hero.is_dead:
		_play_visual(&"dash", 1.0, true)


func on_death() -> void:
	if _animation == null:
		return
	hero._visual.show()
	_play_visual(&"death", 1.0, true)


## Удар, жест или рывок доиграли — снова полёт или зависание.
func _on_clip_finished(_clip: StringName) -> void:
	if not hero.is_dead:
		_play_locomotion()


## Повтор того же клипа (второй укол подряд) — с первого кадра, без плавного перехода назад.
func _play_visual(clip: StringName, speed: float = 1.0, restart := false) -> void:
	if _animation.current_animation != clip or restart:
		_animation.speed_scale = 1.0
		_animation.play(clip, blend_time, speed)
		if restart:
			_animation.seek(0.0, true)
