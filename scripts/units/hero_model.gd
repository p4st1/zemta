class_name HeroModel
extends RefCounted
## Внешний вид героя: модель и её анимация. Только картинка — что происходит в игре,
## решает сам герой (Hero). Герой создаёт модель в _init (model = XModel.new(self)),
## а Hero сам вызывает её: build() вместо заглушки, animate() каждый кадр, play_attack()
## и play_cast() по сигналам, on_death() и on_respawned().
##
## Здесь — общее для моделей из Blender (.glb со скелетом и клипами): загрузка, плавная
## смена клипов, бег по реальной скорости, удар в такт замаху, клип смерти, моргание
## (shape key Blink), сокеты на костях и шаги в такт клипу бега.

## Шаги — тихо и «из-под ног» (SoundFx.play_near).
const STEP_VOLUME_DB := -4.0

var hero: Hero = null

## Смена клипов — плавная, за столько секунд.
var blend_time := 0.15
## Клип бега и скорость героя (м/с), при которой он идёт со скоростью 1:
## ноги не скользят по земле.
var move_clip: StringName = &"run"
var move_reference_speed := 3.0
## Сколько глаза остаются закрытыми при моргании.
var blink_hold := 0.028

var _body: Node3D = null
var _animation: AnimationPlayer = null
var _blink_mesh: MeshInstance3D = null
var _blink_index := -1
var _blink_time := 0.0
var _blink_tween: Tween = null
## Позиция клипа бега в прошлом кадре (-1 — клип не играл): для шагов.
var _step_position := -1.0


func _init(p_hero: Hero) -> void:
	hero = p_hero


# --- Что вызывает Hero (наследники переопределяют) ------------------------------------

## Собирает модель; Hero добавляет её узлом "Visual".
func build() -> Node3D:
	return null


## Модель уже в дереве. Сразу в стойку: у героя-витрины в меню обработка выключена,
## и сам клип не пошёл бы.
func start() -> void:
	if _animation != null:
		_play_visual(&"idle")
		_animation.seek(0.0, true)


## Каждый кадр.
func animate(_delta: float) -> void:
	pass


func play_attack(_target: Unit) -> void:
	pass


func play_cast(_ability: Ability) -> void:
	pass


## Hero уже спрятал модель — показываем, пока играет клип падения
## (в конце он снова спрячет её: _on_animation_finished).
func on_death() -> void:
	if _animation == null:
		return
	hero._visual.show()
	_play_visual(&"death")


func on_respawned() -> void:
	_reset_blink()
	if _animation != null:
		_animation.stop()
		_play_visual(&"idle")


## Доиграл клип, кроме смерти (её обрабатывает база).
func _on_clip_finished(_clip: StringName) -> void:
	pass


# --- Помощники для наследников -------------------------------------------------------

## Модель из .glb: узел тела, его AnimationPlayer, зацикленные клипы.
func _load_body(scene: PackedScene, node_name: String, looped: Array[StringName]) -> Node3D:
	_body = scene.instantiate() as Node3D
	_body.name = node_name
	_animation = _body.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for clip in looped:
		_animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_animation.animation_finished.connect(_on_animation_finished)
	return _body


func _skeleton() -> Skeleton3D:
	return _body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D


## Узел, который следует за костью (держать предмет, прицепить эффект).
func _socket(bone: StringName, node_name := "") -> BoneAttachment3D:
	var socket := BoneAttachment3D.new()
	socket.name = node_name if node_name != "" else String(bone).replace(".", "_")
	socket.bone_name = bone
	_skeleton().add_child(socket)
	return socket


func _play_visual(clip: StringName, speed: float = 1.0, restart: bool = false) -> void:
	if _animation.current_animation == clip:
		if not restart:
			return
		_animation.stop(true)
	_animation.speed_scale = 1.0
	_animation.play(clip, blend_time, speed)


## Бег — по реальной скорости: упёрся в крипа — не бежит на месте.
func _play_locomotion() -> void:
	if hero.is_walking():
		_play_visual(move_clip)
		_animation.speed_scale = maxf(hero.visual_speed, 1.0) / move_reference_speed
	else:
		_play_visual(&"idle")


## Удар: кадр контакта (contact_time в клипе) совпадает с концом игрового замаха.
func _play_strike(clip: StringName, contact_time: float, restart := true) -> void:
	_play_visual(clip, contact_time / maxf(hero.get_attack_point_time(), 0.001), restart)


func _on_animation_finished(clip: StringName) -> void:
	if clip == &"death":
		if hero.is_dead:
			hero._visual.hide()
	else:
		_on_clip_finished(clip)


## Шаги: звук, когда клип бега проходит касание земли ногой.
## steps — пары [время в клипе, звук].
func _update_steps(steps: Array) -> void:
	if _animation.current_animation != move_clip:
		_step_position = -1.0
		return
	var now := _animation.current_animation_position
	var before := _step_position
	_step_position = now
	if before < 0.0:
		return
	for step: Array in steps:
		var time: float = step[0]
		# Клип зациклен: после конца позиция начинается заново.
		var crossed := (before < time and now >= time) if now >= before else (before < time or now >= time)
		if crossed:
			SoundFx.play_near(hero, step[1], STEP_VOLUME_DB)


# --- Моргание ------------------------------------------------------------------------

## Моргание через shape key Blink у этого меша (если ключа нет — не моргает).
func _setup_blink(mesh: MeshInstance3D) -> void:
	_blink_mesh = mesh
	_blink_index = mesh.find_blend_shape_by_name(&"Blink")
	if _blink_index >= 0:
		mesh.set_blend_shape_value(_blink_index, 0.0)
	_blink_time = randf_range(2.5, 5.0)


func _update_blink(delta: float) -> void:
	if _blink_index < 0:
		return
	_blink_time -= delta
	if _blink_time <= 0.0:
		_blink_time = randf_range(2.5, 5.0)
		_blink_tween = hero.create_tween()
		var value := NodePath("blend_shapes/Blink")
		_blink_tween.tween_property(_blink_mesh, value, 1.0, 0.055)
		_blink_tween.tween_interval(blink_hold)
		_blink_tween.tween_property(_blink_mesh, value, 0.0, 0.075)


## Глаза открыты, отсчёт до следующего моргания — заново.
func _reset_blink() -> void:
	if _blink_tween != null:
		_blink_tween.kill()
	if _blink_index >= 0:
		_blink_mesh.set_blend_shape_value(_blink_index, 0.0)
		_blink_time = randf_range(2.5, 5.0)


## В импорте glTF материал может не брать цвет вершин — включаем, где он есть.
static func use_vertex_colors(instance: MeshInstance3D) -> void:
	var mesh := instance.mesh as ArrayMesh
	if mesh == null:
		return
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as BaseMaterial3D
		if material != null:
			material.vertex_color_use_as_albedo = (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0
