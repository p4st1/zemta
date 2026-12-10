class_name Fountain
extends Actor
## Фонтан в углу базы.
##
##   • Союзники рядом быстро восстанавливают здоровье и ману.
##   • Враги в радиусе получают очень сильные и частые удары —
##     нырять под чужой фонтан смертельно опасно.
##   • Сам фонтан неуязвим.
##   • Рядом с ним — магазин и точка возрождения героев.

## Радиус лечения союзников.
const HEAL_RADIUS := 10.0
## Доля от максимума в секунду.
const HEALTH_PERCENT_PER_SECOND := 0.05
const MANA_PERCENT_PER_SECOND := 0.06
const HEAL_INTERVAL := 0.25
const ATTACK_RANGE := 9.0

const TEAM_WATER_COLORS := {
	Unit.Team.DAWN: Color(1.0, 0.62, 0.15),
	Unit.Team.DUSK: Color(0.58, 0.3, 1.0),
}
var _heal_timer := 0.0


static func create(p_team: Unit.Team) -> Fountain:
	var fountain := Fountain.new()
	fountain.team = p_team
	fountain.kind = Kind.BUILDING
	fountain.position = MapLayout.get_fountain_position(p_team)
	fountain.unit_name = "Фонтан Зари" if p_team == Unit.Team.DAWN else "Фонтан Мглы"
	fountain.name = "Fountain_Dawn" if p_team == Unit.Team.DAWN else "Fountain_Dusk"
	fountain.base_max_health = 10000.0
	fountain.base_armor = 50.0
	fountain.base_damage_min = 180.0
	fountain.base_damage_max = 200.0
	fountain.base_attack_range = ATTACK_RANGE
	fountain.acquisition_range = ATTACK_RANGE
	fountain.base_attack_time = 0.4
	fountain.attack_point = 0.0
	fountain.is_ranged = true
	fountain.projectile_speed = 30.0
	fountain.projectile_color = TEAM_WATER_COLORS[p_team]
	fountain.collision_radius = MapBuilder.FOUNTAIN_FOOTPRINT
	return fountain


## Фонтан команды (или null, если ещё не создан).
static func get_for_team(tree: SceneTree, p_team: Unit.Team) -> Fountain:
	for node in tree.get_nodes_in_group("fountains"):
		if node.team == p_team:
			return node
	return null


func _ready() -> void:
	super()
	add_to_group("fountains")
	Modifier.invulnerable(self).named("Неуязвимость фонтана").apply_to(self)
	_build_visual()
	FountainFx.zone(self, HEAL_RADIUS)


func _physics_process(delta: float) -> void:
	super(delta)
	_heal_timer -= delta
	if _heal_timer <= 0.0:
		_heal_timer = HEAL_INTERVAL
		_heal_allies(HEAL_INTERVAL)


## Фонтан держит цель, пока она в радиусе, и бьёт ближайшего врага.
func _process_idle() -> void:
	if attack_target != null and (not can_attack_target(attack_target) \
			or not is_in_attack_range(attack_target, WINDUP_RANGE_BUFFER)):
		_cancel_windup()
		attack_target = null
	if attack_target == null and _acquire_timer <= 0.0:
		_acquire_timer = ACQUIRE_INTERVAL
		attack_target = find_auto_target(get_attack_range())
	if attack_target != null:
		_engage(attack_target, false)


func _heal_allies(interval: float) -> void:
	for node in get_tree().get_nodes_in_group("units"):
		var unit := node as Unit
		if unit == null or unit == self or unit.team != team or unit.is_dead:
			continue
		if unit.kind == Kind.BUILDING or flat_distance_to(unit.global_position) > HEAL_RADIUS:
			continue
		unit.heal(unit.get_max_health() * HEALTH_PERCENT_PER_SECOND * interval, self)
		unit.restore_mana(unit.get_max_mana() * MANA_PERCENT_PER_SECOND * interval)
		# Значок эффекта для интерфейса (сам эффект ничего не даёт — лечим выше).
		var buff := Modifier.new(&"fountain_regen", self, interval * 2.0).named("Сила фонтана")
		buff.icon_color = TEAM_WATER_COLORS[team]
		buff.with_fx(FountainFx.regen)
		buff.apply_to(unit)


# --- Внешний вид ---------------------------------------------------------------
# Большая каменная чаша со светящейся водой, четыре пилона с кристаллами по краю,
# в центре — постамент с верхней чашей, из которой бьёт струя, и парящая сфера.

