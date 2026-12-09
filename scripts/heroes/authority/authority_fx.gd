class_name AuthorityFx
extends RefCounted
## Эффекты и предметы способностей Authority (только картинка; логика — в Authority):
##   ChairsDisplay — два стула загадки Q над головой цели;
##   make_bunk()   — шконка W, set_model_visible() — спрятать модель под ней;
##   make_kettle(), make_mug() — чайник и кружка чефира E;
##   ChainLine, chain_link() — цепь ульты R; shame() — аура унижения (with_fx).


## Два стула над головой цели: висят, пока она думает; выбранный падает на неё.
class ChairsDisplay extends Node3D:
	const HEIGHT := 3.6
	const SPREAD := 0.85
	const CHAIR_SCALE := 1.6
	const COLORS := [Color(0.95, 0.3, 0.25), Color(0.45, 0.85, 0.35)]
	const LABELS := ["Урон", "Без лечения"]
	var question: Authority.RiddleQuestion = null
	var _chairs: Array[Node3D] = []
	var _labels: Array[Label3D] = []
	var _time := 0.0
	var _done := false

	func setup(p_question: Authority.RiddleQuestion) -> void:
		question = p_question

	func _ready() -> void:
		top_level = true
		for i in 2:
			var chair := AuthorityFx.make_chair(COLORS[i])
			chair.position = Vector3((i * 2 - 1) * SPREAD, HEIGHT, 0)
			chair.scale = Vector3.ONE * 0.05
			add_child(chair)
			_chairs.append(chair)
			chair.create_tween().tween_property(chair, "scale", Vector3.ONE * CHAIR_SCALE, 0.25) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			var label := Label3D.new()
			label.text = "%d · %s" % [i + 1, LABELS[i]]
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.font_size = 64
			label.outline_size = 16
			label.pixel_size = 0.005
			label.modulate = COLORS[i].lightened(0.3)
			# Левая подпись прижата вправо, правая — влево: не наезжают друг на друга.
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if i == 0 else HORIZONTAL_ALIGNMENT_LEFT
			label.position = Vector3((i * 2 - 1) * 0.3, HEIGHT + 0.9, 0)
			label.no_depth_test = true
			add_child(label)
			_labels.append(label)
		_follow()

	func _process(delta: float) -> void:
		_time += delta
		_follow()
		if _done:
			return
		for i in _chairs.size():
			_chairs[i].rotation.y = sin(_time * 2.0 + i * PI) * 0.35
			_chairs[i].position.y = HEIGHT + sin(_time * 3.0 + i * 1.7) * 0.06

	func _follow() -> void:
		if question != null and is_instance_valid(question.target):
			global_position = question.target.global_position

	## Выбранный стул падает на цель со вспышкой, второй исчезает.
	func show_choice(chair: int) -> void:
		_done = true
		for label in _labels:
			label.queue_free()
		_labels.clear()
		for i in _chairs.size():
			var node := _chairs[i]
			var tween := node.create_tween()
			if i == chair:
				tween.tween_property(node, "position", Vector3(0, 1.3, 0), 0.18).set_ease(Tween.EASE_IN)
				tween.tween_callback(func() -> void:
					if is_instance_valid(question.target) and question.target.get_parent() is Node3D:
						CombatFx.impact(question.target.get_parent() as Node3D,
							question.target.global_position + Vector3(0, 1.3, 0), COLORS[i], 0.32))
				tween.tween_property(node, "scale", Vector3.ONE * 0.01, 0.2)
			else:
				tween.tween_property(node, "scale", Vector3.ONE * 0.01, 0.2)
		var cleanup := create_tween()
		cleanup.tween_interval(0.5)
		cleanup.tween_callback(queue_free)

	## Загадка отменена (цель умерла) — стулья просто исчезают.
	func vanish() -> void:
		_done = true
		var tween := create_tween()
		tween.tween_property(self, "scale", Vector3.ONE * 0.01, 0.2)
		tween.tween_callback(queue_free)


static var _link_mesh: TorusMesh = null

## Одно звено цепи (как у кандалов).
static func chain_link() -> MeshInstance3D:
	if _link_mesh == null:
		_link_mesh = TorusMesh.new()
		_link_mesh.inner_radius = 0.02
		_link_mesh.outer_radius = 0.042
		_link_mesh.rings = 8
		_link_mesh.ring_segments = 6
	var link := MeshInstance3D.new()
	link.mesh = _link_mesh
	link.material_override = AuthorityModel.material(Authority.IRON_COLOR.lightened(0.1), 0.35)
	link.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return link


