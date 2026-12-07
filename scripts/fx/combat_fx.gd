class_name CombatFx
extends RefCounted
## Эффекты боя: искры от ударов, вспышки попаданий, кольца каста, повышение уровня.
##
## Всё создаётся одноразовыми узлами, которые сами удаляются, когда отыграют.
## Материалы, текстуры и сетки общие (кэш), поэтому эффекты дешёвые.
##
## Примеры:
##   CombatFx.melee_hit(attacker, target, dealt)
##   CombatFx.impact(parent, position, color, 0.3)
##   CombatFx.level_up(hero)
##   CombatFx.cast_burst(hero, ability.icon_color)

const MISS_TIME := 0.9
const FX_SHADER := preload("res://shaders/fx.gdshader")
const MELEE_SPARK_COLOR := Color(1.0, 0.78, 0.42)
const LEVEL_UP_COLOR := Color(1.0, 0.82, 0.35)
## Высота центра юнита, куда приходятся удары.
const HIT_HEIGHT := 1.0

static var _materials := {}
static var _textures := {}
static var _meshes := {}
static var _processes := {}


# --- Публичные эффекты ------------------------------------------------------------

## Удар в ближнем бою: искры летят от цели в сторону бьющего + короткая вспышка.
static func melee_hit(attacker: Unit, target: Unit, dealt: float) -> void:
	var parent := target.get_parent() as Node3D
	if parent == null or not target.is_inside_tree():
		return
	var to_attacker := attacker.global_position - target.global_position
	to_attacker.y = 0.0
	if to_attacker.length_squared() < 0.0001:
		to_attacker = Vector3.FORWARD
	to_attacker = to_attacker.normalized()
	var big := target.kind == Unit.Kind.HERO or attacker.kind == Unit.Kind.HERO or dealt >= 60.0
	var height := HIT_HEIGHT * (1.6 if target.kind == Unit.Kind.BUILDING else 1.0)
	var point := target.global_position + Vector3(0.0, height, 0.0) \
		+ to_attacker * minf(target.collision_radius, 1.2) * 0.8
	_flash(parent, point, MELEE_SPARK_COLOR, 1.7 if big else 1.15, 3.8, 0.18)
	_sparks(parent, point, to_attacker, MELEE_SPARK_COLOR, 18 if big else 11, 1.0 if big else 0.8)


## Попадание снаряда: вспышка его цвета, искры во все стороны, у крупных — свет.
static func impact(parent: Node3D, point: Vector3, color: Color, size: float) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var scale := clampf(size / 0.18, 0.7, 1.8)
	_flash(parent, point, color, 1.2 * scale, 3.5, 0.2)
	_flash(parent, point, Color(1, 1, 1), 0.45 * scale, 2.5, 0.1)
	_sparks(parent, point, Vector3.UP, color, int(8 * scale), 0.8 * scale, 160.0)
	if size >= 0.25:
		_light_flash(parent, point, color, 5.0, 5.0, 0.3)


## Промах: над целью всплывает серое «Промах» и тает.
static func miss(target: Unit) -> void:
	var parent := target.get_parent() as Node3D if target != null and target.is_inside_tree() else null
	if parent == null:
		return
	var label := Label3D.new()
	label.text = "Промах"
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.font_size = 44
	label.outline_size = 10
	label.pixel_size = 0.01
	label.modulate = Color(0.86, 0.86, 0.9)
	label.outline_modulate = Color(0.05, 0.05, 0.1)
	parent.add_child(label)
	var start := target.global_position + Vector3(randf_range(-0.3, 0.3), 3.6, 0.0)
	label.global_position = start
	var tween := label.create_tween().set_parallel(true)
	tween.tween_property(label, "global_position", start + Vector3(0.0, 0.9, 0.0), MISS_TIME) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(label, "modulate:a", 0.0, MISS_TIME * 0.5).set_delay(MISS_TIME * 0.5)
	tween.tween_property(label, "outline_modulate:a", 0.0, MISS_TIME * 0.5).set_delay(MISS_TIME * 0.5)
	tween.chain().tween_callback(label.queue_free)


