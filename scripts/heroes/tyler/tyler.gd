class_name Tyler
extends Hero
## Тайно Дернул — ловкость, ближний бой. Инициация и взрывной урон.
##
##   Q  Брепси             — себе или союзному герою: мгновенно +40% от максимума здоровья
##   W  Нитроглицерин      — ставит в точку скрытый от врагов заряд (до 4/6/8/10 штук,
##                           лишний — убирает самый старый)
##   D  Подрыв             — доп. способность: взорвать все заряды разом (магический урон
##                           по области каждого); изучается вместе с W, своей клавишей
##   E  Мыло               — «липосакция» вражеского героя: +50% получаемого урона на 15 с;
##                           из добытого — кусок мыла: E превращается в бросок мыла
##                           (чистый урон по любому врагу), пока его не бросят
##   R  Бойцовский клуб    — дуэль с вражеским героем в мини-файтинге (FightClub):
##                           оба пропадают с карты, победитель возвращается, проигравший
##                           погибает
##
## Файлы героя: tyler.gd — характеристики и способности (логика);
## tyler_model.gd — модель и анимация (TylerModel); tyler_fx.gd — эффекты способностей (TylerFx).

const PORTRAIT := preload("res://assets/heroes/tyler/portrait.png")

const ICON_BREPSI := preload("res://assets/heroes/tyler/brepsi.png")
const ICON_NITROGLYCERIN := preload("res://assets/heroes/tyler/nitroglycerin.png")
const ICON_SOAP := preload("res://assets/heroes/tyler/soap.png")
const ICON_FIGHT_CLUB := preload("res://assets/heroes/tyler/fight_club.png")
const BREPSI_COLOR := Color(0.15, 0.35, 0.85)
const NITRO_COLOR := Color(0.85, 0.42, 0.12)
const SOAP_COLOR := Color(0.96, 0.78, 0.82)

var nitro: Nitroglycerin = null
var detonate: Detonate = null
var soap: Soap = null
## Модель и анимация (tyler_model.gd).
var model: TylerModel = null


func _init() -> void:
	super()
	unit_name = "Тайно Дернул"
	portrait = PORTRAIT
	primary_attribute = Attribute.AGILITY
	base_strength = 20.0
	base_agility = 23.0
	base_intelligence = 16.0
	strength_gain = 2.3
	agility_gain = 2.9
	intelligence_gain = 1.6
	base_damage_min = 25.0
	base_damage_max = 29.0
	base_armor = 2.0
	base_attack_range = 1.5
	base_attack_time = 1.7
	attack_point = 0.35
	base_move_speed = 3.1
	is_ranged = false

	model = TylerModel.new(self)
	add_ability(Brepsi.new())
	nitro = add_ability(Nitroglycerin.new()) as Nitroglycerin
	soap = add_ability(Soap.new()) as Soap
	add_ability(FightClubCall.new())
	# Пятая — подрыв зарядов (клавиша «Способность 5», по умолчанию D).
	detonate = add_ability(Detonate.new()) as Detonate


func _ready() -> void:
	super()
	attack_started.connect(func(_target: Unit) -> void: model.play_attack())
	ability_cast.connect(func(_ability: Ability) -> void: model.play_cast())
	respawned.connect(func(_hero: Hero) -> void: model.on_respawned())
	model.start()


func _process(delta: float) -> void:
	model.animate(delta)
	model.set_soap_visible(soap.has_soap)


# =====================================================================================
# Q — Брепси
# =====================================================================================

## Бутылка «Брепси» себе или союзному герою: мгновенно лечит долю от максимума здоровья.
class Brepsi extends Ability:
	func _init() -> void:
		id = &"brepsi"
		display_name = "Брепси"
		icon_color = BREPSI_COLOR
		icon = ICON_BREPSI
		target_type = TargetType.UNIT
		target_team = TargetTeam.ALLY
		cast_ranges = [6.0]
		cast_point = 0.2
		mana_costs = [80.0, 90.0, 100.0, 110.0]
		cooldowns = [40.0, 35.0, 30.0, 25.0]
		values = {
			"heal": [40.0],
		}
		description = "Вручает себе или союзному герою бутылку легендарного напитка: " \
			+ "мгновенно восстанавливает {heal}% от максимума здоровья.\n" \
			+ "Брепси — выбор поколения, которому нечего терять."

	## Только герои: крипы и курьеры Брепси не пьют.
	func is_valid_target(unit: Unit) -> bool:
		return super(unit) and unit is Hero

	func _on_cast(unit: Unit, _point: Vector3) -> void:
		unit.heal(unit.get_max_health() * get_value("heal") / 100.0, owner)
		TylerFx.show_bottle(unit)


# =====================================================================================
# W — Нитроглицерин, D — Подрыв
# =====================================================================================

