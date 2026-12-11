class_name Creep
extends Actor
## Линейный крип: идёт по маршруту линии к вражескому трону и дерётся по пути.
##
## Поведение:
##   • Двигается «атакой с ходу» от точки к точке маршрута.
##   • Замечает врагов в радиусе обзора: сначала крипов, потом здания и героев.
##   • Если вражеский герой рядом приказывает атаковать или бьёт нашего героя — крип
##     переключается на обидчика («агро», AGGRO_TIME, каждый удар продлевает).
##     Приказ этого героя атаковать своего же союзника (крипа) агро сбрасывает.
##   • Разобравшись с врагами, возвращается на маршрут.
##   • Тело исчезает через пару секунд после смерти.
##
## Масштаб: 1 единица мира ≈ 100 единиц классических MOBA.

enum CreepType { MELEE, RANGED }

const STATS := {
	CreepType.MELEE: {
		"name": "Мечник", "health": 550.0, "armor": 2.0, "damage": [19.0, 23.0],
		"range": 1.0, "ranged": false, "gold": [34, 40], "xp": 57, "radius": 0.45,
	},
	CreepType.RANGED: {
		"name": "Лучник", "health": 300.0, "armor": 0.0, "damage": [21.0, 26.0],
		"range": 5.0, "ranged": true, "gold": [41, 49], "xp": 69, "radius": 0.4,
	},
}
const MOVE_SPEED := 3.25
const ACCELERATION_TIME := 0.25
const AGGRO_RADIUS := 5.0
## Сколько секунд крип преследует героя, на которого сагрился, прежде чем вернуться к линии.
const AGGRO_TIME := 2.5
## Как близко надо подойти к точке маршрута, чтобы идти к следующей
## (в толпе ровно в точку не встать).
const WAYPOINT_RADIUS := 2.5
## Смерть (тайминги общие с CreepFx.death): падение ничком, тело лежит, оседает и рассыпается прахом.
const DEATH_FALL_TIME := 0.45
## Когда тело впервые ударяется о землю (первый удар «отскока» TRANS_BOUNCE: ≈0,36 от падения).
const DEATH_HIT_TIME := 0.16
## Когда тело начинает рассыпаться и сколько это длится.
const DISSOLVE_START := 0.85
const DISSOLVE_TIME := 0.55
## До какой доли размера тело сжимается, прежде чем исчезнуть (остаток прячется в прахе).
const DISSOLVE_SHRINK := 0.25

const TEAM_COLORS := {
	Unit.Team.DAWN: { "body": Color(0.80, 0.68, 0.45), "trim": Color(1.0, 0.7, 0.2) },
	Unit.Team.DUSK: { "body": Color(0.36, 0.28, 0.44), "trim": Color(0.7, 0.4, 1.0) },
}

var creep_type: CreepType = CreepType.MELEE
var route: Array[Vector3] = []
var waypoint_index := 0

var _visual: Node3D = null
var _body: Node3D = null
var _torso: Node3D = null
var _head: Node3D = null
var _arm_left: Node3D = null
var _arm_right: Node3D = null
var _leg_left: Node3D = null
var _leg_right: Node3D = null
## Идёт анимация атаки — руки не трогаем походкой.
var _attacking := false
var _walk_phase := 0.0
var _idle_phase := 0.0
## У каждого крипа свой темп шага — пачка не марширует в ногу.
var _gait_rate := 1.0
## Насколько крип сейчас «идёт» (0 — стоит, 1 — шагает): плавный переход между позами.
var _walk_blend := 0.0
## Насколько упирается в соседа (хочет идти, но стоит).
var _push_blend := 0.0
## Крен в повороте и прошлый курс (для скорости поворота).
var _lean := 0.0
var _last_yaw := 0.0
## Стоя крип иногда оглядывается.
var _look_yaw := 0.0
var _look_left := 0.0
var _aggro_left := 0.0
## На кого сейчас агро (null — ни на кого).
var _aggro_target: Hero = null


