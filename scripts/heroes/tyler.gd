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
## Модель пока заглушка из примитивов: бордовый пиджак, рыжие дреды, тёмные очки,
## сигарета. Ноги и руки качаются при ходьбе, правая рука бьёт при атаке.

const PORTRAIT := preload("res://assets/heroes/tyler/portrait.png")

const JACKET_COLOR := Color(0.42, 0.12, 0.17)
const SHIRT_COLOR := Color(0.78, 0.70, 0.55)
const PANTS_COLOR := Color(0.24, 0.17, 0.12)
const SKIN_COLOR := Color(0.86, 0.62, 0.48)
const HAIR_COLOR := Color(0.62, 0.20, 0.12)
const GLASSES_COLOR := Color(0.05, 0.05, 0.06)
const SHOE_COLOR := Color(0.86, 0.84, 0.80)
const BREPSI_COLOR := Color(0.15, 0.35, 0.85)
const NITRO_COLOR := Color(0.85, 0.42, 0.12)
const SOAP_COLOR := Color(0.96, 0.78, 0.82)

## Шаг ходьбы: сколько радиан фазы на метр пути и размах ног/рук.
const WALK_PHASE_PER_METER := 4.2
const LEG_SWING := 0.6
const ARM_SWING := 0.45
## Удар рукой при атаке: вынос вперёд и возврат (сек).
const PUNCH_TIME := 0.32

var _body: Node3D = null
var _leg_left: Node3D = null
var _leg_right: Node3D = null
var _arm_left: Node3D = null
var _arm_right: Node3D = null
var _walk_phase := 0.0
var _punch_left := 0.0

var nitro: Nitroglycerin = null
var detonate: Detonate = null
var soap: Soap = null
var _soap_in_hand: MeshInstance3D = null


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

	add_ability(Brepsi.new())
	nitro = add_ability(Nitroglycerin.new()) as Nitroglycerin
	soap = add_ability(Soap.new()) as Soap
	add_ability(FightClubCall.new())
	# Пятая — подрыв зарядов (клавиша «Способность 5», по умолчанию D).
	detonate = add_ability(Detonate.new()) as Detonate


func _ready() -> void:
	super()
	attack_started.connect(func(_target: Unit) -> void: _punch_left = PUNCH_TIME)


func _process(delta: float) -> void:
	_animate(delta)
	if _soap_in_hand != null:
		_soap_in_hand.visible = soap.has_soap


# =====================================================================================
# Q — Брепси
# =====================================================================================

## Бутылка «Брепси» себе или союзному герою: мгновенно лечит долю от максимума здоровья.
class Brepsi extends Ability:
	func _init() -> void:
		id = &"brepsi"
		display_name = "Брепси"
		icon_color = BREPSI_COLOR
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
		Tyler.show_bottle(unit)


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
			charges.pop_front().queue_free()
		var charge := NitroCharge.new()
		charge.owner_hero = owner
		charge.damage = get_value("damage")
		owner.get_tree().current_scene.add_child(charge)
		charge.global_position = Vector3(point.x, 0.0, point.z)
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
		charges.assign(charges.filter(func(c: NitroCharge) -> bool: return is_instance_valid(c)))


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


## Заряд на земле: связка шашек с мигающим огоньком. Видна только своей команде
## (команде игрока, если это заряд союзника); врагам — нет.
class NitroCharge extends Node3D:
	const RADIUS := 3.5

	var owner_hero: Hero = null
	var damage := 0.0
	var _blink := 0.0
	var _light: MeshInstance3D = null

	func _ready() -> void:
		for i in 3:
			var stick := Tyler._part(CylinderMesh.new(), Color(0.75, 0.16, 0.12), Vector3((i - 1) * 0.09, 0.07, 0))
			(stick.mesh as CylinderMesh).top_radius = 0.05
			(stick.mesh as CylinderMesh).bottom_radius = 0.05
			(stick.mesh as CylinderMesh).height = 0.32
			stick.rotation.x = PI * 0.5
			add_child(stick)
		_light = Tyler._part(SphereMesh.new(), Color(1.0, 0.3, 0.1), Vector3(0, 0.15, 0))
		(_light.mesh as SphereMesh).radius = 0.04
		(_light.mesh as SphereMesh).height = 0.08
		((_light.mesh as SphereMesh).material as StandardMaterial3D).emission_enabled = true
		((_light.mesh as SphereMesh).material as StandardMaterial3D).emission = Color(1.0, 0.3, 0.1)
		add_child(_light)
		visible = _seen_by_player()

	func _process(delta: float) -> void:
		visible = _seen_by_player()
		_blink = fmod(_blink + delta, 1.0)
		_light.visible = _blink < 0.25

	func _seen_by_player() -> bool:
		var game := Game.instance
		if game == null or game.player_hero == null or owner_hero == null or not is_instance_valid(owner_hero):
			return true
		return not game.player_hero.is_enemy_of(owner_hero)

	func explode() -> void:
		if owner_hero != null and is_instance_valid(owner_hero):
			var center := global_position
			for node in owner_hero.get_tree().get_nodes_in_group("units"):
				var unit := node as Unit
				if unit == null or not owner_hero.is_enemy_of(unit) or not Unit.is_valid_target(unit) \
						or unit.kind == Unit.Kind.BUILDING:
					continue
				var distance := Vector2(unit.global_position.x - center.x, unit.global_position.z - center.z).length()
				if distance - unit.collision_radius <= RADIUS:
					unit.take_damage(damage, owner_hero, Unit.DamageType.MAGICAL)
		Tyler.show_blast(get_parent(), global_position, RADIUS)
		queue_free()


