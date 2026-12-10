class_name CombatFx
extends RefCounted
## Эффекты боя: готовые (удар, попадание, взрыв, повышение уровня) и детали,
## из которых собираются свои эффекты способностей.
##
## Каждый готовый эффект — одноразовый корень Fx (туман войны, самоудаление), в нём детали.
## Материалы, текстуры, сетки и настройки частиц общие (кэш), поэтому эффекты дешёвые.
##
## Готовые:
##   CombatFx.melee_hit(attacker, target, dealt)
##   CombatFx.impact(parent, position, color, 0.3, caster)
##   CombatFx.blast(parent, point, color, radius, caster)
##   CombatFx.level_up(hero)
##   CombatFx.cast_burst(hero, ability.icon_color)
##
## Свой эффект из деталей:
##   var fx := Fx.make(parent, point, 0.8, caster)
##   CombatFx.flash(fx, Vector3(0, 1, 0), color, 2.0, 3.0, 0.25)
##   CombatFx.ground_ring(fx, Vector3(0, 0.1, 0), color, 0.5, radius, 0.4, 0.0)

const MISS_TIME := 0.9
const FX_SHADER := preload("res://shaders/fx.gdshader")
const MELEE_SPARK_COLOR := Color(1.0, 0.78, 0.42)
const LEVEL_UP_COLOR := Color(1.0, 0.82, 0.35)
const DEATH_WISP := Color(0.65, 0.52, 0.72)
const RESPAWN_GLEAM := Color(0.83, 0.96, 1.0)
## Высота центра юнита, куда приходятся удары.
const HIT_HEIGHT := 1.0

static var _materials := {}
static var _textures := {}
static var _meshes := {}
static var _processes := {}


## Цвет команды совпадает с цветом её меток в интерфейсе матча.
static func team_color(team: Unit.Team) -> Color:
	return HeroHud.COLOR_DAWN if team == Unit.Team.DAWN else HeroHud.COLOR_DUSK


# --- Готовые эффекты ---------------------------------------------------------------

## Удар в ближнем бою: искры летят от цели в сторону бьющего + короткая вспышка.
static func melee_hit(attacker: Unit, target: Unit, dealt: float) -> void:
	if not target.is_inside_tree():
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
	var fx := Fx.make(target.get_parent(), point, 0.9, attacker)
	if fx == null:
		return
	flash(fx, Vector3.ZERO, MELEE_SPARK_COLOR, 1.7 if big else 1.15, 3.8, 0.18)
	sparks(fx, Vector3.ZERO, to_attacker, MELEE_SPARK_COLOR, 18 if big else 11, 1.0 if big else 0.8)


## Попадание снаряда: вспышка его цвета, искры во все стороны, у крупных — свет.
static func impact(parent: Node3D, point: Vector3, color: Color, size: float, source: Unit = null) -> void:
	var fx := Fx.make(parent, point, 0.9, source)
	if fx == null:
		return
	var scale := clampf(size / 0.18, 0.7, 1.8)
	flash(fx, Vector3.ZERO, color, 1.2 * scale, 3.5, 0.2)
	flash(fx, Vector3.ZERO, Color(1, 1, 1), 0.45 * scale, 2.5, 0.1)
	sparks(fx, Vector3.ZERO, Vector3.UP, color, int(8 * scale), 0.8 * scale, 160.0)
	if size >= 0.25:
		light_flash(fx, Vector3.ZERO, color, 5.0, 5.0, 0.3)


## Взрыв радиусом radius: огненный шар, кольцо по земле до края, искры и свет.
## point — на земле.
static func blast(parent: Node, point: Vector3, color: Color, radius: float, source: Unit = null) -> void:
	var fx := Fx.make(parent, point, 1.0, source)
	if fx == null:
		return
	var core := color.lerp(Color(1, 1, 1), 0.55)
	var center := Vector3(0, minf(radius * 0.3, 1.2), 0)
	flash(fx, center, color, radius * 2.2, 3.2, 0.35)
	flash(fx, center, core, radius * 0.9, 3.0, 0.18)
	ground_ring(fx, Vector3(0, 0.1, 0), color, radius * 0.25, radius, 0.35, 0.0)
	sparks(fx, center, Vector3.UP, color, int(clampf(radius * 7.0, 10.0, 40.0)), 1.4, 170.0)
	light_flash(fx, center + Vector3(0, 0.5, 0), color, 8.0, radius * 2.5, 0.45)


