class_name Actor
extends Unit
## Юнит, который выполняет приказы: ходит, атакует, держит позицию.
## На нём строятся герои, крипы и башни (башни просто не умеют ходить).
##
## Приказы:
##   order_move(point)        — идти в точку, не отвлекаясь
##   order_attack(target)     — атаковать цель (догонять, если далеко)
##   order_attack_move(point) — идти в точку, атакуя врагов по пути
##   order_hold()             — стоять на месте, бить только тех, кто в радиусе атаки
##   order_stop()             — остановиться (дальше юнит сам отвечает на врагов рядом)
##
## Цикл атаки: замах (attack_point) → удар → ожидание до следующей атаки.
## Если во время замаха дать другой приказ, удар отменяется («отмена анимации»).

signal order_changed(order: Order)
signal attack_started(target: Unit)
signal attack_landed(target: Unit, damage: float)
## Атака долетела, но промахнулась (ослепление, чернила): урона и эффектов нет.
signal attack_missed(target: Unit)
## Попала критическая атака; damage — сколько урона прошло (после брони).
signal critical_hit(target: Unit, damage: float)

## CAST — применение способности (обрабатывает наследник в _process_cast).
enum Order { IDLE, MOVE, ATTACK, ATTACK_MOVE, HOLD, CAST }

const REPATH_DISTANCE := 0.5
const REPATH_INTERVAL := 0.25
const ACQUIRE_INTERVAL := 0.2
const ARRIVE_DISTANCE := 0.2
## Точка пути пройдена, если до неё ближе этого по плоскости (м).
const PATH_REACHED := 0.25
## Насколько цель может отойти за радиус атаки во время замаха, прежде чем удар отменится.
const WINDUP_RANGE_BUFFER := 0.75
## Отклонение (рад), при котором юнит уже может начать атаку.
const ATTACK_FACING_TOLERANCE := 0.4
## Если надо развернуться сильнее этого угла — сначала поворот на месте. Меньше — юнит
## идёт туда, куда смотрит, и доворачивает на ходу (дугой), притормаживая на крутом повороте.
const TURN_IN_PLACE_ANGLE := 1.5
## Рядом соседи и прямо по взгляду не пройти — на месте доворачиваем уже с этого угла.
const TURN_TIGHT_ANGLE := 0.2
## Сглаживание видимой скорости (для анимации шагов): чем больше, тем быстрее догоняет.
const VISUAL_SPEED_SMOOTHING := 12.0
## Анимация шага включается выше этой видимой скорости и выключается ниже второй.
const WALK_START_SPEED := 0.6
const WALK_STOP_SPEED := 0.3
## В режиме покоя юнит преследует автоцель не дальше (радиус обзора * это число) от места стоянки.
const IDLE_LEASH := 1.5
## Своего крипа можно добить, если у него меньше этой доли здоровья.
const DENY_CREEP_THRESHOLD := 0.5
const DENY_BUILDING_THRESHOLD := 0.1
## Шанс промаха атаки снизу вверх: с нижнего яруса по цели на верхнем (из реки на берег,
## с линии на плато базы). Складывается с собственным промахом (ослепление и т.п.).
const UPHILL_MISS_CHANCE := 0.25

## Радиус, в котором юнит сам замечает врагов.
@export var acquisition_range := 8.0
## Атаковать ли врагов рядом без приказа.
@export var auto_attack := true
@export var projectile_color := Color(1.0, 0.9, 0.6)
## Вид снаряда дальней атаки: &"orb" или &"arrow" (см. Projectile).
var projectile_style := &"orb"

var order: Order = Order.IDLE
var order_point := Vector3.ZERO
var order_target: Unit = null
## Кого юнит бьёт прямо сейчас (по приказу или сам выбрал).
var attack_target: Unit = null
var is_moving := false
## Реальная скорость за последний кадр (с учётом упоров в соседей, рывков, толчков), м/с.
var actual_velocity := Vector3.ZERO
## Сглаженная реальная скорость — по ней анимации решают, идёт ли юнит и как быстро.
## Упёрся в соседа — ноги не бегут на месте.
var visual_speed := 0.0
## Время разгона с места до полной скорости (0 — сразу, как у героев в Dota).
var acceleration_time := 0.0

var _idle_anchor := Vector3.ZERO
var _in_windup := false
var _windup_left := 0.0
var _attack_cooldown := 0.0
var _acquire_timer := 0.0
var _repath_timer := 0.0
var _delta := 0.0
var _desired_velocity := Vector3.ZERO
var _nav_agent: NavigationAgent3D = null
var _path_index := 1
var _path_fresh := true
var _last_nav_target := Vector3.INF
var _last_position := Vector3.INF
var _walking := false
## Доля скорости при разгоне (0..1).
var _speed_ramp := 0.0

static var _nav_cache_frame := -1
static var _nav_cache_value := false


func _ready() -> void:
	super()
	_idle_anchor = global_position
	if kind != Kind.BUILDING:
		_create_nav_agent()


func _physics_process(delta: float) -> void:
	super(delta)
	_delta = delta
	_track_velocity(delta)
	_desired_velocity = Vector3.ZERO
	if is_dead:
		_apply_movement()
		return

	_attack_cooldown = maxf(0.0, _attack_cooldown - delta)
	_acquire_timer -= delta
	_repath_timer -= delta

	if not can_act():
		_cancel_windup()
		_apply_movement()
		return

	_update_windup(delta)

	match order:
		Order.IDLE:
			_process_idle()
		Order.MOVE:
			if _move_to(order_point):
				_set_order(Order.IDLE)
		Order.ATTACK:
			_process_attack_order()
		Order.ATTACK_MOVE:
			_process_attack_move()
		Order.HOLD:
			_process_hold()
		Order.CAST:
			_process_cast()

	_apply_movement()


# --- Приказы -------------------------------------------------------------------

func order_move(point: Vector3) -> void:
	_cancel_windup()
	attack_target = null
	order_target = null
	order_point = _reachable(point)
	_set_order(Order.MOVE)