## Вспышка взрыва: огненный шар растёт до радиуса и гаснет.
static func show_blast(parent: Node, point: Vector3, radius: float) -> void:
	if parent == null:
		return
	var ball := _part(SphereMesh.new(), Color(1.0, 0.55, 0.15), Vector3.ZERO)
	var material := (ball.mesh as SphereMesh).material as StandardMaterial3D
	material.emission_enabled = true
	material.emission = Color(1.0, 0.45, 0.1)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	parent.add_child(ball)
	ball.global_position = point + Vector3(0, 0.3, 0)
	ball.scale = Vector3.ONE * 0.3
	var tween := ball.create_tween().set_parallel()
	tween.tween_property(ball, "scale", Vector3(radius, radius * 0.6, radius), 0.25) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tween.tween_property(material, "albedo_color:a", 0.0, 0.35).set_delay(0.1)
	tween.chain().tween_callback(ball.queue_free)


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


## Способность, которой пока нет (R — следующий шаг): изучить и применить нельзя.
# =====================================================================================
# R — Бойцовский клуб
# =====================================================================================

## Вызов вражеского героя на дуэль (FightClub): мини-файтинг на 40 с.
class FightClubCall extends Ability:
	func _init() -> void:
		id = &"fight_club"
		display_name = "Бойцовский клуб"
		icon_color = Color(0.62, 0.16, 0.2)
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


