class_name Modifier
extends RefCounted
## Временный (или постоянный) эффект на юните: оглушение, замедление, бафф,
## горение, аура и т.п.
##
## Эффект — «источник бонусов» для Unit: отдаёт плоские и процентные бонусы
## к характеристикам и состояния (оглушён, немой...). Может периодически
## наносить урон, лечить или восстанавливать ману.
##
## Создание — цепочкой:
##   Modifier.new(&"stone_skin", caster, 5.0).with_bonus(Unit.Stat.ARMOR, 8).apply_to(target)
## Или готовыми фабриками:
##   Modifier.stun(caster, 1.5).apply_to(target)
##
## Картинка эффекта — через with_fx: она появляется, когда эффект наложен, и гаснет,
## когда снят (по времени, развеиванием, смертью):
##   Modifier.new(&"shame", caster, 6.0).with_fx(MyHero.shame_fx).apply_to(target)

enum Stacking {
	REFRESH,     # повторное наложение от того же источника обновляет длительность
	INDEPENDENT, # каждый экземпляр живёт сам по себе и складывается
}

## Идентификатор вида эффекта (по нему ищутся дубликаты при наложении).
var id: StringName
var display_name := ""
var is_debuff := false
## Цвет значка в интерфейсе.
var icon_color := Color.WHITE
## Картинка для значка баффа. Если нет — цветной квадрат по icon_color.
var icon: Texture2D = null
## Способность (или предмет), создавшая эффект: её значок показывается на панели эффектов.
## Ставится сама, если эффект создан во время работы способности (Ability.current).
var ability: Ability = null
var stacking: Stacking = Stacking.REFRESH

## Полная длительность; меньше нуля — бессрочный эффект.
var duration := -1.0
var remaining := -1.0

## Кто наложил эффект (может уже не существовать).
var source: Unit = null
## На ком висит эффект.
var target: Unit = null

var flat_bonuses := {}     # Unit.Stat -> float
var percent_bonuses := {}  # Unit.Stat -> float (0.2 = +20%)
var states: Array[int] = []  # Unit.State

## Периодические эффекты.
var tick_interval := 1.0
var damage_per_tick := 0.0
var damage_type: Unit.DamageType = Unit.DamageType.MAGICAL
var heal_per_tick := 0.0
var mana_per_tick := 0.0

## Картинка эффекта, пока он висит (см. with_fx).
var fx: Fx = null
var _fx_factory: Callable = Callable()

var _tick_timer := 0.0
var _expired := false


func _init(p_id: StringName = &"modifier", p_source: Unit = null, p_duration := -1.0) -> void:
	id = p_id
	display_name = String(p_id)
	source = p_source
	duration = p_duration
	remaining = p_duration
	_take_ability()


# --- Построение (цепочкой) -----------------------------------------------------

func named(p_name: String) -> Modifier:
	display_name = p_name
	return self


func as_debuff(color := Color(0.9, 0.3, 0.3)) -> Modifier:
	is_debuff = true
	icon_color = color
	return self


func with_bonus(stat: Unit.Stat, value: float) -> Modifier:
	flat_bonuses[stat] = flat_bonuses.get(stat, 0.0) + value
	return self


func with_percent(stat: Unit.Stat, value: float) -> Modifier:
	percent_bonuses[stat] = percent_bonuses.get(stat, 0.0) + value
	return self


func with_state(state: Unit.State) -> Modifier:
	if not states.has(state):
		states.append(state)
	return self


func with_periodic_damage(amount: float, interval := 1.0, type: Unit.DamageType = Unit.DamageType.MAGICAL) -> Modifier:
	damage_per_tick = amount
	tick_interval = interval
	damage_type = type
	return self


func with_periodic_heal(amount: float, interval := 1.0) -> Modifier:
	heal_per_tick = amount
	tick_interval = interval
	return self


func with_periodic_mana(amount: float, interval := 1.0) -> Modifier:
	mana_per_tick = amount
	tick_interval = interval
	return self


## Картинка на время действия: factory(unit: Unit) -> Fx вызывается при наложении
## (обычно строит Fx.attach(unit) или берёт StatusFx), при снятии эффект гаснет через stop().
func with_fx(factory: Callable) -> Modifier:
	_fx_factory = factory
	return self


func independent() -> Modifier:
	stacking = Stacking.INDEPENDENT
	return self


# --- Готовые эффекты -------------------------------------------------------------

static func stun(p_source: Unit, p_duration: float) -> Modifier:
	return Modifier.new(&"stun", p_source, p_duration).named("Оглушение") \
		.as_debuff(Color(1.0, 0.85, 0.2)).with_state(Unit.State.STUNNED).with_fx(StatusFx.stun)


static func silence(p_source: Unit, p_duration: float) -> Modifier:
	return Modifier.new(&"silence", p_source, p_duration).named("Немота") \
		.as_debuff(Color(0.6, 0.4, 1.0)).with_state(Unit.State.SILENCED) \
		.with_fx(StatusFx.silence)


static func root(p_source: Unit, p_duration: float) -> Modifier:
	return Modifier.new(&"root", p_source, p_duration).named("Обездвиживание") \
		.as_debuff(Color(0.4, 0.8, 0.3)).with_state(Unit.State.ROOTED) \
		.with_fx(StatusFx.root)


