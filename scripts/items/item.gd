class_name Item
extends Ability
## Предмет героя. Лежит в одном из слотов инвентаря (Hero.items).
##
## Предмет — это «способность без уровней»: перезарядка, цель и применение работают так же,
## как у способностей (Hero.order_use_item). Плюс у предмета есть цена, а у расходников —
## заряды: каждая покупка добавляет заряд, каждое применение тратит один; на нуле предмет
## пропадает из инвентаря.
##
## Предмет — ещё и «источник бонусов» для героя (как эффект): плоские и процентные
## прибавки к характеристикам, пока он лежит в инвентаре.
##
## Что продаётся в магазине — Item.catalog().

## Сколько золота стоит (за один заряд у расходников).
var price := 0
## Расходник: тратится при применении, покупки складываются в заряды.
var is_consumable := false
var charges := 0
var max_charges := 1
var flat_bonuses := {}     # Unit.Stat -> float
var percent_bonuses := {}  # Unit.Stat -> float


func _init() -> void:
	level = 1
	max_level = 1
	target_type = TargetType.NO_TARGET
	cast_point = 0.0
	mana_costs = [0.0]
	cooldowns = [0.0]


## Все предметы магазина, по порядку показа.
static func catalog() -> Array[Item]:
	return [HealingSalve.new(), ManaTea.new()]


## Новый предмет по id (или null).
static func create(item_id: StringName) -> Item:
	for item in catalog():
		if item.id == item_id:
			return item
	return null


## Тратит один заряд расходника; последний — предмет пропадает из инвентаря.
func use_charge() -> void:
	if not is_consumable:
		return
	charges -= 1
	if charges <= 0 and owner != null:
		owner.remove_item(self)


# --- Источник бонусов (как Modifier) ---------------------------------------------------

func get_bonus(stat: int) -> float:
	return flat_bonuses.get(stat, 0.0)


func get_percent(stat: int) -> float:
	return percent_bonuses.get(stat, 0.0)


func has_state(_state: int) -> bool:
	return false


# --- Значок -----------------------------------------------------------------------------

## Рисует значок предмета в прямоугольнике (картинок пока нет — рисуем фигурами).
func draw_icon(canvas: CanvasItem, rect: Rect2) -> void:
	canvas.draw_rect(rect, icon_color.darkened(0.6))


# =====================================================================================
# Расходники
# =====================================================================================

## Лечебная мазь: здоровье понемногу за несколько секунд. Урон от вражеского героя
## или башни сбивает лечение.
class HealingSalve extends Item:
	func _init() -> void:
		super()
		id = &"healing_salve"
		display_name = "Лечебная мазь"
		icon_color = Color(0.35, 0.8, 0.35)
		price = 110
		is_consumable = true
		max_charges = 10
		values = {
			"heal": [400.0],
			"duration": [10.0],
		}
		description = "Восстанавливает {heal} здоровья за {duration} сек. " \
			+ "Урон от вражеского героя или башни прерывает лечение."

	func _on_cast(_unit: Unit, _point: Vector3) -> void:
		var duration := get_value("duration")
		RegenModifier.new(&"healing_salve", owner, duration).named(display_name) \
			.with_periodic_heal(get_value("heal") / duration * RegenModifier.INTERVAL, RegenModifier.INTERVAL) \
			.apply_to(owner)
		var modifier := Modifier.find_on(owner, &"healing_salve")
		if modifier != null:
			modifier.icon_color = icon_color
		use_charge()

	func draw_icon(canvas: CanvasItem, rect: Rect2) -> void:
		canvas.draw_rect(rect, Color(0.12, 0.22, 0.14))
		var c := rect.get_center()
		var s := rect.size.x / 44.0
		# Баночка с крышкой и красным крестом.
		canvas.draw_rect(Rect2(c + Vector2(-12, -8) * s, Vector2(24, 22) * s), Color(0.85, 0.88, 0.8))
		canvas.draw_rect(Rect2(c + Vector2(-14, -14) * s, Vector2(28, 7) * s), Color(0.3, 0.65, 0.3))
		canvas.draw_rect(Rect2(c + Vector2(-2.5, -4) * s, Vector2(5, 14) * s), Color(0.85, 0.2, 0.2))
		canvas.draw_rect(Rect2(c + Vector2(-7, 0.5) * s, Vector2(14, 5) * s), Color(0.85, 0.2, 0.2))


## Травяной чай: мана понемногу за несколько секунд. Урон от вражеского героя
## или башни сбивает восстановление.
class ManaTea extends Item:
	func _init() -> void:
		super()
		id = &"mana_tea"
		display_name = "Травяной чай"
		icon_color = Color(0.3, 0.55, 0.95)
		price = 60
		is_consumable = true
		max_charges = 10
		values = {
			"mana": [150.0],
			"duration": [20.0],
		}
		description = "Восстанавливает {mana} маны за {duration} сек. " \
			+ "Урон от вражеского героя или башни прерывает восстановление."

	func _on_cast(_unit: Unit, _point: Vector3) -> void:
		var duration := get_value("duration")
		RegenModifier.new(&"mana_tea", owner, duration).named(display_name) \
			.with_periodic_mana(get_value("mana") / duration * RegenModifier.INTERVAL, RegenModifier.INTERVAL) \
			.apply_to(owner)
		var modifier := Modifier.find_on(owner, &"mana_tea")
		if modifier != null:
			modifier.icon_color = icon_color
		use_charge()

	func draw_icon(canvas: CanvasItem, rect: Rect2) -> void:
		canvas.draw_rect(rect, Color(0.1, 0.14, 0.26))
		var c := rect.get_center()
		var s := rect.size.x / 44.0
		# Кружка с синим чаем и паром.
		canvas.draw_rect(Rect2(c + Vector2(-11, -6) * s, Vector2(20, 18) * s), Color(0.82, 0.82, 0.86))
		canvas.draw_rect(Rect2(c + Vector2(-9, -4) * s, Vector2(16, 5) * s), Color(0.3, 0.55, 0.95))
		canvas.draw_arc(c + Vector2(11, 3) * s, 5.0 * s, -PI * 0.5, PI * 0.5, 10, Color(0.82, 0.82, 0.86), 2.5 * s)
		for k in 2:
			var x := (-5.0 + k * 7.0) * s
			canvas.draw_polyline(PackedVector2Array([c + Vector2(x, -9 * s), c + Vector2(x + 3 * s, -13 * s),
				c + Vector2(x, -17 * s)]), Color(0.85, 0.9, 1.0, 0.8), 1.5 * s)


## Восстановление от расходника: сбивается уроном от вражеского героя или башни.
class RegenModifier extends Modifier:
	const INTERVAL := 0.5

	func on_applied(unit: Unit) -> void:
		super(unit)
		if not unit.damaged.is_connected(_on_damaged):
			unit.damaged.connect(_on_damaged)

	func on_removed(unit: Unit) -> void:
		super(unit)
		if unit.damaged.is_connected(_on_damaged):
			unit.damaged.disconnect(_on_damaged)

	func _on_damaged(unit: Unit, amount: float, attacker: Unit, _damage_type: int) -> void:
		if amount <= 0.0 or attacker == null or not is_instance_valid(attacker):
			return
		if attacker.is_enemy_of(unit) and (attacker is Hero or attacker.kind == Unit.Kind.BUILDING):
			expire()