static func create(p_team: Unit.Team, p_type: CreepType, p_route: Array[Vector3]) -> Creep:
	var creep := Creep.new()
	var stats: Dictionary = STATS[p_type]
	creep.team = p_team
	creep.kind = Kind.CREEP
	creep.creep_type = p_type
	creep.route = p_route
	creep.unit_name = stats.name
	creep.base_max_health = stats.health
	creep.base_health_regen = 0.5
	creep.base_armor = stats.armor
	creep.base_magic_resist = 0.0
	creep.base_damage_min = stats.damage[0]
	creep.base_damage_max = stats.damage[1]
	creep.base_attack_range = stats.range
	creep.base_attack_time = 1.0
	creep.attack_point = 0.47 if p_type == CreepType.MELEE else 0.5
	creep.is_ranged = stats.ranged
	creep.projectile_speed = 9.0
	creep.projectile_color = TEAM_COLORS[p_team].trim
	creep.projectile_style = &"arrow"
	creep.base_move_speed = MOVE_SPEED
	# Крипы трогаются с места с коротким разгоном — волна не «срывается» рывком.
	creep.acceleration_time = ACCELERATION_TIME
	creep.acquisition_range = 6.0
	creep.collision_radius = stats.radius
	creep.bounty_gold_min = stats.gold[0]
	creep.bounty_gold_max = stats.gold[1]
	creep.bounty_xp = stats.xp
	creep.position = p_route[0] if not p_route.is_empty() else Vector3.ZERO
	return creep


func _ready() -> void:
	super()
	add_to_group("creeps")
	_build_visual()
	_walk_phase = randf() * TAU
	_idle_phase = randf() * 10.0
	_gait_rate = randf_range(0.92, 1.08)
	_look_left = randf_range(0.5, 3.0)
	_last_yaw = rotation.y
	attack_started.connect(_on_attack_started)
	waypoint_index = mini(1, route.size() - 1)
	_go_to_waypoint()


func _physics_process(delta: float) -> void:
	if not is_dead:
		_update_lane_ai()
	super(delta)


func _process(delta: float) -> void:
	_animate(delta)


# --- ИИ линии ------------------------------------------------------------------

func _update_lane_ai() -> void:
	# Агро на героя короткое: время вышло — снова выбираем цель как обычно (крипы важнее).
	if _aggro_left > 0.0:
		_aggro_left -= get_physics_process_delta_time()
		if _aggro_left <= 0.0:
			_end_aggro()
			return

	match order:
		Order.ATTACK:
			# Целились в конкретного врага, а он умер или убежал — назад на линию.
			if not can_attack_target(order_target) \
					or flat_distance_to(order_target.global_position) > acquisition_range * IDLE_LEASH:
				_go_to_waypoint()
		Order.ATTACK_MOVE:
			if attack_target == null and waypoint_index < route.size() - 1 \
					and flat_distance_to(route[waypoint_index]) <= WAYPOINT_RADIUS:
				waypoint_index += 1
				_go_to_waypoint()
		Order.IDLE:
			# Дошли до конца маршрута (вражеский трон) — продолжаем атаку с ходу там же.
			if attack_target == null:
				_go_to_waypoint()


# --- Агро -------------------------------------------------------------------------------

## Вражеский герой aggressor напал на нашего героя victim: крипы команды victim рядом
## с обидчиком бросают свои цели и бьют его.
static func aggro_on(aggressor: Hero, victim: Hero) -> void:
	if not aggressor.is_inside_tree():
		return
	for node in aggressor.get_tree().get_nodes_in_group("creeps"):
		var creep := node as Creep
		if creep == null or creep.is_dead or creep.team != victim.team:
			continue
		if creep.flat_distance_to(aggressor.global_position) <= AGGRO_RADIUS:
			creep._start_aggro(aggressor)


