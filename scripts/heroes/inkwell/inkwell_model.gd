class_name InkwellModel
extends HeroModel
## Внешний вид Inkwell: модель из примитивов (мантия с пятнами, глаза, чернильница с пером,
## 8 щупалец-цепочек) и её анимация. Только картинка: игровая логика щупалец (сколько их,
## какие заняты) живёт в Inkwell и лишь сообщает сюда, что показать (update_tentacles).
##
## Клипов и скелета нет — всё движение считается здесь же (animate), поэтому от HeroModel
## нужен только порядок вызовов.
##
## Вперёд — это -Z. Мантия (голова-тело) висит над кольцом из 8 щупалец; каждое
## щупальце — цепочка из 4 шарниров, смотрит наружу и изгибается к земле.

## Центр мантии (головы-тела) и её радиусы.
const MANTLE_CENTER := Vector3(0.0, 1.18, 0.06)
const MANTLE_RADIUS := 0.5
const MANTLE_SCALE := Vector3(1.0, 1.22, 1.05)
## Где растут щупальца: кольцо под мантией.
const TENTACLE_RING_Y := 0.6
const TENTACLE_RING_RADIUS := 0.27
const SEGMENT_LENGTHS := [0.32, 0.3, 0.27, 0.24]
const SEGMENT_RADII := [0.11, 0.085, 0.062, 0.04, 0.02]
## Изгиб щупальца в покое (каждый сустав относительно предыдущего).
const SEGMENT_PITCH := [-0.95, 0.35, 0.4, 0.6]
## Насколько тело поднято и уменьшено, когда сидит на союзнике.
const WRAP_LIFT := 0.75
const WRAP_SCALE := 0.75

static var _material_cache := {}

var _mantle: Node3D = null
var _face: Node3D = null
var _siphon: Node3D = null
## Щупальца: у каждого — список шарниров от основания к кончику.
var _tentacles: Array[Array] = []
## Последний шарнир каждого щупальца — к нему крепится кончик.
var _tips: Array[Node3D] = []
## Обвил союзника (R): поза «в обнимку», кольца щупалец вокруг союзника.
var _wrapping := false
var _wrap_coils: Node3D = null
var _walk_phase := 0.0
var _anim_time := 0.0
## Плевок: -1..0 — набирает чернила (мантия сжимается), 0..1 — выплёвывает.
var _spit := 0.0
var _spit_tween: Tween = null
## Колдует: щупальца поднимаются веером (0..1).
var _cast := 0.0
var _cast_tween: Tween = null


func _init(p_hero: Inkwell) -> void:
	super(p_hero)


## Поза «обвил союзника»: тело выше и меньше, щупальца поджаты, на союзнике — кольца.
func set_wrapped(on: bool, ally: Unit = null) -> void:
	_wrapping = on
	if is_instance_valid(_wrap_coils):
		_wrap_coils.queue_free()
	_wrap_coils = null
	if on and ally != null:
		_wrap_coils = Node3D.new()
		_wrap_coils.name = "InkwellCoils"
		var size := ally.collision_radius / 0.5
		for k in 3:
			var torus := TorusMesh.new()
			torus.inner_radius = 0.44 * size
			torus.outer_radius = 0.6 * size
			torus.rings = 20
			torus.ring_segments = 8
			var coil := MeshInstance3D.new()
			coil.mesh = torus
			coil.material_override = material(Inkwell.SKIN_COLOR, 0.6)
			coil.position = Vector3(0, 0.45 + k * 0.38, 0)
			coil.rotation = Vector3(0.25 * (1.0 if k % 2 == 0 else -1.0), 0.0, 0.18 * (k - 1))
			_wrap_coils.add_child(coil)
			# Присоски по кольцу.
			for m in 6:
				var angle := m * TAU / 6.0
				var sucker := part(coil, sphere(0.035), Inkwell.SUCKER_COLOR,
					Vector3(cos(angle), 0.0, sin(angle)) * 0.6 * size)
				sucker.scale = Vector3(1.0, 0.5, 1.0)
		ally.add_child(_wrap_coils)


## Целые — спереди, обрубки — сзади; занятые хватанием (held) спрятаны целиком.
func update_tentacles(tentacles_left: int, held: Array[int]) -> void:
	for order in Inkwell.CUT_ORDER.size():
		var index: int = Inkwell.CUT_ORDER[order]
		if index >= _tentacles.size():
			continue
		var whole := order >= Inkwell.TENTACLE_COUNT - tentacles_left
		var chain: Array = _tentacles[index]
		var root: Node3D = chain[0]
		(chain[1] as Node3D).visible = whole
		root.scale = Vector3.ONE if whole else Vector3(1.0, 1.0, 0.45)
		root.get_node("Stump").visible = not whole
		root.visible = not held.has(index)


