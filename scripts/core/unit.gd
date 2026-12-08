class_name Unit
extends Node3D
## Базовый класс всех боевых юнитов: героев, крипов и зданий.
##
## Здесь только «правила»: характеристики, здоровье, мана, урон, смерть.
## Внешний вид (меши) живёт в дочерних нодах и сюда не протекает —
## так логику потом проще запускать на сервере для сетевой игры.
##
## Бонусы к характеристикам дают «источники бонусов» (эффекты, позже предметы).
## Источник — любой объект с методами:
##   get_bonus(stat: int) -> float     — плоский бонус (+10 брони)
##   get_percent(stat: int) -> float   — процентный бонус (0.2 = +20%)
##   has_state(state: int) -> bool     — даёт ли состояние (оглушение и т.п.)
## Эффекты дополнительно имеют tick(delta), is_expired(), on_applied(unit), on_removed(unit).

signal died(unit: Unit, killer: Unit)
signal damaged(unit: Unit, amount: float, source: Unit, damage_type: int)
signal health_changed(health: float, max_health: float)
signal mana_changed(mana: float, max_mana: float)
## Юнита вылечили. healer — кто лечил (null — реген, вампиризм и т.п.).
signal healed(unit: Unit, amount: float, healer: Unit)
## Урон по юниту принял другой (redirect_to): amount — сколько он реально получил.
signal damage_redirected(unit: Unit, amount: float, redirect_to: Unit)

enum Team { NEUTRAL, DAWN, DUSK }
## WARD — вызванный неподвижный объект (щупальце Inkwell): за него ни золота, ни опыта.
## COURIER — курьер команды (Courier): за него золото убийце.
enum Kind { HERO, CREEP, BUILDING, WARD, COURIER }
enum DamageType { PHYSICAL, MAGICAL, PURE }

enum Stat {
	MAX_HEALTH,
	HEALTH_REGEN,
	MAX_MANA,
	MANA_REGEN,
	ARMOR,
	MAGIC_RESIST,
	DAMAGE,
	ATTACK_SPEED,
	ATTACK_RANGE,
	MOVE_SPEED,
	LIFESTEAL,
	# Атрибуты героев (у остальных юнитов не используются).
	STRENGTH,
	AGILITY,
	INTELLIGENCE,
	## Усиление магического урона, который наносит юнит (0.2 = +20%).
	SPELL_AMPLIFY,
	## Снижение любого получаемого урона (0.3 = на 30% меньше). Складывается, не больше 90%.
	DAMAGE_REDUCTION,
	## Шанс, что атака юнита промахнётся (0.4 = 40%). Складывается, не больше 100%.
	MISS_CHANCE,
	## Усиление любого получаемого урона (0.5 = на 50% больше). Складывается.
	DAMAGE_TAKEN,
}

enum State {
	STUNNED,      # не может ничего делать
	SILENCED,     # не может применять способности
	DISARMED,     # не может атаковать
	ROOTED,       # не может двигаться
	INVULNERABLE, # не получает урон и не может быть целью
	DEBUFF_IMMUNE, # на юнита не накладываются негативные эффекты
	PHASED,       # проходит сквозь других юнитов (и они сквозь него)
}

const ARMOR_FACTOR := 0.06
const MIN_ATTACK_SPEED := 20.0
const MAX_ATTACK_SPEED := 700.0
const MIN_MOVE_SPEED := 1.0
const MAX_MOVE_SPEED := 9.0
const MAX_MAGIC_RESIST := 0.9
const MAX_DAMAGE_REDUCTION := 0.9
const MAX_REDIRECT_DEPTH := 2

static var _redirect_depth := 0

@export var unit_name := "Unit"
@export var team: Team = Team.NEUTRAL
@export var kind: Kind = Kind.CREEP

@export_group("Health & Mana")
@export var base_max_health := 500.0
@export var base_health_regen := 0.5
@export var base_max_mana := 0.0
@export var base_mana_regen := 0.0

@export_group("Defense")
@export var base_armor := 0.0
@export var base_magic_resist := 0.25