## Герой hero приказал атаковать своего союзника: вражеские крипы, сагрившиеся на него,
## бросают его и выбирают цель заново (обычно — ближайшего крипа).
static func drop_aggro_on(hero: Hero) -> void:
	if not hero.is_inside_tree():
		return
	for node in hero.get_tree().get_nodes_in_group("creeps"):
		var creep := node as Creep
		if creep != null and not creep.is_dead and creep._aggro_target == hero:
			creep._end_aggro()


func _start_aggro(aggressor: Hero) -> void:
	if not can_attack_target(aggressor):
		return
	_aggro_target = aggressor
	_aggro_left = AGGRO_TIME
	if order != Order.ATTACK or order_target != aggressor:
		order_attack(aggressor)


func _end_aggro() -> void:
	var target := _aggro_target
	_aggro_target = null
	_aggro_left = 0.0
	if order == Order.ATTACK and order_target == target:
		_go_to_waypoint()


func _go_to_waypoint() -> void:
	if route.is_empty():
		return
	order_attack_move(route[waypoint_index])


## Крипы сначала бьют крипов, потом здания, героев — в последнюю очередь.
func _target_score(unit: Unit) -> float:
	var score := edge_distance_to(unit)
	match unit.kind:
		Kind.BUILDING:
			score += 4.0
		Kind.HERO:
			score += 8.0
	return score


# --- Смерть ----------------------------------------------------------------------

