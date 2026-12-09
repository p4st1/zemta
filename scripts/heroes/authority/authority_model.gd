class_name AuthorityModel
extends RefCounted
## Внешний вид Authority: модель из Blender (tools/blender/authority.py) со скелетом и клипами,
## поверх неё — цепь между наручниками (звенья из кода: её длина меняется вместе с позой рук).
## Клипы, моргание, шаги. Только картинка: что происходит в игре, решает Authority.

const CHAIN_LINKS := 9
## Модель (tools/blender/authority.py): скелет и клипы idle, walk, attack, cast, pull,
## sit, hide, death; сокеты cuff.L/R, head_socket, mug_socket; shape key Blink.
const AUTHORITY_MODEL := preload("res://assets/heroes/authority/authority.glb")
const ANIMATION_BLEND := 0.15
## Кадр удара в клипе attack (12 из 30 в секунду) — совпадает с концом игрового замаха.
const ATTACK_CONTACT_TIME := 12.0 / 30.0
## При какой скорости бега клип walk идёт с обычной скоростью.
const WALK_REFERENCE_SPEED := 3.0
const LOOPED_CLIPS: Array[StringName] = [&"idle", &"walk", &"pull", &"sit"]
## Касание земли в клипе walk (сек): левая и правая нога в самой нижней точке.
const STEP_TIMES: Array[float] = [0.02, 0.42]
## Шаги — тихо и «из-под ног» (SoundFx.play_near).
const STEP_VOLUME_DB := -4.0

static var _material_cache := {}

var hero: Authority = null
## Тянет цепь (ульта): клип pull. Ставит Authority.Humiliate.
var pulling := false

var _body: Node3D = null
var _animation: AnimationPlayer = null
var _mesh: MeshInstance3D = null
var _blink_index := -1
var _blink_time := 0.0
var _blink_tween: Tween = null
## Точки на наручниках, между которыми висит цепь.
var _cuff_left: Node3D = null
var _cuff_right: Node3D = null
## Сокет в правой руке — туда ставится кружка чифира.
var _mug_holder: Node3D = null
var _chain: Array[Node3D] = []
## Позиция клипа walk в прошлом кадре (-1 — клип не играл): для шагов.
var _walk_position := -1.0


func _init(p_hero: Authority) -> void:
	hero = p_hero


## Середина между наручниками — откуда летит цепь ульты.
func get_chain_anchor() -> Vector3:
	if _cuff_left != null and _cuff_left.is_inside_tree():
		return (_cuff_left.global_position + _cuff_right.global_position) * 0.5
	return hero.global_position + Vector3(0, 1.2, 0)