@export_group("Attack")
@export var base_damage_min := 20.0
@export var base_damage_max := 24.0
@export var base_attack_range := 1.5
## Базовое время между атаками (сек) при скорости атаки 100.
@export var base_attack_time := 1.7
@export var base_attack_speed := 100.0
## Время замаха (сек при скорости атаки 100): урон наносится в конце замаха.
@export var attack_point := 0.4
@export var is_ranged := false
@export var projectile_speed := 18.0

@export_group("Movement")
## Единиц мира в секунду.
@export var base_move_speed := 3.0
## Радиан в секунду.
@export var turn_rate := 10.0
@export var collision_radius := 0.5

@export_group("Rewards")
@export var bounty_gold_min := 0
@export var bounty_gold_max := 0
@export var bounty_xp := 0

var health := 0.0
var mana := 0.0
var is_dead := false
## Почему юнит сейчас спрятан (см. set_hidden_by): причина -> true.
var _hidden_reasons := {}
## Активные эффекты (оглушения, замедления, баффы).
var modifiers: Array = []
## Кто последним нанёс урон — нужен для засчитывания убийства.
var last_attacker: Unit = null

var _last_max_health := 0.0
var _last_max_mana := 0.0


func _ready() -> void:
	add_to_group("units")
	health = get_max_health()
	mana = get_max_mana()
	_last_max_health = health
	_last_max_mana = mana


func _physics_process(delta: float) -> void:
	if is_dead:
		return
	_tick_modifiers(delta)
	_sync_max_values()
	_regenerate(delta)


# --- Характеристики --------------------------------------------------------

# Суммы бонусов и состояния спрашивают сотни раз за тик (скорость, броня, «оглушён ли»),
# а меняются они редко. Поэтому они запоминаются до конца тика физики; любое изменение
# эффектов, предметов или уровня способностей сбрасывает запомненное сразу
# (invalidate_stats). Источник, чьи числа меняются сами по себе, обновится к следующему тику.
var _stats_frame := -1
var _flat_cache := {}
var _percent_cache := {}
var _state_cache := {}
var _stat_value_cache := {}


## Забыть запомненные бонусы и состояния: изменились эффекты, предметы или способности.
func invalidate_stats() -> void:
	_flat_cache.clear()
	_percent_cache.clear()
	_state_cache.clear()
	_stat_value_cache.clear()


func _refresh_stats_cache() -> void:
	var frame := Engine.get_physics_frames()
	if frame != _stats_frame:
		_stats_frame = frame
		invalidate_stats()


## Все объекты, дающие бонусы. Наследники (герой) добавят сюда предметы.
func get_bonus_sources() -> Array:
	return modifiers


func get_flat_bonus(stat: Stat) -> float:
	_refresh_stats_cache()
	var cached: Variant = _flat_cache.get(stat)
	if cached != null:
		return cached
	var total := 0.0
	for source in get_bonus_sources():
		total += source.get_bonus(stat)
	_flat_cache[stat] = total
	return total


func get_percent_bonus(stat: Stat) -> float:
	_refresh_stats_cache()
	var cached: Variant = _percent_cache.get(stat)
	if cached != null:
		return cached
	var total := 0.0
	for source in get_bonus_sources():
		total += source.get_percent(stat)
	_percent_cache[stat] = total
	return total


## (база + плоские бонусы) * (1 + процентные бонусы). Запоминается до конца тика
## (ключ — стат и база: сменилась база — посчитаем заново).
func compute_stat(stat: Stat, base_value: float) -> float:
	_refresh_stats_cache()
	var key := Vector2(stat, base_value)
	var cached: Variant = _stat_value_cache.get(key)
	if cached != null:
		return cached
	var value := (base_value + get_flat_bonus(stat)) * (1.0 + get_percent_bonus(stat))
	_stat_value_cache[key] = value
	return value


func get_max_health() -> float:
	return maxf(1.0, compute_stat(Stat.MAX_HEALTH, base_max_health))


func get_health_regen() -> float:
	return compute_stat(Stat.HEALTH_REGEN, base_health_regen)


func get_max_mana() -> float:
	return maxf(0.0, compute_stat(Stat.MAX_MANA, base_max_mana))


func get_mana_regen() -> float:
	return compute_stat(Stat.MANA_REGEN, base_mana_regen)