## Где растёт щупальце (мировые координаты).
func get_tentacle_root(index: int) -> Vector3:
	if index < 0 or index >= _tentacles.size():
		return hero.global_position + Vector3(0.0, TENTACLE_RING_Y, 0.0)
	return (_tentacles[index][0] as Node3D).global_position


## Мировая позиция кончика щупальца (для хватания, эффектов).
func get_tentacle_tip(index: int) -> Vector3:
	if index < 0 or index >= _tips.size():
		return hero.global_position + Vector3(0.0, 0.6, 0.0)
	return _tips[index].global_position


## Откуда вылетают чернила (сифон).
func get_siphon_position() -> Vector3:
	if _siphon != null and _siphon.is_inside_tree():
		return _siphon.global_position
	return hero.global_position + Vector3(0.0, 1.0, 0.0)


## Собирает модель (Inkwell._build_visual потом расставляет щупальца).
func build() -> Node3D:
	var root := Node3D.new()
	_body = Node3D.new()
	_body.name = "Body"
	root.add_child(_body)
	_mantle = pivot(_body, MANTLE_CENTER)
	_build_mantle()
	_face = pivot(_mantle, Vector3(0.0, -0.18, 0.0))
	_build_face()
	_build_inkwell_hat()
	for i in Inkwell.TENTACLE_COUNT:
		_build_tentacle(i)
	return root


## Мантия: вытянутый купол с пятнами и чернильными потёками.
func _build_mantle() -> void:
	var dome := part(_mantle, sphere(MANTLE_RADIUS), Inkwell.SKIN_COLOR, Vector3.ZERO, Vector3.ZERO, 0.55)
	dome.scale = MANTLE_SCALE
	# Светлое брюшко под глазами.
	var belly := part(_mantle, sphere(MANTLE_RADIUS * 0.82), Inkwell.SKIN_COLOR.lightened(0.18), Vector3(0, -0.3, -0.1))
	belly.scale = Vector3(1.0, 0.7, 0.95)
	# Пятна по куполу.
	var spots := [Vector3(0.55, 0.45, 0.3), Vector3(-0.6, 0.3, 0.35), Vector3(0.2, 0.75, 0.55),
		Vector3(-0.25, 0.6, -0.5), Vector3(0.7, 0.1, -0.3), Vector3(-0.75, 0.05, -0.1),
		Vector3(0.05, 0.35, 0.9), Vector3(0.45, -0.05, 0.85), Vector3(-0.45, 0.2, 0.75)]
	for i in spots.size():
		var size := 0.07 if i % 3 == 0 else 0.05
		_surface_blob(_mantle, spots[i], Inkwell.SPOT_COLOR, size, 0.3)
	# Чернила, пролившиеся из чернильницы: клякса на макушке и потёки вниз.
	_surface_blob(_mantle, Vector3(0.05, 1.0, 0.1), Inkwell.INK_COLOR, 0.2, 0.25)
	for drip: Vector3 in [Vector3(0.35, 0.8, 0.15), Vector3(-0.3, 0.82, 0.3), Vector3(0.1, 0.78, -0.45)]:
		# Потёк — одна вытянутая капля, сужающаяся книзу, и круглая капелька на конце.
		var streak := _surface_blob(_mantle, drip * Vector3(1.04, 0.86, 1.04), Inkwell.INK_COLOR, 0.055, 0.3)
		streak.scale *= Vector3(0.8, 2.4, 1.0)
		_surface_blob(_mantle, drip * Vector3(1.1, 0.62, 1.1), Inkwell.INK_COLOR, 0.05, 0.45)


## Пятно, прижатое к поверхности мантии; direction — откуда смотрит (не обязательно единичный).
func _surface_blob(parent: Node3D, direction: Vector3, color: Color, size: float, flatness: float) -> MeshInstance3D:
	var normal := direction.normalized()
	var at := Vector3(normal.x * MANTLE_SCALE.x, normal.y * MANTLE_SCALE.y, normal.z * MANTLE_SCALE.z) \
		* MANTLE_RADIUS * 0.985
	var blob := part(parent, sphere(size), color, at)
	var up := Vector3.UP if absf(normal.y) < 0.95 else Vector3.FORWARD
	blob.basis = Basis.looking_at(normal, up).scaled_local(Vector3(1.0, 1.0, flatness))
	return blob


