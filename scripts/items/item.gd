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
	return [HealingSalve.new(), ManaTea.new(), TeleportScroll.new(), Boots.new(),
		Knife.new(), Glove.new(), AgilityKnife.new(), Cleaver.new(),
		ChainMail.new(), VitalityAmulet.new(), ForgedGauntlet.new(), Swordfish.new()]


## Новый предмет по id (или null).
static func create(item_id: StringName) -> Item:
	for item in catalog():
		if item.id == item_id:
			return item
	return null


## Сколько золота вернёт продажа count зарядов (у расходников; -1 — всех оставшихся):
## в матче — половина цены, full_refund — полная (стартовый закуп до матча, StrategyShop).
func get_sell_price(count := -1, full_refund := false) -> int:
	var units := (charges if count < 0 else count) if is_consumable else 1
	var total := price * maxi(units, 0)
	return total if full_refund else int(total * 0.5)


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

## Картинки предметов: assets/items/icons/<id>.png (загружаются один раз на id).
const ICON_DIR := "res://assets/items/icons/"
static var _icons := {}  # id -> Texture2D или null


func get_icon() -> Texture2D:
	if not _icons.has(id):
		var path := ICON_DIR + String(id) + ".png"
		_icons[id] = load(path) if ResourceLoader.exists(path) else null
	return _icons[id]


## Рисует значок предмета в прямоугольнике: картинку, а если её нет — плашку цвета.
func draw_icon(canvas: CanvasItem, rect: Rect2) -> void:
	var icon := get_icon()
	if icon != null:
		canvas.draw_texture_rect(icon, rect, false)
	else:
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
			.with_fx(ItemFx.salve).apply_to(owner)
		var modifier := Modifier.find_on(owner, &"healing_salve")
		if modifier != null:
			modifier.icon_color = icon_color
		use_charge()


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
			.with_fx(ItemFx.tea).apply_to(owner)
		var modifier := Modifier.find_on(owner, &"mana_tea")
		if modifier != null:
			modifier.icon_color = icon_color
		use_charge()


# =====================================================================================
# Предметы на характеристики: работают сами, пока лежат в инвентаре
# =====================================================================================

## Предмет с постоянными прибавками к характеристикам. Применять не нужно.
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


## Ножик: немного урона, дёшево.
class Knife extends StatItem:
	func _init() -> void:
		super()
		id = &"knife"
		display_name = "Ножик"
		icon_color = Color(0.6, 0.45, 0.3)
		price = 300
		_set_bonus(Unit.Stat.DAMAGE, "damage", 10.0)
		description = "+{damage} к урону от атаки."


## Нож ловкости: +ловкость.
class AgilityKnife extends StatItem:
	func _init() -> void:
		super()
		id = &"agility_knife"
		display_name = "Нож ловкости"
		icon_color = Color(0.3, 0.7, 0.35)
		price = 450
		_set_bonus(Unit.Stat.AGILITY, "agility", 10.0)
		description = "+{agility} к ловкости."


## Перчатка: +скорость атаки.
class Glove extends StatItem:
	func _init() -> void:
		super()
		id = &"glove"
		display_name = "Перчатка"
		icon_color = Color(0.6, 0.4, 0.22)
		price = 350
		_set_bonus(Unit.Stat.ATTACK_SPEED, "attack_speed", 10.0)
		description = "+{attack_speed} к скорости атаки."


## Кованая перчатка: +сила.
class ForgedGauntlet extends StatItem:
	func _init() -> void:
		super()
		id = &"forged_gauntlet"
		display_name = "Кованая перчатка"
		icon_color = Color(0.6, 0.25, 0.22)
		price = 1000
		_set_bonus(Unit.Stat.STRENGTH, "strength", 20.0)
		description = "+{strength} к силе."


## Рыба-меч: ловкость, скорость атаки и урон разом.
class Swordfish extends StatItem:
	func _init() -> void:
		super()
		id = &"swordfish"
		display_name = "Рыба-меч"
		icon_color = Color(0.25, 0.45, 0.9)
		price = 3200
		_set_bonus(Unit.Stat.AGILITY, "agility", 35.0)
		_set_bonus(Unit.Stat.ATTACK_SPEED, "attack_speed", 20.0)
		_set_bonus(Unit.Stat.DAMAGE, "damage", 30.0)
		description = "+{agility} к ловкости, +{attack_speed} к скорости атаки, +{damage} к урону."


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
			# Сбитое лечение гаснет сразу, а не плавно, как по времени.
			ItemFx.interrupt(fx)
			expire()