## Железная кружка с чефиром и паром над ней.
static func make_mug() -> Node3D:
	var mug := Node3D.new()
	_bunk_part(mug, AuthorityModel.cylinder(0.075, 0.07, 0.15), Color(0.55, 0.55, 0.58), Vector3.ZERO, 0.35)
	_bunk_part(mug, AuthorityModel.cylinder(0.066, 0.066, 0.01), Color(0.2, 0.09, 0.03), Vector3(0, 0.07, 0), 0.2)
	var handle := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.035
	torus.outer_radius = 0.05
	handle.mesh = torus
	handle.material_override = AuthorityModel.material(Color(0.55, 0.55, 0.58), 0.35)
	handle.position = Vector3(0.085, 0.0, 0)
	handle.rotation.x = PI * 0.5
	mug.add_child(handle)
	_add_steam(mug, Vector3(0, 0.1, 0), 0.6)
	return mug


## Закопчённый чайник на земле между двумя «собеседниками».
static func make_kettle() -> Node3D:
	var kettle := Node3D.new()
	var metal := Color(0.22, 0.22, 0.24)
	var body := MeshInstance3D.new()
	body.mesh = AuthorityModel.sphere(0.2)
	body.material_override = AuthorityModel.material(metal, 0.35)
	body.position = Vector3(0, 0.17, 0)
	body.scale = Vector3(1.0, 0.8, 1.0)
	kettle.add_child(body)
	_bunk_part(kettle, AuthorityModel.cylinder(0.08, 0.1, 0.06), metal, Vector3(0, 0.33, 0), 0.35)
	var spout := MeshInstance3D.new()
	spout.mesh = AuthorityModel.cylinder(0.025, 0.045, 0.22)
	spout.material_override = AuthorityModel.material(metal, 0.35)
	spout.position = Vector3(0.2, 0.22, 0)
	spout.rotation.z = -0.9
	kettle.add_child(spout)
	var handle := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.13
	torus.outer_radius = 0.155
	handle.mesh = torus
	handle.material_override = AuthorityModel.material(metal.darkened(0.2), 0.4)
	handle.position = Vector3(0, 0.34, 0)
	handle.rotation.x = PI * 0.5
	kettle.add_child(handle)
	_add_steam(kettle, Vector3(0.29, 0.33, 0), 1.0)
	return kettle


## Пар: полупрозрачные клубы поднимаются и тают по кругу.
static func _add_steam(parent: Node3D, at: Vector3, size: float) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(1, 1, 1, 0.35)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in 3:
		var puff := MeshInstance3D.new()
		puff.mesh = AuthorityModel.sphere(0.05 * size)
		puff.material_override = material
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(puff)
		var tween := puff.create_tween().set_loops()
		tween.tween_interval(i * 0.4)
		tween.tween_property(puff, "position", at + Vector3(0.03 * (i - 1), 0.45 * size, 0), 1.2) \
			.from(at).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(puff, "scale", Vector3.ONE * 2.2, 1.2).from(Vector3.ONE * 0.6)
		tween.tween_interval(maxf(0.0, 0.8 - i * 0.4))


## Аура унижения: тёмно-красное кольцо у ног и звенья, кружащие вокруг цели.
## Висит, пока висит унижение (Authority.HumiliateModifier.with_fx).
static func shame(unit: Unit) -> Fx:
	var fx := Fx.attach(unit)
	if fx == null:
		return null
	fx.name = "ShameAura"
	var ring := CombatFx.part(fx, CombatFx.plane(), CombatFx.glow_material(Color(0.9, 0.12, 0.1), 2.2, "ring"),
		Vector3(0, 0.06, 0))
	ring.scale = Vector3.ONE * 1.9
	var orbit := Node3D.new()
	orbit.position.y = 1.1
	fx.add_child(orbit)
	for i in 8:
		var link := chain_link()
		var angle := TAU * i / 8.0
		link.position = Vector3(cos(angle) * 0.55, 0.05 * sin(angle * 2.0), sin(angle) * 0.55)
		link.rotation.y = -angle
		if i % 2 == 1:
			link.rotation.z = PI * 0.5
		orbit.add_child(link)
	var spin := orbit.create_tween().set_loops()
	spin.tween_property(orbit, "rotation:y", TAU, 2.5).from(0.0)
	return fx


