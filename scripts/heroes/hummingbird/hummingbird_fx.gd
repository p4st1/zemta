class_name HummingbirdFx
extends RefCounted
## Эффекты способностей Колибри (только картинка; логика — в Hummingbird):
##   FlowerFx, flower() — цветок Цветника Q;
##   BuffAura — кольцо и пыльца «Нектарного прилива» E и метки «Неистовства» R.
##   dash_start(), dash_heal() — шлейф, воздушные кольца и вспышка лечения W.

const DASH_HEAL := Color(0.56, 1.0, 0.58)


## Вызывать до перемещения. По завершении или прерыванию вызвать stop(0.5).
static func dash_start(hero: Unit, direction: Vector3) -> Fx:
	if not is_instance_valid(hero) or not hero.is_inside_tree():
		return null
	var fx := DashFx.new()
	fx.source = hero
	fx.direction = Vector3(direction.x, 0.0, direction.z).normalized()
	if fx.direction.is_zero_approx():
		fx.direction = Vector3.FORWARD.rotated(Vector3.UP, hero.global_rotation.y)
	# У ленты и каждого кольца свои точки проверки тумана.
	fx.seen_by = Fx.Seen.ALWAYS
	if fx.place(hero.get_parent(), hero.global_position + DashFx.BODY_OFFSET) == null:
		return null
	fx.name = "DashWake"
	fx.begin()
	return fx


## Короткая вспышка в фактической конечной точке живого героя.
static func dash_heal(hero: Unit) -> void:
	if is_instance_valid(hero) and hero.is_inside_tree() and not hero.is_dead:
		_dash_heal_at(hero.get_parent(), hero.global_position, hero)


## Совместимость с вызовом из SwiftDash.stop_dash() до подключения dash_start().
static func dash(_start: Vector3, finish: Vector3, _team: Unit.Team, source: Unit = null) -> void:
	var game := Game.instance
	var caster := source if is_instance_valid(source) else null
	var parent := caster.get_parent() if caster != null else (game.units_root if game != null else null)
	_dash_heal_at(parent, finish, caster)


static func _dash_heal_at(parent: Node, point: Vector3, caster: Unit) -> void:
	var heal := Fx.make(parent, point, 0.18, caster)
	if heal == null:
		return
	heal.name = "DashHeal"
	CombatFx.flash(heal, Vector3.UP * 0.62, DASH_HEAL, 0.94, 1.9, 0.15)