func get_armor() -> float:
	return compute_stat(Stat.ARMOR, base_armor)


func get_magic_resist() -> float:
	return clampf(base_magic_resist + get_flat_bonus(Stat.MAGIC_RESIST), 0.0, MAX_MAGIC_RESIST)


func get_damage_min() -> float:
	return compute_stat(Stat.DAMAGE, base_damage_min)


func get_damage_max() -> float:
	return compute_stat(Stat.DAMAGE, base_damage_max)


func roll_attack_damage() -> float:
	return randf_range(get_damage_min(), get_damage_max())


func get_attack_speed() -> float:
	var value := base_attack_speed + get_flat_bonus(Stat.ATTACK_SPEED)
	return clampf(value, MIN_ATTACK_SPEED, MAX_ATTACK_SPEED)


## Секунд между атаками с учётом скорости атаки.
func get_attack_interval() -> float:
	return base_attack_time / (get_attack_speed() / 100.0)


## Длительность замаха с учётом скорости атаки.
func get_attack_point_time() -> float:
	return attack_point / (get_attack_speed() / 100.0)


func get_attack_range() -> float:
	return maxf(0.5, base_attack_range + get_flat_bonus(Stat.ATTACK_RANGE))


func get_move_speed() -> float:
	var value := compute_stat(Stat.MOVE_SPEED, base_move_speed)
	return clampf(value, MIN_MOVE_SPEED, MAX_MOVE_SPEED)


func get_spell_amplify() -> float:
	return maxf(0.0, get_flat_bonus(Stat.SPELL_AMPLIFY))


func get_lifesteal() -> float:
	return maxf(0.0, get_flat_bonus(Stat.LIFESTEAL))


## Множитель физического урона от брони: 1 - 0.06*A / (1 + 0.06*|A|).
## Отрицательная броня увеличивает получаемый урон.
func get_physical_multiplier() -> float:
	var armor := get_armor()
	return 1.0 - (ARMOR_FACTOR * armor) / (1.0 + ARMOR_FACTOR * absf(armor))


# --- Состояния --------------------------------------------------------------

func has_state(state: State) -> bool:
	_refresh_stats_cache()
	var cached: Variant = _state_cache.get(state)
	if cached != null:
		return cached
	var result := false
	for source in get_bonus_sources():
		if source.has_state(state):
			result = true
			break
	_state_cache[state] = result
	return result


func is_stunned() -> bool:
	return has_state(State.STUNNED)


func can_act() -> bool:
	return not is_dead and not is_stunned()


func can_move() -> bool:
	return can_act() and kind != Kind.BUILDING and not has_state(State.ROOTED)


func can_attack() -> bool:
	return can_act() and not has_state(State.DISARMED)


func can_cast() -> bool:
	return can_act() and not has_state(State.SILENCED)


func is_invulnerable() -> bool:
	return has_state(State.INVULNERABLE)


func is_debuff_immune() -> bool:
	return has_state(State.DEBUFF_IMMUNE)


## Доля, на которую снижен получаемый урон (0..0.9).
func get_damage_reduction() -> float:
	return clampf(get_flat_bonus(Stat.DAMAGE_REDUCTION), 0.0, MAX_DAMAGE_REDUCTION)


## Шанс промаха собственных атак (0..1).
func get_miss_chance() -> float:
	return clampf(get_flat_bonus(Stat.MISS_CHANCE), 0.0, 1.0)


## Кто примет урон вместо этого юнита (или null). Эффект на юните может перенаправить
## урон методом redirect_damage(unit) -> Unit (например, осьминог, обвивший союзника).
func get_damage_redirect() -> Unit:
	for source in get_bonus_sources():
		if source.has_method("redirect_damage"):
			var other: Unit = source.redirect_damage(self)
			if other != null and other != self and is_instance_valid(other) and not other.is_dead:
				return other
	return null


# --- Команды и цели -----------------------------------------------------------

func is_enemy_of(other: Unit) -> bool:
	return other != null and other.team != team