## Спрятать/показать модель юнита (узел "Visual" есть у героев и крипов).
static func set_model_visible(unit: Unit, shown: bool) -> void:
	var visual := unit.get_node_or_null("Visual") as Node3D
	if visual != null:
		visual.visible = shown


## Деревянный стул; цветная подсветка сиденья показывает, что он сулит.
static func make_chair(glow: Color) -> Node3D:
	var chair := Node3D.new()
	var wood := Color(0.5, 0.33, 0.2)
	var seat := MeshInstance3D.new()
	seat.mesh = AuthorityModel.box(Vector3(0.42, 0.06, 0.42))
	seat.position = Vector3(0, 0.0, 0)
	var seat_material := StandardMaterial3D.new()
	seat_material.albedo_color = wood
	seat_material.emission_enabled = true
	seat_material.emission = glow
	seat_material.emission_energy_multiplier = 0.9
	seat.material_override = seat_material
	chair.add_child(seat)
	for x in [-0.18, 0.18]:
		for z in [-0.18, 0.18]:
			var leg := MeshInstance3D.new()
			leg.mesh = AuthorityModel.cylinder(0.022, 0.022, 0.42)
			leg.material_override = AuthorityModel.material(wood.darkened(0.15), 0.8)
			leg.position = Vector3(x, -0.22, z)
			chair.add_child(leg)
	for x in [-0.18, 0.18]:
		var post := MeshInstance3D.new()
		post.mesh = AuthorityModel.cylinder(0.022, 0.022, 0.46)
		post.material_override = AuthorityModel.material(wood.darkened(0.15), 0.8)
		post.position = Vector3(x, 0.24, 0.19)
		chair.add_child(post)
	for y in [0.2, 0.38]:
		var slat := MeshInstance3D.new()
		slat.mesh = AuthorityModel.box(Vector3(0.38, 0.07, 0.03))
		slat.material_override = AuthorityModel.material(wood, 0.8)
		slat.position = Vector3(0, y, 0.19)
		chair.add_child(slat)
	var halo := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.9, 0.9)
	halo.mesh = quad
	halo.material_override = CombatFx.glow_material(glow, 1.4, "dot", true)
	halo.position = Vector3(0, 0.05, 0.05)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chair.add_child(halo)
	return chair


## Тюремная шконка: железная рама на ножках, полосатый матрас, подушка, одеяло,
## а из-под неё выглядывают глаза спрятанного.
static func make_bunk() -> Node3D:
	var bunk := Node3D.new()
	bunk.name = "Bunk"
	var frame := Color(0.32, 0.4, 0.36)
	const LENGTH := 2.0
	const WIDTH := 0.95
	const HEIGHT := 0.55
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			_bunk_part(bunk, AuthorityModel.cylinder(0.035, 0.035, HEIGHT), frame, Vector3(x * LENGTH * 0.5, HEIGHT * 0.5, z * WIDTH * 0.5), 0.4)
	for z in [-1.0, 1.0]:
		_bunk_part(bunk, AuthorityModel.box(Vector3(LENGTH, 0.06, 0.05)), frame, Vector3(0, HEIGHT - 0.06, z * WIDTH * 0.5), 0.4)
	for x in [-1.0, 1.0]:
		_bunk_part(bunk, AuthorityModel.box(Vector3(0.05, 0.06, WIDTH)), frame, Vector3(x * LENGTH * 0.5, HEIGHT - 0.06, 0), 0.4)
		# Спинка в изголовье и в ногах.
		_bunk_part(bunk, AuthorityModel.box(Vector3(0.04, 0.35, WIDTH)), frame, Vector3(x * LENGTH * 0.5, HEIGHT + 0.15, 0), 0.4)
	# Матрас в полоску.
	_bunk_part(bunk, AuthorityModel.box(Vector3(LENGTH - 0.08, 0.12, WIDTH - 0.08)), Color(0.82, 0.82, 0.78), Vector3(0, HEIGHT + 0.03, 0))
	for i in 6:
		var z := -0.36 + i * 0.145
		_bunk_part(bunk, AuthorityModel.box(Vector3(LENGTH - 0.07, 0.122, 0.04)), Color(0.36, 0.42, 0.55), Vector3(0, HEIGHT + 0.031, z))
	_bunk_part(bunk, AuthorityModel.box(Vector3(0.35, 0.09, WIDTH - 0.25)), Color(0.93, 0.93, 0.9), Vector3(-LENGTH * 0.5 + 0.28, HEIGHT + 0.13, 0))
	_bunk_part(bunk, AuthorityModel.box(Vector3(1.0, 0.05, WIDTH - 0.04)), Color(0.42, 0.4, 0.36), Vector3(0.35, HEIGHT + 0.11, 0))
	# Глаза из-под шконки.
	for side in [-1.0, 1.0]:
		_bunk_part(bunk, AuthorityModel.sphere(0.05), Color(0.95, 0.95, 0.9), Vector3(side * 0.09, 0.14, -WIDTH * 0.5 + 0.02), 0.3)
		_bunk_part(bunk, AuthorityModel.sphere(0.025), Color(0.05, 0.05, 0.05), Vector3(side * 0.09, 0.14, -WIDTH * 0.5 - 0.02), 0.3)
	return bunk


