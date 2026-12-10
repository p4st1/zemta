class_name InkwellFx
extends RefCounted
## Эффекты способностей Inkwell (только картинка; логика — в Inkwell):
##   TentacleLine   — длинное щупальце Q от тела к схваченному врагу;
##   CloudFx        — летящий сгусток и облако чернил W (через ink_cloud для with_fx);
##   drop_severed() — отрезанный кусок щупальца E.
##   wrap(), wrap_absorb() — кольца защиты и поглощение перенаправленного удара.

const WRAP_INK := Color(0.35, 0.27, 0.67)
const WRAP_GLINT := Color(0.52, 0.81, 0.96)


## Кольца обхватывают защищённого героя у ног, оставляя модель и полоски читаемыми.
static func wrap(ally: Unit) -> Fx:
	if not is_instance_valid(ally) or not ally.is_inside_tree():
		return null
	var fx := WrapFx.new()
	fx.radius = ally.collision_radius + 0.32
	fx.team_color = CombatFx.team_color(ally.team)
	if fx.place_on(ally) == null:
		return null
	fx.name = "InkWrap"
	return fx


## Капли втягиваются в кольца при каждом принятом Inkwell ударе.
static func wrap_absorb(ally: Unit) -> void:
	if not is_instance_valid(ally) or not ally.is_inside_tree() or not ally.is_visible_in_tree():
		return
	var fx := Fx.make(ally.get_parent(), ally.global_position, 0.52, ally)
	if fx == null:
		return
	fx.name = "WrapAbsorb"
	CombatFx.flash(fx, Vector3.UP * 0.55, WRAP_GLINT, 1.25, 1.85, 0.18)
	var drop := CombatFx.glow_material(WRAP_INK, 2.4, "dot", true)
	for i in 9:
		var angle := TAU * float(i) / 9.0
		var edge := Vector3(cos(angle), 0.0, sin(angle))
		var part := CombatFx.part(fx, CombatFx.quad(0.42), drop, edge * 0.96 + Vector3.UP * 0.84)
		part.create_tween().tween_property(part, "position", edge * 0.35 + Vector3.UP * 0.29, 0.24) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
		CombatFx.fade(part, 0.16, 0.13)


class WrapFx extends Fx:
	var radius := 0.85
	var team_color := Color.WHITE
	var _coils: Node3D
	static var _tube: TorusMesh

	func _ready() -> void:
		if _tube == null:
			_tube = TorusMesh.new()
			_tube.inner_radius = 0.83
			_tube.outer_radius = 1.0
			_tube.rings = 20
			_tube.ring_segments = 6
		_coils = Node3D.new()
		add_child(_coils)
		var ink := CombatFx.glow_material(WRAP_INK, 1.50)
		for i in 2:
			var coil := CombatFx.part(_coils, _tube, ink, Vector3.UP * (0.28 + i * 0.22))
			coil.scale = Vector3.ONE * (radius - i * 0.08)
			coil.rotation.x = 0.19 if i == 0 else -0.22
		var rim := CombatFx.part(_coils, CombatFx.plane(), CombatFx.glow_material(team_color, 1.15, "ring"),
			Vector3.UP * 0.10)
		rim.scale = Vector3.ONE * radius * 2.23
		_coils.create_tween().set_loops().tween_property(_coils, "rotation:y", TAU, 3.2).from(0.0)
		_coils.create_tween().tween_property(_coils, "scale", Vector3.ONE, 0.24).from(Vector3.ONE * 0.35)

	func _on_stop(fade_time: float) -> void:
		_coils.visible = visible
		seen_by = Seen.FOG
		_coils.create_tween().tween_property(_coils, "scale", Vector3(0.12, 0.03, 0.12), fade_time) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)


