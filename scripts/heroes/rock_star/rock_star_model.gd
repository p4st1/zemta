class_name RockStarModel
extends RefCounted
## Внешний вид The Rock Star: звезда (rock_star.glb) со скелетом, клипами idle, walk, roll,
## attack_right/left, hide, death и shape key Blink, плюс отдельный камень (rock.glb) —
## укрытие Q и «колесо» ульты. Удары чередуются: правой, левой. Шаги — в такт клипу walk.
## Только картинка: что происходит в игре, решает RockStar.

const STAR_MODEL := preload("res://assets/heroes/rock_star/rock_star.glb")
const ROCK_MODEL := preload("res://assets/heroes/rock_star/rock.glb")
const ANIMATION_BLEND := 0.16
const STRIKE_TIME := 0.4
const WALK_REFERENCE_SPEED := 3.05
## Касание земли в клипе walk (сек): левая и правая нога в самой нижней точке.
const STEP_TIME_LEFT := 0.20
const STEP_TIME_RIGHT := 0.55
## Шаги — тихо и «из-под ног» (SoundFx.play_near).
const STEP_VOLUME_DB := -4.0

var hero: RockStar = null
## Каким кулаком идёт текущий удар (для звука попадания).
var strike_right := true

var _star: Node3D = null
var _rock: Node3D = null
var _animation: AnimationPlayer = null
var _star_mesh: MeshInstance3D = null
var _brain_holder: BoneAttachment3D = null
var _blink_index := -1
var _blink_time := 0.0
var _blink_tween: Tween = null
var _height_tween: Tween = null
var _squash_tween: Tween = null
var _pop_tween: Tween = null
var _hidden := false
var _punch_right := true
## Позиция клипа walk в прошлом кадре: ловим, когда она проходит момент шага.
var _walk_position := -1.0


func _init(p_hero: RockStar) -> void:
	hero = p_hero


## Собирает модель (вызывает RockStar._build_visual).
func build() -> Node3D:
	var root := Node3D.new()

	_star = STAR_MODEL.instantiate() as Node3D
	_star.name = "Star"
	root.add_child(_star)
	_animation = _star.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for clip: StringName in [&"idle", &"walk", &"roll"]:
		_animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_animation.animation_finished.connect(_on_animation_finished)
	_star_mesh = _model_mesh(_star)
	_blink_index = _star_mesh.find_blend_shape_by_name(&"Blink")
	_star_mesh.set_blend_shape_value(_blink_index, 0.0)
	_blink_time = randf_range(2.5, 5.0)

	var skeleton := _star.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	_brain_holder = BoneAttachment3D.new()
	_brain_holder.name = "BrainHolder"
	_brain_holder.bone_name = "brain_socket"
	skeleton.add_child(_brain_holder)

	_rock = ROCK_MODEL.instantiate() as Node3D
	_rock.name = "Rock"
	_rock.hide()
	root.add_child(_rock)
	_model_mesh(_rock)
	return root


func start() -> void:
	_play_visual(&"idle")


## Куда «садится» запасной мозг (см. RockStar.BrainModifier); null — модели ещё нет.
func get_brain_holder() -> Node3D:
	return _brain_holder


## Под камнем (Q): звезда ныряет (клип hide), камень вырастает над ней.
func set_hidden(hidden: bool) -> void:
	if _star == null or _hidden == hidden:
		return
	_hidden = hidden
	_rock.visible = hidden or hero.is_rolling()
	if hidden:
		_rock.position = Vector3(0.0, 0.45, 0.0)
		_pop_rock(Vector3.ONE * 1.15)
		if not hero.is_dead:
			_play_visual(&"hide")
	else:
		_star.show()
		if not hero.is_dead:
			_play_locomotion()


## Катание (R): звезда запрыгивает на камень.
func set_rolling(rolling: bool) -> void:
	if _star == null:
		return
	if _height_tween != null:
		_height_tween.kill()
	_height_tween = hero.create_tween()
	_height_tween.tween_property(_star, "position:y", RockStar.ROCK_RADIUS * 1.75 if rolling else 0.0, 0.25) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	if _hidden:
		return
	_rock.visible = rolling
	_rock.position = Vector3(0.0, RockStar.ROCK_RADIUS, 0.0)
	if rolling:
		_pop_rock(Vector3.ONE)
		_play_visual(&"roll")
	elif not hero.is_dead:
		_play_locomotion()


