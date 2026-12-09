class_name AryaModel
extends RefCounted
## Внешний вид Арьи: модель arya.glb со скелетом и клипами idle, run, attack_throw, cast,
## death; кинжал в руке (HandDagger) прячется, пока летит брошенный. Сверху — маска метки
## ульты (сокет mask_socket), кольцо у ног и цвет плаща, пока у неё чужие способности,
## и камень для чужого «Под камнем». Шаги — в такт клипу run.
## Только картинка: что происходит в игре, решает Arya. Волкодав — WolfModel ниже.

const ARYA_MODEL := preload("res://assets/heroes/arya/arya.glb")
const ROCK_MODEL_PATH := "res://assets/heroes/rock_star/rock.glb"
const ANIMATION_BLEND := 0.16
const RELEASE_TIME := 11.0 / 30.0
const DAGGER_RETURN_TIME := 0.88
const RUN_REFERENCE_SPEED := 2.95
## Касание земли в клипе run (сек): правая и левая нога в самой нижней точке.
const STEP_TIMES: Array[float] = [0.01, 0.31]
## Шаги — тихо и «из-под ног» (SoundFx.play_near).
const STEP_VOLUME_DB := -4.0

var hero: Arya = null

var _body: Node3D = null
var _rock: Node3D = null
var _cloak: MeshInstance3D = null
var _mask: Node3D = null
var _face_ring: MeshInstance3D = null
var _animation: AnimationPlayer = null
var _hand_dagger: Node3D = null
var _cloak_base_color: Color = Arya.CLOAK_COLOR
var _throw_released := false
## Позиция клипа run в прошлом кадре (-1 — клип не играл): для шагов.
var _run_position := -1.0


func _init(p_hero: Arya) -> void:
	hero = p_hero


## Собирает модель (вызывает Arya._build_visual).
func build() -> Node3D:
	var root := Node3D.new()
	_body = ARYA_MODEL.instantiate() as Node3D
	_body.name = "Body"
	root.add_child(_body)

	_animation = _body.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for clip: StringName in [&"idle", &"run"]:
		_animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_animation.animation_finished.connect(_on_animation_finished)

	_cloak = _body.find_child("Cloak", true, false) as MeshInstance3D
	var cloth := _cloak.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
	_cloak.material_override = cloth
	_cloak_base_color = cloth.albedo_color
	_hand_dagger = _body.find_child("HandDagger", true, false) as Node3D

	_rock = _build_hideout_rock()
	_rock.hide()
	root.add_child(_rock)

	# Маска над головой — пока действует метка ульты.
	_mask = Node3D.new()
	var skeleton := _body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var socket := BoneAttachment3D.new()
	socket.name = "MaskHolder"
	socket.bone_name = "mask_socket"
	skeleton.add_child(socket)
	var face := mesh(sphere(0.16), Arya.MASK_COLOR, Vector3.ZERO, true)
	face.scale = Vector3(0.8, 1.0, 0.35)
	_mask.add_child(face)
	for side in [-1.0, 1.0]:
		_mask.add_child(mesh(sphere(0.03), Color(0.05, 0.02, 0.08), Vector3(side * 0.05, 0.03, -0.05)))
	_mask.visible = false
	socket.add_child(_mask)

	# Кольцо у ног — пока у неё чужие способности (цвета жертвы).
	_face_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 0.65
	_face_ring.mesh = torus
	_face_ring.position.y = 0.05
	_face_ring.visible = false
	_face_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(_face_ring)
	return root