func order_attack(target: Unit) -> void:
	_on_attack_ordered(target)
	if not can_attack_target(target):
		# По союзнику, которого нельзя добить, ПКМ работает как «подойти».
		if target != null and is_instance_valid(target) and target != self:
			order_move(target.global_position)
		return
	if target != attack_target:
		_cancel_windup()
	order_target = target
	attack_target = target
	_set_order(Order.ATTACK)


## Отдан приказ атаковать target (даже если атаковать его нельзя). Герои так тянут
## и сбрасывают агро крипов (Hero).
func _on_attack_ordered(_target: Unit) -> void:
	pass


func order_attack_move(point: Vector3) -> void:
	_cancel_windup()
	attack_target = null
	order_target = null
	order_point = _reachable(point)
	_acquire_timer = 0.0
	_set_order(Order.ATTACK_MOVE)


## Точка приказа на проходимой земле: кликнули в лес или в камень — идём к ближайшей
## точке, куда можно встать (и там считаем, что дошли), а не трёмся о кромку.
func _reachable(point: Vector3) -> Vector3:
	if is_inside_tree() and _has_navigation():
		point = _on_navmesh(point)
	return _flat(point)


func order_hold() -> void:
	_cancel_windup()
	attack_target = null
	order_target = null
	_set_order(Order.HOLD)


func order_stop() -> void:
	_cancel_windup()
	attack_target = null
	order_target = null
	_set_order(Order.IDLE)


func _set_order(new_order: Order) -> void:
	if new_order == Order.IDLE:
		_idle_anchor = global_position
	if order != new_order:
		order = new_order
		order_changed.emit(order)


# --- Обработка приказов -----------------------------------------------------------

func _process_idle() -> void:
	if attack_target != null:
		var too_far := flat_distance_to(_idle_anchor) > acquisition_range * IDLE_LEASH
		if not can_attack_target(attack_target) or too_far:
			_cancel_windup()
			attack_target = null
	if attack_target == null and auto_attack and _acquire_timer <= 0.0:
		_acquire_timer = ACQUIRE_INTERVAL
		attack_target = find_auto_target(acquisition_range)
	if attack_target != null:
		_retarget_if_crowded(acquisition_range)
		_engage(attack_target, kind != Kind.BUILDING)


func _process_attack_order() -> void:
	if not can_attack_target(order_target):
		# Цель ушла в туман — идём туда, где её видели последний раз.
		if is_instance_valid(order_target) and order_target.is_hidden_by(&"fog") and not order_target.is_dead:
			order_move(order_target.global_position)
			return
		order_stop()
		return
	attack_target = order_target
	_engage(order_target, true)


func _process_attack_move() -> void:
	if attack_target != null:
		var lost := flat_distance_to(attack_target.global_position) > acquisition_range * IDLE_LEASH
		if not can_attack_target(attack_target) or lost:
			_cancel_windup()
			attack_target = null
	if attack_target == null and _acquire_timer <= 0.0:
		_acquire_timer = ACQUIRE_INTERVAL
		attack_target = find_auto_target(acquisition_range)
	if attack_target != null:
		_retarget_if_crowded(acquisition_range)
		_engage(attack_target, true)
	elif _move_to(order_point):
		_set_order(Order.IDLE)


func _process_hold() -> void:
	if attack_target != null:
		if not can_attack_target(attack_target) or not is_in_attack_range(attack_target, WINDUP_RANGE_BUFFER):
			_cancel_windup()
			attack_target = null
	if attack_target == null and _acquire_timer <= 0.0:
		_acquire_timer = ACQUIRE_INTERVAL
		attack_target = find_auto_target(get_attack_range())
	if attack_target != null:
		_engage(attack_target, false)


## Применение способности. У простых юнитов способностей нет — сразу стоп.
func _process_cast() -> void:
	order_stop()


## Атаковать цель: если в радиусе — замах, иначе (если можно) — догонять.
func _engage(target: Unit, can_chase: bool) -> void:
	var buffer := WINDUP_RANGE_BUFFER if _in_windup else 0.0
	if is_in_attack_range(target, buffer):
		var angle_left := _face_towards(target.global_position)
		var facing_ok := kind == Kind.BUILDING or angle_left <= ATTACK_FACING_TOLERANCE
		if facing_ok and not _in_windup and _attack_cooldown <= 0.0 and can_attack():
			_start_windup(target)
		return
	_cancel_windup()
	if can_chase:
		_move_to(_approach_point(target))


# --- Место у цели ----------------------------------------------------------------------
# Ближний бой: подходя к цели, идём не в её центр, а на свободное место вокруг неё —
# крипы облепляют цель, а не ждут в очереди за спиной у своих.

## Места ищем только для ближнего боя и только вблизи цели (м).
const SLOT_MAX_RANGE := 2.0
const SLOT_LOOK_DISTANCE := 4.0
## Сколько мест на кольце вокруг цели и как часто пересматриваем выбор (с).
const SLOT_COUNT := 16
const SLOT_INTERVAL := 0.3

var _slot_target: Unit = null
var _slot_offset := Vector3.INF
var _slot_timer := 0.0


## Куда идти, чтобы бить target.
func _approach_point(target: Unit) -> Vector3:
	var center := target.global_position
	if get_attack_range() > SLOT_MAX_RANGE or not blocks_movement() \
			or flat_distance_to(center) > SLOT_LOOK_DISTANCE + target.collision_radius:
		_slot_target = null
		return center
	_slot_timer -= _delta
	if _slot_target != target or _slot_timer <= 0.0 or (_slot_offset != Vector3.INF \
			and _slot_taken(center + _slot_offset, target)):
		_slot_target = target
		_slot_timer = SLOT_INTERVAL
		_slot_offset = _find_slot(target)
	return center if _slot_offset == Vector3.INF else center + _slot_offset