## Промах: над целью всплывает серое «Промах» и тает.
static func miss(target: Unit) -> void:
	if target == null or not target.is_inside_tree():
		return
	var start := target.global_position + Vector3(randf_range(-0.3, 0.3), 3.6, 0.0)
	var fx := Fx.make(target.get_parent(), start, MISS_TIME + 0.05)
	if fx == null:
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
	fx.add_child(label)
	var tween := label.create_tween().set_parallel(true)
	tween.tween_property(label, "position", Vector3(0.0, 0.9, 0.0), MISS_TIME) \
		.set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
	tween.tween_property(label, "modulate:a", 0.0, MISS_TIME * 0.5).set_delay(MISS_TIME * 0.5)
	tween.tween_property(label, "outline_modulate:a", 0.0, MISS_TIME * 0.5).set_delay(MISS_TIME * 0.5)


## Повышение уровня: золотые кольца по земле, столб света и искры вверх. Идёт за героем.
static func level_up(hero: Unit) -> void:
	if not hero.is_inside_tree():
		return
	var fx := Fx.make(hero.get_parent(), hero.global_position, 1.6, hero)
	if fx == null:
		return
	fx.follow_node(hero)

	ground_ring(fx, Vector3(0, 0.08, 0), LEVEL_UP_COLOR, 0.6, 5.5, 0.9, 0.0)
	ground_ring(fx, Vector3(0, 0.1, 0), Color(1.0, 0.95, 0.7), 0.4, 3.6, 0.7, 0.18)

	var beam := part(fx, beam_mesh(), glow_material(LEVEL_UP_COLOR, 2.2, "beam"), Vector3(0, 3.0, 0))
	var beam_tween := beam.create_tween().set_parallel()
	beam_tween.tween_property(beam, "scale", Vector3(1.6, 1.15, 1.6), 1.1).from(Vector3(0.4, 0.6, 0.4)) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	fade(beam, 0.85, 0.25)

	var rising := particles(fx, rising_process(), glow_material(LEVEL_UP_COLOR, 3.0, "dot", true),
		quad(0.22), 46, 1.3, 0.55)
	rising.position = Vector3(0, 0.2, 0)

	light_flash(fx, Vector3(0, 1.5, 0), LEVEL_UP_COLOR, 7.0, 8.0, 0.9)


## Применение способности: кольцо её цвета у ног, вспышка и искры вверх.
static func cast_burst(hero: Unit, color: Color) -> void:
	if not hero.is_inside_tree():
		return
	var fx := Fx.make(hero.get_parent(), hero.global_position, 1.2, hero)
	if fx == null:
		return
	var bright := color.lerp(Color(1, 1, 1), 0.25)
	ground_ring(fx, Vector3(0, 0.09, 0), bright, 0.5, 3.4, 0.5, 0.0)
	flash(fx, Vector3(0, 1.3, 0), bright, 1.9, 2.6, 0.3)
	var rising := particles(fx, rising_process(), glow_material(bright, 2.8, "dot", true),
		quad(0.16), 18, 0.8, 0.9)
	rising.position = Vector3(0, 0.3, 0)


## Кольцо стягивается в точку падения и оставляет короткий шлейф.
static func hero_death(hero: Hero) -> void:
	if not is_instance_valid(hero) or not hero.is_inside_tree():
		return
	var fx := Fx.make(hero.get_parent(), Terrain.on_ground(hero.global_position), 0.85, hero)
	if fx == null:
		return
	fx.name = "HeroDeath"
	ground_ring(fx, Vector3.UP * 0.12, team_color(hero.team), 1.32, 0.23, 0.43, 0.0)
	flash(fx, Vector3.UP * 0.7, DEATH_WISP, 1.65, 2.45, 0.23)
	var wisps := particles(fx, rising_process(), glow_material(DEATH_WISP, 2.0, "streak", true),
		quad(0.26), 16, 0.66, 0.8)
	wisps.position.y = 0.36


## У точки возрождения раскрывается кольцо, свет поднимается выше модели.
static func hero_respawn(hero: Hero) -> void:
	if not is_instance_valid(hero) or not hero.is_inside_tree():
		return
	var fx := Fx.make(hero.get_parent(), Terrain.on_ground(hero.global_position), 1.04, hero)
	if fx == null:
		return
	fx.name = "HeroRespawn"
	var color := team_color(hero.team)
	ground_ring(fx, Vector3.UP * 0.10, color, 0.32, 1.63, 0.49, 0.0)
	ground_ring(fx, Vector3.UP * 0.14, RESPAWN_GLEAM, 0.32, 1.30, 0.39, 0.09)
	var beam := part(fx, beam_mesh(), glow_material(color, 1.8, "beam"), Vector3.UP * 1.52)
	beam.scale = Vector3(0.68, 0.85, 0.68)
	beam.create_tween().tween_property(beam, "scale:y", 1.28, 0.35).set_ease(Tween.EASE_OUT)
	fade(beam, 0.46, 0.12)
	particles(fx, rising_process(), glow_material(RESPAWN_GLEAM, 2.5, "star", true),
		quad(0.27), 25, 0.76, 0.73)


