class_name RockStarFx
extends RefCounted
## Эффекты способностей The Rock Star (только картинка; логика — в RockStar):
##   brain() — запасной мозг W над головой цели.
##   heavy_hit() — каменная крошка и удар по земле при срабатывании E.

const STONE_DUST := Color(0.82, 0.63, 0.46, 0.73)
const STONE_FLASH := Color(1.0, 0.74, 0.49)

static var _chip_mesh: SphereMesh
static var _chip_material: StandardMaterial3D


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
	if _chip_mesh == null:
		_chip_mesh = SphereMesh.new()
		_chip_mesh.radius = 0.5
		_chip_mesh.height = 1.0
		_chip_mesh.radial_segments = 5
		_chip_mesh.rings = 2
		_chip_material = StandardMaterial3D.new()
		_chip_material.albedo_color = Color(0.51, 0.38, 0.29)
		_chip_material.roughness = 0.94
	var chip := CombatFx.part(parent, _chip_mesh, _chip_material, at)
	chip.scale = size
	return chip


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