## Свободное место у цели (смещение от её центра) — ближайшее к тому направлению,
## откуда мы подходим. INF — всё занято.
func _find_slot(target: Unit) -> Vector3:
	var center := target.global_position
	var ring := target.collision_radius + collision_radius + get_attack_range() * 0.5
	var from := _flat(global_position - center)
	if from.length_squared() < 0.0001:
		from = Vector3.FORWARD
	from = from.normalized() * ring
	for k in SLOT_COUNT / 2 + 1:
		for side in ([1] if k == 0 or k == SLOT_COUNT / 2 else [1, -1]):
			var offset := from.rotated(Vector3.UP, side * k * TAU / SLOT_COUNT)
			var point := center + offset
			if WalkGrid.is_ready() and not WalkGrid.cell_walkable(point):
				continue
			if not _slot_taken(point, target):
				return offset
	return Vector3.INF


## Цель, выбранная сама (не приказом), со всех сторон облеплена — берём другого врага
## рядом, у которого есть свободное место (как в Dota: крип не ждёт за спинами своих).
func _retarget_if_crowded(radius: float) -> void:
	if attack_target == null or _slot_target != attack_target or _slot_offset != Vector3.INF \
			or _slot_timer < SLOT_INTERVAL - 0.0001 or is_in_attack_range(attack_target):
		return
	var best: Unit = null
	var best_score := INF
	for other in UnitCollision.nearby(self, global_position, radius + MAX_COLLISION_RADIUS * 2.0):
		if other == attack_target or not is_enemy_of(other) or not Unit.is_valid_target(other) \
				or edge_distance_to(other) > radius or other.is_hidden_by(&"fog"):
			continue
		var score := _target_score(other)
		if score < best_score and _find_slot(other) != Vector3.INF:
			best_score = score
			best = other
	if best != null:
		attack_target = best


## Занято ли место point кем-то, кроме нас и цели.
func _slot_taken(point: Vector3, target: Unit) -> bool:
	for other in UnitCollision.nearby(self, point, collision_radius + MAX_COLLISION_RADIUS):
		if other != target and _flat(other.global_position - point).length() < collision_radius + other.collision_radius + 0.05:
			return true
	return false


# --- Цикл атаки --------------------------------------------------------------------

func _start_windup(target: Unit) -> void:
	_in_windup = true
	_windup_left = get_attack_point_time()
	# Интервал атаки отсчитывается от начала замаха.
	_attack_cooldown = get_attack_interval()
	attack_started.emit(target)


func _update_windup(delta: float) -> void:
	if not _in_windup:
		return
	if not Unit.is_valid_target(attack_target) or not can_attack():
		_cancel_windup()
		return
	_windup_left -= delta
	if _windup_left <= 0.0:
		_in_windup = false
		_release_attack(attack_target)


func _cancel_windup() -> void:
	if _in_windup:
		_in_windup = false
		# Отменённый замах не тратит атаку.
		_attack_cooldown = 0.0


func _release_attack(target: Unit) -> void:
	var damage := _compute_attack_damage(target)
	var crit := _consume_crit()
	if is_ranged:
		var projectile := Projectile.launch(self, target, projectile_speed, 0.0, DamageType.PHYSICAL,
			func(hit: Unit, _projectile: Projectile) -> void: _land_attack(hit, damage, crit),
			projectile_color, 0.18, projectile_style)
		if self is Fountain:
			FountainFx.dress_shot(projectile)
	else:
		_land_attack(target, damage, crit)


## crit — атака критическая (см. _consume_crit): при попадании шлём critical_hit.
func _land_attack(target: Unit, damage: float, crit := false) -> void:
	if not Unit.is_valid_target(target):
		return
	var miss_chance := get_miss_chance()
	if is_attacking_uphill(target):
		miss_chance = 1.0 - (1.0 - miss_chance) * (1.0 - UPHILL_MISS_CHANCE)
	if miss_chance > 0.0 and randf() < miss_chance:
		CombatFx.miss(target)
		attack_missed.emit(target)
		return
	var dealt := target.take_damage(damage, self, DamageType.PHYSICAL)
	# Снаряды дают свою вспышку при попадании; ближний бой — искры.
	if not is_ranged:
		CombatFx.melee_hit(self, target, dealt)
	var lifesteal := get_lifesteal()
	if lifesteal > 0.0 and target.kind != Kind.BUILDING:
		heal(dealt * lifesteal)
	_on_attack_landed(target, dealt)
	attack_landed.emit(target, dealt)
	if crit:
		critical_hit.emit(target, dealt)


## Цель на ярусе выше атакующего (см. UPHILL_MISS_CHANCE).
func is_attacking_uphill(target: Unit) -> bool:
	if not Terrain.is_ready():
		return false
	return Terrain.level_at(target.global_position) > Terrain.level_at(global_position)


## Переопределяется для критов и т.п.
func _compute_attack_damage(_target: Unit) -> float:
	return roll_attack_damage()


## Был ли крит в последнем _compute_attack_damage (вызывается сразу после него).
## Переопределяется героем: криты дают пассивки.
func _consume_crit() -> bool:
	return false


## Переопределяется для эффектов при ударе (оглушение, замедление...).
func _on_attack_landed(_target: Unit, _damage: float) -> void:
	pass


func is_attacking() -> bool:
	return _in_windup


# --- Выбор целей -------------------------------------------------------------------

func can_attack_target(target: Unit) -> bool:
	if not Unit.is_valid_target(target) or target == self:
		return false
	# Врага в тумане войны не видно — атаковать нельзя (туман — для команды игрока).
	if target.is_hidden_by(&"fog") and is_enemy_of(target):
		return false
	return is_enemy_of(target) or is_deniable(target)


## Союзника можно добить, если он почти мёртв (крип < 50%, здание < 10%).
func is_deniable(target: Unit) -> bool:
	if target.team != team or target.kind == Kind.HERO:
		return false
	var threshold := DENY_CREEP_THRESHOLD if target.kind == Kind.CREEP else DENY_BUILDING_THRESHOLD
	return target.get_health_fraction() < threshold


## Самый крупный радиус цели (здания) — для грубой отсечки по расстоянию.
const MAX_TARGET_RADIUS := 6.0

