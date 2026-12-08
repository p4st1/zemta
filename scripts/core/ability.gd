class_name Ability
extends RefCounted
## Основа способности героя.
##
## Конкретная способность наследуется и:
##   • в _init() задаёт имя, тип цели, ману/перезарядку/дальность по уровням
##     и свои числа (values), например values["damage"] = [75, 150, 225, 300];
##   • переопределяет _on_cast(unit, point) — что происходит при применении;
##   • пассивные — переопределяют хуки modify_attack_damage / on_attack_landed / tick.
##
## Применение идёт по шагам (как у атаки):
##   подойти на дальность → развернуться → замах (cast_point) → эффект.
## Если в процессе дать другой приказ, применение отменяется без траты маны.

signal cast(ability: Ability)

enum TargetType {
	NO_TARGET, # сразу вокруг себя (рёв, бафф)
	UNIT,      # в выбранного юнита (молния)
	POINT,     # в точку на земле (огненный круг)
	PASSIVE,   # работает сама (шанс оглушить при ударе)
}
enum TargetTeam { ENEMY, ALLY, ANY }
enum CastError { OK, NOT_LEARNED, PASSIVE, COOLDOWN, NO_MANA, SILENCED, BAD_TARGET, UNAVAILABLE }

const NORMAL_MAX_LEVEL := 4
const ULTIMATE_MAX_LEVEL := 3
## На каких уровнях героя открываются уровни ульты.
const ULTIMATE_LEVELS := [6, 12, 18]
## Насколько точно надо развернуться к цели перед замахом (рад).
const FACING_TOLERANCE := 0.35

## Способность, чей код выполняется прямо сейчас (каст, тик, попадание атаки).
## Эффекты (Modifier), созданные в это время, берут её значок для панели эффектов.
static var current: Ability = null

var id: StringName = &"ability"
var display_name := "Способность"
## Описание с подстановками вида {damage} — берутся из values для текущего уровня.
var description := ""
var icon_color := Color(0.6, 0.6, 0.6)
## Картинка-иконка. Если нет — рисуется цветной значок по icon_color.
var icon: Texture2D = null

var target_type: TargetType = TargetType.UNIT
var target_team: TargetTeam = TargetTeam.ENEMY
## Можно ли целиться в здания.
var can_target_buildings := false
var is_ultimate := false
var max_level := NORMAL_MAX_LEVEL

## Значения по уровням (индекс = уровень - 1). Массив из одного числа — для всех уровней.
var mana_costs: Array = [0.0]
var cooldowns: Array = [0.0]
var cast_ranges: Array = [6.0]
## Радиус области (для подсказки-круга при наведении).
var aoe_radius := 0.0
## Время замаха (сек).
var cast_point := 0.3
var values := {}

var owner: Hero = null
var level := 0
var cooldown_left := 0.0

# Состояние текущего применения.
var _target_unit: Unit = null
var _target_point := Vector3.ZERO
var _windup_left := -1.0


# --- Уровни ---------------------------------------------------------------------

func is_learned() -> bool:
	return level > 0


## Можно ли вложить очко навыка при данном уровне героя.
func can_level_up(hero_level: int) -> bool:
	if level >= max_level:
		return false
	if is_ultimate:
		return hero_level >= ULTIMATE_LEVELS[level]
	# Обычные: 1-й уровень сразу, дальше — не чаще, чем на каждом втором уровне героя.
	return hero_level >= level * 2 + 1


func level_up() -> void:
	level = mini(level + 1, max_level)
	_on_level_changed()
	# Пассивки — источники бонусов (Водяной танец): числа поменялись.
	if owner != null and is_instance_valid(owner):
		owner.invalidate_stats()


## Значение по текущему уровню (или по уровню for_level, если указан).
func get_value(key: String, for_level := -1) -> float:
	return _pick(values.get(key, [0.0]), for_level)


