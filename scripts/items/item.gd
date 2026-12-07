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
## Бонусы не складываются: из нескольких одинаковых предметов работает один (сапоги).
var is_unique := false


func _init() -> void:
	level = 1
	max_level = 1
	target_type = TargetType.NO_TARGET
	cast_point = 0.0
	mana_costs = [0.0]
	cooldowns = [0.0]


## Все предметы магазина, по порядку показа.
static func catalog() -> Array[Item]:
	return [HealingSalve.new(), ManaTea.new(), TeleportScroll.new(), Boots.new(), Cleaver.new(), ChainMail.new(), VitalityAmulet.new()]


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


# =====================================================================================
# Предметы на характеристики: работают сами, пока лежат в инвентаре
# =====================================================================================

## Предмет с постоянной прибавкой к одной характеристике. Применять не нужно.
class StatItem extends Item:
	func _init() -> void:
		super()
		target_type = TargetType.PASSIVE

	## Прибавка stat на amount; в описании — «{key}».
	func _set_bonus(stat: int, key: String, amount: float) -> void:
		flat_bonuses[stat] = amount
		values[key] = [amount]


## Сапоги: +скорость передвижения. Две пары не складываются.
class Boots extends StatItem:
	## Скорость в единицах мира; на экране — в сотых (0.45 → «+45»).
	const SPEED := 0.45

	func _init() -> void:
		super()
		id = &"boots"
		display_name = "Сапоги"
		icon_color = Color(0.55, 0.35, 0.2)
		price = 500
		is_unique = true
		flat_bonuses[Unit.Stat.MOVE_SPEED] = SPEED
		values["speed"] = [SPEED * 100.0]
		description = "+{speed} к скорости передвижения. Вторая пара не прибавляет."

	func draw_icon(canvas: CanvasItem, rect: Rect2) -> void:
		canvas.draw_rect(rect, Color(0.18, 0.14, 0.10))
		var c := rect.get_center()
		var s := rect.size.x / 44.0
		var leather := Color(0.55, 0.33, 0.18)
		# Голенище, носок, подошва и шнуровка.
		canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(-9, -16) * s, c + Vector2(3, -16) * s,
			c + Vector2(4, 4) * s, c + Vector2(15, 7) * s, c + Vector2(16, 13) * s, c + Vector2(-10, 13) * s]), leather)
		canvas.draw_rect(Rect2(c + Vector2(-11, 12) * s, Vector2(28, 4) * s), Color(0.25, 0.16, 0.10))
		canvas.draw_rect(Rect2(c + Vector2(-10, -17) * s, Vector2(14, 4) * s), Color(0.7, 0.5, 0.3))
		for k in 3:
			var y := (-9.0 + k * 5.0) * s
			canvas.draw_line(c + Vector2(-5 * s, y), c + Vector2(1 * s, y + 2 * s), Color(0.9, 0.85, 0.7), 1.2 * s)
		# Крылышко у пятки — знак скорости.
		canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(-9, -6) * s, c + Vector2(-19, -11) * s,
			c + Vector2(-16, -5) * s, c + Vector2(-19, -2) * s, c + Vector2(-9, 0) * s]), Color(0.95, 0.95, 0.9))


## Тесак: +урон.
class Cleaver extends StatItem:
	func _init() -> void:
		super()
		id = &"cleaver"
		display_name = "Тесак"
		icon_color = Color(0.75, 0.75, 0.8)
		price = 500
		_set_bonus(Unit.Stat.DAMAGE, "damage", 15.0)
		description = "+{damage} к урону от атаки."

	func draw_icon(canvas: CanvasItem, rect: Rect2) -> void:
		canvas.draw_rect(rect, Color(0.24, 0.12, 0.10))
		var c := rect.get_center()
		var s := rect.size.x / 44.0
		# Широкое лезвие наискосок и деревянная рукоять.
		var blade := PackedVector2Array([c + Vector2(-14, 2) * s, c + Vector2(4, -16) * s,
			c + Vector2(13, -7) * s, c + Vector2(-5, 11) * s])
		canvas.draw_colored_polygon(blade, Color(0.82, 0.84, 0.88))
		canvas.draw_line(c + Vector2(4, -16) * s, c + Vector2(13, -7) * s, Color(1, 1, 1), 1.5 * s)
		canvas.draw_line(c + Vector2(-3, 9) * s, c + Vector2(-13, 19) * s, Color(0.5, 0.3, 0.15), 5.0 * s)


## Кольчуга: +броня.
class ChainMail extends StatItem:
	func _init() -> void:
		super()
		id = &"chain_mail"
		display_name = "Кольчуга"
		icon_color = Color(0.55, 0.6, 0.65)
		price = 450
		_set_bonus(Unit.Stat.ARMOR, "armor", 5.0)
		description = "+{armor} к броне: меньше урона от атак."

	func draw_icon(canvas: CanvasItem, rect: Rect2) -> void:
		canvas.draw_rect(rect, Color(0.14, 0.16, 0.20))
		var c := rect.get_center()
		var s := rect.size.x / 44.0
		# Рубаха: туловище и рукава, сверху — сетка колечек.
		var shirt := PackedVector2Array([c + Vector2(-8, -14) * s, c + Vector2(8, -14) * s,
			c + Vector2(17, -6) * s, c + Vector2(12, 0) * s, c + Vector2(10, -3) * s,
			c + Vector2(10, 15) * s, c + Vector2(-10, 15) * s, c + Vector2(-10, -3) * s,
			c + Vector2(-12, 0) * s, c + Vector2(-17, -6) * s])
		canvas.draw_colored_polygon(shirt, Color(0.6, 0.64, 0.7))
		for row in 5:
			for col in 4:
				var p := c + Vector2(-6.0 + col * 4.0 + (2.0 if row % 2 == 1 else 0.0), -8.0 + row * 5.0) * s
				canvas.draw_arc(p, 1.8 * s, 0.0, TAU, 8, Color(0.32, 0.35, 0.4), 1.0 * s)


## Амулет здоровья: +максимум здоровья.
class VitalityAmulet extends StatItem:
	func _init() -> void:
		super()
		id = &"vitality_amulet"
		display_name = "Амулет здоровья"
		icon_color = Color(0.85, 0.25, 0.3)
		price = 500
		_set_bonus(Unit.Stat.MAX_HEALTH, "health", 250.0)
		description = "+{health} к максимуму здоровья."

	func draw_icon(canvas: CanvasItem, rect: Rect2) -> void:
		canvas.draw_rect(rect, Color(0.22, 0.08, 0.10))
		var c := rect.get_center()
		var s := rect.size.x / 44.0
		# Шнурок и красный камень в золотой оправе.
		canvas.draw_arc(c + Vector2(0, -6) * s, 13.0 * s, PI * 1.05, PI * 1.95, 16, Color(0.55, 0.4, 0.25), 1.5 * s)
		canvas.draw_circle(c + Vector2(0, 5) * s, 10.0 * s, Color(0.95, 0.75, 0.3))
		canvas.draw_circle(c + Vector2(0, 5) * s, 7.0 * s, Color(0.85, 0.15, 0.2))
		canvas.draw_circle(c + Vector2(-2.5, 2.5) * s, 2.0 * s, Color(1.0, 0.7, 0.7))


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
