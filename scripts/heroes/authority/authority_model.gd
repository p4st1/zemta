class_name AuthorityModel
extends HeroModel
## Внешний вид Authority: модель из Blender (tools/blender/authority.py) со скелетом и клипами,
## поверх неё — цепь между наручниками (звенья из кода: её длина меняется вместе с позой рук).
## Клипы, моргание, шаги. Только картинка: что происходит в игре, решает Authority.

const CHAIN_LINKS := 9
## Модель (tools/blender/authority.py): скелет и клипы idle, walk, attack, cast, pull,
## sit, hide, death; сокеты cuff.L/R, head_socket, mug_socket; shape key Blink.
const AUTHORITY_MODEL := preload("res://assets/heroes/authority/authority.glb")
## Кадр удара в клипе attack (12 из 30 в секунду) — совпадает с концом игрового замаха.
const ATTACK_CONTACT_TIME := 12.0 / 30.0
const LOOPED_CLIPS: Array[StringName] = [&"idle", &"walk", &"pull", &"sit"]
## Касание земли в клипе walk (сек): левая и правая нога в самой нижней точке.
const STEP_TIMES: Array[float] = [0.02, 0.42]

static var _material_cache := {}

## Тянет цепь (ульта): клип pull. Ставит Authority.Humiliate.
var pulling := false

## Точки на наручниках, между которыми висит цепь.
var _cuff_left: Node3D = null
var _cuff_right: Node3D = null
## Сокет в правой руке — туда ставится кружка чифира.
var _mug_holder: Node3D = null
var _chain: Array[Node3D] = []


func _init(p_hero: Authority) -> void:
	super(p_hero)
	blend_time = 0.15
	move_clip = &"walk"
	move_reference_speed = 3.0
	blink_hold = 0.03


## Середина между наручниками — откуда летит цепь ульты.
func get_chain_anchor() -> Vector3:
	if _cuff_left != null and _cuff_left.is_inside_tree():
		return (_cuff_left.global_position + _cuff_right.global_position) * 0.5
	return hero.global_position + Vector3(0, 1.2, 0)


func build() -> Node3D:
	var root := Node3D.new()
	root.add_child(_load_body(AUTHORITY_MODEL, "Body", LOOPED_CLIPS))
	var mesh := _body.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	# Импорт Godot может пропустить цвет вершин у первого материала GLB (пятна на майке).
	use_vertex_colors(mesh)
	_setup_blink(mesh)
	_cuff_left = _socket(&"cuff.L")
	_cuff_right = _socket(&"cuff.R")
	_mug_holder = _socket(&"mug_socket")
	_build_chain()
	return root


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
func play_attack(_target: Unit) -> void:
	if _animation == null or hero.is_dead:
		return
	_play_strike(&"attack", ATTACK_CONTACT_TIME)


## Жест рукой — только для загадки и шконки.
func play_cast(ability: Ability) -> void:
	if not hero.is_dead and (ability is Authority.Riddle or ability is Authority.UnderTheBunk):
		_play_visual(&"cast", 1.0, true)


## Клипы, моргание, цепь и шаги каждый кадр.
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
	_update_steps([[STEP_TIMES[0], Authority.SOUND_STEP], [STEP_TIMES[1], Authority.SOUND_STEP]])


## Смерть: цепь ульты уже оборвана — руки больше не тянут.
func on_death() -> void:
	pulling = false
	super()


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
