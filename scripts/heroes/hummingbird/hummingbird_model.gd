class_name HummingbirdModel
extends RefCounted
## Внешний вид Колибри: модель assets/heroes/hummingbird/hummingbird.glb (собирает
## tools/blender/hummingbird.py по заданию tasks/gpt_model_hummingbird.md) со скелетом,
## клипами idle, fly, attack_1/2, cast, dash, death и shape key Blink.
## Только картинка: что происходит в игре, решает Hummingbird.

const MODEL := preload("res://assets/heroes/hummingbird/hummingbird.glb")
## Сверху птица должна читаться не мельче других героев.
const VISUAL_SCALE := 1.35
const ANIMATION_BLEND := 0.12
## Кадр укола в клипах attack_1/attack_2 (9-й из 30 в секунду).
const STRIKE_TIME := 0.3
## При какой скорости клип fly идёт с обычной скоростью.
const FLY_REFERENCE_SPEED := 3.15

var hero: Hummingbird = null

var _model: Node3D = null
var _animation: AnimationPlayer = null
var _mesh: MeshInstance3D = null
var _blink_index := -1
var _blink_time := 0.0
var _blink_tween: Tween = null
var _second_strike := false


func _init(p_hero: Hummingbird) -> void:
	hero = p_hero


## Собирает модель (вызывает Hummingbird._build_visual).
func build() -> Node3D:
	var root := Node3D.new()
	_model = MODEL.instantiate() as Node3D
	_model.name = "Model"
	_model.scale = Vector3.ONE * VISUAL_SCALE
	root.add_child(_model)
	_animation = _model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for clip: StringName in [&"idle", &"fly"]:
		_animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_animation.animation_finished.connect(_on_animation_finished)
	for instance: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		use_vertex_colors(instance)
		# Веера крыльев полупрозрачные: тень от них была бы сплошной.
		if instance.name.begins_with("WingBlur"):
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh = _model.find_child("Hummingbird", true, false) as MeshInstance3D
	_blink_index = _mesh.find_blend_shape_by_name(&"Blink")
	_mesh.set_blend_shape_value(_blink_index, 0.0)
	_blink_time = randf_range(2.5, 5.0)
	return root


## Сразу в позу idle: в меню герой стоит «манекеном» без обработки, и поза покоя
## модели (размах крыльев для рига) там выглядит странно.
func start() -> void:
	_play_visual(&"idle")
	_animation.seek(0.0, true)


## В импорте glTF материал может не брать цвет вершин (атрибут Tint) — включаем.
static func use_vertex_colors(instance: MeshInstance3D) -> void:
	var mesh := instance.mesh as ArrayMesh
	if mesh == null:
		return
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as StandardMaterial3D
		if material != null:
			material.vertex_color_use_as_albedo = (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0


## Точка кончика клюва в мире (для эффектов удара).
func get_beak_tip() -> Vector3:
	var skeleton := _model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var bone := skeleton.find_bone("beak_tip")
	return skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin


# --- Анимация -----------------------------------------------------------------------

## Клипы и моргание каждый кадр (зовёт Hummingbird._process).
func animate(delta: float) -> void:
	if _animation == null or hero.is_dead:
		return
	var clip := _animation.current_animation
	if clip != &"attack_1" and clip != &"attack_2" and clip != &"cast" and clip != &"dash":
		_play_locomotion()
	_blink_time -= delta
	if _blink_time <= 0.0:
		_blink_time = randf_range(2.5, 5.0)
		_blink_tween = hero.create_tween()
		var value := NodePath("blend_shapes/Blink")
		_blink_tween.tween_property(_mesh, value, 1.0, 0.055)
		_blink_tween.tween_interval(0.028)
		_blink_tween.tween_property(_mesh, value, 0.0, 0.075)


func _play_locomotion() -> void:
	if hero.is_walking():
		_play_visual(&"fly")
		_animation.speed_scale = maxf(hero.visual_speed, 1.0) / FLY_REFERENCE_SPEED
	else:
		_play_visual(&"idle")


func _play_visual(clip: StringName, speed: float = 1.0, restart := false) -> void:
	if _animation.current_animation != clip or restart:
		_animation.speed_scale = 1.0
		_animation.play(clip, ANIMATION_BLEND, speed)
		if restart:
			_animation.seek(0.0, true)


## Укол клювом: два клипа по очереди, кадр укола совпадает с концом игрового замаха.
func play_attack() -> void:
	if _animation == null or hero.is_dead:
		return
	var clip := &"attack_2" if _second_strike else &"attack_1"
	_second_strike = not _second_strike
	_play_visual(clip, STRIKE_TIME / maxf(hero.get_attack_point_time(), 0.001), true)


func play_cast(ability: Ability) -> void:
	# У рывка свой клип (play_dash), его не перебиваем.
	if _animation != null and not hero.is_dead and not ability is Hummingbird.SwiftDash:
		_play_visual(&"cast", 1.0, true)


## Рывок (W): короткий клип «стрелой».
func play_dash() -> void:
	if _animation != null and not hero.is_dead:
		_play_visual(&"dash", 1.0, true)


## Смерть: Hero прячет модель сразу — показываем, пока играет падение.
func on_death() -> void:
	if _animation == null:
		return
	hero._visual.show()
	_play_visual(&"death", 1.0, true)


func _on_animation_finished(clip: StringName) -> void:
	if clip == &"death":
		if hero.is_dead:
			hero._visual.hide()
	elif not hero.is_dead:
		_play_locomotion()


func on_respawned() -> void:
	if _blink_tween != null:
		_blink_tween.kill()
	_mesh.set_blend_shape_value(_blink_index, 0.0)
	_blink_time = randf_range(2.5, 5.0)
	_animation.stop()
	_play_visual(&"idle")