## Повышение уровня: золотые кольца по земле, столб света и искры вверх.
static func level_up(hero: Unit) -> void:
	if not hero.is_inside_tree():
		return
	var root := Node3D.new()
	root.name = "LevelUpFx"
	hero.add_child(root)
	# Эффект не крутится вместе с героем.
	root.top_level = true
	root.global_position = hero.global_position

	_ground_ring(root, Vector3(0, 0.08, 0), LEVEL_UP_COLOR, 0.6, 5.5, 0.9, 0.0)
	_ground_ring(root, Vector3(0, 0.1, 0), Color(1.0, 0.95, 0.7), 0.4, 3.6, 0.7, 0.18)

	var beam := MeshInstance3D.new()
	beam.mesh = _beam_mesh()
	beam.material_override = _material(LEVEL_UP_COLOR, 2.2, "beam", false)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	beam.position = Vector3(0, 3.0, 0)
	root.add_child(beam)
	var beam_tween := beam.create_tween().set_parallel()
	beam_tween.tween_property(beam, "scale", Vector3(1.6, 1.15, 1.6), 1.1).from(Vector3(0.4, 0.6, 0.4)) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_fade(beam, 0.85, 0.25)

	var particles := _particles(root, _rising_process(), _material(LEVEL_UP_COLOR, 3.0, "dot", true),
		_quad(0.22), 46, 1.3, 0.55)
	particles.position = Vector3(0, 0.2, 0)

	_light_flash(root, Vector3(0, 1.5, 0), LEVEL_UP_COLOR, 7.0, 8.0, 0.9)
	_free_after(root, 1.6)
	# Кольцо следует за героем, пока эффект жив.
	var follow := func(_v: float) -> void:
		if is_instance_valid(hero) and is_instance_valid(root):
			root.global_position = hero.global_position
	root.create_tween().tween_method(follow, 0.0, 1.0, 1.5)


## Применение способности: кольцо её цвета у ног, вспышка и искры вверх.
static func cast_burst(hero: Unit, color: Color) -> void:
	var parent := hero.get_parent() as Node3D
	if parent == null or not hero.is_inside_tree():
		return
	var base := hero.global_position
	var bright := color.lerp(Color(1, 1, 1), 0.25)
	_ground_ring(parent, base + Vector3(0, 0.09, 0), bright, 0.5, 3.4, 0.5, 0.0)
	_flash(parent, base + Vector3(0, 1.3, 0), bright, 1.9, 2.6, 0.3)
	var particles := _particles(parent, _rising_process(), _material(bright, 2.8, "dot", true),
		_quad(0.16), 18, 0.8, 0.9)
	particles.global_position = base + Vector3(0, 0.3, 0)
	_free_after(particles, 1.2)


## Материал для своих светящихся частей (ядро снаряда, шлейф).
static func glow_material(color: Color, energy: float, mask := "", billboard := false) -> ShaderMaterial:
	return _material(color, energy, mask, billboard)


# --- Составные части ---------------------------------------------------------------

## Мягкая вспышка-«диск», который смотрит в камеру, быстро растёт и гаснет.
static func _flash(parent: Node3D, point: Vector3, color: Color, size: float, energy: float, time: float) -> void:
	var flash := MeshInstance3D.new()
	flash.mesh = _quad(1.0)
	flash.material_override = _material(color, energy, "dot", true)
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(flash)
	flash.global_position = point
	var tween := flash.create_tween()
	tween.tween_property(flash, "scale", Vector3.ONE * size, time).from(Vector3.ONE * size * 0.35) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_fade(flash, time, 0.0)


## Кольцо на земле: расходится от radius_from до radius_to и тает.
static func _ground_ring(parent: Node3D, point: Vector3, color: Color, radius_from: float,
		radius_to: float, time: float, delay: float) -> void:
	var ring := MeshInstance3D.new()
	ring.mesh = _plane()
	ring.material_override = _material(color, 2.6, "ring", false)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.scale = Vector3.ONE * radius_from * 2.0
	ring.set_instance_shader_parameter("fade", 0.0 if delay > 0.0 else 1.0)
	parent.add_child(ring)
	if parent.top_level:
		ring.position = point
	else:
		ring.global_position = point
	var tween := ring.create_tween()
	if delay > 0.0:
		tween.tween_interval(delay)
		tween.tween_callback(func() -> void: ring.set_instance_shader_parameter("fade", 1.0))
	tween.tween_property(ring, "scale", Vector3.ONE * radius_to * 2.0, time) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_fade(ring, time * 0.7, delay + time * 0.3)