## Короткое «сплющивание» при отскоке.
func bounce_punch() -> void:
	if _star == null:
		return
	if _squash_tween != null:
		_squash_tween.kill()
	_squash_tween = hero.create_tween()
	_squash_tween.tween_property(_star, "scale", Vector3(1.25, 0.8, 1.25), 0.08)
	_squash_tween.tween_property(_star, "scale", Vector3.ONE, 0.2) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _pop_rock(target_scale: Vector3) -> void:
	if _pop_tween != null:
		_pop_tween.kill()
	_rock.scale = target_scale * 0.3
	_pop_tween = hero.create_tween()
	_pop_tween.tween_property(_rock, "scale", target_scale, 0.25) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# --- Анимация -----------------------------------------------------------------------

## Клипы, катящийся камень, моргание и шаги каждый кадр (зовёт RockStar._process).
func animate(delta: float) -> void:
	if _animation == null or hero.is_dead or _hidden:
		return
	if hero.is_rolling():
		_rock.rotate_x(-hero.get_move_speed() / RockStar.ROCK_RADIUS * delta)
	var clip := _animation.current_animation
	if clip != &"attack_right" and clip != &"attack_left":
		_play_locomotion()
	_update_steps()

	_blink_time -= delta
	if _blink_time <= 0.0:
		_blink_time = randf_range(2.5, 5.0)
		_blink_tween = hero.create_tween()
		var value := NodePath("blend_shapes/Blink")
		_blink_tween.tween_property(_star_mesh, value, 1.0, 0.055)
		_blink_tween.tween_interval(0.028)
		_blink_tween.tween_property(_star_mesh, value, 0.0, 0.075)


## Удары чередуются; кадр контакта должен совпадать с концом игрового замаха.
func play_attack() -> void:
	strike_right = _punch_right
	_punch_right = not _punch_right
	if _animation == null or hero.is_rolling() or _hidden or hero.is_dead:
		return
	var clip := &"attack_right" if strike_right else &"attack_left"
	_play_visual(clip, STRIKE_TIME / maxf(hero.get_attack_point_time(), 0.001))


## Смерть: Hero прячет модель сразу — показываем, пока играет падение.
func on_death() -> void:
	if _animation != null:
		hero._visual.show()
		_star.show()
		_play_visual(&"death")


func on_respawned() -> void:
	_hidden = false
	_rock.hide()
	_star.show()
	if _height_tween != null:
		_height_tween.kill()
	if _squash_tween != null:
		_squash_tween.kill()
	if _blink_tween != null:
		_blink_tween.kill()
	_star.position.y = 0.0
	_star.scale = Vector3.ONE
	_star_mesh.set_blend_shape_value(_blink_index, 0.0)
	_blink_time = randf_range(2.5, 5.0)
	_animation.stop()
	_play_visual(&"idle")


func _play_locomotion() -> void:
	if hero.is_rolling():
		_play_visual(&"roll")
	elif hero.is_walking():
		_play_visual(&"walk")
		_animation.speed_scale = maxf(hero.visual_speed, 1.0) / WALK_REFERENCE_SPEED
	else:
		_play_visual(&"idle")


func _play_visual(clip: StringName, speed: float = 1.0) -> void:
	if _animation.current_animation != clip:
		_animation.speed_scale = 1.0
		_animation.play(clip, ANIMATION_BLEND, speed)


## Шаги: звук, когда клип walk проходит момент касания земли левой или правой ногой.
func _update_steps() -> void:
	if _animation.current_animation != &"walk":
		_walk_position = -1.0
		return
	var now := _animation.current_animation_position
	var before := _walk_position
	_walk_position = now
	if before < 0.0:
		return
	for step: Array in [[STEP_TIME_LEFT, RockStar.SOUND_STEP_LEFT], [STEP_TIME_RIGHT, RockStar.SOUND_STEP_RIGHT]]:
		var time: float = step[0]
		# Клип зациклен: после конца позиция начинается заново.
		var crossed := (before < time and now >= time) if now >= before else (before < time or now >= time)
		if crossed:
			SoundFx.play_near(hero, step[1], STEP_VOLUME_DB)


func _on_animation_finished(clip: StringName) -> void:
	if clip == &"death":
		if hero.is_dead:
			hero._visual.hide()
	elif clip == &"hide" and _hidden:
		_star.hide()


func _model_mesh(model: Node3D) -> MeshInstance3D:
	var instance := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var mesh := instance.mesh as ArrayMesh
	# В импорте glTF материал первой поверхности может игнорировать цвет вершин.
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as StandardMaterial3D
		material.vertex_color_use_as_albedo = (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0
	return instance
