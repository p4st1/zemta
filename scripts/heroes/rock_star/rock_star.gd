class_name RockStar
extends Hero
## The Rock Star — морская звезда в зелёных шортах в цветочек.
## Сила, ближний бой. Живучий задира, который прячется под камнем и катается на нём.
##
##   Q  Под камнем      — неуязвимость и лечение; повторное нажатие — вылезти раньше
##   W  Запасной мозг   — себе или союзнику: усиление магического урона
##   E  Тяжёлые тычки   — (пассивная) доп. урон и замедление при ударе
##   R  Рок-н-ролл      — катается на камне, не может остановиться, отскакивает
##                        от препятствий и бьёт вражеских героев на ходу
##
## Звуки — assets/heroes/rock_star/sounds (SoundFx): шаги в такт ходьбе, удар правой
## или левой при попадании, падение при смерти; Q — нырок и выход из-под камня,
## W — бульканье мозга у цели, E — каменный акцент поверх удара; R — запрыгивание,
## прокат по кругу, отскоки и удары поверх проката, торможение.
##
## Файлы героя: rock_star.gd — характеристики и способности (логика); rock_star_model.gd —
## модель и анимация (RockStarModel); rock_star_fx.gd — эффекты способностей (RockStarFx).

const SKIN_COLOR := Color(0.86, 0.33, 0.2)
const SKIN_DARK := Color(0.7, 0.22, 0.14)
const SHORTS_COLOR := Color(0.30, 0.64, 0.27)
const FLOWER_COLORS := [Color(1.0, 0.93, 0.35), Color(1.0, 1.0, 1.0), Color(0.98, 0.55, 0.80)]
const ROCK_COLOR := Color(0.46, 0.45, 0.44)
const ROCK_RADIUS := 0.8

var hideout: RockHideout = null
var roll: RockRoll = null

const PORTRAIT := preload("res://assets/heroes/rock_star/portrait.png")
const ICON_ROCK_HIDEOUT := preload("res://assets/heroes/rock_star/rock_hideout.png")
const ICON_SPARE_BRAIN := preload("res://assets/heroes/rock_star/spare_brain.png")
const ICON_ROCK_ROLL := preload("res://assets/heroes/rock_star/rock_roll.png")

## Модель и анимация (rock_star_model.gd).
var model: RockStarModel = null

const SOUND_STEP_LEFT := preload("res://assets/heroes/rock_star/sounds/walk_step_left.wav")
const SOUND_STEP_RIGHT := preload("res://assets/heroes/rock_star/sounds/walk_step_right.wav")
const SOUND_HIT_LEFT := preload("res://assets/heroes/rock_star/sounds/attack_left_hit.wav")
const SOUND_HIT_RIGHT := preload("res://assets/heroes/rock_star/sounds/attack_right_hit.wav")
const SOUND_DEATH := preload("res://assets/heroes/rock_star/sounds/death_fall.wav")
const SOUND_HIDE_ENTER := preload("res://assets/heroes/rock_star/sounds/q_hide_enter.wav")
const SOUND_HIDE_EXIT := preload("res://assets/heroes/rock_star/sounds/q_hide_exit.wav")
const SOUND_SPARE_BRAIN := preload("res://assets/heroes/rock_star/sounds/w_spare_brain.wav")
const SOUND_HEAVY_HIT := preload("res://assets/heroes/rock_star/sounds/e_heavy_hit.wav")
const SOUND_ROLL_START := preload("res://assets/heroes/rock_star/sounds/r_rock_and_roll_start.wav")
const SOUND_ROLL_LOOP := preload("res://assets/heroes/rock_star/sounds/r_rock_and_roll_loop.wav")
const SOUND_ROLL_BOUNCE := preload("res://assets/heroes/rock_star/sounds/r_rock_and_roll_bounce.wav")
const SOUND_ROLL_HIT := preload("res://assets/heroes/rock_star/sounds/r_rock_and_roll_hit.wav")
const SOUND_ROLL_STOP := preload("res://assets/heroes/rock_star/sounds/r_rock_and_roll_stop.wav")
## За сколько стихает прокат, когда катание кончилось.
const ROLL_LOOP_FADE := 0.12


