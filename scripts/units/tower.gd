class_name Tower
extends Actor
## Оборонительная башня.
##
## Правила (как в классических MOBA):
##   • Башня неуязвима, пока стоит хотя бы одна башня, которая её «прикрывает»
##     (T2 прикрыта T1 своей линии, T3 — T2, стражи трона — всеми T3).
##   • Бьёт в первую очередь крипов, героев — если рядом больше никого нет.
##   • Если вражеский герой атакует союзного героя в радиусе башни — башня
##     немедленно переключается на обидчика.
##   • После разрушения остаются руины.
##
## Все башни карты создаются одной функцией Tower.spawn_all(parent).

const TIER_STATS := {
	MapLayout.Tier.T1: { "health": 1800.0, "armor": 12.0, "damage": 100.0, "bounty": 160 },
	MapLayout.Tier.T2: { "health": 2100.0, "armor": 14.0, "damage": 120.0, "bounty": 200 },
	MapLayout.Tier.T3: { "health": 2300.0, "armor": 16.0, "damage": 130.0, "bounty": 225 },
	MapLayout.Tier.CORE_GUARD: { "health": 2600.0, "armor": 18.0, "damage": 130.0, "bounty": 250 },
}
const ATTACK_RANGE := 7.0
## Высота, с которой вылетают снаряды (кристалл на вершине).
const CRYSTAL_HEIGHT := 5.4
## Очки «приоритета» героя: чем больше, тем реже башня выбирает героя вместо крипа.
const HERO_TARGET_PENALTY := 1000.0

var lane: MapLayout.Lane = MapLayout.Lane.MID
var tier: MapLayout.Tier = MapLayout.Tier.T1
## Башни, которые прикрывают эту. Пока живы ВСЕ — башня неуязвима.
var protectors: Array[Tower] = []

var _protection: Modifier = null
var _visual: Node3D = null
var _crystal: Node3D = null
## Верх башни: ломается при разрушении, низ остаётся руинами.
var _upper: Node3D = null
var _shards: Node3D = null
var _rune: MeshInstance3D = null
var _light: OmniLight3D = null


## Создаёт все башни обеих команд и связывает прикрытие.
static func spawn_all(parent: Node) -> Array[Tower]:
	var towers: Array[Tower] = []
	for team in [Unit.Team.DAWN, Unit.Team.DUSK]:
		var by_key := {}  # "lane:tier" -> Tower
		var guards: Array[Tower] = []
		var tier3: Array[Tower] = []
		for data in MapLayout.get_towers(team):
			var tower := Tower.create(team, data.lane, data.tier, data.position)
			parent.add_child(tower)
			towers.append(tower)
			by_key["%d:%d" % [data.lane, data.tier]] = tower
			if data.tier == MapLayout.Tier.CORE_GUARD:
				guards.append(tower)
			elif data.tier == MapLayout.Tier.T3:
				tier3.append(tower)
		for tower in towers:
			if tower.team != team:
				continue
			match tower.tier:
				MapLayout.Tier.T2:
					var previous: Array[Tower] = [by_key["%d:%d" % [tower.lane, MapLayout.Tier.T1]]]
					tower.set_protectors(previous)
				MapLayout.Tier.T3:
					var previous: Array[Tower] = [by_key["%d:%d" % [tower.lane, MapLayout.Tier.T2]]]
					tower.set_protectors(previous)
				MapLayout.Tier.CORE_GUARD:
					tower.set_protectors(tier3)
	return towers


static func create(p_team: Unit.Team, p_lane: MapLayout.Lane, p_tier: MapLayout.Tier, p_position: Vector3) -> Tower:
	var tower := Tower.new()
	tower.team = p_team
	tower.lane = p_lane
	tower.tier = p_tier
	tower.position = p_position
	var side := "Зари" if p_team == Unit.Team.DAWN else "Мглы"
	var lane_name: String = ["верх", "мид", "низ"][p_lane]
	tower.unit_name = "Страж трона %s" % side if p_tier == MapLayout.Tier.CORE_GUARD \
		else "Башня %s (%s, T%d)" % [side, lane_name, p_tier]
	tower.name = "Tower_%s_%s_T%d" % ["Dawn" if p_team == Unit.Team.DAWN else "Dusk", lane_name, p_tier]
	tower._apply_tier_stats()
	return tower


func _apply_tier_stats() -> void:
	var stats: Dictionary = TIER_STATS[tier]
	kind = Kind.BUILDING
	base_max_health = stats.health
	base_health_regen = 0.0
	base_armor = stats.armor
	base_magic_resist = 0.0
	base_damage_min = stats.damage - 8.0
	base_damage_max = stats.damage + 8.0
	base_attack_range = ATTACK_RANGE
	acquisition_range = ATTACK_RANGE
	base_attack_time = 1.0
	attack_point = 0.25
	is_ranged = true
	projectile_speed = 22.0
	collision_radius = MapBuilder.TOWER_FOOTPRINT
	bounty_gold_min = stats.bounty
	bounty_gold_max = stats.bounty
	projectile_color = BuildingKit.style(team).crystal