## Ближайший враг в радиусе. Наследники меняют приоритеты через _target_score().
func find_auto_target(radius: float) -> Unit:
	var best: Unit = null
	var best_score := INF
	# Сначала дешёвые проверки (команда, грубое расстояние), потом остальное.
	var rough := radius + collision_radius + MAX_TARGET_RADIUS
	for node in get_tree().get_nodes_in_group("units"):
		var unit := node as Unit
		if unit == null or not is_enemy_of(unit) or flat_distance_to(unit.global_position) > rough:
			continue
		if not Unit.is_valid_target(unit) or edge_distance_to(unit) > radius or unit.is_hidden_by(&"fog"):
			continue
		var score := _target_score(unit)
		if score < best_score:
			best_score = score
			best = unit
	return best


## Вражеский герой в радиусе, который сейчас атакует нашего героя (тоже в радиусе).
## Нужен для «агро»: башни и крипы переключаются на такого героя.
func find_hero_aggressor(radius: float) -> Unit:
	# Героев единицы, юнитов — десятки: перебираем только группу героев.
	for node in get_tree().get_nodes_in_group("heroes"):
		var enemy := node as Actor
		if enemy == null or enemy.kind != Kind.HERO or not is_enemy_of(enemy):
			continue
		if not Unit.is_valid_target(enemy) or edge_distance_to(enemy) > radius:
			continue
		var victim := enemy.attack_target
		if victim != null and is_instance_valid(victim) and victim.kind == Kind.HERO \
				and victim.team == team and edge_distance_to(victim) <= radius:
			return enemy
	return null


## Чем меньше — тем приоритетнее. По умолчанию — расстояние.
func _target_score(unit: Unit) -> float:
	return edge_distance_to(unit)


# --- Движение ----------------------------------------------------------------------

## Шаг движения к точке. Возвращает true, когда дошли — или ближе не подойти: точку
## заняли (идём вплотную) или упёрлись рядом с ней, а обхода нет.
func _move_to(point: Vector3) -> bool:
	if flat_distance_to(point) <= GIVE_UP_DISTANCE * 2.0:
		# На точке стоит чужое тело (кликнули в крипа) — идём вплотную к его ближнему боку.
		var occupant := _point_occupant(point)
		if occupant != null:
			var side := _flat(global_position - occupant.global_position).normalized()
			point = occupant.global_position + side * (collision_radius + occupant.collision_radius + 0.05)
	if flat_distance_to(point) <= ARRIVE_DISTANCE:
		return true
	if not can_move():
		return false
	var next_point := _next_path_point(point)
	var direction := _flat(next_point - global_position)
	if direction.length_squared() < 0.0001:
		direction = _flat(point - global_position)
	if direction.length_squared() < 0.0001:
		return true
	var wanted := direction.normalized()
	direction = _steer(wanted, point)
	_check_blocked(direction, wanted, point)
	if _no_way_closer and flat_distance_to(point) <= GIVE_UP_DISTANCE:
		return true
	if direction == Vector3.ZERO:
		# Пути нет — стоим лицом к цели.
		_face_towards(global_position + wanted)
		return false
	var angle_left := _face_towards(global_position + direction)
	# Идём туда, куда уже смотрим: поворот на ходу даёт дугу, а не скольжение боком.
	var turn_factor := 0.0 if angle_left > TURN_IN_PLACE_ANGLE else maxf(cos(angle_left), 0.0)
	var forward := Vector3(-sin(rotation.y), 0.0, -cos(rotation.y))
	# В тесноте (окружили, протискиваемся в щель) сначала доворачиваем на месте:
	# дуга по взгляду увела бы в соседа.
	if turn_factor > 0.0 and angle_left > TURN_TIGHT_ANGLE and not _forward_clear(forward):
		turn_factor = 0.0
	var ramp := 1.0
	if acceleration_time > 0.0:
		_speed_ramp = move_toward(_speed_ramp, 1.0, _delta / acceleration_time)
		ramp = _speed_ramp
	_desired_velocity = forward * get_move_speed() * turn_factor * ramp
	return false


## Свободно ли прямо по взгляду на короткий шаг (для дуги в тесноте).
func _forward_clear(forward: Vector3) -> bool:
	if not blocks_movement():
		return true
	var obstacles := _steer_obstacles(forward, STEER_SHORT_LOOKAHEAD)
	return obstacles.is_empty() or _path_clear(forward, STEER_SHORT_LOOKAHEAD, obstacles, 0.0)


func _next_path_point(point: Vector3) -> Vector3:
	if not _has_navigation():
		return point
	var detour := _detour_point(point)
	if detour != Vector3.INF:
		return detour
	if _repath_timer <= 0.0 or point.distance_to(_last_nav_target) > REPATH_DISTANCE:
		# Цель — на высоте рельефа: иначе сервер может взять точку соседнего яруса.
		_nav_agent.target_position = Terrain.on_ground(point)
		_last_nav_target = point
		_repath_timer = REPATH_INTERVAL
	# Агент обновляет путь при этом вызове; по точкам пути идём сами (_follow_path).
	var next := _nav_agent.get_next_path_position()
	var path := _nav_agent.get_current_navigation_path()
	return next if path.is_empty() else _follow_path(path)


## Следующая точка пути. Точку считаем пройденной, когда до неё ближе PATH_REACHED
## по плоскости (агент меряет в 3D, а на склонах путь висит над землёй) или когда уже
## миновали угол. Раньше на угол не сворачиваем: срезали бы его — в башню, в камень.
func _follow_path(path: PackedVector3Array) -> Vector3:
	if _path_fresh:
		# Новый путь начинается там, где стоим.
		_path_fresh = false
		_path_index = 1
	_path_index = mini(_path_index, path.size() - 1)
	while _path_index < path.size() - 1:
		var corner := _flat(path[_path_index] - global_position)
		var beyond := _flat(path[_path_index + 1] - path[_path_index])
		if corner.length() > PATH_REACHED and (corner.length() > 1.0 or corner.dot(beyond) > 0.0):
			break
		_path_index += 1
	return path[_path_index]


# --- Обход стоящих юнитов (UnitDetour) ----------------------------------------------
# Упёрлись (вперёд дороги нет или почти стоим) — прокладываем короткий путь в обход
# стоящих юнитов и какое-то время идём по нему, а не по навигационной сетке.