## Большие глаза с бровями, щёки и сифон сбоку — им он плюётся.
func _build_face() -> void:
	for side in [-1.0, 1.0]:
		var eye := pivot(_face, Vector3(side * 0.2, 0.06, -0.44))
		var white := part(eye, sphere(0.13), Inkwell.EYE_COLOR, Vector3.ZERO, Vector3.ZERO, 0.3)
		white.scale = Vector3(1.0, 1.1, 0.8)
		part(eye, sphere(0.068), Inkwell.PUPIL_COLOR, Vector3(side * -0.015, -0.01, -0.085), Vector3.ZERO, 0.3)
		part(eye, sphere(0.022), Color(1, 1, 1), Vector3(side * -0.04, 0.03, -0.14), Vector3.ZERO, 0.3)
		# Веко сверху — взгляд спокойный, чуть хитрый.
		var lid := part(eye, sphere(0.135), Inkwell.SKIN_DARK, Vector3(0, 0.045, 0.005))
		lid.scale = Vector3(1.04, 0.62, 0.84)
		var brow := part(eye, capsule(0.022, 0.2), Inkwell.SKIN_DARK.darkened(0.2), Vector3(0, 0.16, -0.06))
		brow.rotation = Vector3(0.0, 0.0, PI * 0.5 + side * 0.25)
		# Розовые щёки.
		var cheek := part(_face, sphere(0.055), Inkwell.SUCKER_COLOR, Vector3(side * 0.32, -0.08, -0.36))
		cheek.scale = Vector3(1.0, 0.6, 0.5)
	# Улыбка-полоска.
	var smile := part(_face, capsule(0.016, 0.14), Inkwell.SKIN_DARK.darkened(0.35), Vector3(0, -0.12, -0.47))
	smile.rotation = Vector3(0.0, 0.0, PI * 0.5)
	# Сифон справа: трубочка, смотрит вперёд.
	_siphon = pivot(_face, Vector3(0.36, -0.2, -0.28))
	var tube := part(_siphon, cylinder(0.05, 0.075, 0.2), Inkwell.SKIN_DARK, Vector3(0, 0, -0.06))
	tube.rotation.x = -PI * 0.5 + 0.3
	part(_siphon, cylinder(0.035, 0.035, 0.02), Inkwell.INK_COLOR, Vector3(0, -0.03, -0.16), Vector3(-PI * 0.5 + 0.3, 0, 0))


## Чернильница набекрень на макушке, из неё торчит гусиное перо.
func _build_inkwell_hat() -> void:
	var top_y := MANTLE_RADIUS * MANTLE_SCALE.y
	var hat := pivot(_mantle, Vector3(0.08, top_y - 0.04, 0.05))
	hat.rotation = Vector3(0.12, 0.0, -0.22)
	part(hat, cylinder(0.15, 0.17, 0.2), Inkwell.GLASS_COLOR, Vector3(0, 0.1, 0), Vector3.ZERO, 0.55)
	part(hat, cylinder(0.1, 0.15, 0.06), Inkwell.GLASS_COLOR.lightened(0.1), Vector3(0, 0.23, 0), Vector3.ZERO, 0.55)
	part(hat, cylinder(0.075, 0.075, 0.07), Inkwell.GLASS_COLOR, Vector3(0, 0.29, 0), Vector3.ZERO, 0.55)
	# Чернила внутри, видные сквозь «стекло» сверху, и наплыв по краю.
	part(hat, cylinder(0.065, 0.065, 0.01), Inkwell.INK_COLOR, Vector3(0, 0.325, 0), Vector3.ZERO, 0.3)
	var spill := part(hat, sphere(0.05), Inkwell.INK_COLOR, Vector3(0.07, 0.31, -0.02))
	spill.scale = Vector3(1.0, 0.5, 1.2)
	# Перо: светлое опахало на тёмном стержне, наклонено назад.
	var quill := pivot(hat, Vector3(-0.02, 0.3, 0.0))
	quill.rotation = Vector3(0.45, 0.0, 0.35)
	part(quill, cylinder(0.012, 0.012, 0.6), Inkwell.SHAFT_COLOR, Vector3(0, 0.3, 0))
	var vane := part(quill, sphere(0.1), Inkwell.QUILL_COLOR, Vector3(0.02, 0.4, 0))
	vane.scale = Vector3(0.55, 2.3, 0.12)
	var vane_tip := part(quill, sphere(0.05), Inkwell.QUILL_COLOR, Vector3(0.01, 0.62, 0))
	vane_tip.scale = Vector3(0.6, 1.6, 0.15)