func _ready() -> void:
	super()
	add_to_group("towers")
	_build_visual()
	_update_protection()


func _process(delta: float) -> void:
	# Чисто визуальное: кристалл вращается и «дышит», осколки кружат вокруг.
	if _crystal != null and not is_dead:
		var t := Time.get_ticks_msec() * 0.001
		_crystal.rotate_y(delta * 0.8)
		_crystal.position.y = CRYSTAL_HEIGHT + sin(t * 2.0) * 0.12
		_shards.rotate_y(-delta * 1.6)
		_shards.position.y = CRYSTAL_HEIGHT + sin(t * 2.0 + 1.0) * 0.18
		_light.light_energy = 1.4 + sin(t * 3.0) * 0.2


# --- Прикрытие ----------------------------------------------------------------

func set_protectors(list: Array[Tower]) -> void:
	protectors = list
	for protector in protectors:
		protector.died.connect(func(_unit: Unit, _killer: Unit) -> void: _update_protection())
	if is_inside_tree():
		_update_protection()


func is_protected() -> bool:
	if protectors.is_empty():
		return false
	for protector in protectors:
		if protector.is_dead:
			return false
	return true


func _update_protection() -> void:
	if is_dead:
		return
	if is_protected() and _protection == null:
		_protection = Modifier.invulnerable(self).named("Защита башни")
		_protection.apply_to(self)
	elif not is_protected() and _protection != null:
		remove_modifier(_protection)
		_protection = null


# --- Выбор цели -----------------------------------------------------------------

## Башня стоит на месте: держит цель, пока та в радиусе, иначе ищет новую.
func _process_idle() -> void:
	if attack_target != null and (not can_attack_target(attack_target) \
			or not is_in_attack_range(attack_target, WINDUP_RANGE_BUFFER)):
		_cancel_windup()
		attack_target = null

	var aggressor := find_hero_aggressor(get_attack_range())
	if aggressor != null and aggressor != attack_target:
		_cancel_windup()
		attack_target = aggressor

	if attack_target == null and _acquire_timer <= 0.0:
		_acquire_timer = ACQUIRE_INTERVAL
		attack_target = find_auto_target(get_attack_range())
	if attack_target != null:
		_engage(attack_target, false)


## Крипы приоритетнее героев.
func _target_score(unit: Unit) -> float:
	var score := edge_distance_to(unit)
	if unit.kind == Kind.HERO:
		score += HERO_TARGET_PENALTY
	return score


# --- Атака ------------------------------------------------------------------------

## Снаряд вылетает из кристалла на вершине, а не из основания.
func _release_attack(target: Unit) -> void:
	var damage := _compute_attack_damage(target)
	var projectile := Projectile.launch(self, target, projectile_speed, 0.0, DamageType.PHYSICAL,
		func(hit: Unit, _projectile: Projectile) -> void: _land_attack(hit, damage),
		projectile_color, 0.3)
	projectile.global_position = global_position + Vector3(0.0, CRYSTAL_HEIGHT, 0.0)


# --- Разрушение ---------------------------------------------------------------------

func _on_death(killer: Unit) -> void:
	super(killer)
	_protection = null
	remove_from_group("units")
	BuildingFx.collapse(self)
	_show_ruins()


## Верх башни рушится: камни разлетаются и остаются лежать, кристалл раскалывается,
## поднимается пыль. Остаётся обломанный низ.
func _show_ruins() -> void:
	var s := BuildingKit.style(team)
	var crystal_center := Vector3(0.0, CRYSTAL_HEIGHT, 0.0)
	if _crystal != null:
		crystal_center = _crystal.position
		_crystal.queue_free()
		_crystal = null
		_shards.queue_free()
		BuildingKit.shatter_crystal(_visual, crystal_center, s.crystal, 8, 0.22)
	if _light != null:
		var light_tween := create_tween()
		light_tween.tween_property(_light, "light_energy", 0.0, 0.8)
		light_tween.tween_callback(_light.queue_free)
		_light = null
	if _rune != null:
		_rune.queue_free()
	if _upper != null:
		_upper.queue_free()
		_upper = null
		var materials := [BuildingKit.stone(team, global_position), BuildingKit.stone(team, global_position, true)]
		BuildingKit.spawn_debris(_visual, Vector3(0.0, 2.4, 0.0), materials, 22, 3.2, 2.6)
		# Зубцы на обломанном верху.
		BuildingKit.spawn_debris(_visual, Vector3(0.0, 2.2, 0.0), materials, 6, 0.3, 0.2, 0.3, 0.55)
	BuildingKit.spawn_dust(_visual, Vector3(0.0, 2.0, 0.0), s.dark.lightened(0.3), 1.6)


# --- Внешний вид ---------------------------------------------------------------------
# Каменная башня на ступенчатом основании с контрфорсами, зубчатой площадкой,
# знамёнами и кристаллом в «короне» из четырёх зубьев. Цвета — по стилю команды.

