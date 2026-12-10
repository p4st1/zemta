class_name TylerFx
extends RefCounted
## Эффекты способностей Тайлера (только картинка; логика — в Tyler):
##   show_bottle() — бутылка Брепси Q и короткая вспышка лечения на цели;
##   NitroFx, nitro() — заряд Нитроглицерина W (видят только союзники).
##   soap_mark(), dress_soap(), soap_impact() — метка, брусок и пена для E.
##   duel_vanish(), duel_marker(), duel_return() — эффекты ухода с карты и возврата для R.

const FOAM_COLOR := Color(1.0, 0.93, 0.96)
const SOAP_ACCENT := Color(0.98, 0.43, 0.62)
const SOAP_DEBUFF := Color(0.95, 0.25, 0.47, 0.88)
const DUEL_BORDER := Color(0.72, 0.25, 0.39)
const DUEL_FLASH := Color(1.0, 0.78, 0.63)
const BREPSI_HEAL := Color(0.52, 1.0, 0.60)

static var _soap_mesh: BoxMesh
static var _stamp_mesh: BoxMesh
static var _soap_material: StandardMaterial3D
static var _bubble_trail: ParticleProcessMaterial
static var _duel_smoke: ParticleProcessMaterial


## Бутылка взлетает над головой цели, кружится и тает.
static func show_bottle(unit: Unit) -> void:
	if not is_instance_valid(unit) or not unit.is_inside_tree():
		return
	var heal := Fx.attach(unit)
	if heal != null:
		heal.name = "BrepsiHeal"
		heal.lifetime = 0.74
		CombatFx.ground_ring(heal, Vector3.UP * 0.10, BREPSI_HEAL, 0.32, unit.collision_radius + 0.57, 0.39, 0.0)
		CombatFx.flash(heal, Vector3.UP * 0.58, BREPSI_HEAL, 1.4, 2.45, 0.22)
		var fizz := CombatFx.particles(heal, CombatFx.rising_process(),
			CombatFx.glow_material(Color(0.72, 0.94, 1.0), 1.9, "ring", true), CombatFx.quad(0.25), 14, 0.55, 0.77)
		fizz.position.y = 0.24
	var bottle := Node3D.new()
	var glass := TylerModel.part(CylinderMesh.new(), Tyler.BREPSI_COLOR, Vector3(0, 0.22, 0))
	(glass.mesh as CylinderMesh).top_radius = 0.11
	(glass.mesh as CylinderMesh).bottom_radius = 0.13
	(glass.mesh as CylinderMesh).height = 0.44
	bottle.add_child(glass)
	var neck := TylerModel.part(CylinderMesh.new(), Tyler.BREPSI_COLOR.lightened(0.2), Vector3(0, 0.52, 0))
	(neck.mesh as CylinderMesh).top_radius = 0.04
	(neck.mesh as CylinderMesh).bottom_radius = 0.1
	(neck.mesh as CylinderMesh).height = 0.18
	bottle.add_child(neck)
	var label := TylerModel.part(CylinderMesh.new(), Color(0.9, 0.15, 0.15), Vector3(0, 0.24, 0))
	(label.mesh as CylinderMesh).top_radius = 0.135
	(label.mesh as CylinderMesh).bottom_radius = 0.135
	(label.mesh as CylinderMesh).height = 0.1
	bottle.add_child(label)
	unit.add_child(bottle)
	bottle.name = "BrepsiBottle"
	bottle.position = Vector3(0, 2.0, 0)
	var tween := bottle.create_tween().set_parallel()
	tween.tween_property(bottle, "position:y", 2.8, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(bottle, "rotation:y", TAU, 0.9)
	tween.tween_property(bottle, "scale", Vector3.ONE * 0.2, 0.35).set_delay(0.55)
	tween.chain().tween_callback(bottle.queue_free)


## Картинка заряда (Tyler.NitroCharge.with_fx): видят только союзники Тайлера.
static func nitro(area: AreaEffect) -> Fx:
	var fx := NitroFx.new()
	fx.seen_by = Fx.Seen.ALLIES
	fx.source = area.get_caster()
	if fx.place(area.get_parent(), area.global_position) == null:
		return null
	fx.name = "NitroFx"
	return fx


## Метка усиленного урона. Modifier управляет временем её жизни.
static func soap_mark(unit: Unit, caster: Unit = null) -> Fx:
	if unit == null or not unit.is_inside_tree():
		return null
	var fx := SoapMarkFx.new()
	fx.radius = unit.collision_radius + 0.5
	var team := caster.team if is_instance_valid(caster) else MapLayout.get_enemy_team(unit.team)
	fx.team_color = CombatFx.team_color(team)
	if fx.place_on(unit) == null:
		return null
	fx.name = "SoapMark"
	return fx


## Вызывается после Projectile.launch, когда стандартная картинка уже создана.
static func dress_soap(projectile: Projectile) -> void:
	if not projectile.is_inside_tree() or projectile.has_node("SoapFlight"):
		return
	var sphere := projectile.get_node_or_null("Visual") as Node3D
	if sphere != null:
		sphere.hide()
	var ribbon := projectile.get_node_or_null("Trail") as Node3D
	if ribbon != null:
		ribbon.hide()
	var fx := Fx.new()
	fx.source = projectile.source if is_instance_valid(projectile.source) else null
	fx.lifetime = Projectile.MAX_LIFETIME
	fx.place(projectile, projectile.global_position)
	fx.name = "SoapFlight"
	_prepare_soap_resources()
	var bar := Node3D.new()
	bar.name = "Bar"
	fx.add_child(bar)
	CombatFx.part(bar, _soap_mesh, _soap_material)
	var team_color := CombatFx.team_color(fx.source.team) if is_instance_valid(fx.source) else FOAM_COLOR
	var stamp := CombatFx.glow_material(team_color, 1.0)
	for x in [-0.105, 0.0, 0.105]:
		CombatFx.part(bar, _stamp_mesh, stamp, Vector3(x, 0.126, 0.0))
		CombatFx.part(bar, _stamp_mesh, stamp, Vector3(x, -0.126, 0.0))
	var tumble := bar.create_tween().set_loops().set_parallel()
	tumble.tween_property(bar, "rotation:x", TAU * 2.0, 0.64).from(0.0)
	tumble.tween_property(bar, "rotation:z", TAU, 0.64).from(0.0)

	var bubbles := CombatFx.particles(fx, _bubble_trail, _bubble_material(), CombatFx.quad(0.25), 16, 0.32, 0.0)
	bubbles.one_shot = false
	bubbles.emitting = true


## Пена остаётся в мире после удаления снаряда. Вызывать из Projectile.on_hit.
static func soap_impact(projectile: Projectile) -> void:
	if not projectile.is_inside_tree():
		return
	var caster := projectile.source if is_instance_valid(projectile.source) else null
	var fx := Fx.make(projectile.get_parent(), projectile.global_position, 0.68, caster)
	if fx == null:
		return
	fx.name = "SoapImpact"
	var team_color := CombatFx.team_color(fx.source.team) if is_instance_valid(fx.source) else SOAP_ACCENT
	CombatFx.flash(fx, Vector3.ZERO, team_color, 1.05, 2.1, 0.19)
	var bubble_mesh := CombatFx.quad(1.0)
	var froth := CombatFx.glow_material(FOAM_COLOR, 1.25, "dot", true)
	for i in 12:
		var angle := TAU * float(i) / 12.0
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		var big := i % 3 == 0
		var bubble := CombatFx.part(fx, bubble_mesh, _bubble_material() if big else froth, direction * 0.12)
		bubble.scale = Vector3.ONE * (0.32 if big else 0.24)
		var travel := bubble.create_tween().set_parallel()
		travel.tween_property(bubble, "position", direction * (0.93 if big else 0.56)
			+ Vector3.UP * (0.46 if big else 0.28), 0.43).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		travel.tween_property(bubble, "scale", bubble.scale * 1.55, 0.36).set_trans(Tween.TRANS_QUAD)
		CombatFx.fade(bubble, 0.27, 0.16 if big else 0.08)


static func _prepare_soap_resources() -> void:
	if _soap_mesh != null:
		return
	_soap_mesh = BoxMesh.new()
	_soap_mesh.size = Vector3(0.54, 0.24, 0.76)
	_stamp_mesh = BoxMesh.new()
	_stamp_mesh.size = Vector3(0.045, 0.025, 0.34)
	_soap_material = StandardMaterial3D.new()
	_soap_material.albedo_color = Tyler.SOAP_COLOR
	_soap_material.roughness = 0.36
	_soap_material.emission_enabled = true
	_soap_material.emission = Tyler.SOAP_COLOR
	_soap_material.emission_energy_multiplier = 0.3
	_bubble_trail = ParticleProcessMaterial.new()
	_bubble_trail.direction = Vector3.UP
	_bubble_trail.spread = 55.0
	_bubble_trail.initial_velocity_min = 0.9
	_bubble_trail.initial_velocity_max = 2.3
	_bubble_trail.gravity = Vector3.UP * 0.8
	_bubble_trail.scale_min = 0.55
	_bubble_trail.scale_max = 1.25
	var gradient := Gradient.new()
	gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	gradient.add_point(0.65, Color.WHITE)
	var ramp := GradientTexture1D.new()
	ramp.gradient = gradient
	_bubble_trail.color_ramp = ramp


static func _bubble_material() -> ShaderMaterial:
	return CombatFx.glow_material(FOAM_COLOR, 1.55, "ring", true)


## Вспышка стягивается в точку, оставляя дым на месте ушедшего героя.
static func duel_vanish(hero: Hero) -> void:
	var fx := _duel_burst(hero, "DuelVanish")
	if fx == null:
		return
	var team_color := CombatFx.team_color(hero.team)
	CombatFx.ground_ring(fx, Vector3.UP * 0.10, team_color, 1.28, 0.25, 0.32, 0.0)
	CombatFx.flash(fx, Vector3.UP * 0.85, DUEL_FLASH, 1.7, 3.0, 0.22)
	CombatFx.particles(fx, _duel_smoke_process(),
		CombatFx.glow_material(Color(0.58, 0.29, 0.39, 0.7), 1.7, "dot", true),
		CombatFx.quad(0.95), 22, 0.72, 0.86).position.y = 0.34


## Метка на точке ухода. Не следует за героем и остаётся видимой в тумане.
static func duel_marker(hero: Hero) -> Fx:
	if not is_instance_valid(hero) or not hero.is_inside_tree():
		return null
	var fx := DuelMarkerFx.new()
	fx.seen_by = Fx.Seen.ALWAYS
	fx.team_color = CombatFx.team_color(hero.team)
	if fx.place(hero.get_parent(), Terrain.on_ground(hero.global_position)) == null:
		return null
	fx.name = "DuelMarker"
	return fx


## Тёплая вспышка раскрывается от ног вверх, расходятся два кольца.
static func duel_return(hero: Hero) -> void:
	var fx := _duel_burst(hero, "DuelReturn")
	if fx == null:
		return
	var team_color := CombatFx.team_color(hero.team)
	CombatFx.ground_ring(fx, Vector3.UP * 0.10, DUEL_FLASH, 0.35, 1.65, 0.42, 0.0)
	CombatFx.ground_ring(fx, Vector3.UP * 0.12, team_color, 0.4, 1.3, 0.47, 0.10)
	CombatFx.flash(fx, Vector3.UP * 0.55, DUEL_FLASH, 1.6, 3.1, 0.23)
	var beam := CombatFx.part(fx, CombatFx.beam_mesh(),
		CombatFx.glow_material(team_color, 1.65, "beam"), Vector3.UP * 0.85)
	beam.scale = Vector3(0.52, 0.42, 0.52)
	beam.create_tween().tween_property(beam, "scale:y", 0.85, 0.27).set_ease(Tween.EASE_OUT)
	CombatFx.fade(beam, 0.25, 0.05)
	CombatFx.particles(fx, CombatFx.rising_process(),
		CombatFx.glow_material(DUEL_FLASH, 1.8, "star", true), CombatFx.quad(0.24), 22, 0.64, 0.85)


static func _duel_burst(hero: Hero, fx_name: String) -> Fx:
	if not is_instance_valid(hero) or not hero.is_inside_tree():
		return null
	var fx := Fx.make(hero.get_parent(), Terrain.on_ground(hero.global_position), 0.93, hero)
	if fx != null:
		fx.name = fx_name
	return fx


static func _duel_smoke_process() -> ParticleProcessMaterial:
	if _duel_smoke != null:
		return _duel_smoke
	_duel_smoke = ParticleProcessMaterial.new()
	_duel_smoke.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	_duel_smoke.emission_sphere_radius = 0.45
	_duel_smoke.direction = Vector3.UP
	_duel_smoke.spread = 66.0
	_duel_smoke.gravity = Vector3.UP * 0.44
	_duel_smoke.initial_velocity_min = 0.65
	_duel_smoke.initial_velocity_max = 2.2
	_duel_smoke.scale_min = 0.60
	_duel_smoke.scale_max = 1.25
	var opacity := Gradient.new()
	opacity.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = opacity
	_duel_smoke.color_ramp = ramp
	return _duel_smoke


## Низкий ринг с крестом и четырьмя стойками. Время жизни задаёт FightClub.
class DuelMarkerFx extends Fx:
	const HALF_SIDE := 0.96
	var team_color := Color.WHITE
	var _ring: Node3D
	static var _bar_mesh: BoxMesh

	func _ready() -> void:
		if _bar_mesh == null:
			_bar_mesh = BoxMesh.new()
			_bar_mesh.size = Vector3.ONE
		_ring = Node3D.new()
		add_child(_ring)
		var cross := CombatFx.glow_material(DUEL_BORDER, 2.25, "streak")
		for angle in [-PI * 0.25, PI * 0.25]:
			var stroke := CombatFx.part(_ring, CombatFx.plane(), cross, Vector3.UP * 0.10)
			stroke.scale = Vector3(0.37, 1.0, 1.86)
			stroke.rotation.y = angle
		var corners := CombatFx.glow_material(team_color, 1.95)
		var rope := CombatFx.glow_material(DUEL_BORDER, 1.45)
		for x in [-HALF_SIDE, HALF_SIDE]:
			for z in [-HALF_SIDE, HALF_SIDE]:
				var post := CombatFx.part(_ring, _bar_mesh, corners, Vector3(x, 0.23, z))
				post.scale = Vector3(0.16, 0.42, 0.16)
			var across := CombatFx.part(_ring, _bar_mesh, rope, Vector3(0.0, 0.28, x))
			across.scale = Vector3(HALF_SIDE * 2.0, 0.065, 0.065)
			var along := CombatFx.part(_ring, _bar_mesh, rope, Vector3(x, 0.28, 0.0))
			along.scale = Vector3(0.065, 0.065, HALF_SIDE * 2.0)
		_ring.create_tween().tween_property(_ring, "scale", Vector3.ONE, 0.28) \
			.from(Vector3(0.7, 0.15, 0.7)).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	func _on_stop(fade_time: float) -> void:
		_ring.create_tween().tween_property(_ring, "scale", Vector3(0.4, 0.03, 0.4), fade_time) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)