## Ставит скрытый заряд в точку. Враги его не видят; лишний сверх максимума — самый
## старый — пропадает без взрыва.
class Nitroglycerin extends Ability:
	var charges: Array[NitroCharge] = []

	func _init() -> void:
		id = &"nitroglycerin"
		display_name = "Нитроглицерин"
		icon_color = NITRO_COLOR
		icon = ICON_NITROGLYCERIN
		target_type = TargetType.POINT
		cast_ranges = [6.0]
		cast_point = 0.3
		aoe_radius = NitroCharge.RADIUS
		mana_costs = [90.0, 110.0, 130.0, 150.0]
		cooldowns = [5.0]
		values = {
			"damage": [150.0, 225.0, 300.0, 375.0],
			"max_charges": [4.0, 6.0, 8.0, 10.0],
			"radius": [NitroCharge.RADIUS],
		}
		description = "Устанавливает в точке скрытый взрывной заряд (до {max_charges} штук). " \
			+ "«Подрыв» взрывает все заряды разом: каждый наносит {damage} магического урона " \
			+ "в радиусе {radius} м.\nВсё, чем ты владеешь, рано или поздно взорвётся."

	func _on_level_changed() -> void:
		var tyler := owner as Tyler
		if tyler != null and tyler.detonate != null:
			tyler.detonate.level = level

	func _on_cast(_unit: Unit, point: Vector3) -> void:
		_forget_gone()
		while charges.size() >= int(get_value("max_charges")):
			charges.pop_front().end()
		var charge := NitroCharge.new()
		charge.caster = owner
		charge.damage = get_value("damage")
		charge.place(owner.get_tree().current_scene, Vector3(point.x, 0.0, point.z))
		charges.append(charge)

	## Взорвать все заряды. Возвращает, сколько взорвалось.
	func detonate_all() -> int:
		_forget_gone()
		var count := charges.size()
		for charge in charges:
			charge.explode()
		charges.clear()
		return count

	func count_charges() -> int:
		_forget_gone()
		return charges.size()

	func _forget_gone() -> void:
		charges.assign(charges.filter(func(c: Object) -> bool:
			return is_instance_valid(c) and (c as NitroCharge).is_active()))


## Доп. способность: подрыв всех зарядов. Уровень — как у Нитроглицерина, отдельно не учится.
class Detonate extends Ability:
	func _init() -> void:
		id = &"detonate"
		display_name = "Подрыв"
		icon_color = Color(0.95, 0.25, 0.15)
		target_type = TargetType.NO_TARGET
		cast_point = 0.0
		mana_costs = [0.0]
		cooldowns = [0.0]
		description = "Взрывает все установленные заряды Нитроглицерина."

	func can_level_up(_hero_level: int) -> bool:
		return false

	## Число на значке — сколько зарядов стоит.
	func get_charges() -> int:
		var tyler := owner as Tyler
		return tyler.nitro.count_charges() if tyler != null and tyler.nitro.is_learned() else -1

	func _unavailable_reason() -> String:
		var tyler := owner as Tyler
		return "" if tyler != null and tyler.nitro.count_charges() > 0 else "Нет установленных зарядов"

	func _on_cast(_unit: Unit, _point: Vector3) -> void:
		(owner as Tyler).nitro.detonate_all()


## Заряд на земле: зона без времени жизни, взрывается по «Подрыву».
## Картинку (связку шашек с мигающим огоньком) видят только союзники Тайлера.
class NitroCharge extends AreaEffect:
	const RADIUS := 3.5
	const BLAST_COLOR := Color(1.0, 0.5, 0.12)

	var damage := 0.0

	func _init() -> void:
		radius = RADIUS
		with_fx(TylerFx.nitro)

	## Взрыв: урон врагам в радиусе, огненная вспышка; заряд исчезает.
	func explode() -> void:
		if not is_active():
			return
		var attacker := get_caster()
		if attacker != null:
			for unit in units_inside():
				unit.take_damage(damage, attacker, Unit.DamageType.MAGICAL)
		CombatFx.blast(get_parent(), global_position, BLAST_COLOR, RADIUS, attacker)
		end()

	## Шашки пропадают сразу: их место занимает вспышка (или заряд просто сняли).
	func _fx_fade_time(_expired: bool) -> float:
		return 0.0


# =====================================================================================
# E — Мыло
# =====================================================================================