## Длинное щупальце от тела Inkwell к цели: дуга из сегментов и кольца вокруг цели.
## Мигает белым, когда по нему бьют; втягивается или рвётся в конце.
class TentacleLine extends Node3D:
	const SEGMENTS := 14
	const ROOT_RADIUS := 0.13
	const TIP_RADIUS := 0.07

	var inkwell: Inkwell = null
	var index := -1
	var link: Unit = null
	var target: Unit = null
	var _segments: Array[MeshInstance3D] = []
	var _suckers: Array[MeshInstance3D] = []
	var _coils: Node3D = null
	var _material: StandardMaterial3D = null
	var _sucker_material: StandardMaterial3D = null
	var _flash := 0.0
	var _time := 0.0
	## Насколько щупальце вытянуто: 0 — у тела, 1 — дотянулось до цели.
	var _reach := 0.0
	var _retracting := false

	func setup(p_inkwell: Inkwell, p_index: int, p_link: Unit, p_target: Unit) -> void:
		inkwell = p_inkwell
		index = p_index
		link = p_link
		target = p_target

	func _ready() -> void:
		top_level = true
		_material = StandardMaterial3D.new()
		_material.albedo_color = Inkwell.SKIN_COLOR
		_material.roughness = 0.6
		_sucker_material = StandardMaterial3D.new()
		_sucker_material.albedo_color = Inkwell.SUCKER_COLOR
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 1.0
		cylinder.bottom_radius = 1.0
		cylinder.height = 1.0
		cylinder.radial_segments = 10
		cylinder.rings = 1
		var ball := SphereMesh.new()
		ball.radius = 1.0
		ball.height = 2.0
		ball.radial_segments = 10
		ball.rings = 5
		for i in SEGMENTS:
			var part := MeshInstance3D.new()
			part.mesh = cylinder
			part.material_override = _material
			add_child(part)
			_segments.append(part)
			if i % 2 == 1:
				var sucker := MeshInstance3D.new()
				sucker.mesh = ball
				sucker.material_override = _sucker_material
				add_child(sucker)
				_suckers.append(sucker)
		# Кольца вокруг цели.
		_coils = Node3D.new()
		add_child(_coils)
		for k in 2:
			var torus := TorusMesh.new()
			torus.inner_radius = 0.4 + k * 0.04
			torus.outer_radius = 0.58 + k * 0.04
			torus.rings = 20
			torus.ring_segments = 8
			var coil := MeshInstance3D.new()
			coil.mesh = torus
			coil.material_override = _material
			coil.position = Vector3(0, 0.55 + k * 0.42, 0)
			coil.rotation = Vector3(0.22 if k == 0 else -0.18, 0.0, 0.15 if k == 0 else -0.2)
			_coils.add_child(coil)
		_coils.scale = Vector3.ONE * 0.01
		if link != null:
			link.connect(&"hit", func() -> void: _flash = 1.0)
		_update(0.0)

	func _process(delta: float) -> void:
		_update(delta)

	func _update(delta: float) -> void:
		if not is_instance_valid(inkwell):
			queue_free()
			return
		_time += delta
		_reach = move_toward(_reach, 0.0 if _retracting else 1.0, delta * (5.0 if _retracting else 7.0))
		if _retracting and _reach <= 0.0:
			queue_free()
			return
		_flash = maxf(0.0, _flash - delta * 5.0)
		_material.albedo_color = Inkwell.SKIN_COLOR.lerp(Color(1, 1, 1), _flash * 0.7)

		var start := inkwell.get_tentacle_root(index)
		var grip := start
		if is_instance_valid(target):
			var from_target := start - target.global_position
			from_target.y = 0.0
			var side := from_target.normalized() if from_target.length() > 0.01 else Vector3.FORWARD
			grip = target.global_position + Vector3(0, 0.75, 0) + side * (target.collision_radius * 0.9)
			_coils.global_position = target.global_position
			_coils.rotation.y = _time * 1.5
			var squeeze := 1.0 + _flash * 0.15 + sin(_time * 7.0) * 0.03
			var coil_scale := maxf(0.01, smoothstep(0.75, 1.0, _reach)) * target.collision_radius / 0.5
			_coils.scale = Vector3(coil_scale * squeeze, coil_scale, coil_scale * squeeze)
		var end := start.lerp(grip, _reach)
		var span := start.distance_to(end)
		# Дуга: середина приподнята, щупальце чуть извивается.
		var across := (end - start).cross(Vector3.UP).normalized() if span > 0.01 else Vector3.RIGHT
		var control := (start + end) * 0.5 + Vector3(0, 0.35 + span * 0.12, 0) + across * sin(_time * 5.0) * 0.12
		var sucker_i := 0
		for i in SEGMENTS:
			var a := float(i) / SEGMENTS
			var b := float(i + 1) / SEGMENTS
			var p0 := _bezier(start, control, end, a)
			var p1 := _bezier(start, control, end, b)
			var radius := lerpf(ROOT_RADIUS, TIP_RADIUS, a)
			_place(_segments[i], p0, p1, radius)
			if i % 2 == 1:
				var mid := (p0 + p1) * 0.5 + Vector3(0, -radius * 0.85, 0)
				_suckers[sucker_i].global_position = mid
				_suckers[sucker_i].scale = Vector3(radius * 0.45, radius * 0.25, radius * 0.45)
				sucker_i += 1

	static func _bezier(a: Vector3, c: Vector3, b: Vector3, t: float) -> Vector3:
		return a.lerp(c, t).lerp(c.lerp(b, t), t)

	## Цилиндр единичного размера — растянуть между двумя точками.
	static func _place(part: MeshInstance3D, p0: Vector3, p1: Vector3, radius: float) -> void:
		var dir := p1 - p0
		var length := dir.length()
		if length < 0.001:
			part.visible = false
			return
		part.visible = true
		var basis := Basis(Quaternion(Vector3.UP, dir / length)).scaled_local(Vector3(radius, length * 1.15, radius))
		part.global_transform = Transform3D(basis, (p0 + p1) * 0.5)

	## Конец: втягивается к телу; если его сломали — сначала чернильная вспышка.
	func vanish(broken: bool) -> void:
		_retracting = true
		target = null if broken else target
		if broken:
			_reach = minf(_reach, 0.55)
			_flash = 1.0
		_coils.visible = false