## Сколько идём по обходу и как часто можно искать новый.
const DETOUR_TIME := 2.0
const DETOUR_INTERVAL := 0.5
## Сколько надо почти стоять, пытаясь идти, чтобы искать обход.
const BLOCKED_DELAY := 0.3
## Точка обхода пройдена, если до неё ближе этого (м).
const DETOUR_REACHED := 0.35
## Ближе этого к цели (м) можно остановиться, если упёрлись и обхода нет.
const GIVE_UP_DISTANCE := 2.0

var _detour := PackedVector3Array()
var _detour_goal := Vector3.INF
var _detour_left := 0.0
var _detour_cooldown := 0.0
var _blocked_time := 0.0
## Упёрлись, а обхода нет (цель заняли): рядом с целью — считаем, что дошли.
var _no_way_closer := false


## Стоящий на point чужой юнит (кроме цели атаки), из-за которого туда не встать.
func _point_occupant(point: Vector3) -> Actor:
	if not blocks_movement():
		return null
	for other in UnitCollision.nearby(self, point, collision_radius + MAX_COLLISION_RADIUS):
		if other == attack_target or other == order_target or _obstacle_velocity(other) != Vector3.ZERO:
			continue
		if _flat(other.global_position - point).length() < collision_radius + other.collision_radius:
			return other
	return null


## Упёрлись ли (обход вперёд не нашёлся или шли, а почти не сдвинулись) — тогда ищем
## обход стоящих.
func _check_blocked(direction: Vector3, wanted: Vector3, point: Vector3) -> void:
	_detour_cooldown -= _delta
	if is_moving and actual_velocity.length() < get_move_speed() * 0.3:
		_blocked_time += _delta
	else:
		_blocked_time = 0.0
		_no_way_closer = false
	if not _detour.is_empty() or _detour_cooldown > 0.0 or not blocks_movement() or not _has_navigation():
		return
	if direction == Vector3.ZERO or direction.dot(wanted) < 0.0 or _blocked_time > BLOCKED_DELAY:
		_detour_cooldown = DETOUR_INTERVAL
		_blocked_time = 0.0
		_detour = UnitDetour.find(self, _detour_target(point))
		_detour_goal = point
		_detour_left = DETOUR_TIME
		_no_way_closer = _detour.is_empty()


## Куда вести обход: к цели, если она в окне поиска, иначе — к точке пути на краю окна.
func _detour_target(point: Vector3) -> Vector3:
	var reach := UnitDetour.RADIUS - 1.0
	if flat_distance_to(point) <= reach:
		return point
	var ahead := point
	var path := _nav_agent.get_current_navigation_path()
	for i in range(_nav_agent.get_current_navigation_path_index(), path.size()):
		if flat_distance_to(path[i]) > reach:
			ahead = path[i]
			break
	return global_position + _flat(ahead - global_position).normalized() * reach


## Текущая точка обхода (или INF — обхода нет: дошли, время вышло, цель ушла).
func _detour_point(point: Vector3) -> Vector3:
	if _detour.is_empty():
		return Vector3.INF
	_detour_left -= _delta
	if _detour_left <= 0.0 or point.distance_to(_detour_goal) > 1.0:
		_detour.clear()
		return Vector3.INF
	while not _detour.is_empty() and flat_distance_to(_detour[0]) < DETOUR_REACHED:
		_detour.remove_at(0)
	return Vector3.INF if _detour.is_empty() else _detour[0]


func _apply_movement() -> void:
	is_moving = _desired_velocity.length_squared() > 0.0001
	# Остановился — следующий старт снова с разгона.
	if not is_moving and acceleration_time > 0.0:
		_speed_ramp = 0.0
	_move_body()


## Реальная скорость — по сдвигу с прошлого кадра (ходьба, рывки, притягивания).
## Телепорты (возрождение, прыжок через пол-карты) не считаем.
func _track_velocity(delta: float) -> void:
	var moved := Vector3.ZERO
	if _last_position != Vector3.INF and delta > 0.0:
		moved = _flat(global_position - _last_position)
		if moved.length() > maxf(get_move_speed(), 1.0) * delta * 6.0:
			moved = Vector3.ZERO
	_last_position = global_position
	actual_velocity = moved / delta if delta > 0.0 else Vector3.ZERO
	var speed := actual_velocity.length()
	visual_speed = lerpf(visual_speed, speed, 1.0 - exp(-VISUAL_SPEED_SMOOTHING * delta))
	if _walking:
		_walking = visual_speed > WALK_STOP_SPEED
	else:
		_walking = visual_speed > WALK_START_SPEED


## Видно, что юнит идёт (для анимации шагов). Упёрся или стоит — нет.
func is_walking() -> bool:
	return _walking and not is_dead


func _move_body() -> void:
	if not _has_navigation():
		if is_moving:
			global_position += _desired_velocity * _delta
		_stick_to_ground()
		return
	if is_dead:
		return
	if is_moving:
		_step_by(_desired_velocity)
	elif blocks_movement():
		_separate()
	_stick_to_ground()


## Стоять на земле: после появления, телепорта, рывка — на высоте рельефа (ярусы).
func _stick_to_ground() -> void:
	if Terrain.is_ready():
		global_position.y = Terrain.height_at(global_position)


## Шаг по навигационной сетке со скоростью velocity (за этот кадр), с твёрдыми
## столкновениями: в других юнитов не входим, а скользим вдоль них.
func _step_by(velocity: Vector3) -> void:
	var from := global_position
	var motion := _flat(velocity) * _delta
	var resolved := _resolve_move(from, motion)
	# Не выходим за пределы проходимой области.
	var target := _on_navmesh(resolved)
	var wanted := _flat(resolved - from).length()
	if wanted > 0.0001 and _flat(target - from).length() < wanted * 0.3:
		# Упёрлись в край проходимой земли (угол камня, кромка леса) — скользим вдоль
		# края, а не стоим.
		for angle: float in [0.5, -0.5, 1.0, -1.0, 1.4, -1.4]:
			var turned := motion.rotated(Vector3.UP, angle) * cos(angle)
			var slide := _on_navmesh(_resolve_move(from, turned))
			if _flat(slide - from).length() >= turned.length() * 0.5:
				target = slide
				break
	global_position = target


