class_name RockStarFx
extends RefCounted
## Эффекты способностей The Rock Star (только картинка; логика — в RockStar):
##   brain() — запасной мозг W над головой цели.
##   heavy_hit() — каменная крошка и удар по земле при срабатывании E.
##   roll_trail(), roll_bounce(), roll_hit() — пыль, отскок и удар с камня для R.
##   hide_enter(), hide_exit(), hide_heal() — появление камня, выход и лечение Q.

const STONE_DUST := Color(0.82, 0.63, 0.46, 0.73)
const STONE_FLASH := Color(1.0, 0.74, 0.49)
const HIDE_HEAL_COLOR := Color(0.58, 0.98, 0.58)

static var _chip_mesh: SphereMesh
static var _chip_material: StandardMaterial3D
static var _roll_dust_process: ParticleProcessMaterial
static var _roll_gravel_process: ParticleProcessMaterial


## Розовый мозг, парящий над головой.
static func brain() -> Node3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.98, 0.62, 0.72)
	material.emission_enabled = true
	material.emission = Color(0.98, 0.5, 0.65)
	material.emission_energy_multiplier = 0.4
	material.roughness = 0.6
	var brain := Node3D.new()
	brain.name = "Brain"
	brain.position.y = 2.3
	# Два полушария и несколько «извилин».
	for side in [-1.0, 1.0]:
		var half := MeshInstance3D.new()
		var mesh := SphereMesh.new()
		mesh.radius = 0.17
		mesh.height = 0.3
		half.mesh = mesh
		half.material_override = material
		half.position = Vector3(side * 0.1, 0.0, 0.0)
		half.scale = Vector3(0.9, 0.85, 1.25)
		brain.add_child(half)
		for i in 3:
			var fold := MeshInstance3D.new()
			var fold_mesh := SphereMesh.new()
			fold_mesh.radius = 0.07
			fold_mesh.height = 0.14
			fold.mesh = fold_mesh
			fold.material_override = material
			fold.position = Vector3(side * 0.13, 0.11, -0.12 + i * 0.12)
			brain.add_child(fold)
	brain.ready.connect(func() -> void:
		var rest_y := brain.position.y
		var tween := brain.create_tween().set_loops()
		tween.tween_property(brain, "position:y", rest_y + 0.15, 0.6).set_trans(Tween.TRANS_SINE)
		tween.tween_property(brain, "position:y", rest_y, 0.6).set_trans(Tween.TRANS_SINE)
	)
	return brain


## Всплеск крошки и короткая волна под целью. Работает и на добивании.
static func heavy_hit(attacker: Unit, target: Unit) -> void:
	if not is_instance_valid(target) or not target.is_inside_tree() or target.kind == Unit.Kind.BUILDING:
		return
	var caster := attacker if is_instance_valid(attacker) else null
	var fx := Fx.make(target.get_parent(), Terrain.on_ground(target.global_position), 0.79, caster)
	if fx == null:
		return
	fx.name = "HeavyHit"
	var color := CombatFx.team_color(caster.team) if caster != null else STONE_FLASH
	CombatFx.ground_ring(fx, Vector3.UP * 0.12, color, 0.22, target.collision_radius + 0.7, 0.28, 0.0)
	CombatFx.flash(fx, Vector3.UP * 0.64, STONE_FLASH, 1.35, 2.7, 0.16)
	_stone_dust(fx, 12, 0.46, 0.54)
	_scatter_chips(fx, 8, 0.95)


static func _stone_dust(fx: Fx, amount: int, duration: float, size: float) -> void:
	var dust := CombatFx.particles(fx, CombatFx.rising_process(),
		CombatFx.glow_material(STONE_DUST, 1.28, "dot", true), CombatFx.quad(size), amount, duration, 0.82)
	dust.position.y = 0.12


static func _stone_chip(parent: Node3D, size: Vector3, at: Vector3) -> MeshInstance3D:
	_prepare_chips()
	var chip := CombatFx.part(parent, _chip_mesh, _chip_material, at)
	chip.scale = size
	return chip