## Материал для своих светящихся частей (ядро снаряда, шлейф). Общий для одинаковых настроек.
## mask: dot, ring, streak, ribbon, beam, star (см. mask_texture); billboard — всегда к камере.
static func glow_material(color: Color, energy: float, mask := "", billboard := false) -> ShaderMaterial:
	var key := "%s|%.2f|%s|%s" % [color.to_html(), energy, mask, billboard]
	if _materials.has(key):
		return _materials[key]
	var material := ShaderMaterial.new()
	material.shader = FX_SHADER
	material.set_shader_parameter("tint", color)
	material.set_shader_parameter("energy", energy)
	material.set_shader_parameter("billboard", billboard)
	if mask != "":
		material.set_shader_parameter("mask", mask_texture(mask))
	_materials[key] = material
	return material


# --- Детали (из них собираются эффекты) ---------------------------------------------
#
# Все детали добавляются в эффект fx (обычно Fx) в его локальных координатах at
# и сами удаляются, когда отыграют.

## Светящаяся часть эффекта без анимации (для своих долгих эффектов).
static func part(fx: Node3D, mesh: Mesh, material: Material, at := Vector3.ZERO) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.position = at
	fx.add_child(node)
	return node


## Мягкая вспышка-«диск», который смотрит в камеру, быстро растёт и гаснет.
static func flash(fx: Node3D, at: Vector3, color: Color, size: float, energy: float, time: float) -> void:
	var node := part(fx, quad(1.0), glow_material(color, energy, "dot", true), at)
	var tween := node.create_tween()
	tween.tween_property(node, "scale", Vector3.ONE * size, time).from(Vector3.ONE * size * 0.35) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	fade(node, time, 0.0)


## Кольцо на земле: расходится от radius_from до radius_to и тает.
static func ground_ring(fx: Node3D, at: Vector3, color: Color, radius_from: float,
		radius_to: float, time: float, delay: float) -> void:
	var ring := part(fx, plane(), glow_material(color, 2.6, "ring"), at)
	ring.scale = Vector3.ONE * radius_from * 2.0
	ring.set_instance_shader_parameter("fade", 0.0 if delay > 0.0 else 1.0)
	var tween := ring.create_tween()
	if delay > 0.0:
		tween.tween_interval(delay)
		tween.tween_callback(func() -> void: ring.set_instance_shader_parameter("fade", 1.0))
	tween.tween_property(ring, "scale", Vector3.ONE * radius_to * 2.0, time) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	fade(ring, time * 0.7, delay + time * 0.3)


## Искры: вытянутые вдоль скорости чёрточки, летят в direction (с разбросом spread°)
## и падают под гравитацией.
static func sparks(fx: Node3D, at: Vector3, direction: Vector3, color: Color, amount: int,
		strength: float, spread := 55.0) -> void:
	var node := particles(fx, spark_process(spread), glow_material(color, 4.0, "streak"),
		streak(), maxi(amount, 2), 0.38, 1.0)
	node.transform_align = GPUParticles3D.TRANSFORM_ALIGN_Z_BILLBOARD_Y_TO_VELOCITY
	node.speed_scale = 0.85 + 0.3 * strength
	node.position = at
	# Направление искр задаём поворотом узла: локальная -Z смотрит в direction (чуть вверх).
	var aim := (direction + Vector3(0, 0.45, 0)).normalized()
	if absf(aim.dot(Vector3.UP)) < 0.98:
		node.look_at(node.global_position + aim, Vector3.UP)
	free_after(node, 0.8)


## Короткая вспышка света (освещает землю и юнитов вокруг).
static func light_flash(fx: Node3D, at: Vector3, color: Color, energy: float, light_range: float,
		time: float) -> void:
	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = energy
	light.omni_range = light_range
	light.shadow_enabled = false
	light.position = at
	fx.add_child(light)
	var tween := light.create_tween()
	tween.tween_property(light, "light_energy", 0.0, time).set_ease(Tween.EASE_IN)
	tween.tween_callback(light.queue_free)