## Искры: вытянутые вдоль скорости чёрточки, падают под гравитацией.
static func _sparks(parent: Node3D, point: Vector3, direction: Vector3, color: Color, amount: int,
		strength: float, spread := 55.0) -> void:
	var process := _spark_process(spread)
	var particles := _particles(parent, process, _material(color, 4.0, "streak", false),
		_streak(), maxi(amount, 2), 0.38, 1.0)
	particles.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	particles.speed_scale = 0.85 + 0.3 * strength
	# Направление искр задаём поворотом узла: локальная -Z смотрит в direction (чуть вверх).
	var aim := (direction + Vector3(0, 0.45, 0)).normalized()
	particles.global_position = point
	if absf(aim.dot(Vector3.UP)) < 0.98:
		particles.look_at(point + aim, Vector3.UP)
	_free_after(particles, 0.8)


static func _light_flash(parent: Node3D, point: Vector3, color: Color, energy: float, light_range: float,
		time: float) -> void:
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = light_range
	light.shadow_enabled = false
	parent.add_child(light)
	if parent.top_level:
		light.position = point
	else:
		light.global_position = point
	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, time).set_ease(Tween.EASE_IN)
	tween.tween_callback(light.queue_free)


static func _particles(parent: Node3D, process: ParticleProcessMaterial, material: Material, mesh: Mesh,
		amount: int, lifetime: float, explosiveness: float) -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = lifetime
	particles.one_shot = true
	particles.explosiveness = explosiveness
	particles.local_coords = false
	particles.process_material = process
	particles.draw_pass_1 = mesh
	particles.material_override = material
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.visibility_aabb = AABB(Vector3(-4, -2, -4), Vector3(8, 8, 8))
	parent.add_child(particles)
	particles.emitting = true
	return particles


## Через delay плавно гасит экземпляр (fade 1 → 0) за duration, затем удаляет узел.
static func _fade(node: GeometryInstance3D, duration: float, delay: float) -> void:
	var set_fade := func(value: float) -> void:
		node.set_instance_shader_parameter("fade", value)
	var tween := node.create_tween()
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.tween_method(set_fade, 1.0, 0.0, maxf(duration, 0.05)).set_ease(Tween.EASE_IN)
	tween.tween_callback(node.queue_free)


## Удаляет узел через seconds (твин живёт на самом узле — безопасно).
static func _free_after(node: Node, seconds: float) -> void:
	var tween := node.create_tween()
	tween.tween_interval(seconds)
	tween.tween_callback(node.queue_free)


# --- Кэш ресурсов -------------------------------------------------------------------

static func _material(color: Color, energy: float, mask: String, billboard: bool) -> ShaderMaterial:
	var key := "%s|%.2f|%s|%s" % [color.to_html(), energy, mask, billboard]
	if _materials.has(key):
		return _materials[key]
	var material := ShaderMaterial.new()
	material.shader = FX_SHADER
	material.set_shader_parameter("tint", color)
	material.set_shader_parameter("energy", energy)
	material.set_shader_parameter("billboard", billboard)
	if mask != "":
		material.set_shader_parameter("mask", _texture(mask))
	_materials[key] = material
	return material