## Ближайшая к point точка проходимой земли (на высоте юнитов). Внутри проходимой
## земли отвечает сетка (WalkGrid), у кромки — навигационный сервер.
func _on_navmesh(point: Vector3) -> Vector3:
	return WalkGrid.closest_point(get_world_3d().navigation_map, point)


# --- Столкновения юнитов ---------------------------------------------------------------
# Каждый ходячий юнит — твёрдый круг (collision_radius). Никто никого не толкает:
# двигается только тот, кто идёт, и только туда, где свободно (UnitCollision).

## Сколько раз за шаг уточняем позицию, если касаемся нескольких соседей сразу.
const COLLISION_ITERATIONS := 3
## Самый крупный радиус ходячего юнита (для поиска соседей).
const MAX_COLLISION_RADIUS := 0.6
## Скорость, с которой стоящие юниты расходятся, если всё же оказались внахлёст
## (появились в одной точке, приземлились после рывка).
const SEPARATION_SPEED := 1.5


## Мешает ли юнит другим ходить. Курьер (без навигации), здания, мёртвые и
## юниты «сквозь всех» (PHASED) — не мешают.
func blocks_movement() -> bool:
	return not is_dead and _nav_agent != null and not has_state(State.PHASED)


## Куда юнит реально сдвинется, если хочет пройти motion из from.
## Упёрся в соседа — скользит вдоль него (по касательной), а прямо в лоб — обходит
## с той стороны, куда ближе цель (если поровну — всегда с одной и той же).
func _resolve_move(from: Vector3, motion: Vector3) -> Vector3:
	var target := from + motion
	if not blocks_movement() or motion.length_squared() < 0.000001:
		return target
	var others := UnitCollision.nearby(self, from,
		collision_radius + MAX_COLLISION_RADIUS + motion.length() + 0.5)
	if others.is_empty():
		return target
	for iteration in COLLISION_ITERATIONS:
		var touched := false
		for other in others:
			var pushed := _push_out(from, target, other)
			if pushed != target:
				# Упёрлись почти в лоб: шаг вперёд превращается в шаг вбок (обход).
				# В спину попутчику — не обходим, ждём: он сейчас пойдёт.
				if iteration == 0 and not _is_fellow_traveller(other, motion.normalized()):
					pushed = _sidestep(from, motion, pushed, other)
				target = pushed
				touched = true
		if not touched:
			break
	# Последняя проверка: если обход сам упёрся в кого-то — остаёмся на месте.
	for other in others:
		if _push_out(from, target, other) != target:
			return from
	return target


## Точка target, отодвинутая из круга other (не ближе суммы радиусов; если уже были
## внахлёст — не ближе, чем стояли).
func _push_out(from: Vector3, target: Vector3, other: Actor) -> Vector3:
	var center := other.global_position
	var min_distance := collision_radius + other.collision_radius
	var start_distance := _flat(from - center).length()
	var limit := minf(min_distance, start_distance)
	var offset := _flat(target - center)
	var distance := offset.length()
	if distance >= limit - 0.0005:
		return target
	var normal := offset / distance if distance > 0.0001 else _flat(from - center).normalized()
	if normal.length_squared() < 0.5:
		normal = Vector3.RIGHT
	return Vector3(center.x, target.y, center.z) + normal * limit


## Упёрлись в other: потерянную часть шага тратим на движение по касательной.
func _sidestep(from: Vector3, motion: Vector3, pushed: Vector3, other: Actor) -> Vector3:
	var lost := motion.length() - _flat(pushed - from).length()
	if lost <= 0.0001:
		return pushed
	var normal := _flat(pushed - other.global_position).normalized()
	var tangent := Vector3(-normal.z, 0.0, normal.x)
	var along := tangent.dot(motion)
	if absf(along) < motion.length() * 0.05:
		# Ровно в лоб: обходим справа. У встречного «справа» — в другую сторону мира,
		# так что расходимся, а не съезжаем вбок вместе.
		along = tangent.dot(_right_of(motion))
	if along < 0.0:
		tangent = -tangent
	return pushed + tangent * lost


# --- Обход юнитов -------------------------------------------------------------------
# Впереди стоят юниты (пачка крипов, герой) — заранее сворачиваем туда, где свободно,
# а не упираемся в них. Смотрим вперёд на STEER_LOOKAHEAD: идём впритык к пачке —
# можно зацепиться (как в Dota), а издалека юнит обходит её плавно.
# Идущих юнитов обходим по тому, где они будут, а не где стоят сейчас (по их скорости).
# Сторону обхода выбираем так, чтобы двое всегда выбрали разные стороны мира:
# от того места, где окажется сосед, а если он ровно на пути — вправо (встречный
# тоже возьмёт вправо — и они разойдутся).

## Насколько вперёд смотрим, свободен ли путь (м).
const STEER_LOOKAHEAD := 2.5
## Если вперёд на всю длину свободного пути нет (окружили) — ищем хотя бы щель на шаг.
const STEER_SHORT_LOOKAHEAD := 0.6
## Шаг перебора направлений и сколько шагов в каждую сторону (до 180° — и назад).
const STEER_ANGLE := deg_to_rad(15.0)
const STEER_STEPS := 12
## Обходим с запасом: так юнит проходит мимо пачки, не задевая её. Если с запасом
## дороги нет — идём впритык (тогда можно и зацепиться).
const STEER_MARGIN := 0.2
## Если обход с запасом уводит круче этого — смотрим, нет ли пути прямее впритык.
const STEER_TIGHT_ANGLE := deg_to_rad(45.0)
## Свернув в одну сторону, какое-то время предпочитаем её — без метаний влево-вправо.
const STEER_SIDE_MEMORY := 0.6
## Фора своей стороне обхода (в шагах STEER_ANGLE).
const STEER_SIDE_BIAS := 6
## Насколько сосед должен быть сбоку от пути (м), чтобы обходить его с другой стороны,
## а не по правилу «вправо».
const SIDE_TIE := 0.05
## Шаг проверки проходимой земли вдоль пути обхода (м).
## Первая точка проверки — сразу перед юнитом: у самой кромки препятствия шаг в него
## не пустит навигационная сетка. Допуск — насколько точка может быть вне сетки.
const WALKABLE_STEP := 0.4
const WALKABLE_FIRST := 0.15
const WALKABLE_TOLERANCE := 0.1

