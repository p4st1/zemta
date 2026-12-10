class_name TylerFx
extends RefCounted
## Эффекты способностей Тайлера (только картинка; логика — в Tyler):
##   show_bottle() — бутылка Брепси Q над головой цели;
##   NitroFx, nitro() — заряд Нитроглицерина W (видят только союзники).
##   soap_mark(), dress_soap(), soap_impact() — метка, брусок и пена для E.

const FOAM_COLOR := Color(1.0, 0.93, 0.96)
const SOAP_ACCENT := Color(0.98, 0.43, 0.62)

static var _soap_mesh: BoxMesh
static var _stamp_mesh: BoxMesh
static var _soap_material: StandardMaterial3D
static var _bubble_trail: ParticleProcessMaterial


## Бутылка взлетает над головой цели, кружится и тает.
static func show_bottle(unit: Unit) -> void:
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
	bottle.position = Vector3(0, 2.0, 0)
	var tween := bottle.create_tween().set_parallel()
	tween.tween_property(bottle, "position:y", 2.8, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(bottle, "rotation:y", TAU, 0.9)
	tween.tween_property(bottle, "scale", Vector3.ONE * 0.2, 0.35).set_delay(0.55)
	tween.chain().tween_callback(bottle.queue_free)


## Картинка заряда (Tyler.NitroCharge.with_fx): видят только союзники Тайлера.
static func nitro(area: AreaEffect) -> Fx:
	var fx := NitroFx.new()
	fx.name = "NitroFx"
	fx.seen_by = Fx.Seen.ALLIES
	fx.source = area.get_caster()
	return fx.place(area.get_parent(), area.global_position)


## Метка усиленного урона. Modifier управляет временем её жизни.
static func soap_mark(unit: Unit, caster: Unit = null) -> Fx:
	if unit == null or not unit.is_inside_tree():
		return null
	var fx := SoapMarkFx.new()
	fx.name = "SoapMark"
	fx.radius = unit.collision_radius + 0.5
	var team := caster.team if is_instance_valid(caster) else MapLayout.get_enemy_team(unit.team)
	fx.team_color = _soap_team_color(team)
	return fx.place_on(unit)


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
	fx.name = "SoapFlight"
	fx.source = projectile.source if is_instance_valid(projectile.source) else null
	fx.lifetime = Projectile.MAX_LIFETIME
	fx.place(projectile, projectile.global_position)
	_prepare_soap_resources()
	var bar := Node3D.new()
	bar.name = "Bar"
	fx.add_child(bar)
	CombatFx.part(bar, _soap_mesh, _soap_material)
	var team_color := _soap_team_color(fx.source.team) if is_instance_valid(fx.source) else FOAM_COLOR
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
	var team_color := _soap_team_color(fx.source.team) if is_instance_valid(fx.source) else SOAP_ACCENT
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


static func _soap_team_color(team: Unit.Team) -> Color:
	return Color(0.40, 0.85, 0.40) if team == Unit.Team.DAWN else Color(0.90, 0.35, 0.30)


## Низкая метка: розовые стрелки указывают внутрь, пузырьки поднимаются по краям.
class SoapMarkFx extends Fx:
	var radius := 1.0
	var team_color := Color.WHITE
	var _marker: Node3D

	func _ready() -> void:
		_marker = Node3D.new()
		add_child(_marker)
		var rim := CombatFx.part(_marker, CombatFx.plane(),
			CombatFx.glow_material(team_color, 1.35, "ring"), Vector3.UP * 0.09)
		rim.scale = Vector3.ONE * radius * 2.4
		var arrow_material := CombatFx.glow_material(SOAP_ACCENT, 1.9, "streak")
		for i in 3:
			var angle := TAU * float(i) / 3.0
			var bracket := Node3D.new()
			bracket.rotation.y = angle
			bracket.position = Vector3(sin(angle) * radius, 0.11, cos(angle) * radius)
			_marker.add_child(bracket)
			for side in [-1.0, 1.0]:
				var arm := CombatFx.part(bracket, CombatFx.plane(), arrow_material,
					Vector3(side * 0.105, 0.0, -0.085))
				arm.scale = Vector3(0.12, 1.0, 0.40)
				arm.rotation.y = side * 0.72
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