func _init() -> void:
	super()
	unit_name = "The Rock Star"
	portrait = PORTRAIT
	primary_attribute = Attribute.STRENGTH
	base_strength = 24.0
	base_agility = 14.0
	base_intelligence = 18.0
	strength_gain = 3.0
	agility_gain = 1.6
	intelligence_gain = 1.8
	base_damage_min = 27.0
	base_damage_max = 33.0
	base_armor = 1.0
	base_attack_range = 1.5
	base_attack_time = 1.7
	attack_point = 0.4
	base_move_speed = 3.05
	is_ranged = false

	model = RockStarModel.new(self)
	hideout = add_ability(RockHideout.new()) as RockHideout
	add_ability(SpareBrain.new())
	add_ability(HeavyPokes.new())
	roll = add_ability(RockRoll.new()) as RockRoll


func _ready() -> void:
	super()
	attack_started.connect(func(_target: Unit) -> void: model.play_attack())
	attack_landed.connect(_on_attack_landed_sound)
	respawned.connect(func(_hero: Hero) -> void: model.on_respawned())
	model.start()


func _physics_process(delta: float) -> void:
	super(delta)
	# Оглушение (или смерть) останавливает катание.
	if roll.is_rolling and not can_act():
		roll.stop_roll()


func _process(delta: float) -> void:
	model.animate(delta)


## Куда «садится» запасной мозг (см. BrainModifier).
func get_brain_holder() -> Node3D:
	var holder := model.get_brain_holder()
	return holder if holder != null else self


func is_rolling() -> bool:
	return roll != null and roll.is_rolling


# --- Приказы во время катания ---------------------------------------------------
# Остановиться нельзя: ПКМ только задаёт направление, стоп/удержание игнорируются.

func order_move(point: Vector3) -> void:
	if is_rolling():
		roll.steer_towards(point)
		return
	super(point)


func order_attack(target: Unit) -> void:
	if is_rolling():
		if target != null and is_instance_valid(target):
			roll.steer_towards(target.global_position)
		return
	super(target)


func order_attack_move(point: Vector3) -> void:
	if is_rolling():
		roll.steer_towards(point)
		return
	super(point)


func order_stop() -> void:
	if is_rolling():
		return
	super()


func order_hold() -> void:
	if is_rolling():
		return
	super()


func order_cast(index: int, target_unit: Unit = null, target_point := Vector3.ZERO) -> bool:
	if is_rolling():
		cast_failed.emit(get_ability(index), "Нельзя во время катания")
		return false
	return super(index, target_unit, target_point)


func _on_death(killer: Unit) -> void:
	if is_rolling():
		roll.stop_roll()
	super(killer)
	SoundFx.play_at(self, global_position, SOUND_DEATH)
	model.on_death()


# =====================================================================================
# Q — Под камнем
# =====================================================================================

class RockHideout extends Ability:
	var _modifier: Modifier = null

	func _init() -> void:
		id = &"rock_hideout"
		icon = ICON_ROCK_HIDEOUT
		display_name = "Под камнем"
		icon_color = Color(0.55, 0.53, 0.5)
		target_type = TargetType.NO_TARGET
		cast_point = 0.1
		mana_costs = [80.0, 90.0, 100.0, 110.0]
		cooldowns = [22.0, 20.0, 18.0, 16.0]
		values = {
			"duration": [2.0, 2.5, 3.0, 3.5],
			"heal": [4.0, 5.0, 6.0, 7.0],
		}
		description = "Достаёт камень и прячется под ним на {duration} сек: не получает урона " \
			+ "и восстанавливает {heal}% здоровья в секунду. Двигаться, атаковать и применять " \
			+ "другие способности нельзя. Повторное применение — вылезти раньше."

	func is_hiding() -> bool:
		return _modifier != null and not _modifier.is_expired()

	## Под камнем способность можно «применить» ещё раз, чтобы вылезти.
	func check_cast() -> CastError:
		if is_hiding():
			return CastError.OK
		return super()

	func update_cast(delta: float) -> bool:
		if is_hiding():
			_modifier.expire()
			return false
		return super(delta)

	func _on_cast(_unit: Unit, _point: Vector3) -> void:
		_modifier = HideModifier.new(owner, get_value("duration"), get_value("heal") / 100.0)
		_modifier.apply_to(owner)