static func disarm(p_source: Unit, p_duration: float) -> Modifier:
	return Modifier.new(&"disarm", p_source, p_duration).named("Обезоруживание") \
		.as_debuff(Color(0.8, 0.5, 0.3)).with_state(Unit.State.DISARMED) \
		.with_fx(StatusFx.disarm)


## move_percent: 0.3 = замедление бега на 30%; attack_speed: на сколько снизить скорость атаки.
static func slow(p_source: Unit, p_duration: float, move_percent: float, attack_speed := 0.0) -> Modifier:
	var modifier := Modifier.new(&"slow", p_source, p_duration).named("Замедление") \
		.as_debuff(Color(0.4, 0.7, 1.0)).with_percent(Unit.Stat.MOVE_SPEED, -move_percent) \
		.with_fx(StatusFx.slow)
	if attack_speed > 0.0:
		modifier.with_bonus(Unit.Stat.ATTACK_SPEED, -attack_speed)
	return modifier


static func damage_over_time(p_id: StringName, p_source: Unit, p_duration: float, dps: float,
		type: Unit.DamageType = Unit.DamageType.MAGICAL) -> Modifier:
	return Modifier.new(p_id, p_source, p_duration).as_debuff(Color(1.0, 0.5, 0.2)) \
		.with_periodic_damage(dps * 0.5, 0.5, type)


static func invulnerable(p_source: Unit, p_duration := -1.0) -> Modifier:
	return Modifier.new(&"invulnerable", p_source, p_duration).named("Неуязвимость") \
		.with_state(Unit.State.INVULNERABLE)


# --- Наложение ---------------------------------------------------------------------

## Накладывает эффект на юнита с учётом правил складывания.
## Возвращает эффект, который в итоге висит на юните (новый или обновлённый).
func apply_to(p_target: Unit) -> Modifier:
	if p_target == null or not is_instance_valid(p_target) or p_target.is_dead:
		return null
	_take_ability()
	if stacking == Stacking.REFRESH:
		var existing := find_on(p_target, id, source)
		if existing != null:
			existing.refresh(duration)
			return existing
	p_target.add_modifier(self)
	return self


## Ищет на юните эффект с данным id (и, если указан, от данного источника).
static func find_on(unit: Unit, p_id: StringName, p_source: Unit = null) -> Modifier:
	for modifier in unit.modifiers:
		if modifier is Modifier and modifier.id == p_id and (p_source == null or modifier.source == p_source):
			return modifier
	return null


## Обновляет длительность: остаётся большая из оставшейся и новой.
func refresh(new_duration: float) -> void:
	if new_duration < 0.0 or remaining < 0.0:
		duration = -1.0
		remaining = -1.0
		return
	if new_duration > remaining:
		duration = new_duration
		remaining = new_duration


## Досрочно снимает эффект (снимется в ближайшем тике юнита).
func expire() -> void:
	_expired = true


# --- Интерфейс источника бонусов (используется Unit) ------------------------------------

func get_bonus(stat: int) -> float:
	return flat_bonuses.get(stat, 0.0)


func get_percent(stat: int) -> float:
	return percent_bonuses.get(stat, 0.0)


func has_state(state: int) -> bool:
	return states.has(state)


func on_applied(unit: Unit) -> void:
	target = unit
	_tick_timer = 0.0
	if _fx_factory.is_valid() and fx == null:
		fx = _fx_factory.call(unit)


func on_removed(_unit: Unit) -> void:
	_expired = true
	if fx != null and is_instance_valid(fx):
		fx.stop()
	fx = null


func tick(delta: float) -> void:
	if _expired or target == null or not is_instance_valid(target) or target.is_dead:
		return
	if damage_per_tick > 0.0 or heal_per_tick > 0.0 or mana_per_tick > 0.0:
		_tick_timer += delta
		while _tick_timer >= tick_interval and not target.is_dead:
			_tick_timer -= tick_interval
			_apply_periodic()
	if remaining >= 0.0:
		remaining -= delta
		if remaining <= 0.0:
			_expired = true


func is_expired() -> bool:
	return _expired


## Запоминаем способность (или предмет), которая сейчас выполняется и создаёт этот эффект
## (Ability.current); своей картинки нет — берём её значок.
func _take_ability() -> void:
	if ability == null and Ability.current != null:
		ability = Ability.current
	if icon == null and ability != null:
		icon = ability.get_icon()


## Эффект от этой способности (для созданных вне её кода: снаряды, поединки и т.п.).
func from_ability(p_ability: Ability) -> Modifier:
	ability = p_ability
	_take_ability()
	return self


func is_permanent() -> bool:
	return duration < 0.0


## Доля оставшегося времени (1 → 0), для полоски на значке эффекта.
func get_time_fraction() -> float:
	if duration <= 0.0:
		return 1.0
	return clampf(remaining / duration, 0.0, 1.0)


func _apply_periodic() -> void:
	if damage_per_tick > 0.0:
		var attacker: Unit = source if source != null and is_instance_valid(source) else null
		target.take_damage(damage_per_tick, attacker, damage_type)
	if heal_per_tick > 0.0 and not target.is_dead:
		target.heal(heal_per_tick, source if source != null and is_instance_valid(source) else null)
	if mana_per_tick > 0.0 and not target.is_dead:
		target.restore_mana(mana_per_tick)