func get_mana_cost(for_level := -1) -> float:
	return _pick(mana_costs, for_level)


func get_cooldown(for_level := -1) -> float:
	return _pick(cooldowns, for_level)


func get_cast_range(for_level := -1) -> float:
	return _pick(cast_ranges, for_level)


func _pick(list: Array, for_level: int) -> float:
	if list.is_empty():
		return 0.0
	var lvl := level if for_level < 0 else for_level
	return float(list[clampi(lvl - 1, 0, list.size() - 1)])


# --- Готовность ------------------------------------------------------------------

func is_passive() -> bool:
	return target_type == TargetType.PASSIVE


func is_on_cooldown() -> bool:
	return cooldown_left > 0.0


## Заряды (как у рывка Колибри): сколько сейчас. -1 — способность без зарядов.
func get_charges() -> int:
	return -1


## Насколько готов следующий заряд (0..1).
func get_charge_progress() -> float:
	return 1.0


func get_cooldown_fraction() -> float:
	var total := get_cooldown()
	return clampf(cooldown_left / total, 0.0, 1.0) if total > 0.0 else 0.0


func check_cast() -> CastError:
	if not is_learned():
		return CastError.NOT_LEARNED
	if is_passive():
		return CastError.PASSIVE
	if is_on_cooldown():
		return CastError.COOLDOWN
	if owner == null or not owner.can_cast():
		return CastError.SILENCED
	if owner.mana < get_mana_cost():
		return CastError.NO_MANA
	if not _unavailable_reason().is_empty():
		return CastError.UNAVAILABLE
	return CastError.OK


## Своя причина, почему сейчас нельзя применить (например, «Нет свободных щупалец»).
## Пустая строка — можно. Переопределяется в способностях.
func _unavailable_reason() -> String:
	return ""


## Текст ошибки с учётом своей причины способности.
func get_error_text(error: CastError) -> String:
	if error == CastError.UNAVAILABLE:
		return _unavailable_reason()
	return error_text(error)


func can_cast() -> bool:
	return check_cast() == CastError.OK


## Подходит ли юнит как цель этой способности.
func is_valid_target(unit: Unit) -> bool:
	if not Unit.is_valid_target(unit):
		return false
	if unit.kind == Unit.Kind.BUILDING and not can_target_buildings:
		return false
	match target_team:
		TargetTeam.ENEMY:
			return owner.is_enemy_of(unit)
		TargetTeam.ALLY:
			return not owner.is_enemy_of(unit)
	return true


static func error_text(error: CastError) -> String:
	match error:
		CastError.NOT_LEARNED:
			return "Способность не изучена"
		CastError.COOLDOWN:
			return "Способность перезаряжается"
		CastError.NO_MANA:
			return "Недостаточно маны"
		CastError.SILENCED:
			return "Нельзя применять способности"
		CastError.BAD_TARGET:
			return "Неверная цель"
	return ""


# --- Применение (вызывает герой) ---------------------------------------------------------

func begin_cast(target_unit: Unit, target_point: Vector3) -> void:
	_target_unit = target_unit
	_target_point = target_point
	_windup_left = -1.0


## Шаг применения. Возвращает true, пока применение продолжается.
func update_cast(delta: float) -> bool:
	if not can_cast():
		return false
	var point := _target_point
	if target_type == TargetType.UNIT:
		if not is_valid_target(_target_unit):
			return false
		point = _target_unit.global_position

	if target_type != TargetType.NO_TARGET:
		if not _in_cast_range(point):
			_windup_left = -1.0
			owner._move_to(point)
			return true
		if owner._face_towards(point) > FACING_TOLERANCE:
			return true

	if _windup_left < 0.0:
		_windup_left = cast_point
	_windup_left -= delta
	if _windup_left > 0.0:
		return true

	_execute(point)
	return false


func _in_cast_range(point: Vector3) -> bool:
	var max_range := get_cast_range()
	if target_type == TargetType.UNIT:
		return owner.edge_distance_to(_target_unit) <= max_range
	return owner.flat_distance_to(point) <= max_range


