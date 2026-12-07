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
## Насколько цель может отойти за радиус атаки во время замаха, прежде чем удар отменится.
const WINDUP_RANGE_BUFFER := 0.75
## Отклонение (рад), при котором юнит уже может начать атаку.
const ATTACK_FACING_TOLERANCE := 0.4
## Если надо развернуться сильнее этого угла — сначала поворот на месте.
const TURN_IN_PLACE_ANGLE := 1.5
## В режиме покоя юнит преследует автоцель не дальше (радиус обзора * это число) от места стоянки.
const IDLE_LEASH := 1.5
## Своего крипа можно добить, если у него меньше этой доли здоровья.
const DENY_CREEP_THRESHOLD := 0.5
const DENY_BUILDING_THRESHOLD := 0.1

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

var _idle_anchor := Vector3.ZERO
var _in_windup := false
var _windup_left := 0.0
var _attack_cooldown := 0.0
var _acquire_timer := 0.0
var _repath_timer := 0.0
var _delta := 0.0
var _desired_velocity := Vector3.ZERO
var _nav_agent: NavigationAgent3D = null
var _last_nav_target := Vector3.INF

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
	order_point = _flat(point)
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
	order_point = _flat(point)
	_acquire_timer = 0.0
	_set_order(Order.ATTACK_MOVE)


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
		_engage(attack_target, kind != Kind.BUILDING)


func _process_attack_order() -> void:
	if not can_attack_target(order_target):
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
		_move_to(target.global_position)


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
		Projectile.launch(self, target, projectile_speed, 0.0, DamageType.PHYSICAL,
			func(hit: Unit, _projectile: Projectile) -> void: _land_attack(hit, damage, crit),
			projectile_color, 0.18, projectile_style)
	else:
		_land_attack(target, damage, crit)


## crit — атака критическая (см. _consume_crit): при попадании шлём critical_hit.
func _land_attack(target: Unit, damage: float, crit := false) -> void:
	if not Unit.is_valid_target(target):
		return
	var miss_chance := get_miss_chance()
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
	return is_enemy_of(target) or is_deniable(target)


## Союзника можно добить, если он почти мёртв (крип < 50%, здание < 10%).
func is_deniable(target: Unit) -> bool:
	if target.team != team or target.kind == Kind.HERO:
		return false
	var threshold := DENY_CREEP_THRESHOLD if target.kind == Kind.CREEP else DENY_BUILDING_THRESHOLD
	return target.get_health_fraction() < threshold


## Ближайший враг в радиусе. Наследники меняют приоритеты через _target_score().
func find_auto_target(radius: float) -> Unit:
	var best: Unit = null
	var best_score := INF
	for node in get_tree().get_nodes_in_group("units"):
		var unit := node as Unit
		if unit == null or not is_enemy_of(unit) or not Unit.is_valid_target(unit):
			continue
		if edge_distance_to(unit) > radius:
			continue
		var score := _target_score(unit)
		if score < best_score:
			best_score = score
			best = unit
	return best


## Вражеский герой в радиусе, который сейчас атакует нашего героя (тоже в радиусе).
## Нужен для «агро»: башни и крипы переключаются на такого героя.
func find_hero_aggressor(radius: float) -> Unit:
	for node in get_tree().get_nodes_in_group("units"):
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

## Шаг движения к точке. Возвращает true, когда дошли.
func _move_to(point: Vector3) -> bool:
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
	direction = direction.normalized()
	var angle_left := _face_towards(global_position + direction)
	var speed := 0.0 if angle_left > TURN_IN_PLACE_ANGLE else get_move_speed()
	_desired_velocity = direction * speed
	return false


func _next_path_point(point: Vector3) -> Vector3:
	if not _has_navigation():
		return point
	if _repath_timer <= 0.0 or point.distance_to(_last_nav_target) > REPATH_DISTANCE:
		_nav_agent.target_position = point
		_last_nav_target = point
		_repath_timer = REPATH_INTERVAL
	return _nav_agent.get_next_path_position()


func _apply_movement() -> void:
	is_moving = _desired_velocity.length_squared() > 0.0001
	if _has_navigation():
		# Сквозь юнитов: выходим из обхода (никого не обходим, нас тоже) и идём напрямую.
		var phased := has_state(State.PHASED)
		if phased == _nav_agent.avoidance_enabled and not is_dead:
			_nav_agent.avoidance_enabled = not phased
		if phased:
			if is_moving:
				_step_by(_desired_velocity)
			return
		# Скорость пройдёт через обход других юнитов и вернётся в _on_velocity_computed.
		_nav_agent.max_speed = get_move_speed()
		_nav_agent.velocity = _desired_velocity
	elif is_moving:
		global_position += _desired_velocity * _delta


func _on_velocity_computed(safe_velocity: Vector3) -> void:
	# Без навигационной сетки двигаемся напрямую в _apply_movement, а «ближайшая
	# точка» пустой карты — это (0,0,0), так что колбэк надо игнорировать.
	if not is_moving or is_dead or not _has_navigation() or has_state(State.PHASED):
		return
	_step_by(safe_velocity)


## Шаг по навигационной сетке со скоростью velocity (за этот кадр).
func _step_by(velocity: Vector3) -> void:
	var new_position := global_position + _flat(velocity) * _delta
	# Не даём обходу вытолкнуть юнита за пределы проходимой области.
	var map := get_world_3d().navigation_map
	new_position = NavigationServer3D.map_get_closest_point(map, new_position)
	new_position.y = 0.0
	global_position = new_position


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
	_nav_agent.avoidance_enabled = true
	_nav_agent.neighbor_distance = 4.0
	_nav_agent.max_neighbors = 10
	_nav_agent.time_horizon_agents = 0.6
	_nav_agent.max_speed = get_move_speed()
	add_child(_nav_agent)
	_nav_agent.velocity_computed.connect(_on_velocity_computed)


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