class DashFx extends Fx:
	const BODY_OFFSET := Vector3.UP * 1.48
	const SAMPLE_STEP := 0.24
	const RING_DISTANCE := [1.45, 2.9]
	const RING_TIME := 0.25
	const TRAIL_COLOR := Color(0.22, 0.85, 0.43, 0.90)
	const FIRST_RING_COLOR := Color(0.69, 1.0, 0.83, 0.46)
	const RING_COLOR := Color(0.64, 1.0, 0.77, 0.36)
	static var _ring_mesh: ArrayMesh

	var direction: Vector3
	var _points := PackedVector3Array()
	var _distances := PackedFloat32Array()
	var _length := 0.0
	var _next_ring := 0
	var _fade_progress := 0.0
	var _mesh := ImmediateMesh.new()
	var _trail: MeshInstance3D

	func begin() -> void:
		_points.append(global_position)
		_distances.append(0.0)
		_trail = CombatFx.part(self, _mesh, CombatFx.glow_material(TRAIL_COLOR, 2.4, "ribbon"))
		_trail.name = "DashTrail"
		_trail.hide()
		_air_ring(global_position, true)

	func _process(_delta: float) -> void:
		if not is_stopping():
			# Подстраховка, если источник удалён или вызов stop() потерян.
			if not is_instance_valid(source) or not source.is_inside_tree() or source.is_dead \
					or _age >= Hummingbird.SwiftDash.DASH_TIME + 0.10:
				stop(0.5)
			else:
				_record_position()
		_draw_trail()

	func _on_stop(fade_time: float) -> void:
		_record_position()
		var tween := create_tween()
		tween.tween_property(self, "_fade_progress", 1.0, fade_time)

	func _record_position() -> void:
		if not is_instance_valid(source) or not source.is_inside_tree():
			return
		var previous := _points[-1]
		var point := source.global_position + BODY_OFFSET
		var step := Vector2(point.x - previous.x, point.z - previous.z).length()
		if step < 0.005:
			return
		var end_distance := _length + step
		while _next_ring < RING_DISTANCE.size() and RING_DISTANCE[_next_ring] <= end_distance:
			var progress := (float(RING_DISTANCE[_next_ring]) - _length) / step
			_air_ring(previous.lerp(point, progress), false)
			_next_ring += 1
		# Дополнительные вершины удерживают плавное затухание даже между редкими кадрами.
		var samples := ceili(step / SAMPLE_STEP)
		for i in range(1, samples + 1):
			var progress := float(i) / float(samples)
			_points.append(previous.lerp(point, progress))
			_distances.append(_length + step * progress)
		_length = end_distance

	func _draw_trail() -> void:
		if _points.size() < 2:
			return
		var caster := source if is_instance_valid(source) else null
		_mesh.clear_surfaces()
		_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
		var camera := get_viewport().get_camera_3d()
		var fade_edge := lerpf(-0.20, 1.0, _fade_progress)
		var has_visible_point := false
		for i in _points.size():
			var point := _points[i]
			var to_camera := camera.global_position - point if camera != null else Vector3.UP
			var side := direction.cross(to_camera).normalized()
			if side.is_zero_approx():
				side = direction.cross(Vector3.UP)
			var progress := _distances[i] / _length
			var half_width := lerpf(0.04, 0.47, sqrt(progress))
			var alpha := smoothstep(0.0, 0.38, progress)
			alpha *= smoothstep(fade_edge, fade_edge + 0.20, progress)
			if not Fx.is_seen(Fx.Seen.FOG, caster, point):
				alpha = 0.0
			has_visible_point = has_visible_point or alpha > 0.0
			_mesh.surface_set_color(Color(1.0, 1.0, 1.0, alpha))
			_mesh.surface_set_uv(Vector2(0.0, progress))
			_mesh.surface_add_vertex(to_local(point - side * half_width))
			_mesh.surface_set_uv(Vector2(1.0, progress))
			_mesh.surface_add_vertex(to_local(point + side * half_width))
		_mesh.surface_end()
		_trail.visible = has_visible_point

	func _air_ring(point: Vector3, first: bool) -> void:
		var ring := Fx.make(self, point, RING_TIME, source)
		ring.name = "DashAirRing%d" % (0 if first else _next_ring + 1)
		ring.look_at(point + direction)
		var color := FIRST_RING_COLOR if first else RING_COLOR
		var material := CombatFx.glow_material(color, 1.65 if first else 1.35)
		var wave := CombatFx.part(ring, _air_ring_mesh(), material)
		wave.scale = Vector3.ONE * (1.85 if first else 1.55)
		var target_scale := Vector3.ONE * (2.65 if first else 2.28)
		ring.create_tween().tween_property(wave, "scale", target_scale, RING_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		CombatFx.fade(wave, RING_TIME, 0.0)

	## Неглубокий профиль даёт кольцу силуэт, когда камера смотрит вдоль его плоскости.
	static func _air_ring_mesh() -> ArrayMesh:
		if _ring_mesh != null:
			return _ring_mesh
		const SEGMENTS := 48
		const RADII := [0.405, 0.46, 0.52]
		const DEPTHS := [-0.045, 0.079, -0.04]
		const OPACITY := [0.0, 1.0, 0.0]
		var surface := SurfaceTool.new()
		_ring_mesh = ArrayMesh.new()
		for band in RADII.size() - 1:
			surface.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
			for i in SEGMENTS + 1:
				var radial := Vector2.from_angle(TAU * float(i) / float(SEGMENTS))
				for profile in range(band, band + 2):
					surface.set_color(Color(1.0, 1.0, 1.0, OPACITY[profile]))
					surface.add_vertex(Vector3(radial.x * RADII[profile], radial.y * RADII[profile], DEPTHS[profile]))
			surface.commit(_ring_mesh)
		return _ring_mesh


## Картинка цветка (Hummingbird.Flower.with_fx), лепестки — в цвет команды.
static func flower(area: AreaEffect) -> Fx:
	var fx := FlowerFx.new()
	fx.team = area.team
	fx.source = area.get_caster()
	if fx.place(area.get_parent(), area.global_position) == null:
		return null
	fx.name = "FlowerFx"
	return fx


## Картинка цветка: распускается, покачивается; при срабатывании разлетается,
## по времени — вянет (уходит в землю).
class FlowerFx extends Fx:
	const MODEL := preload("res://assets/heroes/hummingbird/flower.glb")
	const WILT_TIME := 0.35
	const MODEL_SCALE := 2.0
	## Светящееся кольцо под цветком — где он сработает (и что это не простой цветок карты).
	const RING_COLOR := Color(1.0, 0.55, 0.8, 0.55)
	## Лепестки по команде: у Зари белые с розовым, у Мглы — сиреневые.
	const PETAL_TINT := {
		Unit.Team.DAWN: Color(1.0, 1.0, 1.0),
		Unit.Team.DUSK: Color(0.62, 0.55, 1.0),
	}

	var team: Unit.Team = Unit.Team.DAWN
	var _model: Node3D = null
	var _ring: MeshInstance3D = null
	var _animation: AnimationPlayer = null
	var _bursting := false

	func _ready() -> void:
		_model = MODEL.instantiate() as Node3D
		_model.scale = Vector3.ONE * MODEL_SCALE
		_model.rotation.y = randf() * TAU
		add_child(_model)
		var mesh := _model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		HeroModel.use_vertex_colors(mesh)
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if material != null and material.resource_name == "Petals":
				var petals := material.duplicate() as StandardMaterial3D
				petals.albedo_color = PETAL_TINT.get(team, Color.WHITE)
				mesh.set_surface_override_material(surface, petals)
		_add_ring()
		_animation = _model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
		_animation.get_animation(&"idle").loop_mode = Animation.LOOP_LINEAR
		_animation.play(&"bloom")
		_animation.queue(&"idle")

	## Цветок сработал: кольцо пропадает, лепестки разлетаются (анимация burst).
	func burst() -> void:
		if is_stopping():
			return
		_bursting = true
		if _ring != null:
			_ring.queue_free()
			_ring = null
		_animation.play(&"burst")
		stop(0.0, _animation.get_animation(&"burst").length)

	## Время вышло: цветок уходит в землю.
	func _on_stop(fade_time: float) -> void:
		if _bursting:
			return
		var tween := create_tween().set_parallel(true)
		tween.tween_property(_model, "scale", Vector3.ONE * 0.01, fade_time) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		if _ring != null:
			tween.tween_property(_ring, "scale", Vector3(0.01, 0.15, 0.01), fade_time)

	func _add_ring() -> void:
		var torus := TorusMesh.new()
		torus.inner_radius = Hummingbird.Flower.TRIGGER_RADIUS + 0.35
		torus.outer_radius = Hummingbird.Flower.TRIGGER_RADIUS + 0.45
		torus.rings = 32
		torus.ring_segments = 6
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = RING_COLOR * PETAL_TINT.get(team, Color.WHITE)
		_ring = MeshInstance3D.new()
		_ring.name = "Ring"
		_ring.mesh = torus
		_ring.material_override = material
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ring.position.y = 0.03
		add_child(_ring)
		_ring.scale = Vector3(0.01, 0.15, 0.01)
		create_tween().tween_property(_ring, "scale", Vector3(1.0, 0.15, 1.0), Hummingbird.Flower.ARM_TIME) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Видимая часть эффекта: пульсирующее кольцо у ног и искорки, поднимающиеся вверх.
## Золотое — «Нектарный прилив», красное — «Неистовство».
class BuffAura extends Node3D:
	const RING_RADIUS := 0.75
	const FADE_TIME := 0.3
	var color := Color(1.0, 0.78, 0.25)
	var node_name := "BuffAura"
	var _ring: MeshInstance3D = null
	var _material: StandardMaterial3D = null
	var _pollen: GPUParticles3D = null
	var _time := 0.0

	func _ready() -> void:
		name = node_name
		var torus := TorusMesh.new()
		torus.inner_radius = RING_RADIUS - 0.07
		torus.outer_radius = RING_RADIUS
		torus.rings = 32
		torus.ring_segments = 6
		_material = StandardMaterial3D.new()
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_material.albedo_color = Color(color, 0.7)
		_ring = MeshInstance3D.new()
		_ring.mesh = torus
		_ring.material_override = _material
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ring.position.y = 0.05
		add_child(_ring)
		_ring.scale = Vector3(0.2, 0.15, 0.2)
		create_tween().tween_property(_ring, "scale", Vector3(1.0, 0.15, 1.0), 0.25) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_pollen = _make_pollen()
		add_child(_pollen)

	func _process(delta: float) -> void:
		_time += delta
		if _ring != null:
			var pulse := 1.0 + 0.06 * sin(_time * 7.0)
			_ring.rotation.y += delta * 1.5
			_ring.scale.x = pulse
			_ring.scale.z = pulse

	## Бафф закончился: кольцо гаснет, пыльца долетает, узел удаляется.
	func fade() -> void:
		if not is_inside_tree():
			queue_free()
			return
		set_process(false)
		_pollen.emitting = false
		var tween := create_tween().set_parallel(true)
		tween.tween_property(_material, "albedo_color:a", 0.0, FADE_TIME)
		tween.tween_property(_ring, "scale", Vector3(1.4, 0.15, 1.4), FADE_TIME)
		tween.chain().tween_interval(_pollen.lifetime)
		tween.chain().tween_callback(queue_free)

	func _make_pollen() -> GPUParticles3D:
		var process := ParticleProcessMaterial.new()
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		process.emission_ring_axis = Vector3.UP
		process.emission_ring_radius = RING_RADIUS
		process.emission_ring_inner_radius = RING_RADIUS * 0.6
		process.emission_ring_height = 0.1
		process.direction = Vector3.UP
		process.spread = 12.0
		process.initial_velocity_min = 0.9
		process.initial_velocity_max = 1.5
		process.gravity = Vector3.ZERO
		process.scale_min = 0.6
		process.scale_max = 1.2
		var fade_out := Gradient.new()
		fade_out.set_color(0, Color(1, 1, 1, 1))
		fade_out.set_color(1, Color(1, 1, 1, 0))
		var ramp := GradientTexture1D.new()
		ramp.gradient = fade_out
		process.color_ramp = ramp
		var particles := GPUParticles3D.new()
		particles.amount = 24
		particles.lifetime = 0.9
		particles.local_coords = false
		particles.process_material = process
		var quad := QuadMesh.new()
		quad.size = Vector2(0.17, 0.17)
		particles.draw_pass_1 = quad
		particles.material_override = CombatFx.glow_material(color, 3.2, "dot", true)
		particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		particles.visibility_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 4, 4))
		particles.position.y = 0.1
		particles.emitting = true
		return particles
