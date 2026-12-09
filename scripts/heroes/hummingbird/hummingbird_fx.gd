class_name HummingbirdFx
extends RefCounted
## Эффекты способностей Колибри (только картинка; логика — в Hummingbird):
##   FlowerFx, flower() — цветок Цветника Q;
##   BuffAura — кольцо и пыльца «Нектарного прилива» E и метки «Неистовства» R.


## Картинка цветка (Hummingbird.Flower.with_fx), лепестки — в цвет команды.
static func flower(area: AreaEffect) -> Fx:
	var fx := FlowerFx.new()
	fx.name = "FlowerFx"
	fx.team = area.team
	fx.source = area.get_caster()
	return fx.place(area.get_parent(), area.global_position)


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
		HummingbirdModel.use_vertex_colors(mesh)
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