## Одноразовый выброс частиц (частицы живут в мире, а не в узле).
static func particles(fx: Node3D, process: ParticleProcessMaterial, material: Material, mesh: Mesh,
		amount: int, p_lifetime: float, explosiveness: float) -> GPUParticles3D:
	var node := GPUParticles3D.new()
	node.amount = amount
	node.lifetime = p_lifetime
	node.one_shot = true
	node.explosiveness = explosiveness
	node.local_coords = false
	node.process_material = process
	node.draw_pass_1 = mesh
	node.material_override = material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_aabb = AABB(Vector3(-4, -2, -4), Vector3(8, 8, 8))
	fx.add_child(node)
	node.emitting = true
	return node


## Через delay плавно гасит часть (fade 1 → 0) за duration, затем удаляет её.
static func fade(node: GeometryInstance3D, duration: float, delay: float) -> void:
	var set_fade := func(value: float) -> void:
		node.set_instance_shader_parameter("fade", value)
	var tween := node.create_tween()
	if delay > 0.0:
		tween.tween_interval(delay)
	tween.tween_method(set_fade, 1.0, 0.0, maxf(duration, 0.05)).set_ease(Tween.EASE_IN)
	tween.tween_callback(node.queue_free)


## Удаляет узел через seconds (твин живёт на самом узле — безопасно).
static func free_after(node: Node, seconds: float) -> void:
	var tween := node.create_tween()
	tween.tween_interval(seconds)
	tween.tween_callback(node.queue_free)


# --- Кэш ресурсов -------------------------------------------------------------------

## Маски: dot — мягкая точка, ring — кольцо, streak — мягкая чёрточка,
## ribbon — полоса с мягкими краями (поперёк U), beam — столб, гаснущий кверху,
## star — четырёхлучевая звёздочка.
static func mask_texture(kind: String) -> Texture2D:
	if _textures.has(kind):
		return _textures[kind]
	if kind == "star":
		_textures[kind] = _star_texture()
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


## Четырёхлучевая звёздочка (астроида) с мягким краем и ярким центром.
static func _star_texture() -> Texture2D:
	const SIZE := 64
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	for y in SIZE:
		for x in SIZE:
			var u := absf((x + 0.5) / SIZE * 2.0 - 1.0)
			var v := absf((y + 0.5) / SIZE * 2.0 - 1.0)
			# Внутри астроиды |u|^(2/3) + |v|^(2/3) < 1; чем ближе к центру, тем ярче.
			var shape := pow(u, 0.6667) + pow(v, 0.6667)
			var alpha := clampf((1.0 - shape) * 3.0, 0.0, 1.0)
			alpha = maxf(alpha, clampf(1.0 - Vector2(u, v).length() * 2.2, 0.0, 1.0))
			image.set_pixel(x, y, Color(1, 1, 1, alpha))
	return ImageTexture.create_from_image(image)


static func quad(size: float) -> QuadMesh:
	var key := "quad%.2f" % size
	if not _meshes.has(key):
		var quad := QuadMesh.new()
		quad.size = Vector2(size, size)
		_meshes[key] = quad
	return _meshes[key]


static func streak() -> QuadMesh:
	if not _meshes.has("streak"):
		var quad := QuadMesh.new()
		quad.size = Vector2(0.05, 0.32)
		_meshes["streak"] = quad
	return _meshes["streak"]


static func plane() -> PlaneMesh:
	if not _meshes.has("plane"):
		var plane := PlaneMesh.new()
		plane.size = Vector2(1, 1)
		_meshes["plane"] = plane
	return _meshes["plane"]


static func beam_mesh() -> CylinderMesh:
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


static func fade_ramp() -> GradientTexture1D:
	if not _textures.has("ramp"):
		var gradient := Gradient.new()
		gradient.set_color(0, Color(1, 1, 1, 1))
		gradient.set_color(1, Color(1, 1, 1, 0))
		gradient.add_point(0.6, Color(1, 1, 1, 0.8))
		var ramp := GradientTexture1D.new()
		ramp.gradient = gradient
		_textures["ramp"] = ramp
	return _textures["ramp"]


static func spark_process(spread: float) -> ParticleProcessMaterial:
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
	process.color_ramp = fade_ramp()
	_processes[key] = process
	return process


static func rising_process() -> ParticleProcessMaterial:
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
	process.color_ramp = fade_ramp()
	_processes["rising"] = process
	return process