func _build_hideout_rock() -> Node3D:
	if ResourceLoader.exists(ROCK_MODEL_PATH, "PackedScene"):
		var scene := load(ROCK_MODEL_PATH) as PackedScene
		if scene != null:
			var rock := scene.instantiate() as Node3D
			rock.position.y = 0.36
			rock.scale = Vector3(0.90, 0.72, 0.90)
			var instance := rock.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
			var rock_mesh := instance.mesh as ArrayMesh
			# Импорт Godot может пропустить цвет вершин у первого материала GLB.
			for surface in rock_mesh.get_surface_count():
				var material := rock_mesh.surface_get_material(surface) as StandardMaterial3D
				material.vertex_color_use_as_albedo = (rock_mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0
			return rock

	var fallback := Node3D.new()
	var stone := mesh(sphere(0.75), RockStar.ROCK_COLOR, Vector3(0, 0.3, 0))
	stone.scale = Vector3(1.0, 0.65, 1.0)
	fallback.add_child(stone)
	return fallback


func start() -> void:
	_play_visual(&"idle")


## Для чужого «Под камнем»: прячется под камень.
func set_hidden(hidden: bool) -> void:
	if _body == null:
		return
	_body.visible = not hidden
	_rock.visible = hidden


## Маска над головой — пока действует метка ульты.
func show_mask(enabled: bool) -> void:
	if _mask == null:
		return
	_mask.visible = enabled
	if enabled:
		var tween := _mask.create_tween()
		_mask.scale = Vector3.ONE * 0.2
		tween.tween_property(_mask, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK)


## Кольцо у ног и плащ в цветах жертвы, пока у неё чужие способности (null — свои).
func set_disguise(color: Variant) -> void:
	if _face_ring == null:
		return
	_face_ring.visible = color != null
	if color != null:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 1.2
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_face_ring.material_override = material
		(_cloak.material_override as StandardMaterial3D).albedo_color = _cloak_base_color.lerp(color, 0.45)
	elif _cloak != null:
		(_cloak.material_override as StandardMaterial3D).albedo_color = _cloak_base_color


## Цвет «маскировки» под героя, у которого украдены способности.
static func guess_hero_color(victim: Hero) -> Color:
	if victim is RockStar:
		return RockStar.SKIN_COLOR
	if victim is Arya:
		return Arya.CLOAK_COLOR.lightened(0.3)
	return Color(0.7, 0.7, 0.7)


# --- Анимация -----------------------------------------------------------------------

func play_attack() -> void:
	if _animation == null or hero.is_dead:
		return
	_throw_released = false
	_hand_dagger.show()
	_play_visual(&"attack_throw", RELEASE_TIME / maxf(hero.get_attack_point_time(), 0.001), true)


## Кинжал вылетел (Arya._release_attack): снаряд и кинжал в руке меняются местами
## в один игровой кадр.
func release_dagger() -> void:
	if _animation != null and _animation.current_animation == &"attack_throw":
		_throw_released = true
		_hand_dagger.hide()


## Жест — только для волкодава и ульты.
func play_cast(ability: Ability) -> void:
	if not hero.is_dead and (ability is Arya.SummonWolfhound or ability is Arya.ThousandFaces):
		_hand_dagger.show()
		_play_visual(&"cast", 1.0, true)


## Клипы, маска, кольцо и шаги каждый кадр (зовёт Arya._process).
func animate(delta: float) -> void:
	if _animation == null or hero.is_dead:
		return
	match _animation.current_animation:
		&"attack_throw":
			if _throw_released:
				if _animation.current_animation_position >= DAGGER_RETURN_TIME:
					_hand_dagger.show()
			elif not hero.is_attacking():
				_play_locomotion()
		&"cast":
			pass
		_:
			_play_locomotion()

	_update_steps()
	if _mask.visible:
		_mask.rotation.y += delta * 2.0
	if _face_ring.visible:
		_face_ring.rotation.y += delta * 1.5


## Смерть: Hero прячет модель сразу — показываем, пока играет падение.
func on_death() -> void:
	if _animation != null:
		hero._visual.show()
		show_mask(false)
		_play_visual(&"death")


func on_respawned() -> void:
	_throw_released = false
	_hand_dagger.show()
	_animation.stop()
	_play_visual(&"idle")


func _on_animation_finished(clip: StringName) -> void:
	if clip == &"death" and hero.is_dead:
		hero._visual.hide()
	elif clip == &"attack_throw":
		_hand_dagger.show()


## Шаги: звук, когда клип run проходит касание земли ногой.
func _update_steps() -> void:
	if _animation.current_animation != &"run":
		_run_position = -1.0
		return
	var now := _animation.current_animation_position
	var before := _run_position
	_run_position = now
	if before < 0.0:
		return
	for time in STEP_TIMES:
		# Клип зациклен: после конца позиция начинается заново.
		var crossed := (before < time and now >= time) if now >= before else (before < time or now >= time)
		if crossed:
			SoundFx.play_near(hero, Arya.SOUND_STEP, STEP_VOLUME_DB)


func _play_locomotion() -> void:
	if hero.is_walking():
		_play_visual(&"run")
		_animation.speed_scale = maxf(hero.visual_speed, 1.0) / RUN_REFERENCE_SPEED
	else:
		_play_visual(&"idle")


func _play_visual(clip: StringName, speed: float = 1.0, restart: bool = false) -> void:
	if _animation.current_animation == clip:
		if not restart:
			return
		_animation.stop(true)
	_animation.speed_scale = 1.0
	_animation.play(clip, ANIMATION_BLEND, speed)


# --- Волкодав (Q) -------------------------------------------------------------------

## Волкодав из примитивов: лапы шагают по скорости, хвост виляет, при смерти падает набок.
class WolfModel extends RefCounted:
	const FUR_COLOR := Color(0.47, 0.47, 0.49)
	const FUR_DARK := Color(0.30, 0.30, 0.32)

	var wolf: Arya.Wolfhound = null
	var _visual: Node3D = null
	var _legs: Array[Node3D] = []
	var _tail: Node3D = null
	var _walk_phase := 0.0

	func _init(p_wolf: Arya.Wolfhound) -> void:
		wolf = p_wolf

	func build() -> Node3D:
		var root := Node3D.new()
		root.name = "Visual"
		# Туловище вдоль оси -Z (вперёд).
		var body := AryaModel.mesh(AryaModel.capsule(0.26, 1.05), FUR_COLOR, Vector3(0, 0.62, 0.05))
		body.rotation.x = PI * 0.5
		root.add_child(body)
		var chest := AryaModel.mesh(AryaModel.sphere(0.3), FUR_COLOR, Vector3(0, 0.68, -0.32))
		chest.scale = Vector3(1.0, 1.05, 0.9)
		root.add_child(chest)
		var head := AryaModel.mesh(AryaModel.sphere(0.2), FUR_COLOR, Vector3(0, 0.92, -0.58))
		root.add_child(head)
		var snout := AryaModel.mesh(AryaModel.box(Vector3(0.14, 0.12, 0.22)), FUR_DARK, Vector3(0, 0.86, -0.78))
		root.add_child(snout)
		root.add_child(AryaModel.mesh(AryaModel.sphere(0.04), Color(0.05, 0.05, 0.05), Vector3(0, 0.9, -0.9)))
		for side in [-1.0, 1.0]:
			var ear := AryaModel.mesh(AryaModel.cone(0.06, 0.16), FUR_DARK, Vector3(side * 0.1, 1.12, -0.55))
			root.add_child(ear)
			var eye := AryaModel.mesh(AryaModel.sphere(0.035), Color(1.0, 0.85, 0.2), Vector3(side * 0.08, 0.97, -0.74), true)
			root.add_child(eye)
		for x in [-0.15, 0.15]:
			for z in [-0.3, 0.38]:
				var pivot := Node3D.new()
				pivot.position = Vector3(x, 0.5, z)
				var leg := AryaModel.mesh(AryaModel.cylinder(0.06, 0.05, 0.5), FUR_DARK, Vector3(0, -0.25, 0))
				pivot.add_child(leg)
				root.add_child(pivot)
				_legs.append(pivot)
		_tail = Node3D.new()
		_tail.position = Vector3(0, 0.7, 0.62)
		var tail_mesh := AryaModel.mesh(AryaModel.capsule(0.06, 0.45), FUR_COLOR, Vector3(0, 0.05, 0.2))
		tail_mesh.rotation.x = PI * 0.35
		_tail.add_child(tail_mesh)
		root.add_child(_tail)
		_visual = root
		return root

	func animate(delta: float) -> void:
		if wolf.is_dead or _visual == null:
			return
		if wolf.is_walking():
			_walk_phase += delta * 14.0 * clampf(wolf.visual_speed / maxf(wolf.get_move_speed(), 0.1), 0.4, 1.5)
			for i in _legs.size():
				var phase := _walk_phase + (PI if i % 3 == 0 else 0.0)
				_legs[i].rotation.x = sin(phase) * 0.6
		else:
			for leg in _legs:
				leg.rotation.x = lerpf(leg.rotation.x, 0.0, delta * 10.0)
		_tail.rotation.y = sin(Time.get_ticks_msec() * 0.008) * 0.4

	## Падает набок и уходит под землю, потом волкодав исчезает.
	func play_death() -> void:
		var tween := wolf.create_tween()
		tween.tween_property(_visual, "rotation:z", PI * 0.5, 0.35)
		tween.tween_interval(0.8)
		tween.tween_property(_visual, "position:y", -1.0, 0.8)
		tween.tween_callback(wolf.queue_free)


# --- Помощники для простых мешей (маска, волкодав, кинжалы) ---------------------------

static func mesh(primitive: Mesh, color: Color, position := Vector3.ZERO, glow := false) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.8
	if glow:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 0.8
	var instance := MeshInstance3D.new()
	instance.mesh = primitive
	instance.material_override = material
	instance.position = position
	return instance


static func box(box_size: Vector3) -> BoxMesh:
	var primitive := BoxMesh.new()
	primitive.size = box_size
	return primitive


static func sphere(radius: float) -> SphereMesh:
	var primitive := SphereMesh.new()
	primitive.radius = radius
	primitive.height = radius * 2.0
	primitive.radial_segments = 16
	primitive.rings = 8
	return primitive


static func capsule(radius: float, height: float) -> CapsuleMesh:
	var primitive := CapsuleMesh.new()
	primitive.radius = radius
	primitive.height = height
	primitive.radial_segments = 12
	primitive.rings = 4
	return primitive


static func cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var primitive := CylinderMesh.new()
	primitive.top_radius = top
	primitive.bottom_radius = bottom
	primitive.height = height
	primitive.radial_segments = 12
	return primitive


static func cone(radius: float, height: float) -> CylinderMesh:
	return cylinder(0.0, radius, height)
