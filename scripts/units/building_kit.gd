class_name BuildingKit
## Общие детали для зданий (башни, троны, фонтаны): материалы в цветах команды,
## гранёные формы, кристаллы, рунные круги, а также обломки, пыль и осколки при разрушении.
## Только статические функции.

const STONE_SHADER := preload("res://shaders/stone.gdshader")

## Стиль команды. Заря — светлый песчаник с золотом, Мгла — тёмный камень с лиловым.
const STYLE := {
	Unit.Team.DAWN: {
		stone = Color(0.76, 0.69, 0.55),
		dark = Color(0.63, 0.56, 0.44),
		mortar = Color(0.36, 0.31, 0.24),
		moss = Color(0.36, 0.46, 0.18),
		trim = Color(0.88, 0.67, 0.27),
		trim_metallic = 0.85,
		crystal = Color(1.0, 0.76, 0.30),
		cloth = Color(0.85, 0.30, 0.16),
	},
	Unit.Team.DUSK: {
		stone = Color(0.33, 0.30, 0.39),
		dark = Color(0.21, 0.19, 0.27),
		mortar = Color(0.11, 0.09, 0.14),
		moss = Color(0.20, 0.32, 0.33),
		trim = Color(0.46, 0.40, 0.60),
		trim_metallic = 0.7,
		crystal = Color(0.70, 0.40, 1.0),
		cloth = Color(0.38, 0.18, 0.58),
	},
}

const GRAVITY := 18.0


static func style(team: Unit.Team) -> Dictionary:
	return STYLE[team]


# --- Материалы -----------------------------------------------------------------------------

## Каменная кладка (shaders/stone.gdshader). origin — центр здания, чтобы кладка шла по кругу.
static func stone(team: Unit.Team, origin: Vector3, dark := false, smooth := false) -> ShaderMaterial:
	var s := style(team)
	var material := ShaderMaterial.new()
	material.shader = STONE_SHADER
	material.set_shader_parameter("stone_color", s.dark if dark else s.stone)
	material.set_shader_parameter("mortar_color", s.mortar)
	material.set_shader_parameter("moss_color", s.moss)
	material.set_shader_parameter("origin", origin)
	material.set_shader_parameter("smooth_stone", 1.0 if smooth else 0.0)
	return material


## Металлическая отделка: золото у Зари, тёмное железо у Мглы.
static func trim(team: Unit.Team) -> StandardMaterial3D:
	var s := style(team)
	var material := StandardMaterial3D.new()
	material.albedo_color = s.trim
	material.metallic = s.trim_metallic
	material.roughness = 0.35
	return material


static func cloth(team: Unit.Team) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = style(team).cloth
	material.roughness = 0.9
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


## Светящийся кристалл.
static func crystal(color: Color, energy := 2.2) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color.lightened(0.15)
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	material.metallic = 0.3
	material.roughness = 0.12
	material.rim_enabled = true
	material.rim = 0.6
	return material


## Светящиеся руны на земле — полупрозрачные, без теней.
static func rune(color: Color, alpha := 0.55) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.albedo_color = Color(color, alpha)
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = 1.5
	return material


# --- Сборка --------------------------------------------------------------------------------

## Добавляет деталь в parent и возвращает её.
static func part(parent: Node3D, mesh: Mesh, material: Material, position := Vector3.ZERO,
		rotation := Vector3.ZERO) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position
	instance.rotation = rotation
	parent.add_child(instance)
	return instance


static func box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


# --- Гранёные формы ------------------------------------------------------------------------
# Все формы с плоскими нормалями (низкополигональный вид), основание — в y = 0.

## Призма/усечённая пирамида с крышками.
static func prism(sides: int, r_bottom: float, r_top: float, height: float, angle_offset := 0.0) -> ArrayMesh:
	var geo := _Tris.new()
	var bottom: Array[Vector3] = []
	var top: Array[Vector3] = []
	for i in sides:
		var angle := angle_offset + TAU * i / sides
		var d := Vector3(cos(angle), 0.0, sin(angle))
		bottom.append(d * r_bottom)
		top.append(d * r_top + Vector3.UP * height)
	var top_center := Vector3.UP * height
	for i in sides:
		var j := (i + 1) % sides
		geo.tri(bottom[i], top[i], bottom[j])
		geo.tri(bottom[j], top[i], top[j])
		if r_top > 0.0:
			geo.tri(top_center, top[j], top[i])
		geo.tri(Vector3.ZERO, bottom[i], bottom[j])
	return geo.commit()