func _build_visual() -> void:
	var s := BuildingKit.style(team)
	var stone := BuildingKit.stone(team, global_position)
	var dark := BuildingKit.stone(team, global_position, true)
	var trim := BuildingKit.trim(team)
	var color: Color = TEAM_WATER_COLORS[team]

	var visual := Node3D.new()
	visual.name = "Visual"
	add_child(visual)

	var rune := BuildingKit.part(visual, BuildingKit.rune_ring_mesh(3.75, 3.9, 10, 64), BuildingKit.rune(color, 0.5),
			Vector3(0.0, 0.04, 0.0))
	rune.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	var water_material := StandardMaterial3D.new()
	water_material.albedo_color = color.darkened(0.45)
	water_material.emission_enabled = true
	water_material.emission = color
	water_material.emission_energy_multiplier = 0.35
	water_material.metallic = 0.0
	water_material.roughness = 0.03
	water_material.metallic_specular = 0.9

	# Нижняя чаша: стенка, кромка, вода.
	BuildingKit.part(visual, BuildingKit.band(12, 3.45, 3.0, 0.75), dark)
	BuildingKit.part(visual, BuildingKit.prism(12, 3.05, 3.05, 0.3), dark)
	BuildingKit.part(visual, BuildingKit.band(12, 3.5, 3.0, 0.1), trim, Vector3(0.0, 0.75, 0.0))
	BuildingKit.part(visual, BuildingKit.prism(24, 2.95, 2.95, 0.05), water_material, Vector3(0.0, 0.62, 0.0))

	# Пилоны с кристаллами по краю.
	var small_crystal := BuildingKit.crystal(s.crystal, 2.4)
	for i in 4:
		var angle := TAU * i / 4.0 + PI / 4.0
		var at := Vector3(cos(angle) * 3.2, 0.0, sin(angle) * 3.2)
		BuildingKit.part(visual, BuildingKit.prism(4, 0.42, 0.3, 1.9, PI / 4.0), stone, at)
		BuildingKit.part(visual, BuildingKit.prism(4, 0.36, 0.36, 0.1, PI / 4.0), trim, at + Vector3(0.0, 1.9, 0.0))
		BuildingKit.part(visual, BuildingKit.crystal_mesh(0.18, 0.6, 4), small_crystal, at + Vector3(0.0, 2.35, 0.0))

	# Центр: постамент, верхняя чаша с водой, шпиль и сфера.
	BuildingKit.part(visual, BuildingKit.prism(6, 0.85, 0.55, 1.45), stone, Vector3(0.0, 0.6, 0.0))
	BuildingKit.part(visual, BuildingKit.prism(8, 0.6, 1.35, 0.5), stone, Vector3(0.0, 2.0, 0.0))
	BuildingKit.part(visual, BuildingKit.band(8, 1.38, 1.18, 0.08), trim, Vector3(0.0, 2.48, 0.0))
	BuildingKit.part(visual, BuildingKit.prism(16, 1.18, 1.18, 0.02), water_material, Vector3(0.0, 2.5, 0.0))
	BuildingKit.part(visual, BuildingKit.prism(4, 0.2, 0.04, 1.3, PI / 4.0), trim, Vector3(0.0, 2.45, 0.0))

	var orb_mesh := SphereMesh.new()
	orb_mesh.radius = 0.45
	orb_mesh.height = 0.9
	BuildingKit.part(visual, orb_mesh, BuildingKit.crystal(color, 2.5), Vector3(0.0, 4.2, 0.0))

	var light := OmniLight3D.new()
	light.light_color = color
	light.light_energy = 1.4
	light.omni_range = 8.0
	light.position.y = 3.2
	visual.add_child(light)

	visual.add_child(_make_spray(color))


func _make_spray(color: Color) -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process.emission_sphere_radius = 0.3
	process.direction = Vector3.UP
	process.spread = 25.0
	process.initial_velocity_min = 3.0
	process.initial_velocity_max = 4.5
	process.gravity = Vector3(0.0, -6.0, 0.0)
	process.scale_min = 0.6
	process.scale_max = 1.0

	var drop_material := StandardMaterial3D.new()
	drop_material.albedo_color = color.lightened(0.4)
	drop_material.emission_enabled = true
	drop_material.emission = color
	drop_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var drop := SphereMesh.new()
	drop.radius = 0.08
	drop.height = 0.16
	drop.radial_segments = 6
	drop.rings = 3
	drop.material = drop_material

	var particles := GPUParticles3D.new()
	particles.name = "Spray"
	particles.amount = 60
	particles.lifetime = 1.2
	particles.process_material = process
	particles.draw_pass_1 = drop
	particles.position.y = 3.6
	particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return particles