## Бутылка взлетает над головой цели, кружится и тает.
static func show_bottle(unit: Unit) -> void:
	var bottle := Node3D.new()
	var glass := _part(CylinderMesh.new(), BREPSI_COLOR, Vector3(0, 0.22, 0))
	(glass.mesh as CylinderMesh).top_radius = 0.11
	(glass.mesh as CylinderMesh).bottom_radius = 0.13
	(glass.mesh as CylinderMesh).height = 0.44
	bottle.add_child(glass)
	var neck := _part(CylinderMesh.new(), BREPSI_COLOR.lightened(0.2), Vector3(0, 0.52, 0))
	(neck.mesh as CylinderMesh).top_radius = 0.04
	(neck.mesh as CylinderMesh).bottom_radius = 0.1
	(neck.mesh as CylinderMesh).height = 0.18
	bottle.add_child(neck)
	var label := _part(CylinderMesh.new(), Color(0.9, 0.15, 0.15), Vector3(0, 0.24, 0))
	(label.mesh as CylinderMesh).top_radius = 0.135
	(label.mesh as CylinderMesh).bottom_radius = 0.135
	(label.mesh as CylinderMesh).height = 0.1
	bottle.add_child(label)
	unit.add_child(bottle)
	bottle.position = Vector3(0, 2.0, 0)
	var tween := bottle.create_tween().set_parallel()
	tween.tween_property(bottle, "position:y", 2.8, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(bottle, "rotation:y", TAU, 0.9)
	tween.tween_property(bottle, "scale", Vector3.ONE * 0.2, 0.35).set_delay(0.55)
	tween.chain().tween_callback(bottle.queue_free)


# =====================================================================================
# Модель-заглушка
# =====================================================================================

func _build_visual() -> Node3D:
	var visual := Node3D.new()
	_body = Node3D.new()
	visual.add_child(_body)

	# Ноги (шарнир в бедре) и кроссовки.
	_leg_left = _limb(Vector3(-0.15, 0.85, 0), PANTS_COLOR, 0.11, 0.8)
	_leg_right = _limb(Vector3(0.15, 0.85, 0), PANTS_COLOR, 0.11, 0.8)
	for leg in [_leg_left, _leg_right]:
		var shoe := _part(BoxMesh.new(), SHOE_COLOR, Vector3(0, -0.8, -0.06))
		(shoe.mesh as BoxMesh).size = Vector3(0.18, 0.1, 0.32)
		leg.add_child(shoe)

	# Туловище: пиджак, рубашка в распахе.
	var jacket := _part(BoxMesh.new(), JACKET_COLOR, Vector3(0, 1.17, 0))
	(jacket.mesh as BoxMesh).size = Vector3(0.56, 0.66, 0.3)
	_body.add_child(jacket)
	var shirt := _part(BoxMesh.new(), SHIRT_COLOR, Vector3(0, 1.2, -0.152))
	(shirt.mesh as BoxMesh).size = Vector3(0.16, 0.56, 0.01)
	_body.add_child(shirt)

	# Руки (шарнир в плече), кулаки.
	_arm_left = _limb(Vector3(-0.36, 1.45, 0), JACKET_COLOR, 0.09, 0.6)
	_arm_right = _limb(Vector3(0.36, 1.45, 0), JACKET_COLOR, 0.09, 0.6)
	for arm in [_arm_left, _arm_right]:
		var fist := _part(SphereMesh.new(), SKIN_COLOR, Vector3(0, -0.62, 0))
		(fist.mesh as SphereMesh).radius = 0.09
		(fist.mesh as SphereMesh).height = 0.18
		arm.add_child(fist)
	# Кусок мыла в правой руке, пока его не бросили.
	_soap_in_hand = _part(BoxMesh.new(), SOAP_COLOR, Vector3(0, -0.66, -0.1))
	(_soap_in_hand.mesh as BoxMesh).size = Vector3(0.2, 0.08, 0.13)
	_soap_in_hand.visible = false
	_arm_right.add_child(_soap_in_hand)

	# Голова: лицо, очки, сигарета, дреды торчком.
	var head := _part(SphereMesh.new(), SKIN_COLOR, Vector3(0, 1.72, 0))
	(head.mesh as SphereMesh).radius = 0.19
	(head.mesh as SphereMesh).height = 0.4
	_body.add_child(head)
	var glasses := _part(BoxMesh.new(), GLASSES_COLOR, Vector3(0, 1.75, -0.17))
	(glasses.mesh as BoxMesh).size = Vector3(0.3, 0.07, 0.04)
	_body.add_child(glasses)
	var cigarette := _part(CylinderMesh.new(), Color(0.95, 0.93, 0.88), Vector3(0.06, 1.63, -0.24))
	(cigarette.mesh as CylinderMesh).top_radius = 0.012
	(cigarette.mesh as CylinderMesh).bottom_radius = 0.012
	(cigarette.mesh as CylinderMesh).height = 0.14
	cigarette.rotation.x = PI * 0.5
	_body.add_child(cigarette)
	for i in 9:
		var angle := TAU * i / 9.0
		var spike := _part(CylinderMesh.new(), HAIR_COLOR, Vector3.ZERO)
		var mesh := spike.mesh as CylinderMesh
		mesh.top_radius = 0.0
		mesh.bottom_radius = 0.06
		mesh.height = 0.34
		var tilt := Vector3(cos(angle) * 0.7, 1.0, sin(angle) * 0.7 + 0.25).normalized()
		spike.position = Vector3(0, 1.8, 0) + tilt * 0.2
		spike.basis = Basis(Quaternion(Vector3.UP, tilt))
		_body.add_child(spike)
	return visual


## Конечность: шарнир в точке pivot, цилиндр свисает вниз на length.
func _limb(pivot: Vector3, color: Color, radius: float, length: float) -> Node3D:
	var joint := Node3D.new()
	joint.position = pivot
	var part := _part(CylinderMesh.new(), color, Vector3(0, -length * 0.5, 0))
	var mesh := part.mesh as CylinderMesh
	mesh.top_radius = radius
	mesh.bottom_radius = radius * 0.9
	mesh.height = length
	joint.add_child(part)
	_body.add_child(joint)
	return joint


static func _part(mesh: PrimitiveMesh, color: Color, at: Vector3) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.85
	mesh.material = material
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.position = at
	return instance


## Ходьба — качание ног и рук по пройденному пути; атака — выпад правой.
func _animate(delta: float) -> void:
	if _body == null or is_dead:
		return
	var swing := 0.0
	if is_walking():
		_walk_phase = fmod(_walk_phase + visual_speed * delta * WALK_PHASE_PER_METER, TAU)
		swing = sin(_walk_phase)
	else:
		_walk_phase = lerpf(_walk_phase, 0.0 if _walk_phase < PI else TAU, minf(delta * 10.0, 1.0))
	_leg_left.rotation.x = swing * LEG_SWING
	_leg_right.rotation.x = -swing * LEG_SWING
	_arm_left.rotation.x = -swing * ARM_SWING
	_body.position.y = absf(swing) * 0.04
	var punch := 0.0
	if _punch_left > 0.0:
		_punch_left = maxf(_punch_left - delta, 0.0)
		punch = sin((1.0 - _punch_left / PUNCH_TIME) * PI)
	_arm_right.rotation.x = swing * ARM_SWING * (1.0 - punch) + punch * 1.5
