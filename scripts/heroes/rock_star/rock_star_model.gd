class_name RockStarModel
extends HeroModel
## Внешний вид The Rock Star: звезда (rock_star.glb) со скелетом, клипами idle, walk, roll,
## attack_right/left, hide, death и shape key Blink, плюс отдельный камень (rock.glb) —
## укрытие Q и «колесо» ульты. Удары чередуются: правой, левой. Шаги — в такт клипу walk.
## Только картинка: что происходит в игре, решает RockStar.

const STAR_MODEL := preload("res://assets/heroes/rock_star/rock_star.glb")
const ROCK_MODEL := preload("res://assets/heroes/rock_star/rock.glb")
const STRIKE_TIME := 0.4
## Касание земли в клипе walk (сек): левая и правая нога в самой нижней точке.
const STEP_TIME_LEFT := 0.20
const STEP_TIME_RIGHT := 0.55

var star: RockStar = null
## Каким кулаком идёт текущий удар (для звука попадания).
var strike_right := true

var _rock: Node3D = null
var _brain_holder: BoneAttachment3D = null
var _height_tween: Tween = null
var _squash_tween: Tween = null
var _pop_tween: Tween = null
var _hidden := false
var _punch_right := true


func _init(p_hero: RockStar) -> void:
	super(p_hero)
	star = p_hero
	blend_time = 0.16
	move_clip = &"walk"
	move_reference_speed = 3.05


## Звезда (узел тела — Star) и отдельный камень.
func build() -> Node3D:
	var root := Node3D.new()
	root.add_child(_load_body(STAR_MODEL, "Star", [&"idle", &"walk", &"roll"]))
	_setup_blink(_model_mesh(_body))
	_brain_holder = _socket(&"brain_socket", "BrainHolder")

	_rock = ROCK_MODEL.instantiate() as Node3D
	_rock.name = "Rock"
	_rock.hide()
	root.add_child(_rock)
	_model_mesh(_rock)
	return root


## Куда «садится» запасной мозг (см. RockStar.BrainModifier); null — модели ещё нет.
func get_brain_holder() -> Node3D:
	return _brain_holder


## Под камнем (Q): звезда ныряет (клип hide), камень вырастает над ней.
func set_hidden(hidden: bool) -> void:
	if _body == null or _hidden == hidden:
		return
	_hidden = hidden
	_rock.visible = hidden or star.is_rolling()
	if hidden:
		_rock.position = Vector3(0.0, 0.45, 0.0)
		_pop_rock(Vector3.ONE * 1.15)
		if not hero.is_dead:
			_play_visual(&"hide")
	else:
		_body.show()
		if not hero.is_dead:
			_play_locomotion()


## Катание (R): звезда запрыгивает на камень.
func set_rolling(rolling: bool) -> void:
	if _body == null:
		return
	if _height_tween != null:
		_height_tween.kill()
	_height_tween = hero.create_tween()
	_height_tween.tween_property(_body, "position:y", RockStar.ROCK_RADIUS * 1.75 if rolling else 0.0, 0.25) \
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
	if _body == null:
		return
	if _squash_tween != null:
		_squash_tween.kill()
	_squash_tween = hero.create_tween()
	_squash_tween.tween_property(_body, "scale", Vector3(1.25, 0.8, 1.25), 0.08)
	_squash_tween.tween_property(_body, "scale", Vector3.ONE, 0.2) \
		.set_trans(Tween.TRANS_ELASTIC).set_ease(Tween.EASE_OUT)


func _pop_rock(target_scale: Vector3) -> void:
	if _pop_tween != null:
		_pop_tween.kill()
	_rock.scale = target_scale * 0.3
	_pop_tween = hero.create_tween()
	_pop_tween.tween_property(_rock, "scale", target_scale, 0.25) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# --- Анимация -----------------------------------------------------------------------

## Клипы, катящийся камень, моргание и шаги каждый кадр.
func animate(delta: float) -> void:
	if _animation == null or hero.is_dead or _hidden:
		return
	if star.is_rolling():
		_rock.rotate_x(-hero.get_move_speed() / RockStar.ROCK_RADIUS * delta)
	var clip := _animation.current_animation
	if clip != &"attack_right" and clip != &"attack_left":
		_play_locomotion()
	_update_steps([[STEP_TIME_LEFT, RockStar.SOUND_STEP_LEFT], [STEP_TIME_RIGHT, RockStar.SOUND_STEP_RIGHT]])
	_update_blink(delta)


## Удары чередуются; кадр контакта должен совпадать с концом игрового замаха.
func play_attack(_target: Unit) -> void:
	strike_right = _punch_right
	_punch_right = not _punch_right
	if _animation == null or star.is_rolling() or _hidden or hero.is_dead:
		return
	var clip := &"attack_right" if strike_right else &"attack_left"
	_play_strike(clip, STRIKE_TIME, false)


## Смерть: звезда могла уйти под камень — показываем её на время падения.
func on_death() -> void:
	if _animation != null:
		_body.show()
	super()


func on_respawned() -> void:
	_hidden = false
	_rock.hide()
	_body.show()
	if _height_tween != null:
		_height_tween.kill()
	if _squash_tween != null:
		_squash_tween.kill()
	_body.position.y = 0.0
	_body.scale = Vector3.ONE
	super()


func _play_locomotion() -> void:
	if star.is_rolling():
		_play_visual(&"roll")
	else:
		super()


func _on_clip_finished(clip: StringName) -> void:
	if clip == &"hide" and _hidden:
		_body.hide()


func _model_mesh(model: Node3D) -> MeshInstance3D:
	var instance := model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	use_vertex_colors(instance)
	return instance