func _on_death(killer: Unit) -> void:
	super(killer)
	remove_from_group("units")
	remove_from_group("creeps")
	# Ноги подкашиваются, тело валится ничком, руки обмякают, поднимается пыль,
	# потом тело оседает и рассыпается прахом (эффект — CreepFx.death).
	if _visual != null:
		_attacking = true
		CreepFx.death(self)
		var tween := create_tween().set_parallel()
		tween.tween_property(_visual, "rotation:x", -PI * 0.5, DEATH_FALL_TIME).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tween.tween_property(_visual, "position:y", 0.12, DEATH_FALL_TIME)
		tween.tween_property(_leg_left, "rotation:x", 0.5, 0.3)
		tween.tween_property(_leg_right, "rotation:x", 0.2, 0.3)
		tween.tween_property(_arm_left, "rotation", Vector3(2.2, 0.0, 0.6), 0.35)
		tween.tween_property(_arm_right, "rotation", Vector3(2.6, 0.0, -0.7), 0.35)
		tween.tween_property(_head, "rotation:x", -0.4, 0.4)
		tween.chain().tween_interval(DISSOLVE_START - DEATH_FALL_TIME)
		# Тело рассыпается: сжимается к своей середине (её видно сверху) и сплющивается
		# (модель лежит, её локальная ось Z смотрит вверх), пока из него поднимается прах.
		var crumble := Vector3(DISSOLVE_SHRINK, DISSOLVE_SHRINK, 0.05)
		tween.chain().tween_property(_visual, "scale", crumble, DISSOLVE_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		# Сжатие идёт к ногам (там опора модели) — сдвигаем вперёд, чтобы середина тела стояла.
		var body_middle := CreepFx.BODY_CENTER.z * (1.0 - DISSOLVE_SHRINK)
		tween.tween_property(_visual, "position", Vector3(0.0, 0.04, body_middle), DISSOLVE_TIME) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
		tween.chain().tween_callback(queue_free)
	else:
		queue_free()


# --- Внешний вид -------------------------------------------------------------------
# Низкополигональные человечки на «шарнирах» (ноги, руки, торс, голова), чтобы их
# можно было анимировать. Вперёд — это -Z.
#   Мечник Зари — страж в бронзовых доспехах, шлем с красным гребнем, круглый щит.
#   Мечник Мглы — ратник в тёмных доспехах, рогатый шлем со светящимися глазами, щит-ромб.
#   Лучник — фигура в капюшоне с луком и колчаном; у Мглы глаза светятся.

const LEG_LENGTH := 0.62
const HIP_HEIGHT := 0.66
const TORSO_HEIGHT := 0.56
const ARM_LENGTH := 0.5

## Палитры сторон.
const PALETTE := {
	Unit.Team.DAWN: {
		armor = Color(0.80, 0.60, 0.30), cloth = Color(0.78, 0.24, 0.14), skin = Color(0.88, 0.72, 0.58),
		leather = Color(0.42, 0.29, 0.18), hood = Color(0.85, 0.62, 0.25), eyes = Color(0, 0, 0, 0),
	},
	Unit.Team.DUSK: {
		armor = Color(0.30, 0.28, 0.37), cloth = Color(0.40, 0.18, 0.58), skin = Color(0.58, 0.60, 0.70),
		leather = Color(0.22, 0.18, 0.24), hood = Color(0.26, 0.20, 0.34), eyes = Color(0.80, 0.45, 1.0, 1),
	},
}

## Общие материалы на команду (крипов много — не плодим копии).
static var _materials := {}


static func _team_materials(p_team: Unit.Team) -> Dictionary:
	if _materials.has(p_team):
		return _materials[p_team]
	var p: Dictionary = PALETTE[p_team]
	var result := {
		armor = _make_material(p.armor, 0.7, 0.4),
		cloth = _make_material(p.cloth),
		skin = _make_material(p.skin),
		leather = _make_material(p.leather),
		hood = _make_material(p.hood),
		steel = _make_material(Color(0.82, 0.84, 0.88), 0.85, 0.3),
		wood = _make_material(Color(0.46, 0.31, 0.18)),
		string = _make_material(Color(0.9, 0.88, 0.8)),
		trim = _make_material(TEAM_COLORS[p_team].trim, 0.6, 0.35),
	}
	if (p.eyes as Color).a > 0.0:
		var eyes := _make_material(p.eyes)
		eyes.emission_enabled = true
		eyes.emission = p.eyes
		eyes.emission_energy_multiplier = 3.0
		result.eyes = eyes
	_materials[p_team] = result
	return result


static func _make_material(color: Color, metallic := 0.0, roughness := 0.85) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material


func _build_visual() -> void:
	var m := _team_materials(team)
	var dusk := team == Unit.Team.DUSK
	var melee := creep_type == CreepType.MELEE

	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)
	_body = Node3D.new()
	_visual.add_child(_body)

	# Ноги — шарниры в бёдрах.
	_leg_left = _pivot(_body, Vector3(-0.13, HIP_HEIGHT, 0.0))
	_leg_right = _pivot(_body, Vector3(0.13, HIP_HEIGHT, 0.0))
	for leg in [_leg_left, _leg_right]:
		_limb(leg, 5, 0.09, 0.08, LEG_LENGTH, m.leather if melee else m.cloth)
		BuildingKit.part(leg, BuildingKit.box(Vector3(0.15, 0.12, 0.24)), m.leather, Vector3(0.0, -LEG_LENGTH + 0.06, -0.04))

	# Торс.
	_torso = _pivot(_body, Vector3(0.0, HIP_HEIGHT, 0.0))
	if melee:
		var chest := BuildingKit.part(_torso, BuildingKit.prism(4, 0.25, 0.32, TORSO_HEIGHT, PI / 4.0), m.armor)
		chest.scale = Vector3(1.0, 1.0, 0.7)
		BuildingKit.part(_torso, BuildingKit.prism(6, 0.27, 0.29, 0.22), m.cloth, Vector3(0.0, -0.12, 0.0))  # юбка-туника
		BuildingKit.part(_torso, BuildingKit.box(Vector3(0.5, 0.07, 0.3)), m.leather, Vector3(0.0, 0.05, 0.0))  # пояс
		# Наплечники.
		for side in [-1.0, 1.0]:
			BuildingKit.part(_torso, BuildingKit.prism(5, 0.13, 0.05, 0.14), m.armor, Vector3(side * 0.3, TORSO_HEIGHT - 0.06, 0.0))
	else:
		var tunic := BuildingKit.part(_torso, BuildingKit.prism(6, 0.28, 0.2, TORSO_HEIGHT, PI / 6.0), m.leather)
		tunic.scale = Vector3(1.0, 1.0, 0.75)
		BuildingKit.part(_torso, BuildingKit.prism(6, 0.3, 0.24, 0.3, PI / 6.0), m.hood, Vector3(0.0, TORSO_HEIGHT - 0.22, 0.0))  # плащ на плечах
		# Колчан за спиной со стрелами.
		var quiver := BuildingKit.part(_torso, BuildingKit.prism(6, 0.07, 0.08, 0.45), m.leather,
				Vector3(0.12, 0.12, 0.18), Vector3(0.0, 0.0, -0.35))
		for i in 3:
			BuildingKit.part(quiver, BuildingKit.box(Vector3(0.02, 0.16, 0.02)), m.trim, Vector3((i - 1) * 0.03, 0.5, 0.0))

	# Голова.
	_head = _pivot(_torso, Vector3(0.0, TORSO_HEIGHT + 0.04, 0.0))
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.15
	head_mesh.height = 0.32
	head_mesh.radial_segments = 8
	head_mesh.rings = 4
	BuildingKit.part(_head, head_mesh, m.skin, Vector3(0.0, 0.15, 0.0))
	if melee:
		# Шлем.
		BuildingKit.part(_head, BuildingKit.prism(8, 0.18, 0.12, 0.2), m.armor, Vector3(0.0, 0.17, 0.0))
		if dusk:
			BuildingKit.part(_head, BuildingKit.box(Vector3(0.3, 0.1, 0.3)), m.armor, Vector3(0.0, 0.12, 0.02))  # забрало
			for side in [-1.0, 1.0]:
				BuildingKit.part(_head, BuildingKit.prism(4, 0.05, 0.0, 0.26), m.steel,
						Vector3(side * 0.15, 0.3, 0.0), Vector3(0.0, 0.0, -side * 0.6))  # рога
		else:
			BuildingKit.part(_head, BuildingKit.box(Vector3(0.05, 0.14, 0.32)), m.cloth, Vector3(0.0, 0.42, 0.03))  # гребень
	else:
		# Капюшон.
		BuildingKit.part(_head, BuildingKit.prism(6, 0.2, 0.02, 0.4, PI / 6.0), m.hood, Vector3(0.0, 0.06, 0.07))
	if m.has("eyes"):
		for side in [-1.0, 1.0]:
			BuildingKit.part(_head, BuildingKit.box(Vector3(0.05, 0.025, 0.02)), m.eyes,
					Vector3(side * 0.055, 0.15, -0.155 if melee else -0.14))

	# Руки — шарниры в плечах.
	_arm_left = _pivot(_torso, Vector3(-0.31, TORSO_HEIGHT - 0.08, 0.0))
	_arm_right = _pivot(_torso, Vector3(0.31, TORSO_HEIGHT - 0.08, 0.0))
	for arm in [_arm_left, _arm_right]:
		_limb(arm, 5, 0.07, 0.06, ARM_LENGTH, m.armor if melee else m.leather)
		BuildingKit.part(arm, BuildingKit.box(Vector3(0.1, 0.1, 0.1)), m.skin, Vector3(0.0, -ARM_LENGTH, 0.0))

	var hand := Vector3(0.0, -ARM_LENGTH, 0.0)
	if melee:
		# Меч в правой руке — клинком вперёд.
		var sword := _pivot(_arm_right, hand)
		BuildingKit.part(sword, BuildingKit.box(Vector3(0.05, 0.05, 0.16)), m.leather, Vector3(0.0, 0.0, 0.02))
		BuildingKit.part(sword, BuildingKit.box(Vector3(0.22, 0.04, 0.05)), m.trim, Vector3(0.0, 0.0, -0.07))
		BuildingKit.part(sword, BuildingKit.box(Vector3(0.06, 0.02, 0.62)), m.steel, Vector3(0.0, 0.0, -0.4))
		# Щит на левой руке.
		var shield_mesh := BuildingKit.prism(8, 0.27, 0.27, 0.06) if not dusk else BuildingKit.prism(4, 0.34, 0.34, 0.06)
		var shield := BuildingKit.part(_arm_left, shield_mesh, m.armor if dusk else m.cloth,
				hand + Vector3(-0.04, 0.06, -0.1), Vector3(PI * 0.5, 0.0, 0.0))
		BuildingKit.part(shield, BuildingKit.prism(6, 0.1, 0.06, 0.04), m.trim, Vector3(0.0, -0.04, 0.0))
		if dusk:
			shield.scale = Vector3(1.0, 1.0, 0.7)
	else:
		# Лук в левой руке: две дуги и тетива.
		var bow := _pivot(_arm_left, hand + Vector3(0.0, 0.0, -0.06))
		bow.rotation.x = -PI * 0.5
		for side in [-1.0, 1.0]:
			BuildingKit.part(bow, BuildingKit.box(Vector3(0.04, 0.4, 0.04)), m.wood,
					Vector3(0.0, side * 0.2, -0.06), Vector3(side * 0.35, 0.0, 0.0))
			BuildingKit.part(bow, BuildingKit.box(Vector3(0.05, 0.06, 0.05)), m.trim, Vector3(0.0, side * 0.38, 0.0))
		BuildingKit.part(bow, BuildingKit.box(Vector3(0.012, 0.76, 0.012)), m.string, Vector3(0.0, 0.0, 0.03))

	for child in _visual.find_children("*", "MeshInstance3D", true, false):
		(child as MeshInstance3D).cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _pivot(parent: Node3D, at: Vector3) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = at
	parent.add_child(pivot)
	return pivot