## Одно щупальце: цепочка сегментов, присоски снизу, обрубок на случай отрезания.
func _build_tentacle(index: int) -> void:
	var yaw := (index + 0.5) * TAU / Inkwell.TENTACLE_COUNT
	var out := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var root := pivot(_body, out * TENTACLE_RING_RADIUS + Vector3(0, TENTACLE_RING_Y, 0))
	root.rotation.y = yaw
	var chain: Array[Node3D] = []
	var parent := root
	for j in SEGMENT_LENGTHS.size():
		var joint := parent if j == 0 else pivot(parent, Vector3(0, 0, -SEGMENT_LENGTHS[j - 1]))
		joint.rotation.x = SEGMENT_PITCH[j]
		var length: float = SEGMENT_LENGTHS[j]
		var r_from: float = SEGMENT_RADII[j]
		var r_to: float = SEGMENT_RADII[j + 1]
		# Цилиндр вдоль -Z: верх (top) смотрит наружу.
		var segment := part(joint, cylinder(r_to, r_from, length), Inkwell.SKIN_COLOR, Vector3(0, 0, -length * 0.5))
		segment.rotation.x = -PI * 0.5
		part(joint, sphere(r_from), Inkwell.SKIN_COLOR, Vector3.ZERO)
		# Присоски снизу (локальный -Y смотрит к земле).
		if j < 3:
			var sucker := part(joint, sphere(r_from * 0.42), Inkwell.SUCKER_COLOR, Vector3(0, -r_from * 0.82, -length * 0.55))
			sucker.scale = Vector3(1.0, 0.55, 1.0)
		chain.append(joint)
		parent = joint
	var tip := pivot(parent, Vector3(0, 0, -SEGMENT_LENGTHS[-1]))
	part(tip, sphere(SEGMENT_RADII[-1]), Inkwell.SKIN_COLOR, Vector3.ZERO)
	_tips.append(tip)
	# Обрубок: тёмный срез на конце укороченного основания.
	var stump := part(root, cylinder(SEGMENT_RADII[1] * 1.05, SEGMENT_RADII[1] * 1.05, 0.03), Inkwell.INK_COLOR.lightened(0.15),
		Vector3(0, 0, -SEGMENT_LENGTHS[0]))
	stump.name = "Stump"
	stump.rotation.x = -PI * 0.5
	stump.visible = false
	_tentacles.append(chain)


# --- Анимация -----------------------------------------------------------------------