func _build_visual() -> void:
	var s := BuildingKit.style(team)
	var stone := BuildingKit.stone(team, global_position)
	var dark := BuildingKit.stone(team, global_position, true)
	var trim := BuildingKit.trim(team)
	var color: Color = s.crystal

	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)

	# Рунный круг на земле.
	_rune = BuildingKit.part(_visual, BuildingKit.rune_ring_mesh(1.95, 2.08), BuildingKit.rune(color, 0.45),
			Vector3(0.0, 0.04, 0.0))
	_rune.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Основание: две ступени и четыре контрфорса.
	BuildingKit.part(_visual, BuildingKit.prism(8, 1.8, 1.65, 0.35, PI / 8.0), dark)
	BuildingKit.part(_visual, BuildingKit.prism(8, 1.45, 1.35, 0.3, PI / 8.0), stone, Vector3(0.0, 0.35, 0.0))
	for i in 4:
		var angle := TAU * i / 4.0 + PI / 4.0
		var buttress := BuildingKit.part(_visual, BuildingKit.box(Vector3(0.8, 1.5, 0.42)), dark,
				Vector3(cos(angle) * 1.1, 1.0, sin(angle) * 1.1), Vector3(0.0, -angle, 0.2))
		buttress.name = "Buttress"

	# Низ ствола — остаётся после разрушения.
	BuildingKit.part(_visual, BuildingKit.prism(8, 1.05, 0.96, 1.6, PI / 8.0), stone, Vector3(0.0, 0.65, 0.0))

	# Верх ствола, площадка, зубцы, знамёна и «корона» — рушатся.
	_upper = Node3D.new()
	_upper.name = "Upper"
	_visual.add_child(_upper)
	BuildingKit.part(_upper, BuildingKit.band(8, 1.1, 0.9, 0.14, PI / 8.0), trim, Vector3(0.0, 2.2, 0.0))
	BuildingKit.part(_upper, BuildingKit.prism(8, 0.96, 0.84, 1.85, PI / 8.0), stone, Vector3(0.0, 2.25, 0.0))
	BuildingKit.part(_upper, BuildingKit.prism(8, 0.84, 1.28, 0.45, PI / 8.0), dark, Vector3(0.0, 4.1, 0.0))
	BuildingKit.part(_upper, BuildingKit.prism(8, 1.32, 1.32, 0.18, PI / 8.0), stone, Vector3(0.0, 4.55, 0.0))
	BuildingKit.part(_upper, BuildingKit.band(8, 1.34, 1.1, 0.08, PI / 8.0), trim, Vector3(0.0, 4.5, 0.0))
	for i in 8:
		var angle := TAU * i / 8.0
		BuildingKit.part(_upper, BuildingKit.box(Vector3(0.3, 0.42, 0.42)), stone,
				Vector3(cos(angle) * 1.14, 4.94, sin(angle) * 1.14), Vector3(0.0, -angle, 0.0))
	# Знамёна на две стороны.
	var cloth := BuildingKit.cloth(team)
	for i in 2:
		var angle := PI * i + PI / 8.0 * 3.0
		var dir := Vector3(cos(angle), 0.0, sin(angle))
		BuildingKit.part(_upper, BuildingKit.box(Vector3(0.04, 1.3, 0.62)), cloth,
				dir * 0.9 + Vector3(0.0, 3.4, 0.0), Vector3(0.0, -angle, 0.0))
		BuildingKit.part(_upper, BuildingKit.box(Vector3(0.08, 0.08, 0.78)), trim,
				dir * 0.92 + Vector3(0.0, 4.08, 0.0), Vector3(0.0, -angle, 0.0))
	# «Корона» из четырёх зубьев, держащих кристалл.
	for i in 4:
		var angle := TAU * i / 4.0
		BuildingKit.part(_upper, BuildingKit.prism(4, 0.13, 0.02, 1.25), trim,
				Vector3(cos(angle) * 0.85, 4.7, sin(angle) * 0.85), Vector3(0.0, -angle, 0.38))

	# Кристалл и кружащие вокруг осколки.
	_crystal = Node3D.new()
	_crystal.name = "Crystal"
	_crystal.position.y = CRYSTAL_HEIGHT
	_visual.add_child(_crystal)
	BuildingKit.part(_crystal, BuildingKit.crystal_mesh(0.4, 1.45), BuildingKit.crystal(color))
	_shards = Node3D.new()
	_shards.name = "Shards"
	_shards.position.y = CRYSTAL_HEIGHT
	_visual.add_child(_shards)
	var shard_material := BuildingKit.crystal(color, 3.0)
	for i in 3:
		var angle := TAU * i / 3.0
		BuildingKit.part(_shards, BuildingKit.crystal_mesh(0.1, 0.36, 4), shard_material,
				Vector3(cos(angle) * 0.75, 0.15 * (i - 1), sin(angle) * 0.75))

	_light = OmniLight3D.new()
	_light.light_color = color
	_light.light_energy = 1.4
	_light.omni_range = 6.0
	_light.position.y = CRYSTAL_HEIGHT
	_visual.add_child(_light)