## Конечность, свисающая вниз от шарнира.
func _limb(pivot: Node3D, sides: int, r_top: float, r_bottom: float, length: float, material: Material) -> void:
	BuildingKit.part(pivot, BuildingKit.prism(sides, r_bottom, r_top, length), material, Vector3(0.0, -length, 0.0))


# --- Анимация ------------------------------------------------------------------------

## Шаг: ноги и руки ходят навстречу, тело подпрыгивает, переваливается с ноги на ногу
## и кренится в повороте. Темп и длина шага — по реальной скорости; у каждого крипа свой
## темп и своя фаза. Упёрся в соседа — наваливается вперёд, ноги в упоре.
## Стоя — дыхание, перенос веса, иногда оглядывается. Позы сменяются плавно.
func _animate(delta: float) -> void:
	if _body == null or is_dead:
		return
	var walking := is_walking()
	var pushing := is_moving and not walking
	_walk_blend = move_toward(_walk_blend, 1.0 if walking else 0.0, delta * 5.0)
	_push_blend = move_toward(_push_blend, 1.0 if pushing else 0.0, delta * 4.0)
	var w := _walk_blend
	var rest := 1.0 - w
	var speed := clampf(visual_speed / MOVE_SPEED, 0.5, 1.6)
	if walking:
		_walk_phase += delta * 9.0 * _gait_rate * speed
	_idle_phase += delta
	var smooth := 1.0 - exp(-10.0 * delta)

	# Крен в повороте: наклоняется внутрь дуги.
	var yaw_rate := angle_difference(_last_yaw, rotation.y) / maxf(delta, 0.0001)
	_last_yaw = rotation.y
	_lean = lerpf(_lean, clampf(yaw_rate * 0.05, -0.14, 0.14) * w, 1.0 - exp(-6.0 * delta))

	# Стоя иногда смотрит по сторонам.
	_look_left -= delta
	if _look_left <= 0.0:
		_look_left = randf_range(1.5, 4.0)
		_look_yaw = randf_range(-0.6, 0.6) if randf() < 0.5 else 0.0

	var swing := sin(_walk_phase)
	var bounce := cos(_walk_phase)
	var stride := 0.6 * clampf(speed, 0.75, 1.15)
	var breath := sin(_idle_phase * 2.2)
	var weight := sin(_idle_phase * 0.6)

	# Ноги: шаг, в упоре — одна впереди, другая отставлена назад.
	var brace := _push_blend * rest
	_leg_left.rotation.x = lerpf(_leg_left.rotation.x, swing * stride * w + 0.3 * brace, smooth)
	_leg_right.rotation.x = lerpf(_leg_right.rotation.x, -swing * stride * w - 0.35 * brace, smooth)
	_body.position.y = absf(bounce) * 0.06 * w
	# Переваливается с ноги на ногу на ходу, стоя — медленно переносит вес.
	_body.rotation.z = bounce * 0.05 * w + weight * 0.02 * rest + _lean
	_head.rotation.y = lerpf(_head.rotation.y, _look_yaw * rest * (1.0 - brace), delta * 3.0)
	_head.rotation.x = lerpf(_head.rotation.x, -cos(_walk_phase * 2.0) * 0.05 * w + 0.15 * brace, smooth)
	if _attacking:
		return
	var torso_pitch := -0.12 * w + 0.02 * breath * rest - 0.25 * brace
	_torso.rotation.x = lerpf(_torso.rotation.x, torso_pitch, delta * 8.0)
	_torso.rotation.y = lerpf(_torso.rotation.y, swing * 0.1 * w, delta * 8.0)
	var arm_left := _rest_left() - swing * 0.25 * w + breath * 0.03 * rest
	var arm_right := _rest_right() + swing * 0.45 * w - breath * 0.03 * rest
	_arm_left.rotation.x = lerpf(_arm_left.rotation.x, arm_left, delta * 12.0)
	_arm_right.rotation.x = lerpf(_arm_right.rotation.x, arm_right, delta * 12.0)


