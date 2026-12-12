class_name Alchemist
extends Hero
## Алхимик — сила, ближний бой. Бородатый здоровяк с колбами на поясе.
##
## Способности пока заглушки: название, цветной значок, мана и перезарядка есть,
## эффекта нет — только анимация каста. Настоящие способности придут со спекой героя.
##
##   Q  Кислотная склянка  — в точку (заглушка)
##   W  Нестабильное зелье — на себя (заглушка)
##   E  Едкий плевок       — во вражеского юнита (заглушка)
##   R  Великое делание    — ульта, на себя (заглушка)
##
## Файлы героя: alchemist.gd — характеристики и способности (логика);
## alchemist_model.gd — модель и анимация (AlchemistModel).

const ACID_COLOR := Color(0.55, 0.85, 0.2)
const POTION_COLOR := Color(0.85, 0.45, 0.15)
const SPIT_COLOR := Color(0.35, 0.65, 0.3)
const MAGNUM_OPUS_COLOR := Color(0.9, 0.75, 0.25)

## Модель и анимация (alchemist_model.gd).
var model: AlchemistModel = null


func _init() -> void:
	super()
	unit_name = "Алхимик"
	primary_attribute = Attribute.STRENGTH
	base_strength = 25.0
	base_agility = 16.0
	base_intelligence = 18.0
	strength_gain = 3.0
	agility_gain = 1.5
	intelligence_gain = 1.8
	base_damage_min = 27.0
	base_damage_max = 33.0
	base_armor = 1.0
	base_attack_range = 1.5
	base_attack_time = 1.7
	attack_point = 0.35
	base_move_speed = 3.05
	is_ranged = false

	model = use_model(AlchemistModel.new(self)) as AlchemistModel
	add_ability(AcidFlask.new())
	add_ability(UnstablePotion.new())
	add_ability(CausticSpit.new())
	add_ability(MagnumOpus.new())


## Заглушка: применяется, тратит ману и уходит на перезарядку, эффекта нет.
class StubAbility extends Ability:
	func _on_cast(_unit: Unit, _point: Vector3) -> void:
		pass


# Q — в точку.
class AcidFlask extends StubAbility:
	func _init() -> void:
		id = &"acid_flask"
		display_name = "Кислотная склянка"
		icon_color = ACID_COLOR
		target_type = TargetType.POINT
		cast_ranges = [7.0]
		cast_point = 0.3
		mana_costs = [90.0, 100.0, 110.0, 120.0]
		cooldowns = [18.0, 16.0, 14.0, 12.0]
		description = "Пока без эффекта: способность в разработке."


# W — на себя.
class UnstablePotion extends StubAbility:
	func _init() -> void:
		id = &"unstable_potion"
		display_name = "Нестабильное зелье"
		icon_color = POTION_COLOR
		target_type = TargetType.NO_TARGET
		cast_point = 0.2
		mana_costs = [100.0]
		cooldowns = [22.0, 20.0, 18.0, 16.0]
		description = "Пока без эффекта: способность в разработке."


# E — во вражеского юнита.
class CausticSpit extends StubAbility:
	func _init() -> void:
		id = &"caustic_spit"
		display_name = "Едкий плевок"
		icon_color = SPIT_COLOR
		target_type = TargetType.UNIT
		target_team = TargetTeam.ENEMY
		cast_ranges = [5.0]
		cast_point = 0.3
		mana_costs = [70.0, 80.0, 90.0, 100.0]
		cooldowns = [12.0, 11.0, 10.0, 9.0]
		description = "Пока без эффекта: способность в разработке."


# R — ульта, на себя.
class MagnumOpus extends StubAbility:
	func _init() -> void:
		id = &"magnum_opus"
		display_name = "Великое делание"
		icon_color = MAGNUM_OPUS_COLOR
		is_ultimate = true
		max_level = ULTIMATE_MAX_LEVEL
		target_type = TargetType.NO_TARGET
		cast_point = 0.3
		mana_costs = [150.0, 200.0, 250.0]
		cooldowns = [100.0, 90.0, 80.0]
		description = "Пока без эффекта: способность в разработке."