static func _bunk_part(parent: Node3D, mesh: Mesh, color: Color, at: Vector3, roughness := 0.85) -> void:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = AuthorityModel.material(color, roughness)
	part.position = at
	parent.add_child(part)


## Цепь от наручников Authority к врагу: вылетает (reach 0 → 1), потом
## обматывается вокруг цели (wrapped) и укорачивается, пока Authority подтягивается.
class ChainLine extends Node3D:
	const LINK_STEP := 0.11
	const MAX_LINKS := 120
	var from_hero: Authority = null
	var to_unit: Unit = null
	var reach := 0.0
	var wrapped := false
	var _links: Array[MeshInstance3D] = []
	var _wrap: Array[MeshInstance3D] = []
	var _done := false

	func _ready() -> void:
		top_level = true
		for i in 10:
			var link := AuthorityFx.chain_link()
			link.visible = false
			add_child(link)
			_wrap.append(link)

	func _process(_delta: float) -> void:
		if _done:
			return
		if not is_instance_valid(from_hero) or not is_instance_valid(to_unit):
			vanish()
			return
		var start := from_hero.get_chain_anchor()
		var end := to_unit.global_position + Vector3(0, 1.1, 0)
		var tip := start.lerp(end, reach)
		var length := start.distance_to(tip)
		var count := mini(int(length / LINK_STEP), MAX_LINKS)
		while _links.size() < count:
			var link := AuthorityFx.chain_link()
			add_child(link)
			_links.append(link)
		var direction := (tip - start).normalized() if length > 0.001 else Vector3.FORWARD
		var up := Vector3.UP if absf(direction.y) < 0.95 else Vector3.FORWARD
		for i in _links.size():
			var link := _links[i]
			link.visible = i < count
			if not link.visible:
				continue
			var k := (i + 0.5) / maxf(count, 1)
			var basis := Basis.looking_at(direction, up)
			if i % 2 == 1:
				basis = basis * Basis(Vector3.BACK, PI * 0.5)
			link.global_transform = Transform3D(basis.scaled_local(Vector3(1.0, 1.0, 1.4)),
				start.lerp(tip, k) + Vector3(0, -0.08 * sin(k * PI), 0))
		# Петля цепи вокруг груди цели.
		for i in _wrap.size():
			var link := _wrap[i]
			link.visible = wrapped
			if wrapped:
				var angle := TAU * i / _wrap.size()
				var at := end + Vector3(cos(angle) * 0.42, -0.05 + 0.03 * sin(angle * 3.0), sin(angle) * 0.42)
				var tangent := Vector3(-sin(angle), 0, cos(angle))
				var basis := Basis.looking_at(tangent, Vector3.UP)
				if i % 2 == 1:
					basis = basis * Basis(Vector3.BACK, PI * 0.5)
				link.global_transform = Transform3D(basis.scaled_local(Vector3(1.0, 1.0, 1.4)), at)

	func vanish() -> void:
		if _done:
			return
		_done = true
		var tween := create_tween()
		tween.tween_property(self, "scale", Vector3.ONE * 0.01, 0.2)
		tween.tween_callback(queue_free)