class HideModifier extends Modifier:
	var heal_fraction := 0.0

	func _init(p_source: Unit, p_duration: float, p_heal_fraction: float) -> void:
		super(&"rock_hideout", p_source, p_duration)
		display_name = "Под камнем"
		icon_color = Color(0.55, 0.53, 0.5)
		icon = ICON_ROCK_HIDEOUT
		heal_fraction = p_heal_fraction
		with_state(Unit.State.INVULNERABLE)
		with_state(Unit.State.ROOTED)
		with_state(Unit.State.DISARMED)
		with_state(Unit.State.SILENCED)

	func tick(delta: float) -> void:
		super(delta)
		if not is_expired() and target != null and not target.is_dead:
			target.heal(target.get_max_health() * heal_fraction * delta, target)

	func on_applied(unit: Unit) -> void:
		super(unit)
		unit.order_stop()
		SoundFx.play(unit, SOUND_HIDE_ENTER)
		# Прятаться умеет не только звезда: «Под камнем» может украсть Арья.
		if unit.has_method("set_hidden"):
			unit.set_hidden(true)

	## И по времени, и досрочно (повторное нажатие Q).
	func on_removed(unit: Unit) -> void:
		super(unit)
		if not unit.is_dead:
			SoundFx.play(unit, SOUND_HIDE_EXIT)
		if unit.has_method("set_hidden"):
			unit.set_hidden(false)


# =====================================================================================
# W — Запасной мозг
# =====================================================================================

class SpareBrain extends Ability:
	func _init() -> void:
		id = &"spare_brain"
		icon = ICON_SPARE_BRAIN
		display_name = "Запасной мозг"
		icon_color = Color(0.98, 0.6, 0.72)
		target_type = TargetType.UNIT
		target_team = TargetTeam.ALLY
		cast_ranges = [7.0]
		cast_point = 0.2
		mana_costs = [60.0, 70.0, 80.0, 90.0]
		cooldowns = [16.0, 14.0, 12.0, 10.0]
		values = {
			"amp": [10.0, 15.0, 20.0, 25.0],
			"duration": [15.0],
		}
		description = "Выдаёт союзнику (или себе) запасной мозг на {duration} сек: " \
			+ "магический урон цели усиливается на {amp}%."

	## Звук — у цели при каждом применении (повторное только продлевает эффект, но слышно).
	func _on_cast(unit: Unit, _point: Vector3) -> void:
		BrainModifier.new(owner, get_value("duration"), get_value("amp") / 100.0).apply_to(unit)
		SoundFx.play(unit, SOUND_SPARE_BRAIN)


class BrainModifier extends Modifier:
	var _brain: Node3D = null

	func _init(p_source: Unit, p_duration: float, amplify: float) -> void:
		super(&"spare_brain", p_source, p_duration)
		display_name = "Запасной мозг"
		icon_color = Color(0.98, 0.6, 0.72)
		icon = ICON_SPARE_BRAIN
		with_bonus(Unit.Stat.SPELL_AMPLIFY, amplify)

	func on_applied(unit: Unit) -> void:
		super(unit)
		_brain = RockStarFx.brain()
		# У морской звезды мозг едет вместе с ней (в т.ч. на камне).
		var holder: Node3D = unit.get_brain_holder() if unit.has_method("get_brain_holder") else unit
		if holder is BoneAttachment3D:
			_brain.position.y = 0.12
		holder.add_child(_brain)

	func on_removed(unit: Unit) -> void:
		super(unit)
		if _brain != null and is_instance_valid(_brain):
			_brain.queue_free()
		_brain = null


# =====================================================================================
# E — Тяжёлые тычки (пассивная)
# =====================================================================================