static func _prepare_chips() -> void:
	if _chip_mesh == null:
		_chip_mesh = SphereMesh.new()
		_chip_mesh.radius = 0.5
		_chip_mesh.height = 1.0
		_chip_mesh.radial_segments = 5
		_chip_mesh.rings = 2
		_chip_material = StandardMaterial3D.new()
		_chip_material.albedo_color = Color(0.51, 0.38, 0.29)
		_chip_material.roughness = 0.94


static func _scatter_chips(fx: Fx, count: int, reach: float, direction := Vector3.ZERO) -> void:
	for i in count:
		var angle := TAU * float(i) / count
		var spread := Vector3(cos(angle), 0.0, sin(angle))
		var travel := (spread + direction).normalized() * reach
		var chip := _stone_chip(fx, Vector3(0.19, 0.13, 0.26) * (1.0 + 0.16 * (i % 3)), spread * 0.14)
		chip.position.y = 0.16
		chip.create_tween().tween_property(chip, "rotation", Vector3(angle + 2.0, angle, 2.2), 0.35)
		var arc := chip.create_tween()
		arc.tween_property(chip, "position", travel * 0.55 + Vector3.UP * (0.50 + 0.15 * (i % 3)), 0.17) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
		arc.tween_property(chip, "position", travel + Vector3.UP * 0.09, 0.18) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		arc.parallel().tween_property(chip, "scale", Vector3.ZERO, 0.18)


## Пыль и камешки остаются в мире за катящимся камнем.
static func roll_trail(hero: Hero) -> Fx:
	if not is_instance_valid(hero) or not hero.is_inside_tree():
		return null
	_prepare_chips()
	if _roll_dust_process == null:
		_roll_dust_process = _roll_process(1.05, 2.4, Vector3.UP * 0.45, 0.55, 1.25)
		_roll_gravel_process = _roll_process(1.6, 3.2, Vector3.DOWN * 8.5, 0.09, 0.22)
	var fx := RollTrailFx.new()
	fx.rider = hero
	if fx.place_on(hero) == null:
		return null
	fx.name = "RollTrail"
	return fx


static func _roll_process(min_speed: float, max_speed: float, gravity: Vector3,
		min_size: float, max_size: float) -> ParticleProcessMaterial:
	var process := ParticleProcessMaterial.new()
	process.direction = Vector3(0.0, 0.62, 1.0)
	process.spread = 36.0
	process.initial_velocity_min = min_speed
	process.initial_velocity_max = max_speed
	process.gravity = gravity
	process.scale_min = min_size
	process.scale_max = max_size
	var fade := Gradient.new()
	fade.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
	var ramp := GradientTexture1D.new()
	ramp.gradient = fade
	process.color_ramp = ramp
	return process


## Крошка вылетает от поверхности, о которую ударился камень.
static func roll_bounce(point: Vector3, normal: Vector3, rider: Unit = null) -> void:
	var caster := rider if is_instance_valid(rider) else null
	var game := Game.instance
	var parent := caster.get_parent() if caster != null else (game.units_root if game != null else null)
	var fx := Fx.make(parent, Terrain.on_ground(point), 0.74, caster)
	if fx == null:
		return
	fx.name = "RollBounce"
	var away := Vector3(normal.x, 0.0, normal.z).normalized()
	_scatter_chips(fx, 10, 1.45, away * 1.35)
	_stone_dust(fx, 13, 0.53, 0.65)
	var color := CombatFx.team_color(caster.team) if caster != null else STONE_FLASH
	CombatFx.ground_ring(fx, Vector3.UP * 0.1, color, 0.28, 1.25, 0.27, 0.0)
	CombatFx.sparks(fx, Vector3.UP * 0.46, away, STONE_FLASH, 13, 1.22, 38.0)


## Всплеск на герое, которого Rock Star задел во время проката.
static func roll_hit(target: Unit, rider: Unit = null) -> void:
	if not is_instance_valid(target) or not target.is_inside_tree():
		return
	var caster := rider if is_instance_valid(rider) else null
	var fx := Fx.make(target.get_parent(), Terrain.on_ground(target.global_position), 0.72, caster)
	if fx == null:
		return
	fx.name = "RollHit"
	var color := CombatFx.team_color(caster.team) if caster != null else STONE_FLASH
	CombatFx.flash(fx, Vector3.UP * 0.89, color, 1.7, 2.55, 0.23)
	CombatFx.sparks(fx, Vector3.UP * 0.75, Vector3.UP, STONE_FLASH, 15, 1.1, 150.0)
	_scatter_chips(fx, 6, 0.9)