## Спрятать / показать юнит по причине (&"fog" — туман войны, &"fight_club" — ушёл на
## поединок). Юнит виден, только если причин не осталось: причины не перебивают друг друга.
func set_hidden_by(reason: StringName, hidden: bool) -> void:
	if hidden:
		_hidden_reasons[reason] = true
	else:
		_hidden_reasons.erase(reason)
	visible = _hidden_reasons.is_empty()


func is_hidden_by(reason: StringName) -> bool:
	return _hidden_reasons.has(reason)


func is_alive() -> bool:
	return is_instance_valid(self) and not is_dead


## Можно ли атаковать/выбирать целью этот юнит.
static func is_valid_target(unit: Unit) -> bool:
	return unit != null and is_instance_valid(unit) and not unit.is_dead and not unit.is_invulnerable()


## Расстояние между краями юнитов по плоскости XZ (высота не важна).
func edge_distance_to(other: Unit) -> float:
	return flat_distance_to(other.global_position) - collision_radius - other.collision_radius


func flat_distance_to(point: Vector3) -> float:
	var a := Vector2(global_position.x, global_position.z)
	var b := Vector2(point.x, point.z)
	return a.distance_to(b)


func is_in_attack_range(target: Unit, extra := 0.0) -> bool:
	return edge_distance_to(target) <= get_attack_range() + extra


# --- Урон, лечение, мана --------------------------------------------------------

## Наносит урон с учётом брони/сопротивления. Возвращает реально нанесённый урон.
func take_damage(amount: float, source: Unit, damage_type: DamageType = DamageType.PHYSICAL) -> float:
	if is_dead or amount <= 0.0 or is_invulnerable():
		return 0.0
	# Урон уходит в другого юнита — со всеми его защитами. Глубина ограничена,
	# чтобы два перенаправления друг на друга не зациклились.
	if _redirect_depth < MAX_REDIRECT_DEPTH:
		var redirect := get_damage_redirect()
		if redirect != null:
			_redirect_depth += 1
			var taken := redirect.take_damage(amount, source, damage_type)
			_redirect_depth -= 1
			damage_redirected.emit(self, taken, redirect)
			return taken
	var final_amount := amount
	match damage_type:
		DamageType.PHYSICAL:
			final_amount *= get_physical_multiplier()
		DamageType.MAGICAL:
			if source != null and is_instance_valid(source):
				final_amount *= 1.0 + source.get_spell_amplify()
			final_amount *= 1.0 - get_magic_resist()
		DamageType.PURE:
			pass
	final_amount *= 1.0 - get_damage_reduction()
	final_amount *= 1.0 + maxf(get_flat_bonus(Stat.DAMAGE_TAKEN), 0.0)
	final_amount = minf(final_amount, health)
	health -= final_amount
	if source != null and is_instance_valid(source):
		last_attacker = source
	damaged.emit(self, final_amount, source, damage_type)
	health_changed.emit(health, get_max_health())
	if health <= 0.0:
		die(source)
	return final_amount


## Лечит юнита. healer — кто лечит (союзник, фонтан, сам юнит); null — «ничей» хил
## (реген, вампиризм). Эффекты на юните могут ослабить лечение: метод
## modify_incoming_heal(amount, healer, unit) -> float у источника бонусов.
## Возвращает, сколько здоровья реально восстановлено.
func heal(amount: float, healer: Unit = null) -> float:
	if is_dead or amount <= 0.0:
		return 0.0
	if is_ally_helper(healer):
		notify_ally_help(healer)
		if is_dead:
			return 0.0
	var final_amount := amount
	for source in get_bonus_sources():
		if source.has_method("modify_incoming_heal"):
			final_amount = source.modify_incoming_heal(final_amount, healer, self)
	final_amount = clampf(final_amount, 0.0, get_max_health() - health)
	if final_amount <= 0.0:
		return 0.0
	health += final_amount
	health_changed.emit(health, get_max_health())
	healed.emit(self, final_amount, healer)
	return final_amount


## Помогает ли other этому юниту как союзник (другой юнит той же команды).
func is_ally_helper(other: Unit) -> bool:
	return other != null and is_instance_valid(other) and other != self and other.team == team