class HeavyPokes extends Ability:
	func _init() -> void:
		id = &"heavy_pokes"
		display_name = "Тяжёлые тычки"
		icon_color = Color(0.95, 0.48, 0.58)
		target_type = TargetType.PASSIVE
		values = {
			"damage": [15.0, 25.0, 35.0, 45.0],
			"slow": [15.0, 20.0, 25.0, 30.0],
			"slow_duration": [1.5],
		}
		description = "Каждая атака наносит {damage} доп. урона и замедляет цель " \
			+ "на {slow}% на {slow_duration} сек. Не действует на здания."

	func modify_attack_damage(target: Unit, damage: float) -> float:
		if target.kind == Unit.Kind.BUILDING:
			return damage
		return damage + get_value("damage")

	func on_attack_landed(target: Unit, _damage: float) -> void:
		if target.kind == Unit.Kind.BUILDING:
			return
		# Акцент звучит и на добивающем ударе, а замедлять мёртвого незачем.
		SoundFx.play(owner, SOUND_HEAVY_HIT)
		if Unit.is_valid_target(target):
			Modifier.slow(owner, get_value("slow_duration"), get_value("slow") / 100.0).apply_to(target)


# =====================================================================================
# R — Рок-н-ролл
# =====================================================================================

class RockRoll extends Ability:
	## Скорость поворота на камне (рад/сек) — разворот «если позволяет место».
	const TURN_RATE := 2.2
	## Насколько вперёд смотрим, нет ли препятствия.
	const PROBE_DISTANCE := 0.9
	## Небольшой запас к радиусу атаки: бьём на ходу, цель быстро уезжает.
	const ATTACK_RANGE_BONUS := 0.5

	var is_rolling := false
	var direction := Vector3.FORWARD
	var _time_left := 0.0
	var _steer_point: Variant = null
	var _speed_modifier: Modifier = null
	## Звук проката (петля) — свой проигрыватель на всё время катания.
	var _loop_player: AudioStreamPlayer3D = null

	func _init() -> void:
		id = &"rock_roll"
		icon = ICON_ROCK_ROLL
		display_name = "Рок-н-ролл"
		icon_color = Color(0.62, 0.6, 0.56)
		target_type = TargetType.NO_TARGET
		is_ultimate = true
		max_level = ULTIMATE_MAX_LEVEL
		cast_point = 0.3
		mana_costs = [100.0, 150.0, 200.0]
		cooldowns = [70.0, 60.0, 50.0]
		values = {
			"duration": [6.0, 7.0, 8.0],
			"speed_bonus": [3.0, 3.5, 4.0],
		}
		description = "Встаёт на камень и катится вперёд {duration} сек — остановиться нельзя. " \
			+ "ПКМ плавно разворачивает к точке. Врезавшись в дерево или здание, отскакивает " \
			+ "в другую сторону. На ходу бьёт вражеских героев в радиусе атаки, не тормозя."

	## Пока катимся, «применение» продолжается: так герой не выполняет других приказов.
	func update_cast(delta: float) -> bool:
		if is_rolling:
			return _update_roll(delta)
		var continues := super(delta)
		return continues or is_rolling

	func _on_cast(_unit: Unit, _point: Vector3) -> void:
		is_rolling = true
		_time_left = get_value("duration")
		_steer_point = null
		var yaw := owner.rotation.y
		direction = Vector3(-sin(yaw), 0.0, -cos(yaw))
		_speed_modifier = Modifier.new(&"rock_roll", owner, _time_left + 0.5).named("Рок-н-ролл") \
			.with_bonus(Unit.Stat.MOVE_SPEED, get_value("speed_bonus"))
		_speed_modifier.apply_to(owner)
		(owner as RockStar).set_rolling(true)
		SoundFx.play(owner, SOUND_ROLL_START)
		SoundFx.fade_out(_loop_player, 0.0)
		_loop_player = SoundFx.play_loop(owner, SOUND_ROLL_LOOP)

	func steer_towards(point: Vector3) -> void:
		_steer_point = Vector3(point.x, 0.0, point.z)

	## Прокат стихает; торможение слышно, если катание кончилось не смертью.
	func stop_roll() -> void:
		if not is_rolling:
			return
		is_rolling = false
		SoundFx.fade_out(_loop_player, ROLL_LOOP_FADE)
		_loop_player = null
		if not owner.is_dead:
			SoundFx.play(owner, SOUND_ROLL_STOP)
		if _speed_modifier != null:
			owner.remove_modifier(_speed_modifier)
			_speed_modifier = null
		owner.attack_target = null
		(owner as RockStar).set_rolling(false)

	func _update_roll(delta: float) -> bool:
		_time_left -= delta
		if _time_left <= 0.0 or owner.is_dead:
			stop_roll()
			return false
		_steer(delta)
		_bounce_off_obstacles()
		if owner.can_move():
			_roll_forward(delta)
		owner.rotation.y = atan2(-direction.x, -direction.z)
		_try_attack()
		return true

	## Камень катится напрямую, сквозь толпу (обход юнитов ему не нужен),
	## но не может выкатиться за пределы проходимой области.
	func _roll_forward(delta: float) -> void:
		var map := owner.get_world_3d().navigation_map
		var next := owner.global_position + direction * owner.get_move_speed() * delta
		owner.global_position = WalkGrid.closest_point(map, next)
		owner.is_moving = true

	## Плавный поворот к точке клика.
	func _steer(delta: float) -> void:
		if _steer_point == null:
			return
		var to_point: Vector3 = _steer_point - owner.global_position
		to_point.y = 0.0
		if to_point.length() < 0.5:
			_steer_point = null
			return
		var current := atan2(direction.x, direction.z)
		var wanted := atan2(to_point.x, to_point.z)
		var diff := wrapf(wanted - current, -PI, PI)
		var angle := current + clampf(diff, -TURN_RATE * delta, TURN_RATE * delta)
		direction = Vector3(sin(angle), 0.0, cos(angle))

	## Если впереди непроходимо (дерево, здание, край карты) — отскок.
	func _bounce_off_obstacles() -> void:
		var map := owner.get_world_3d().navigation_map
		var probe := owner.global_position + direction * PROBE_DISTANCE
		var closest := WalkGrid.closest_point(map, probe)
		probe = Terrain.on_ground(probe)
		if probe.distance_to(closest) < 0.15:
			return
		var normal := (closest - probe).normalized()
		var bounced := direction.bounce(normal)
		bounced.y = 0.0
		if bounced.length_squared() < 0.01 or bounced.normalized().dot(direction) > 0.95:
			bounced = -direction
		direction = bounced.normalized()
		# После отскока прежний курс уже не актуален.
		_steer_point = null
		(owner as RockStar).bounce_punch()
		SoundFx.play(owner, SOUND_ROLL_BOUNCE)

	func _try_attack() -> void:
		var hero := owner as RockStar
		if hero._in_windup or hero._attack_cooldown > 0.0 or not hero.can_attack():
			return
		for node in hero.get_tree().get_nodes_in_group("heroes"):
			var enemy := node as Hero
			if enemy != null and hero.is_enemy_of(enemy) and Unit.is_valid_target(enemy) \
					and hero.is_in_attack_range(enemy, ATTACK_RANGE_BONUS):
				hero.attack_target = enemy
				hero._start_windup(enemy)
				return


# =====================================================================================
# Внешний вид — RockStarModel (rock_star_model.gd), эффекты — RockStarFx (rock_star_fx.gd)
# =====================================================================================

func _build_visual() -> Node3D:
	return model.build()


## Под камнем (Q): зовёт HideModifier.
func set_hidden(hidden: bool) -> void:
	model.set_hidden(hidden)


func set_rolling(rolling: bool) -> void:
	model.set_rolling(rolling)


## Короткое «сплющивание» при отскоке.
func bounce_punch() -> void:
	model.bounce_punch()


## На камне бьём не кулаком, а с налёта — свой звук столкновения.
func _on_attack_landed_sound(_target: Unit, _damage: float) -> void:
	if is_rolling():
		SoundFx.play(self, SOUND_ROLL_HIT)
	else:
		SoundFx.play(self, SOUND_HIT_RIGHT if model.strike_right else SOUND_HIT_LEFT)
