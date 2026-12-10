class_name BuildingFx
extends RefCounted
## Краткие вспышка, пыль и крошка поверх разрушения башни и трона.

static var _rubble_mesh: BoxMesh
static var _rubble_materials := {}
static var _rubble_processes := {}


static func collapse(building: Unit) -> void:
	if not is_instance_valid(building) or not building.is_inside_tree() or not (building is Tower or building is Core):
		return
	var core := building is Core
	var style := BuildingKit.style(building.team)
	var crystal: Color = style.crystal
	var fx := Fx.make(building.get_parent(), Terrain.on_ground(building.global_position),
		1.52 if core else 1.12, building)
	if fx == null:
		return
	fx.name = "CoreCollapse" if core else "TowerCollapse"
	var radius := building.collision_radius
	var crown := Vector3.UP * (Core.CRYSTAL_HEIGHT if core else Tower.CRYSTAL_HEIGHT)
	CombatFx.flash(fx, crown, crystal, 4.7 if core else 2.45, 3.2, 0.30 if core else 0.21)
	CombatFx.ground_ring(fx, Vector3.UP * 0.14, crystal, radius * 0.63, radius * 1.42, 0.48, 0.0)
	if core:
		CombatFx.ground_ring(fx, Vector3.UP * 0.17, CombatFx.team_color(building.team),
			radius * 0.56, radius * 1.58, 0.62, 0.15)
	if _rubble_mesh == null:
		_rubble_mesh = BoxMesh.new()
		_rubble_mesh.size = Vector3(1.0, 0.76, 0.84)
	var rocks := CombatFx.particles(fx, _rubble_process(core), _rubble_material(building.team),
		_rubble_mesh, 26 if core else 13, 1.13 if core else 0.9, 0.92)
	rocks.position.y = 2.7 if core else 2.0
	rocks.visibility_aabb = AABB(Vector3(-9.0, -4.0, -9.0), Vector3(18.0, 14.0, 18.0))
	var dust_color: Color = style.dark.lightened(0.30)
	var dust := CombatFx.particles(fx, CombatFx.rising_process(),
		CombatFx.glow_material(Color(dust_color, 0.62), 1.38, "dot", true),
		CombatFx.quad(1.9 if core else 1.1), 26 if core else 13, 0.93, 0.75)
	dust.position.y = 0.63


static func _rubble_material(team: Unit.Team) -> StandardMaterial3D:
	if not _rubble_materials.has(team):
		var material := StandardMaterial3D.new()
		material.albedo_color = BuildingKit.style(team).stone
		material.roughness = 0.93
		_rubble_materials[team] = material
	return _rubble_materials[team]


static func _rubble_process(core: bool) -> ParticleProcessMaterial:
	if not _rubble_processes.has(core):
		var process := ParticleProcessMaterial.new()
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
		process.emission_sphere_radius = 1.2 if core else 0.55
		process.direction = Vector3.UP
		process.spread = 104.0
		process.initial_velocity_min = 2.4 if core else 1.65
		process.initial_velocity_max = 5.3 if core else 3.7
		process.gravity = Vector3.DOWN * 11.0
		process.angular_velocity_min = -250.0
		process.angular_velocity_max = 250.0
		process.scale_min = 0.24 if core else 0.16
		process.scale_max = 0.65 if core else 0.40
		_rubble_processes[core] = process
	return _rubble_processes[core]