var _steer_side := 0
var _steer_side_left := 0.0


## Направление движения с учётом юнитов впереди (desired — куда хотим, к goal).
func _steer(desired: Vector3, goal: Vector3) -> Vector3:
	_steer_side_left -= _delta
	if not blocks_movement():
		return desired
	var to_goal := flat_distance_to(goal)
	var reach := minf(STEER_LOOKAHEAD, to_goal)
	if reach < 0.3:
		return desired
	var obstacles := _steer_obstacles(desired, reach)
	if obstacles.is_empty() or _path_clear(desired, reach, obstacles, STEER_MARGIN):
		return desired
	# С запасом; если с запасом надо сильно свернуть — впритык, если так прямее
	# (щель между соседями по курсу); иначе хоть на шаг (окружили).
	var found := _find_open_direction(desired, reach, obstacles, STEER_MARGIN)
	if found == Vector3.ZERO or found.angle_to(desired) > STEER_TIGHT_ANGLE:
		var tight := _find_open_direction(desired, reach, obstacles, 0.0)
		if tight != Vector3.ZERO and (found == Vector3.ZERO or tight.angle_to(desired) < found.angle_to(desired) - 0.01):
			found = tight
	if found == Vector3.ZERO:
		found = _find_open_direction(desired, minf(STEER_SHORT_LOOKAHEAD, reach), obstacles, 0.0)
	if found != Vector3.ZERO:
		return found
	# Зажали со всех сторон — стоим и ждём, пока откроется проход (не топчемся на месте).
	if _boxed_in(obstacles):
		return Vector3.ZERO
	return desired


## Касаемся соседей так, что шагнуть некуда: вокруг нет просвета шире нашего тела.
func _boxed_in(obstacles: Array[Actor]) -> bool:
	var close := 0
	for other in obstacles:
		if flat_distance_to(other.global_position) < collision_radius + other.collision_radius + STEER_SHORT_LOOKAHEAD:
			close += 1
	return close >= 3


## Ближайшее к desired свободное направление (или ZERO). Своя сторона — та, куда
## сворачивали недавно (без метаний), иначе по _preferred_side — получает фору
## STEER_SIDE_BIAS шагов. Но направление, уводящее назад от цели (круче 90°), всегда
## хуже любого, что к цели приближает: не уходим назад, если можно обойти с другой стороны.
func _find_open_direction(desired: Vector3, reach: float, obstacles: Array[Actor], margin: float) -> Vector3:
	# Прямо (например, в щель впритык) — если можно, не сворачиваем вовсе.
	if _path_clear(desired, reach, obstacles, margin) and _walkable(desired, reach):
		return desired
	var own := _steer_side if _steer_side_left > 0.0 and _steer_side != 0 \
		else _preferred_side(desired, reach, obstacles)
	var forward_steps := int(PI * 0.5 / STEER_ANGLE)
	var candidates: Array[Vector2i] = []  # (цена, шаг со знаком стороны)
	for step in range(1, STEER_STEPS + 1):
		for side in [own, -own]:
			var cost: int = step + (0 if side == own else STEER_SIDE_BIAS)
			if step > forward_steps:
				cost += STEER_STEPS + STEER_SIDE_BIAS
			candidates.append(Vector2i(cost, side * step))
	candidates.sort()
	for candidate in candidates:
		var found := _try_direction(desired, signi(candidate.y), absi(candidate.y), reach, obstacles, margin)
		if found != Vector3.ZERO:
			return found
	return Vector3.ZERO


func _try_direction(desired: Vector3, side: int, step: int, reach: float, obstacles: Array[Actor],
		margin: float) -> Vector3:
	var candidate := desired.rotated(Vector3.UP, side * step * STEER_ANGLE)
	if not _path_clear(candidate, reach, obstacles, margin) or not _walkable(candidate, reach):
		return Vector3.ZERO
	_steer_side = side
	_steer_side_left = STEER_SIDE_MEMORY
	return candidate


## В какую сторону обходить (1 — влево, -1 — вправо): от того места, где окажется
## ближайший по времени сосед на пути. Ровно на пути — вправо.
func _preferred_side(desired: Vector3, reach: float, obstacles: Array[Actor]) -> int:
	var speed := maxf(get_move_speed(), 0.1)
	var velocity := desired * speed
	var horizon := reach / speed
	var soonest := INF
	var lateral := 0.0
	for other in obstacles:
		var offset := _flat(other.global_position - global_position)
		var relative := velocity - _obstacle_velocity(other)
		var closing := offset.dot(relative)
		if closing <= 0.0:
			continue
		var time := minf(closing / relative.length_squared(), horizon)
		var at_closest := offset - relative * time
		if at_closest.length() >= collision_radius + other.collision_radius + STEER_MARGIN or time >= soonest:
			continue
		soonest = time
		lateral = at_closest.dot(-_right_of(desired))
	# Сосед окажется слева — обходим справа, и наоборот.
	return -1 if lateral > -SIDE_TIE else 1


## Как движется сосед (для прогноза). Еле ползёт — считаем, что стоит.
func _obstacle_velocity(other: Actor) -> Vector3:
	var velocity := _flat(other.actual_velocity)
	return velocity if velocity.length() > 0.3 else Vector3.ZERO


## Направление вправо от direction (на плоскости).
static func _right_of(direction: Vector3) -> Vector3:
	return Vector3(-direction.z, 0.0, direction.x)


## Кто может помешать: стоящие и идущие навстречу юниты рядом. Свою цель не обходим
## (к ней и идём), попутчиков (идут туда же, крипы одной волны) — тоже.
## Идущий навстречу за время обзора тоже пройдёт reach — ищем вдвое дальше.
func _steer_obstacles(direction: Vector3, reach: float) -> Array[Actor]:
	var result: Array[Actor] = []
	for other in UnitCollision.nearby(self, global_position, reach * 2.0 + collision_radius + MAX_COLLISION_RADIUS + 0.5):
		if other == attack_target or other == order_target:
			continue
		if _is_fellow_traveller(other, direction):
			continue
		result.append(other)
	return result


