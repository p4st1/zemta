class_name Projectile
extends Node3D
## Самонаводящийся снаряд: дальняя атака героя/крипа/башни или способность.
##
## Летит за целью, даже если та бежит. При попадании наносит урон и вызывает
## on_hit (для доп. эффектов: оглушение, замедление...). Если цель умерла или
## стала неуязвимой в полёте, снаряд долетает до её последней позиции и исчезает
## без урона.
##
## Пример:
##   Projectile.launch(attacker, target, 18.0, 50.0, Unit.DamageType.PHYSICAL)

const HIT_DISTANCE := 0.3
## На какой высоте над землёй (центр юнита) летит и попадает снаряд.
const DEFAULT_HIT_HEIGHT := 1.0
const MAX_LIFETIME := 10.0

var source: Unit = null
var target: Unit = null
var speed := 18.0
var damage := 0.0
var damage_type: Unit.DamageType = Unit.DamageType.PHYSICAL
## Вызывается при попадании: func(target: Unit, projectile: Projectile).
var on_hit: Callable = Callable()
var color := Color(1.0, 0.9, 0.6)
var size := 0.18
## Вид снаряда: &"orb" — светящийся шар, &"arrow" — стрела.
var style := &"orb"
## Шлейф: ширина (0 — без шлейфа), длительность в секундах и яркость.
var trail_width := -1.0
var trail_time := 0.22
var trail_energy := 2.2

var _last_target_point := Vector3.ZERO
var _target_lost := false
var _lifetime := 0.0
var _trail: MeshInstance3D = null
var _trail_mesh: ImmediateMesh = null
## Точки шлейфа: [позиция, время], новые в начале.
var _trail_points: Array = []


## Создаёт снаряд рядом с source и запускает его в target.
static func launch(p_source: Unit, p_target: Unit, p_speed: float, p_damage: float,
		p_type: Unit.DamageType = Unit.DamageType.PHYSICAL, p_on_hit: Callable = Callable(),
		p_color := Color(1.0, 0.9, 0.6), p_size := 0.18, p_style := &"orb") -> Projectile:
	var projectile := Projectile.new()
	projectile.source = p_source
	projectile.target = p_target
	projectile.speed = p_speed
	projectile.damage = p_damage
	projectile.damage_type = p_type
	projectile.on_hit = p_on_hit
	projectile.color = p_color
	projectile.size = p_size
	projectile.style = p_style
	# Снаряд живёт рядом с юнитами, а не внутри стрелка: если стрелок умрёт,
	# снаряд всё равно долетит.
	p_source.get_parent().add_child(projectile)
	projectile.global_position = p_source.global_position + Vector3(0.0, DEFAULT_HIT_HEIGHT, 0.0)
	return projectile


func _ready() -> void:
	add_to_group("projectiles")
	_build_visual()
	if target != null and is_instance_valid(target):
		_last_target_point = _aim_point(target)
	else:
		_target_lost = true
		_last_target_point = global_position


func _physics_process(delta: float) -> void:
	_lifetime += delta
	if _lifetime > MAX_LIFETIME:
		queue_free()
		return

	if not _target_lost:
		if Unit.is_valid_target(target):
			_last_target_point = _aim_point(target)
		else:
			_target_lost = true

	var to_target := _last_target_point - global_position
	var distance := to_target.length()
	var step := speed * delta
	if distance <= maxf(step, HIT_DISTANCE):
		global_position = _last_target_point
		_arrive()
		return

	var direction := to_target / distance
	global_position += direction * step
	# Смотрим по направлению полёта (для вытянутых снарядов).
	if direction.cross(Vector3.UP).length_squared() > 0.0001:
		look_at(global_position + direction, Vector3.UP)
	_update_trail()


func _arrive() -> void:
	if not _target_lost and Unit.is_valid_target(target):
		var attacker: Unit = source if source != null and is_instance_valid(source) else null
		if damage > 0.0:
			target.take_damage(damage, attacker, damage_type)
		# Обработчик — лямбда стрелявшего; тот мог уже исчезнуть (крип умер и удалён),
		# а is_valid() у лямбды этого не видит.
		var owner_id := on_hit.get_object_id()
		if on_hit.is_valid() and (owner_id == 0 or is_instance_id_valid(owner_id)):
			on_hit.call(target, self)
	if style == &"arrow":
		CombatFx.impact(get_parent() as Node3D, global_position, Color(1.0, 0.85, 0.6), size * 0.6)
	else:
		CombatFx.impact(get_parent() as Node3D, global_position, color, size)
	_release_trail()
	queue_free()


func _aim_point(unit: Unit) -> Vector3:
	return unit.global_position + Vector3(0.0, DEFAULT_HIT_HEIGHT, 0.0)


# --- Внешний вид ------------------------------------------------------------
# Логика выше от него не зависит. Узел "Visual" можно спрятать и надеть свой вид
# (так делает Арья с кинжалами) — шлейф и вспышка попадания останутся.

static var _arrow_materials := {}