## Картинка облака: летящий сгусток, затем пятно, кайма и клубы чернил; гаснет плавно.
class CloudFx extends Fx:
	const PUFFS := 11
	const CLOUD_COLOR := Color(0.07, 0.05, 0.16, 0.5)

	var radius := 2.4
	## Откуда летит сгусток (в мире).
	var from := Vector3.ZERO

	var _glob: MeshInstance3D = null
	var _cloud: Node3D = null
	var _puffs: Array[MeshInstance3D] = []
	var _puff_seeds: Array[Vector3] = []
	var _material: StandardMaterial3D = null
	var _flight := 0.0
	var _time := 0.0
	var _landed := false
	var _sound: AudioStreamPlayer3D = null

	func _ready() -> void:
		_material = StandardMaterial3D.new()
		_material.albedo_color = CLOUD_COLOR
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_material.roughness = 1.0
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_glob = MeshInstance3D.new()
		_glob.mesh = InkwellModel.sphere(0.22)
		_glob.material_override = InkwellModel.material(Inkwell.INK_COLOR, 0.3)
		add_child(_glob)

	func _process(delta: float) -> void:
		if not _landed:
			# Сгусток летит дугой; садится, когда зона скажет land().
			_flight = minf(1.0, _flight + delta / Inkwell.InkCloudArea.FLIGHT_TIME)
			var arc := sin(_flight * PI) * 1.4
			_glob.global_position = from.lerp(global_position + Vector3(0, 0.2, 0), _flight) + Vector3(0, arc, 0)
			_glob.scale = Vector3.ONE * (1.0 + _flight * 0.4)
			return
		_time += delta
		for i in _puffs.size():
			var seed := _puff_seeds[i]
			_puffs[i].position.y = seed.y + sin(_time * 1.3 + seed.x * 3.0) * 0.12
			_puffs[i].rotation.y += delta * (0.2 + 0.1 * (i % 3))
		# Облако расползается в первые доли секунды.
		_cloud.scale = _cloud.scale.lerp(Vector3.ONE, minf(1.0, delta * 8.0))

	## Сгусток упал: пятно на земле, светлая кайма по границе и клубы.
	func land() -> void:
		if _landed:
			return
		_landed = true
		_glob.queue_free()
		_cloud = Node3D.new()
		_cloud.scale = Vector3.ONE * 0.2
		add_child(_cloud)
		var stain := MeshInstance3D.new()
		var disk := CylinderMesh.new()
		disk.top_radius = radius
		disk.bottom_radius = radius
		disk.height = 0.02
		disk.radial_segments = 32
		stain.mesh = disk
		stain.material_override = _material
		stain.position = Vector3(0, 0.03, 0)
		_cloud.add_child(stain)
		var edge := CombatFx.part(_cloud, CombatFx.plane(), CombatFx.glow_material(Color(0.45, 0.3, 0.9), 0.6, "ring"),
			Vector3(0, 0.05, 0))
		edge.scale = Vector3.ONE * radius * 2.15
		for i in PUFFS:
			var angle := randf() * TAU
			var dist := sqrt(randf()) * radius * 0.8
			var seed := Vector3(cos(angle) * dist, randf_range(0.35, 1.2), sin(angle) * dist)
			var puff := MeshInstance3D.new()
			puff.mesh = InkwellModel.sphere(randf_range(0.55, 0.85))
			puff.material_override = _material
			puff.position = seed
			puff.scale = Vector3(1.0, randf_range(0.55, 0.75), 1.0)
			_cloud.add_child(puff)
			_puffs.append(puff)
			_puff_seeds.append(seed)
		_sound = SoundFx.play_loop(_cloud, Inkwell.SOUND_CLOUD_LOOP)

	func _on_stop(fade_time: float) -> void:
		var tween := create_tween()
		tween.tween_property(_material, "albedo_color:a", 0.0, fade_time)
		if _cloud != null:
			for child in _cloud.get_children():
				if child is GeometryInstance3D and child.material_override is ShaderMaterial:
					CombatFx.fade(child, fade_time, 0.0)
		SoundFx.fade_out(_sound, fade_time)
		_sound = null