## Собирает модель (вызывает Authority._build_visual).
func build() -> Node3D:
	var root := Node3D.new()
	_body = AUTHORITY_MODEL.instantiate() as Node3D
	_body.name = "Body"
	root.add_child(_body)

	_animation = _body.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for clip in LOOPED_CLIPS:
		_animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_mesh = _body.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	# Импорт Godot может пропустить цвет вершин у первого материала GLB (пятна на майке).
	var mesh := _mesh.mesh
	for surface in mesh.get_surface_count():
		var surface_material := mesh.surface_get_material(surface) as BaseMaterial3D
		if surface_material != null:
			surface_material.vertex_color_use_as_albedo = (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0
	_blink_index = _mesh.find_blend_shape_by_name(&"Blink")
	_blink_time = randf_range(2.5, 5.0)

	var skeleton := _body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	_cuff_left = _socket(skeleton, &"cuff.L")
	_cuff_right = _socket(skeleton, &"cuff.R")
	_mug_holder = _socket(skeleton, &"mug_socket")
	_build_chain()
	_animation.play(&"idle")
	_animation.animation_finished.connect(_on_animation_finished)
	return root


func _socket(skeleton: Skeleton3D, bone: StringName) -> BoneAttachment3D:
	var socket := BoneAttachment3D.new()
	socket.name = String(bone).replace(".", "_")
	socket.bone_name = bone
	skeleton.add_child(socket)
	return socket


func get_mug_holder() -> Node3D:
	return _mug_holder


func _build_chain() -> void:
	var link_mesh := TorusMesh.new()
	link_mesh.inner_radius = 0.016
	link_mesh.outer_radius = 0.034
	link_mesh.rings = 8
	link_mesh.ring_segments = 6
	for i in CHAIN_LINKS:
		var link := MeshInstance3D.new()
		link.mesh = link_mesh
		link.material_override = material(Authority.IRON_COLOR, 0.35)
		_body.add_child(link)
		_chain.append(link)


# --- Анимация -----------------------------------------------------------------------

## Удар двумя руками сразу (цепь!): кадр удара совпадает с концом игрового замаха.
func play_attack() -> void:
	if _animation == null or hero.is_dead:
		return
	_play_visual(&"attack", ATTACK_CONTACT_TIME / maxf(hero.get_attack_point_time(), 0.001), true)


## Жест рукой — только для загадки и шконки.
func play_cast(ability: Ability) -> void:
	if not hero.is_dead and (ability is Authority.Riddle or ability is Authority.UnderTheBunk):
		_play_visual(&"cast", 1.0, true)


## Клипы, моргание, цепь и шаги каждый кадр (зовёт Authority._process).
func animate(delta: float) -> void:
	if _animation == null or hero.is_dead:
		return
	var clip := _animation.current_animation
	if pulling:
		_play_visual(&"pull")
	elif Modifier.find_on(hero, &"chifir") != null:
		# Сидит на корточках и гоняет чефир.
		_play_visual(&"sit")
	elif (clip == &"attack" or clip == &"cast") and not hero.is_walking():
		pass  # даём доиграть удар или жест
	else:
		_play_locomotion()
	_update_blink(delta)
	_update_chain()
	_update_steps()


## Шаги: звук, когда клип walk проходит касание земли ногой.
func _update_steps() -> void:
	if _animation.current_animation != &"walk":
		_walk_position = -1.0
		return
	var now := _animation.current_animation_position
	var before := _walk_position
	_walk_position = now
	if before < 0.0:
		return
	for time in STEP_TIMES:
		# Клип зациклен: после конца позиция начинается заново.
		var crossed := (before < time and now >= time) if now >= before else (before < time or now >= time)
		if crossed:
			SoundFx.play_near(hero, Authority.SOUND_STEP, STEP_VOLUME_DB)


func _play_locomotion() -> void:
	# Шаги — по реальной скорости: упёрся в крипа — не шагает на месте.
	if hero.is_walking():
		_play_visual(&"walk")
		_animation.speed_scale = maxf(hero.visual_speed, 1.0) / WALK_REFERENCE_SPEED
	else:
		_play_visual(&"idle")


func _play_visual(clip: StringName, speed: float = 1.0, restart: bool = false) -> void:
	if _animation.current_animation == clip:
		if not restart:
			return
		_animation.stop(true)
	_animation.speed_scale = 1.0
	_animation.play(clip, ANIMATION_BLEND, speed)


func _update_blink(delta: float) -> void:
	if _blink_index < 0:
		return
	_blink_time -= delta
	if _blink_time <= 0.0:
		_blink_time = randf_range(2.5, 5.0)
		_blink_tween = hero.create_tween()
		var value := NodePath("blend_shapes/Blink")
		_blink_tween.tween_property(_mesh, value, 1.0, 0.055)
		_blink_tween.tween_interval(0.03)
		_blink_tween.tween_property(_mesh, value, 0.0, 0.075)


## Смерть: клип death (после него модель прячется).
func on_death() -> void:
	pulling = false
	if _animation != null:
		hero._visual.show()
		_play_visual(&"death")


func _on_animation_finished(clip: StringName) -> void:
	if clip == &"death" and hero.is_dead:
		hero._visual.hide()


## Возрождение: глаза открыты, снова idle.
func on_respawned() -> void:
	if _blink_tween != null:
		_blink_tween.kill()
	if _blink_index >= 0:
		_mesh.set_blend_shape_value(_blink_index, 0.0)
	_animation.stop()
	_play_visual(&"idle")


## Цепь провисает между наручниками; соседние звенья повёрнуты на 90°.
func _update_chain() -> void:
	if _chain.is_empty() or not _cuff_left.is_inside_tree():
		return
	var a := _body.to_local(_cuff_left.global_position)
	var b := _body.to_local(_cuff_right.global_position)
	var span := a.distance_to(b)
	var sag := clampf(0.55 - span, 0.06, 0.4) * 0.6
	var points: Array[Vector3] = []
	for i in CHAIN_LINKS + 1:
		var k := float(i) / CHAIN_LINKS
		points.append(a.lerp(b, k) + Vector3(0, -sag * 4.0 * k * (1.0 - k), 0))
	for i in CHAIN_LINKS:
		var from := points[i]
		var to := points[i + 1]
		var direction := to - from
		if direction.length_squared() < 0.000001:
			continue
		var link := _chain[i]
		var up := Vector3.UP if absf(direction.normalized().y) < 0.95 else Vector3.FORWARD
		var basis := Basis.looking_at(direction, up)
		if i % 2 == 1:
			basis = basis * Basis(Vector3.BACK, PI * 0.5)
		link.basis = basis
		link.scale = Vector3(1.0, 1.0, 1.4)
		link.position = (from + to) * 0.5


# --- Помощники ----------------------------------------------------------------------

static func material(color: Color, roughness: float) -> StandardMaterial3D:
	var key := "%s|%.2f" % [color.to_html(), roughness]
	if not _material_cache.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = roughness
		if roughness < 0.5:
			mat.metallic = 0.6
		_material_cache[key] = mat
	return _material_cache[key]


static func box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


static func sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	return mesh


static func cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 14
	return mesh