## Низкая метка: розовые стрелки указывают внутрь, пузырьки поднимаются по краям.
class SoapMarkFx extends Fx:
	var radius := 1.0
	var team_color := Color.WHITE
	var _marker: Node3D
	static var _arrow_outline: StandardMaterial3D

	func _ready() -> void:
		if _arrow_outline == null:
			_arrow_outline = StandardMaterial3D.new()
			_arrow_outline.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			_arrow_outline.albedo_color = Color(0.33, 0.08, 0.16)
		_marker = Node3D.new()
		add_child(_marker)
		var rim := CombatFx.part(_marker, CombatFx.plane(),
			CombatFx.glow_material(SOAP_DEBUFF, 1.05, "ring"), Vector3.UP * 0.09)
		rim.scale = Vector3.ONE * radius * 2.4
		var arrow_material := CombatFx.glow_material(SOAP_ACCENT, 1.25)
		var accent := CombatFx.glow_material(team_color, 1.05, "dot")
		for i in 3:
			var angle := TAU * float(i) / 3.0
			var bracket := Node3D.new()
			bracket.rotation.y = angle
			var outer := radius + 0.20
			bracket.position = Vector3(sin(angle) * outer, 0.14, cos(angle) * outer)
			_marker.add_child(bracket)
			for side in [-1.0, 1.0]:
				var center := Vector3(side * 0.18, 0.0, -0.07)
				var outline := CombatFx.part(bracket, CombatFx.plane(), _arrow_outline, center)
				outline.scale = Vector3(0.25, 1.0, 0.66)
				outline.rotation.y = side * 0.68
				var arm := CombatFx.part(bracket, CombatFx.plane(), arrow_material,
					center + Vector3.UP * 0.02)
				arm.scale = Vector3(0.16, 1.0, 0.56)
				arm.rotation.y = outline.rotation.y
			var pip := CombatFx.part(bracket, CombatFx.plane(), accent, Vector3(0.0, 0.01, 0.28))
			pip.scale = Vector3.ONE * 0.22
			var bubble := CombatFx.part(bracket, CombatFx.quad(0.30), TylerFx._bubble_material(), Vector3.UP * 0.2)
			var rise := bubble.create_tween().set_loops().set_parallel()
			rise.tween_property(bubble, "position:y", 0.8, 1.25).from(0.12).set_delay(i * 0.17)
			rise.tween_method(func(alpha: float) -> void: bubble.set_instance_shader_parameter("fade", alpha),
				1.0, 0.0, 0.6).set_delay(i * 0.17 + 0.65)
		_marker.create_tween().tween_property(_marker, "scale", Vector3.ONE, 0.18) \
			.from(Vector3.ONE * 0.72).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)

	func _on_stop(fade_time: float) -> void:
		# После stop() Fx больше не следует за целью. Не раскрываем скрытую метку при затухании.
		_marker.visible = visible
		seen_by = Seen.FOG
		_marker.create_tween().tween_property(_marker, "scale", Vector3.ONE * 0.03, fade_time) \
			.set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)


## Три шашки и мигающий огонёк.
class NitroFx extends Fx:
	const STICK_COLOR := Color(0.75, 0.16, 0.12)
	const LIGHT_COLOR := Color(1.0, 0.3, 0.1)

	var _light: Node3D = null
	var _blink := 0.0

	func _ready() -> void:
		for i in 3:
			var stick := TylerModel.part(CylinderMesh.new(), STICK_COLOR, Vector3((i - 1) * 0.09, 0.07, 0))
			(stick.mesh as CylinderMesh).top_radius = 0.05
			(stick.mesh as CylinderMesh).bottom_radius = 0.05
			(stick.mesh as CylinderMesh).height = 0.32
			stick.rotation.x = PI * 0.5
			add_child(stick)
		_light = CombatFx.part(self, CombatFx.quad(0.24),
			CombatFx.glow_material(LIGHT_COLOR, 3.0, "dot", true), Vector3(0, 0.17, 0))

	func _process(delta: float) -> void:
		_blink = fmod(_blink + delta, 1.0)
		_light.visible = _blink < 0.25