## Картинка облака для Inkwell.InkCloudArea (with_fx).
static func ink_cloud(area: AreaEffect) -> Fx:
	var cloud := area as Inkwell.InkCloudArea
	var fx := CloudFx.new()
	fx.name = "InkCloudFx"
	fx.radius = cloud.radius
	fx.from = cloud.from
	fx.source = cloud.get_caster()
	return fx.place(cloud.get_parent(), cloud.global_position)


## Отрезанный кусок щупальца: падает, дёргается и тает.
static func drop_severed(parent: Node3D, at: Vector3, yaw: float) -> void:
	if parent == null:
		return
	var piece := Node3D.new()
	parent.add_child(piece)
	var out := Vector3(-sin(yaw), 0.0, -cos(yaw))
	piece.global_position = Terrain.on_ground(at + out * 0.45)
	piece.rotation.y = yaw
	var lengths := [0.3, 0.27, 0.22]
	var radii := [0.075, 0.058, 0.04, 0.02]
	var joint := Node3D.new()
	joint.position = Vector3(0, 0.08, 0)
	piece.add_child(joint)
	var joints: Array[Node3D] = []
	for j in lengths.size():
		if j > 0:
			var next := Node3D.new()
			next.position = Vector3(0, 0, -lengths[j - 1])
			joint.add_child(next)
			joint = next
		joint.rotation.x = 0.25
		var mesh := MeshInstance3D.new()
		mesh.mesh = InkwellModel.cylinder(radii[j + 1], radii[j], lengths[j])
		mesh.material_override = InkwellModel.material(Inkwell.SKIN_COLOR, 0.6)
		mesh.rotation.x = -PI * 0.5
		mesh.position = Vector3(0, 0, -lengths[j] * 0.5)
		joint.add_child(mesh)
		var sucker := MeshInstance3D.new()
		sucker.mesh = InkwellModel.sphere(radii[j] * 0.4)
		sucker.material_override = InkwellModel.material(Inkwell.SUCKER_COLOR, 0.8)
		sucker.position = Vector3(0, -radii[j] * 0.8, -lengths[j] * 0.5)
		joint.add_child(sucker)
		joints.append(joint)
	# Обрубленный конец — тёмный срез.
	var cut := MeshInstance3D.new()
	cut.mesh = InkwellModel.cylinder(radii[0], radii[0], 0.02)
	cut.material_override = InkwellModel.material(Inkwell.INK_COLOR.lightened(0.15), 0.8)
	cut.rotation.x = -PI * 0.5
	cut.position = Vector3(0, 0.08, 0.0)
	piece.add_child(cut)
	var tween := piece.create_tween()
	# Дёргается: кончик сворачивается и разворачивается.
	for k in 3:
		for jt in joints:
			tween.parallel().tween_property(jt, "rotation:x", 0.9 if k % 2 == 0 else 0.1, 0.22)
		tween.tween_interval(0.02)
	tween.tween_interval(0.9)
	tween.tween_property(piece, "scale", Vector3(1.0, 0.01, 1.0), 0.5)
	tween.tween_callback(piece.queue_free)