func _build_visual() -> void:
	var visual := Node3D.new()
	visual.name = "Visual"
	add_child(visual)
	if style == &"arrow":
		_build_arrow(visual)
		if trail_width < 0.0:
			trail_width = 0.07
			trail_time = 0.14
			trail_energy = 0.9
	else:
		_build_orb(visual)
		if trail_width < 0.0:
			trail_width = size * 1.5
	if trail_width > 0.0:
		_trail_mesh = ImmediateMesh.new()
		_trail = MeshInstance3D.new()
		_trail.name = "Trail"
		_trail.top_level = true
		_trail.mesh = _trail_mesh
		_trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var trail_color := Color(1.0, 0.95, 0.85) if style == &"arrow" else color
		_trail.material_override = CombatFx.glow_material(trail_color, trail_energy, "ribbon")
		add_child(_trail)
		_trail.global_transform = Transform3D.IDENTITY


## Светящийся шар: яркое почти белое ядро и мягкий ореол цвета снаряда.
func _build_orb(visual: Node3D) -> void:
	var core_mesh := SphereMesh.new()
	core_mesh.radius = size * 0.6
	core_mesh.height = size * 1.2
	core_mesh.radial_segments = 10
	core_mesh.rings = 5
	var core := MeshInstance3D.new()
	core.mesh = core_mesh
	core.material_override = CombatFx.glow_material(color.lerp(Color(1, 1, 1), 0.55), 3.5)
	core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.add_child(core)

	var halo_mesh := QuadMesh.new()
	halo_mesh.size = Vector2.ONE * size * 5.0
	var halo := MeshInstance3D.new()
	halo.mesh = halo_mesh
	halo.material_override = CombatFx.glow_material(color, 2.2, "dot", true)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visual.add_child(halo)


## Стрела: древко, железный наконечник и оперение цвета команды (летит по -Z).
func _build_arrow(visual: Node3D) -> void:
	var shaft_mesh := CylinderMesh.new()
	shaft_mesh.top_radius = 0.018
	shaft_mesh.bottom_radius = 0.018
	shaft_mesh.height = 0.62
	shaft_mesh.radial_segments = 5
	shaft_mesh.rings = 1
	var shaft := _arrow_part(shaft_mesh, Color(0.55, 0.38, 0.22))
	shaft.rotation.x = PI / 2.0
	visual.add_child(shaft)

	var head_mesh := CylinderMesh.new()
	head_mesh.top_radius = 0.0
	head_mesh.bottom_radius = 0.045
	head_mesh.height = 0.13
	head_mesh.radial_segments = 4
	head_mesh.rings = 1
	var head := _arrow_part(head_mesh, Color(0.78, 0.78, 0.8))
	head.rotation.x = -PI / 2.0
	head.position.z = -0.37
	visual.add_child(head)

	var fletch_mesh := BoxMesh.new()
	fletch_mesh.size = Vector3(0.11, 0.008, 0.14)
	for angle in [0.0, PI / 2.0]:
		var fletch := _arrow_part(fletch_mesh, color)
		fletch.position.z = 0.25
		fletch.rotation.z = angle
		visual.add_child(fletch)


func _arrow_part(mesh: Mesh, part_color: Color) -> MeshInstance3D:
	var key := part_color.to_html()
	if not _arrow_materials.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = part_color
		material.roughness = 0.6
		_arrow_materials[key] = material
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = _arrow_materials[key]
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return part


## Шлейф — лента из последних позиций снаряда, развёрнутая к камере,
## сужается и гаснет к хвосту.
func _update_trail() -> void:
	if _trail == null:
		return
	_trail_points.push_front([global_position, _lifetime])
	while _trail_points.size() > 2 and _lifetime - _trail_points[-1][1] > trail_time:
		_trail_points.pop_back()
	_trail_mesh.clear_surfaces()
	if _trail_points.size() < 2:
		return
	var camera := get_viewport().get_camera_3d()
	_trail_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var count := _trail_points.size()
	for i in count:
		var point: Vector3 = _trail_points[i][0]
		var other: Vector3 = _trail_points[maxi(i - 1, 0)][0] if i > 0 else _trail_points[1][0]
		var along := (point - other) if i > 0 else (other - point)
		var to_camera := (camera.global_position - point) if camera != null else Vector3.UP
		var side := along.cross(to_camera)
		if side.length_squared() < 0.000001:
			side = along.cross(Vector3.UP)
		side = side.normalized()
		var k := clampf(1.0 - (_lifetime - float(_trail_points[i][1])) / trail_time, 0.0, 1.0)
		var half := trail_width * 0.5 * (0.25 + 0.75 * k)
		var vertex_color := Color(1, 1, 1, k * k)
		_trail_mesh.surface_set_color(vertex_color)
		_trail_mesh.surface_set_uv(Vector2(0.0, float(i) / float(count - 1)))
		_trail_mesh.surface_add_vertex(point - side * half)
		_trail_mesh.surface_set_color(vertex_color)
		_trail_mesh.surface_set_uv(Vector2(1.0, float(i) / float(count - 1)))
		_trail_mesh.surface_add_vertex(point + side * half)
	_trail_mesh.surface_end()


## При попадании шлейф отрывается от снаряда и быстро тает на месте.
func _release_trail() -> void:
	if _trail == null or get_parent() == null:
		return
	var trail := _trail
	_trail = null
	trail.reparent(get_parent())
	var set_fade := func(value: float) -> void:
		trail.set_instance_shader_parameter("fade", value)
	var tween := trail.create_tween()
	tween.tween_method(set_fade, 1.0, 0.0, trail_time)
	tween.tween_callback(trail.queue_free)