class RollTrailFx extends Fx:
	var rider: Hero
	var _dust: GPUParticles3D
	var _gravel: GPUParticles3D

	func _ready() -> void:
		rotation.y = rider.rotation.y
		_dust = CombatFx.particles(self, RockStarFx._roll_dust_process,
			CombatFx.glow_material(STONE_DUST, 1.36, "dot", true), CombatFx.quad(0.58), 22, 0.46, 0.0)
		_gravel = CombatFx.particles(self, RockStarFx._roll_gravel_process,
			RockStarFx._chip_material, RockStarFx._chip_mesh, 16, 0.39, 0.0)
		for emitter in [_dust, _gravel]:
			emitter.position = Vector3(0.0, 0.18, 0.51)
			emitter.one_shot = false
			emitter.emitting = true

	func _process(_delta: float) -> void:
		if not is_stopping() and is_instance_valid(rider):
			rotation.y = rider.rotation.y

	func stop(fade_time := 0.3, linger := 0.0) -> void:
		super.stop(fade_time, maxf(linger, 0.46))

	func _on_stop(_fade_time: float) -> void:
		seen_by = Seen.FOG
		for emitter in [_dust, _gravel]:
			emitter.visible = visible
			emitter.emitting = false


## Камень встаёт на землю: пыль выбрасывается наружу низко над землёй.
static func hide_enter(hero: Unit) -> void:
	_hide_burst(hero, true)


## Камень раскрывается: вверх летят комья, по земле расходится свет.
static func hide_exit(hero: Unit) -> void:
	_hide_burst(hero, false)


static func _hide_burst(hero: Unit, entering: bool) -> void:
	if not is_instance_valid(hero) or not hero.is_inside_tree():
		return
	var fx := Fx.make(hero.get_parent(), Terrain.on_ground(hero.global_position), 0.76, hero)
	if fx == null:
		return
	fx.name = "HideEnter" if entering else "HideExit"
	_stone_dust(fx, 17 if entering else 11, 0.57, 0.73)
	_scatter_chips(fx, 8, 1.0 if entering else 1.45)
	CombatFx.ground_ring(fx, Vector3.UP * 0.11, CombatFx.team_color(hero.team),
		0.56, 1.36 if entering else 1.59, 0.36, 0.0)
	if not entering:
		CombatFx.flash(fx, Vector3.UP * 0.70, STONE_FLASH, 1.25, 2.0, 0.18)


## Лечение остаётся у основания камня, пока действует модификатор.
static func hide_heal(hero: Unit) -> Fx:
	if not is_instance_valid(hero) or not hero.is_inside_tree():
		return null
	var fx := HideHealFx.new()
	fx.team_color = CombatFx.team_color(hero.team)
	if fx.place_on(hero) == null:
		return null
	fx.name = "HideHeal"
	return fx


class HideHealFx extends Fx:
	var team_color := Color.WHITE
	var _aura: Node3D

	func _ready() -> void:
		_aura = Node3D.new()
		add_child(_aura)
		var rim := CombatFx.part(_aura, CombatFx.plane(),
			CombatFx.glow_material(team_color, 1.25, "ring"), Vector3.UP * 0.10)
		rim.scale = Vector3.ONE * 2.43
		var glint := CombatFx.glow_material(HIDE_HEAL_COLOR, 2.1, "star", true)
		for i in 4:
			var angle := TAU * float(i) / 4.0
			var star := CombatFx.part(_aura, CombatFx.quad(0.42), glint,
				Vector3(cos(angle) * 1.06, 0.25, sin(angle) * 1.06))
			var rise := star.create_tween().set_loops().set_parallel()
			rise.tween_property(star, "position:y", 0.91, 0.88).from(0.25).set_delay(i * 0.13)
			rise.tween_method(func(alpha: float) -> void: star.set_instance_shader_parameter("fade", alpha),
				1.0, 0.0, 0.48).set_delay(i * 0.13 + 0.4)

	func _on_stop(fade_time: float) -> void:
		_aura.visible = visible
		seen_by = Seen.FOG
		_aura.create_tween().tween_property(_aura, "scale", Vector3.ONE * 0.05, fade_time) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