## Два режима. Без мыла — «липосакция» вражеского героя (мана, перезарядка): +50%
## получаемого урона на 15 с, и в руке появляется мыло. С мылом — бросок в любого врага:
## чистый урон, без маны и не дожидаясь перезарядки (она идёт своим чередом).
class Soap extends Ability:
	const THROW_RANGE := 9.0
	const THROW_SPEED := 16.0

	var has_soap := false

	func _init() -> void:
		id = &"soap"
		icon_color = SOAP_COLOR
		icon = ICON_SOAP
		target_type = TargetType.UNIT
		target_team = TargetTeam.ENEMY
		cast_ranges = [4.0]
		cast_point = 0.3
		mana_costs = [100.0, 110.0, 120.0, 130.0]
		cooldowns = [40.0, 35.0, 30.0, 25.0]
		values = {
			"amplify": [50.0],
			"duration": [15.0],
			"damage": [200.0, 300.0, 400.0, 500.0],
		}
		_set_mode(false)

	func _set_mode(soap_ready: bool) -> void:
		has_soap = soap_ready
		if has_soap:
			display_name = "Бросить мыло"
			description = "Метнуть кусок мыла в любого врага: {damage} чистого урона."
		else:
			display_name = "Мыло"
			description = "Принудительная липосакция вражеского героя: получаемый им урон " \
				+ "растёт на {amplify}% на {duration} сек. Из добытого — кусок мыла: следующее " \
				+ "применение метает его в любого врага ({damage} чистого урона).\n" \
				+ "Человеческий жир — отличный материал для бизнеса."

	## Липосакция — только по героям; мыло — по любому врагу, кроме зданий.
	func is_valid_target(unit: Unit) -> bool:
		return super(unit) and (has_soap or unit is Hero)

	func is_on_cooldown() -> bool:
		return not has_soap and super()

	func get_mana_cost(for_level := -1) -> float:
		return 0.0 if has_soap else super(for_level)

	func get_cast_range(for_level := -1) -> float:
		return THROW_RANGE if has_soap else super(for_level)

	func _execute(point: Vector3) -> void:
		if not has_soap:
			super(point)
			return
		# Бросок: без маны и без новой перезарядки.
		_windup_left = -1.0
		_set_mode(false)
		var damage := get_value("damage")
		var hero := owner
		Projectile.launch(owner, _target_unit, THROW_SPEED, 0.0, Unit.DamageType.PURE,
			func(hit: Unit, _projectile: Projectile) -> void:
				if is_instance_valid(hero):
					hit.take_damage(damage, hero, Unit.DamageType.PURE),
			SOAP_COLOR, 0.14)
		cast.emit(self)

	func _on_cast(unit: Unit, _point: Vector3) -> void:
		Modifier.new(&"liposuction", owner, get_value("duration")).named("Липосакция") \
			.as_debuff(SOAP_COLOR).with_bonus(Unit.Stat.DAMAGE_TAKEN, get_value("amplify") / 100.0) \
			.apply_to(unit)
		_set_mode(true)


# =====================================================================================
# R — Бойцовский клуб
# =====================================================================================

## Вызов вражеского героя на дуэль (FightClub): мини-файтинг на 40 с.
class FightClubCall extends Ability:
	func _init() -> void:
		id = &"fight_club"
		display_name = "Бойцовский клуб"
		icon_color = Color(0.62, 0.16, 0.2)
		icon = ICON_FIGHT_CLUB
		is_ultimate = true
		max_level = ULTIMATE_MAX_LEVEL
		target_type = TargetType.UNIT
		target_team = TargetTeam.ENEMY
		cast_ranges = [6.0]
		cast_point = 0.3
		mana_costs = [150.0, 175.0, 200.0]
		cooldowns = [180.0, 150.0, 120.0]
		values = {
			"hp_bonus": [25.0],
			"bomb_cooldown": [5.0],
			"duration": [40.0],
		}
		description = "Вызывает вражеского героя на дуэль — открывается поединок-файтинг. " \
			+ "В бою у Тайно Дернула +{hp_bonus}% здоровья и взрывные заряды " \
			+ "(раз в {bomb_cooldown} с). Бой до {duration} с: победитель возвращается на место, " \
			+ "проигравший погибает, при равном здоровье оба живы. Вмешаться никто не может.\n" \
			+ "Первое правило Бойцовского клуба — не говорить о Бойцовском клубе."

	## Только вражеские герои, которые сейчас не в другом поединке.
	func is_valid_target(unit: Unit) -> bool:
		return super(unit) and unit is Hero and not FightClub.is_dueling(unit as Hero)

	func _unavailable_reason() -> String:
		return "Уже идёт поединок" if FightClub.is_dueling(owner) else ""

	func _on_cast(unit: Unit, _point: Vector3) -> void:
		var target := unit as Hero
		if target != null and not FightClub.is_dueling(target):
			FightClub.start(owner, target)


# =====================================================================================
# Внешний вид — TylerModel (tyler_model.gd), эффекты — TylerFx (tyler_fx.gd)
# =====================================================================================

func _build_visual() -> Node3D:
	return model.build()


func _on_death(killer: Unit) -> void:
	super(killer)
	model.on_death()