func _execute(point: Vector3) -> void:
	owner.spend_mana(get_mana_cost())
	cooldown_left = get_cooldown()
	_windup_left = -1.0
	var target_unit := _target_unit if target_type == TargetType.UNIT else null
	# Способность на союзника — это «помощь»: эффекты на нём могут отреагировать.
	if target_unit != null and target_unit.is_ally_helper(owner):
		target_unit.notify_ally_help(owner)
	if target_unit != null and not Unit.is_valid_target(target_unit):
		cast.emit(self)
		return
	run_as_current(_on_cast.bind(target_unit, point))
	cast.emit(self)


## Отсчёт перезарядки и пассивные эффекты (вызывает герой каждый физический кадр).
func tick(delta: float) -> void:
	if cooldown_left > 0.0:
		cooldown_left = maxf(0.0, cooldown_left - delta)
	if is_learned():
		run_as_current(_on_tick.bind(delta))


## Выполнить код от имени этой способности (см. current) и вернуть его результат.
func run_as_current(callable: Callable) -> Variant:
	var previous := current
	current = self
	var result: Variant = callable.call()
	current = previous
	return result


## Значок для интерфейса (у предметов — картинка из папки значков).
func get_icon() -> Texture2D:
	return icon


# --- Переопределяется в конкретных способностях ------------------------------------------

## Эффект способности. unit — цель (для UNIT), point — точка (для POINT/UNIT).
func _on_cast(_unit: Unit, _point: Vector3) -> void:
	pass


func _on_level_changed() -> void:
	pass


func _on_tick(_delta: float) -> void:
	pass


## Пассивки: изменить урон атаки героя (криты и т.п.).
func modify_attack_damage(_target: Unit, damage: float) -> float:
	return damage


## Пассивки с критом: был ли крит в последнем modify_attack_damage. Сбрасывает флаг.
func consume_crit() -> bool:
	return false


## Пассивки: что-то сделать, когда атака героя попала (оглушение, замедление...).
func on_attack_landed(_target: Unit, _damage: float) -> void:
	pass


# --- Помощники для способностей ----------------------------------------------------------

## Враги (по отношению к герою) в радиусе от точки, без зданий.
func find_enemies_in_radius(center: Vector3, radius: float, include_buildings := false) -> Array[Unit]:
	var result: Array[Unit] = []
	for node in owner.get_tree().get_nodes_in_group("units"):
		var unit := node as Unit
		if unit == null or not owner.is_enemy_of(unit) or not Unit.is_valid_target(unit):
			continue
		if unit.kind == Unit.Kind.BUILDING and not include_buildings:
			continue
		var distance := Vector2(unit.global_position.x - center.x, unit.global_position.z - center.z).length()
		if distance - unit.collision_radius <= radius:
			result.append(unit)
	return result


func deal_damage(target: Unit, amount: float, type: Unit.DamageType = Unit.DamageType.MAGICAL) -> float:
	return target.take_damage(amount, owner, type)


# --- Описание --------------------------------------------------------------------------

## Текст подсказки: числа подставляются для текущего уровня (или 1-го, если не изучена).
func get_description(for_level := -1) -> String:
	var lvl := for_level if for_level > 0 else maxi(level, 1)
	var text := description
	for key in values:
		text = text.replace("{%s}" % key, _format_number(get_value(key, lvl)))
	return text


## Все уровни через «/», например «75 / 150 / 225 / 300».
func get_value_levels(key: String) -> String:
	var parts: PackedStringArray = []
	for lvl in range(1, max_level + 1):
		parts.append(_format_number(get_value(key, lvl)))
	return " / ".join(parts)


static func _format_number(value: float) -> String:
	if is_equal_approx(value, roundf(value)):
		return str(int(roundf(value)))
	return str(snappedf(value, 0.01))