## Поза рук в покое: щит и лук держат перед собой, меч — опущен вперёд.
func _rest_left() -> float:
	return 0.7 if creep_type == CreepType.MELEE else 0.5


func _rest_right() -> float:
	return 0.35 if creep_type == CreepType.MELEE else 0.2


## Атака точно в такт замаху: удар/выстрел приходится на конец attack point.
##   Мечник — заносит меч над головой и рубит сверху вниз, корпус доворачивается.
##   Лучник — поднимает лук, натягивает тетиву и отпускает.
func _on_attack_started(_target: Unit) -> void:
	if _body == null or is_dead:
		return
	_attacking = true
	var windup := get_attack_point_time()
	var tween := create_tween()
	if creep_type == CreepType.MELEE:
		tween.set_parallel()
		tween.tween_property(_arm_right, "rotation:x", 2.7, windup * 0.7).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
		tween.tween_property(_torso, "rotation:y", 0.35, windup * 0.7)
		tween.chain().tween_property(_arm_right, "rotation:x", 0.6, windup * 0.3).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
		tween.tween_property(_torso, "rotation:y", -0.25, windup * 0.3)
		tween.tween_property(_torso, "rotation:x", -0.25, windup * 0.3)
	else:
		tween.set_parallel()
		tween.tween_property(_arm_left, "rotation:x", PI * 0.5, windup * 0.4)
		tween.tween_property(_arm_right, "rotation:x", PI * 0.5, windup * 0.4)
		tween.chain().tween_property(_arm_right, "position:z", 0.2, windup * 0.6).set_ease(Tween.EASE_OUT)
		tween.chain().tween_property(_arm_right, "position:z", 0.0, 0.08)
	tween.chain().tween_interval(0.12)
	tween.chain().tween_callback(func() -> void: _attacking = false)