## Попутчик: идёт, трогается или только разворачивается, чтобы пойти, примерно туда же,
## куда и мы (крипы одной волны).
func _is_fellow_traveller(other: Actor, direction: Vector3) -> bool:
	var threshold := get_move_speed() * 0.4
	if other.actual_velocity.dot(direction) > threshold \
			or (other.is_moving and other._desired_velocity.dot(direction) > threshold):
		return true
	if other.order == Order.MOVE or (other.order == Order.ATTACK_MOVE and other.attack_target == null):
		var heading := _flat(other.order_point - other.global_position)
		return heading.length() > 1.0 and heading.normalized().dot(direction) > 0.6
	return false


## Не столкнёмся ли, пока идём reach вперёд по direction (+ margin с каждой стороны).
## Соседа берём там, где он будет (по его скорости): стоящий — полоса шириной в наш
## диаметр, идущий — точка наибольшего сближения. С кем расходимся — не считаем;
## тех, кого уже касаемся, — без запаса: вдоль них можно скользить.
func _path_clear(direction: Vector3, reach: float, obstacles: Array[Actor], margin := 0.0) -> bool:
	var speed := maxf(get_move_speed(), 0.1)
	var velocity := direction * speed
	var horizon := reach / speed
	for other in obstacles:
		var offset := _flat(other.global_position - global_position)
		var relative := velocity - _obstacle_velocity(other)
		var closing := offset.dot(relative)
		if closing <= 0.0:
			continue
		var contact := collision_radius + other.collision_radius
		var touching := offset.length() < contact + 0.05
		var time := minf(closing / relative.length_squared(), horizon)
		var gap := (offset - relative * time).length()
		if gap < contact + (-0.05 if touching else margin):
			return false
	return true


## Не уведёт ли путь на reach вперёд с проходимой земли (в лес, в здание, в камень на
## линии). Проверяем не только конец: за маленьким препятствием земля снова проходима.
## Это прикидка направления для обхода — у кромки хватает клетки сетки (WalkGrid),
## а точно на проходимую землю шаг ставит _step_by.
func _walkable(direction: Vector3, reach: float) -> bool:
	var distance := minf(WALKABLE_FIRST, reach)
	while true:
		var point := global_position + direction * distance
		var cell := WalkGrid.state(point)
		if cell == WalkGrid.OUTSIDE:
			return false
		if cell == WalkGrid.EDGE and not (WalkGrid.cell_walkable(point) if WalkGrid.is_ready() \
				else _flat(_on_navmesh(point) - point).length() < WALKABLE_TOLERANCE):
			return false
		if distance >= reach:
			return true
		distance = minf(distance + WALKABLE_STEP, reach)
	return true


## Стоим внахлёст с соседями — потихоньку отходим (сдвигается только сам юнит).
func _separate() -> void:
	var others := UnitCollision.nearby(self, global_position, collision_radius + MAX_COLLISION_RADIUS + 0.5)
	var shift := Vector3.ZERO
	for other in others:
		var offset := _flat(global_position - other.global_position)
		var overlap := collision_radius + other.collision_radius - offset.length()
		if overlap <= 0.01:
			continue
		var normal := offset.normalized() if offset.length() > 0.001 \
			else Vector3.RIGHT.rotated(Vector3.UP, float(get_instance_id() % 628) * 0.01)
		# Половину расхождения делает сосед (он тоже стоит внахлёст и отходит сам).
		shift += normal * overlap * 0.5
	if shift == Vector3.ZERO:
		return
	var step := minf(shift.length(), SEPARATION_SPEED * _delta)
	var target := global_position + shift.normalized() * step
	global_position = _on_navmesh(target)


## Поворачивает юнита к точке с ограниченной скоростью. Возвращает оставшийся угол.
func _face_towards(point: Vector3) -> float:
	var direction := _flat(point - global_position)
	if direction.length_squared() < 0.0001:
		return 0.0
	var target_yaw := atan2(-direction.x, -direction.z)
	var diff := wrapf(target_yaw - rotation.y, -PI, PI)
	var step := turn_rate * _delta
	rotation.y += clampf(diff, -step, step)
	return absf(wrapf(target_yaw - rotation.y, -PI, PI))


func _create_nav_agent() -> void:
	_nav_agent = NavigationAgent3D.new()
	_nav_agent.name = "NavAgent"
	_nav_agent.radius = collision_radius
	_nav_agent.height = 1.5
	# Поверхность навигационной сетки приподнята над землёй (~0.5) — опускаем путь
	# на уровень юнита, иначе точки пути «не засчитываются» вовремя.
	_nav_agent.path_height_offset = 0.5
	_nav_agent.path_desired_distance = 0.6
	_nav_agent.target_desired_distance = ARRIVE_DISTANCE
	# Агент — только для поиска пути. Расталкивание (avoidance) выключено:
	# столкновения юнитов твёрдые, их разрешает сам Actor (_resolve_move).
	_nav_agent.avoidance_enabled = false
	_nav_agent.path_changed.connect(func() -> void: _path_fresh = true)
	add_child(_nav_agent)


## Есть ли на карте навигационная сетка (кэшируется на кадр для всех юнитов).
func _has_navigation() -> bool:
	if _nav_agent == null:
		return false
	var frame := Engine.get_physics_frames()
	if frame != _nav_cache_frame:
		_nav_cache_frame = frame
		var map := get_world_3d().navigation_map
		_nav_cache_value = NavigationServer3D.map_get_regions(map).size() > 0
	return _nav_cache_value


func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


# --- Смерть ---------------------------------------------------------------------------

func _on_death(killer: Unit) -> void:
	super(killer)
	_cancel_windup()
	attack_target = null
	order_target = null
	order = Order.IDLE
	_desired_velocity = Vector3.ZERO


func revive() -> void:
	super()
	_attack_cooldown = 0.0
	order_stop()