## Плевок: мантия сжимается, набирая чернила, и резко подаётся вперёд.
func play_attack(_target: Unit) -> void:
	if _mantle == null:
		return
	var windup := hero.get_attack_point_time()
	var set_spit := func(value: float) -> void: _spit = value
	if _spit_tween != null and _spit_tween.is_valid():
		_spit_tween.kill()
	_spit_tween = hero.create_tween()
	_spit_tween.tween_method(set_spit, _spit, -1.0, windup * 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_spit_tween.tween_method(set_spit, -1.0, 1.0, windup * 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_spit_tween.tween_interval(0.08)
	_spit_tween.tween_method(set_spit, 1.0, 0.0, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Колдует: щупальца взлетают веером и опускаются.
func play_cast(_ability: Ability) -> void:
	if _mantle == null:
		return
	var set_cast := func(value: float) -> void: _cast = value
	if _cast_tween != null and _cast_tween.is_valid():
		_cast_tween.kill()
	_cast_tween = hero.create_tween()
	_cast_tween.tween_method(set_cast, _cast, 1.0, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_cast_tween.tween_interval(0.15)
	_cast_tween.tween_method(set_cast, 1.0, 0.0, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Поза и движения каждый кадр.
func animate(delta: float) -> void:
	if _body == null or hero.is_dead:
		return
	_anim_time += delta
	var t := _anim_time
	var blend := minf(1.0, delta * 10.0)
	var moving := hero.is_walking() and _body.visible

	var bob := 0.0
	var lean := 0.0
	var sway := 0.0
	var squash := 1.0
	var wave_speed := 1.6
	var wave_amp := 0.07
	if moving:
		# Ползёт: щупальца гребут волной, мантия покачивается вперёд-назад.
		var pace := clampf(hero.visual_speed / 2.9, 0.6, 1.6)
		var stroke_before := floori(_walk_phase / PI)
		_walk_phase += delta * 6.5 * pace
		# Шлепок — на каждом нижнем положении мантии (|sin| проходит ноль), ~0,48 с.
		if floori(_walk_phase / PI) != stroke_before:
			SoundFx.play_near(hero, Inkwell.SOUND_CRAWL, Inkwell.CRAWL_VOLUME_DB)
		bob = absf(sin(_walk_phase)) * 0.07
		lean = -0.16 + sin(_walk_phase * 2.0) * 0.04
		sway = sin(_walk_phase) * 0.06
		squash = 1.0 + sin(_walk_phase * 2.0) * 0.03
	else:
		var breathe := sin(t * 1.7)
		bob = breathe * 0.025
		lean = 0.03 + breathe * 0.02
		sway = sin(t * 0.6) * 0.04
		squash = 1.0 + breathe * 0.025

	# Плевок поверх позы.
	var wind := maxf(-_spit, 0.0)
	var hit := maxf(_spit, 0.0)
	lean += 0.18 * wind - 0.3 * hit
	squash *= 1.0 - 0.1 * wind + 0.08 * hit

	if _wrapping:
		lean = 0.15
		bob = WRAP_LIFT + sin(t * 2.0) * 0.03
	_body.position.y = lerpf(_body.position.y, bob + 0.08 * _cast, blend)
	_body.scale = _body.scale.lerp(Vector3.ONE * (WRAP_SCALE if _wrapping else 1.0), blend)
	if is_instance_valid(_wrap_coils):
		_wrap_coils.rotation.y += delta * 0.8
	var fast := minf(1.0, delta * 25.0)
	var mantle_blend := fast if _spit != 0.0 else blend
	_mantle.rotation.x = lerpf(_mantle.rotation.x, lean, mantle_blend)
	_mantle.rotation.z = lerpf(_mantle.rotation.z, sway, blend)
	var target_scale := Vector3(2.0 - squash, squash, 2.0 - squash)
	_mantle.scale = _mantle.scale.lerp(target_scale, mantle_blend)
	_face.rotation.y = lerpf(_face.rotation.y, sin(t * 0.45) * 0.15 if not moving else 0.0, blend)
	if _siphon != null:
		_siphon.scale = Vector3.ONE * (1.0 + 0.5 * hit + 0.15 * wind)

	for i in _tentacles.size():
		var chain: Array = _tentacles[i]
		var yaw := (i + 0.5) * TAU / Inkwell.TENTACLE_COUNT
		# Передние щупальца (у морды) — те, у кого направление ближе к -Z.
		var front := maxf(0.0, cos(yaw))
		var offset := i * 0.8
		for j in chain.size():
			var joint: Node3D = chain[j]
			var pitch: float = SEGMENT_PITCH[j]
			var curl := 0.0
			if moving:
				# Гребок: чётные и нечётные щупальца в противофазе, волна бежит к кончику.
				var stroke := sin(_walk_phase + (PI if i % 2 == 0 else 0.0) - j * 0.9)
				curl = stroke * 0.22 * (0.6 + 0.4 * j)
			else:
				curl = sin(t * wave_speed + offset - j * 0.7) * wave_amp * (1.0 + j * 0.6)
			# Плевок: передние щупальца поджимаются и выстреливают вверх-вперёд.
			if j == 0:
				pitch = lerpf(pitch, pitch + 0.55 * front, maxf(wind, hit))
			# Обвил союзника: щупальца уходят вниз и обнимают его (кольца — на союзнике).
			if _wrapping:
				pitch = -1.55 if j == 0 else 0.55
			# Колдовство: все щупальца поднимаются веером, кончики закручиваются.
			if _cast > 0.0:
				pitch = lerpf(pitch, -0.35 if j == 0 else 0.45 + j * 0.15, _cast)
			joint.rotation.x = lerpf(joint.rotation.x, pitch + curl, blend)
			if j == 1:
				joint.rotation.y = lerpf(joint.rotation.y, sin(t * 1.1 + offset) * 0.15, blend)


# --- Помощники (общие и для InkwellFx) ---------------------------------------------

static func pivot(parent: Node3D, at: Vector3) -> Node3D:
	var node := Node3D.new()
	node.position = at
	parent.add_child(node)
	return node


static func part(parent: Node3D, mesh: Mesh, color: Color, at: Vector3, rot := Vector3.ZERO,
		roughness := 0.8) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material(color, roughness)
	instance.position = at
	instance.rotation = rot
	parent.add_child(instance)
	return instance


static func material(color: Color, roughness: float) -> StandardMaterial3D:
	var key := "%s|%.2f" % [color.to_html(), roughness]
	if not _material_cache.has(key):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = roughness
		_material_cache[key] = mat
	return _material_cache[key]


static func sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	return mesh


static func capsule(radius: float, height: float) -> CapsuleMesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 4
	return mesh


static func cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 12
	return mesh