## Полый обод (кольцо с толщиной): для кромок чаш и поясков. Основание — в y = 0.
static func band(sides: int, r_outer: float, r_inner: float, height: float, angle_offset := 0.0) -> ArrayMesh:
	var geo := _Tris.new()
	var up := Vector3.UP * height
	for i in sides:
		var a0 := angle_offset + TAU * i / sides
		var a1 := angle_offset + TAU * (i + 1) / sides
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		var o0 := d0 * r_outer
		var o1 := d1 * r_outer
		var i0 := d0 * r_inner
		var i1 := d1 * r_inner
		# Внешняя стенка.
		geo.tri(o0, o0 + up, o1)
		geo.tri(o1, o0 + up, o1 + up)
		# Внутренняя стенка (смотрит к центру).
		geo.tri(i0, i1, i0 + up)
		geo.tri(i1, i1 + up, i0 + up)
		# Верх.
		geo.tri(i0 + up, i1 + up, o0 + up)
		geo.tri(o0 + up, i1 + up, o1 + up)
	return geo.commit()


## Кристалл-бипирамида. Начало координат — на «поясе» (самом широком месте).
static func crystal_mesh(radius: float, height: float, sides := 6, waist := 0.38) -> ArrayMesh:
	var geo := _Tris.new()
	var top := Vector3.UP * height * (1.0 - waist)
	var bottom := Vector3.DOWN * height * waist
	var ring: Array[Vector3] = []
	for i in sides:
		var angle := TAU * i / sides
		ring.append(Vector3(cos(angle), 0.0, sin(angle)) * radius)
	for i in sides:
		var j := (i + 1) % sides
		geo.tri(ring[i], top, ring[j])
		geo.tri(ring[i], ring[j], bottom)
	return geo.commit()


## Плоское кольцо на земле с ромбиками-рунами по кругу.
static func rune_ring_mesh(inner: float, outer: float, runes := 8, segments := 48) -> ArrayMesh:
	var geo := _Tris.new()
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		var d0 := Vector3(cos(a0), 0.0, sin(a0))
		var d1 := Vector3(cos(a1), 0.0, sin(a1))
		geo.tri(d0 * inner, d1 * inner, d0 * outer)
		geo.tri(d0 * outer, d1 * inner, d1 * outer)
	var mid := (inner + outer) * 0.5
	var size := (outer - inner) * 1.6
	for i in runes:
		var angle := TAU * (i + 0.5) / runes
		var d := Vector3(cos(angle), 0.0, sin(angle))
		var side := Vector3(-d.z, 0.0, d.x)
		var c := d * (mid + size * 1.2)
		var p_in := c - d * size
		var p_out := c + d * size
		var p_left := c - side * size * 0.45
		var p_right := c + side * size * 0.45
		geo.tri(p_in, p_right, p_left)
		geo.tri(p_left, p_right, p_out)
	return geo.commit()


# --- Разрушение ----------------------------------------------------------------------------

## Каменные обломки разлетаются от center и остаются лежать (руины) или исчезают.
## parent — узел, в котором они останутся (обычно визуал здания).
static func spawn_debris(parent: Node3D, center: Vector3, materials: Array, count: int, spread: float,
		height: float, size_min := 0.25, size_max := 0.65, stay := true) -> void:
	for i in count:
		var size := randf_range(size_min, size_max)
		var chunk := MeshInstance3D.new()
		chunk.mesh = box(Vector3(size, size * randf_range(0.6, 1.0), size * randf_range(0.7, 1.2)))
		chunk.material_override = materials[i % materials.size()]
		var start := center + Vector3(randf_range(-0.6, 0.6), randf_range(0.0, height), randf_range(-0.6, 0.6))
		chunk.position = start
		chunk.rotation = Vector3(randf() * TAU, randf() * TAU, randf() * TAU)
		parent.add_child(chunk)
		var angle := randf() * TAU
		var speed := randf_range(0.4, 1.0) * spread
		var velocity := Vector3(cos(angle) * speed, randf_range(2.0, 6.0), sin(angle) * speed)
		var ground := size * 0.3
		var drop := maxf(start.y - ground, 0.0)
		var flight := (velocity.y + sqrt(velocity.y * velocity.y + 2.0 * GRAVITY * drop)) / GRAVITY
		var spin := Vector3(randf_range(-8, 8), randf_range(-8, 8), randf_range(-8, 8))
		var start_rotation := chunk.rotation
		var fly := func(t: float) -> void:
			chunk.position = start + Vector3(velocity.x * t, velocity.y * t - 0.5 * GRAVITY * t * t, velocity.z * t)
			chunk.rotation = start_rotation + spin * minf(t, flight * 0.9)
		var tween := chunk.create_tween()
		tween.tween_method(fly, 0.0, flight, flight)
		if not stay:
			tween.tween_interval(randf_range(1.0, 2.0))
			tween.tween_property(chunk, "scale", Vector3.ZERO, 0.6)
			tween.tween_callback(chunk.queue_free)