## Союзник лечит или усиливает юнита — эффекты на нём могут отреагировать
## (метод on_ally_help(unit, ally) у эффекта; так работает «Унизить» у Authority).
func notify_ally_help(ally: Unit) -> void:
	for modifier in modifiers.duplicate():
		if modifier.has_method("on_ally_help"):
			modifier.on_ally_help(self, ally)


func restore_mana(amount: float) -> void:
	if is_dead or amount <= 0.0:
		return
	mana = minf(mana + amount, get_max_mana())
	mana_changed.emit(mana, get_max_mana())


## Тратит ману, если её хватает. Возвращает true при успехе.
func spend_mana(amount: float) -> bool:
	if mana < amount:
		return false
	mana -= amount
	mana_changed.emit(mana, get_max_mana())
	return true


func get_health_fraction() -> float:
	return health / get_max_health()


func get_mana_fraction() -> float:
	var max_mana := get_max_mana()
	return mana / max_mana if max_mana > 0.0 else 0.0


# --- Смерть -------------------------------------------------------------------

func die(killer: Unit) -> void:
	if is_dead:
		return
	is_dead = true
	health = 0.0
	_clear_modifiers()
	_on_death(killer)
	died.emit(self, killer)


## Переопределяется наследниками: крип исчезает, герой ждёт возрождения и т.д.
func _on_death(_killer: Unit) -> void:
	pass


## Возвращает юнита к жизни с полным здоровьем и маной (для героев).
func revive() -> void:
	is_dead = false
	last_attacker = null
	health = get_max_health()
	mana = get_max_mana()
	health_changed.emit(health, get_max_health())
	mana_changed.emit(mana, get_max_mana())


# --- Эффекты -------------------------------------------------------------------

func add_modifier(modifier) -> void:
	if is_dead:
		return
	# Иммунитет: негативные эффекты не цепляются.
	if modifier.get("is_debuff") == true and is_debuff_immune():
		return
	modifiers.append(modifier)
	invalidate_stats()
	if modifier.has_method("on_applied"):
		modifier.on_applied(self)


func remove_modifier(modifier) -> void:
	if not modifiers.has(modifier):
		return
	modifiers.erase(modifier)
	invalidate_stats()
	if modifier.has_method("on_removed"):
		modifier.on_removed(self)


## Развеивание: снимает положительные (buffs) и/или негативные (debuffs) эффекты.
## Постоянные эффекты (пассивки, ауры) и помеченные purgeable = false не трогает.
## Возвращает, сколько эффектов снято.
func purge(buffs: bool, debuffs: bool) -> int:
	var removed := 0
	for modifier in modifiers.duplicate():
		if not modifier is Modifier or modifier.is_permanent() or modifier.get("purgeable") == false:
			continue
		if (debuffs if modifier.is_debuff else buffs):
			remove_modifier(modifier)
			removed += 1
	return removed


func _tick_modifiers(delta: float) -> void:
	for modifier in modifiers.duplicate():
		modifier.tick(delta)
		if modifier.is_expired():
			remove_modifier(modifier)


func _clear_modifiers() -> void:
	for modifier in modifiers.duplicate():
		remove_modifier(modifier)


# --- Внутреннее ---------------------------------------------------------------

## Если максимум здоровья/маны изменился (предмет, бафф), сохраняем текущий процент.
func _sync_max_values() -> void:
	var max_health := get_max_health()
	if not is_equal_approx(max_health, _last_max_health):
		if _last_max_health > 0.0:
			health = clampf(health / _last_max_health * max_health, 1.0, max_health)
		else:
			health = max_health
		_last_max_health = max_health
		health_changed.emit(health, max_health)
	var max_mana := get_max_mana()
	if not is_equal_approx(max_mana, _last_max_mana):
		mana = mana / _last_max_mana * max_mana if _last_max_mana > 0.0 else 0.0
		_last_max_mana = max_mana
		mana_changed.emit(mana, max_mana)


func _regenerate(delta: float) -> void:
	var max_health := get_max_health()
	if health < max_health:
		health = minf(health + get_health_regen() * delta, max_health)
	var max_mana := get_max_mana()
	if mana < max_mana:
		mana = minf(mana + get_mana_regen() * delta, max_mana)