## Маски: dot — мягкая точка, ring — кольцо, streak — мягкая чёрточка,
## ribbon — полоса с мягкими краями (поперёк U), beam — столб, гаснущий кверху.
static func _texture(kind: String) -> Texture2D:
	if _textures.has(kind):
		return _textures[kind]
	var gradient := Gradient.new()
	var texture := GradientTexture2D.new()
	texture.width = 64
	texture.height = 64
	match kind:
		"dot", "streak":
			texture.fill = GradientTexture2D.FILL_RADIAL
			texture.fill_from = Vector2(0.5, 0.5)
			texture.fill_to = Vector2(0.5, 0.0)
			gradient.set_color(0, Color(1, 1, 1, 1))
			gradient.set_color(1, Color(1, 1, 1, 0))
			gradient.add_point(0.25, Color(1, 1, 1, 0.75))
			gradient.add_point(0.6, Color(1, 1, 1, 0.18))
		"ring":
			texture.width = 128
			texture.height = 128
			texture.fill = GradientTexture2D.FILL_RADIAL
			texture.fill_from = Vector2(0.5, 0.5)
			texture.fill_to = Vector2(0.5, 0.0)
			gradient.set_color(0, Color(1, 1, 1, 0))
			gradient.set_color(1, Color(1, 1, 1, 0))
			gradient.add_point(0.55, Color(1, 1, 1, 0.0))
			gradient.add_point(0.8, Color(1, 1, 1, 0.35))
			gradient.add_point(0.92, Color(1, 1, 1, 1))
			gradient.add_point(0.97, Color(1, 1, 1, 0.3))
		"ribbon":
			texture.fill_from = Vector2(0.0, 0.5)
			texture.fill_to = Vector2(1.0, 0.5)
			gradient.set_color(0, Color(1, 1, 1, 0))
			gradient.set_color(1, Color(1, 1, 1, 0))
			gradient.add_point(0.5, Color(1, 1, 1, 1))
			gradient.add_point(0.3, Color(1, 1, 1, 0.5))
			gradient.add_point(0.7, Color(1, 1, 1, 0.5))
		"beam":
			texture.fill_from = Vector2(0.5, 0.0)
			texture.fill_to = Vector2(0.5, 1.0)
			gradient.set_color(0, Color(1, 1, 1, 0))
			gradient.set_color(1, Color(1, 1, 1, 0.85))
			gradient.add_point(0.6, Color(1, 1, 1, 0.3))
	texture.gradient = gradient
	_textures[kind] = texture
	return texture


static func _quad(size: float) -> QuadMesh:
	var key := "quad%.2f" % size
	if not _meshes.has(key):
		var quad := QuadMesh.new()
		quad.size = Vector2(size, size)
		_meshes[key] = quad
	return _meshes[key]


static func _streak() -> QuadMesh:
	if not _meshes.has("streak"):
		var quad := QuadMesh.new()
		quad.size = Vector2(0.05, 0.32)
		_meshes["streak"] = quad
	return _meshes["streak"]


static func _plane() -> PlaneMesh:
	if not _meshes.has("plane"):
		var plane := PlaneMesh.new()
		plane.size = Vector2(1, 1)
		_meshes["plane"] = plane
	return _meshes["plane"]


static func _beam_mesh() -> CylinderMesh:
	if not _meshes.has("beam"):
		var beam := CylinderMesh.new()
		beam.top_radius = 0.55
		beam.bottom_radius = 0.8
		beam.height = 6.0
		beam.radial_segments = 20
		beam.rings = 1
		beam.cap_top = false
		beam.cap_bottom = false
		_meshes["beam"] = beam
	return _meshes["beam"]


static func _fade_ramp() -> GradientTexture1D:
	if not _textures.has("ramp"):
		var gradient := Gradient.new()
		gradient.set_color(0, Color(1, 1, 1, 1))
		gradient.set_color(1, Color(1, 1, 1, 0))
		gradient.add_point(0.6, Color(1, 1, 1, 0.8))
		var ramp := GradientTexture1D.new()
		ramp.gradient = gradient
		_textures["ramp"] = ramp
	return _textures["ramp"]


static func _spark_process(spread: float) -> ParticleProcessMaterial:
	var key := "spark%d" % int(spread)
	if _processes.has(key):
		return _processes[key]
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0, 0, -1)
	process.spread = spread
	process.initial_velocity_min = 3.5
	process.initial_velocity_max = 8.0
	process.gravity = Vector3(0, -14.0, 0)
	process.damping_min = 2.0
	process.damping_max = 5.0
	process.scale_min = 0.6
	process.scale_max = 1.3
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.08
	process.color_ramp = _fade_ramp()
	_processes[key] = process
	return process


static func _rising_process() -> ParticleProcessMaterial:
	if _processes.has("rising"):
		return _processes["rising"]
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
	process.emission_ring_axis = Vector3.UP
	process.emission_ring_radius = 0.85
	process.emission_ring_inner_radius = 0.5
	process.emission_ring_height = 0.2
	process.direction = Vector3.UP
	process.spread = 12.0
	process.initial_velocity_min = 1.5
	process.initial_velocity_max = 4.5
	process.gravity = Vector3(0, 0.4, 0)
	process.damping_min = 0.5
	process.damping_max = 1.2
	process.scale_min = 0.5
	process.scale_max = 1.2
	process.color_ramp = _fade_ramp()
	_processes["rising"] = process
	return process