## Осколки кристалла: разлетаются, светятся и гаснут.
static func shatter_crystal(parent: Node3D, center: Vector3, color: Color, count: int, size: float) -> void:
	var material := crystal(color, 3.0)
	for i in count:
		var shard := MeshInstance3D.new()
		shard.mesh = crystal_mesh(size * randf_range(0.5, 1.0), size * randf_range(1.6, 2.6), 4)
		shard.material_override = material
		shard.position = center
		parent.add_child(shard)
		var angle := TAU * i / count + randf() * 0.5
		var velocity := Vector3(cos(angle) * randf_range(3.0, 6.0), randf_range(3.0, 7.0), sin(angle) * randf_range(3.0, 6.0))
		var flight := (velocity.y + sqrt(velocity.y * velocity.y + 2.0 * GRAVITY * center.y)) / GRAVITY
		var spin := Vector3(randf_range(-10, 10), randf_range(-10, 10), randf_range(-10, 10))
		var fly := func(t: float) -> void:
			shard.position = center + Vector3(velocity.x * t, velocity.y * t - 0.5 * GRAVITY * t * t, velocity.z * t)
			shard.rotation = spin * t
		var tween := shard.create_tween()
		tween.tween_method(fly, 0.0, flight, flight)
		tween.tween_interval(randf_range(0.8, 1.6))
		tween.tween_property(shard, "scale", Vector3.ZERO, 0.5)
		tween.tween_callback(shard.queue_free)


## Клуб пыли (одноразовые частицы, удаляются сами).
static func spawn_dust(parent: Node3D, center: Vector3, color: Color, radius: float, amount := 28) -> void:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = radius
	process.direction = Vector3.UP
	process.spread = 80.0
	process.initial_velocity_min = 1.0
	process.initial_velocity_max = 3.5
	process.gravity = Vector3(0.0, -0.6, 0.0)
	process.damping_min = 1.5
	process.damping_max = 2.5
	process.scale_min = 1.2
	process.scale_max = 2.4
	var grow := Curve.new()
	grow.add_point(Vector2(0.0, 0.5))
	grow.add_point(Vector2(1.0, 1.6))
	var grow_texture := CurveTexture.new()
	grow_texture.curve = grow
	process.scale_curve = grow_texture
	var fade := Gradient.new()
	fade.set_color(0, Color(1, 1, 1, 0.7))
	fade.set_color(1, Color(1, 1, 1, 0.0))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture

	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_color = color
	material.albedo_texture = _soft_dot()
	var quad := QuadMesh.new()
	quad.size = Vector2(1.0, 1.0)
	quad.material = material

	var particles := GPUParticles3D.new()
	particles.amount = amount
	particles.lifetime = 1.8
	particles.one_shot = true
	particles.explosiveness = 0.9
	particles.process_material = process
	particles.draw_pass_1 = quad
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	particles.position = center
	parent.add_child(particles)
	particles.emitting = true
	particles.finished.connect(particles.queue_free)


static func _soft_dot() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(1, 1, 1, 0))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 32
	texture.height = 32
	return texture


## Треугольники с плоскими нормалями. Вершины передаются против часовой стрелки, если
## смотреть снаружи; в Godot лицевая сторона — по часовой, поэтому пишем a, c, b.
class _Tris:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()

	func tri(a: Vector3, b: Vector3, c: Vector3) -> void:
		var n := (b - a).cross(c - a).normalized()
		vertices.append_array(PackedVector3Array([a, c, b]))
		normals.append_array(PackedVector3Array([n, n, n]))

	func commit() -> ArrayMesh:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		return mesh
