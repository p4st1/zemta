class_name Arya
extends Hero
## Арья Старк — ловкая убийца в плаще. Ловкость, дальний бой (метательные кинжалы).
##
##   Q  Волкодав        — призывает волкодава: ходит следом и лечит её, сам не дерётся
##   W  Водяной танец   — (пассивная) + ловкость и + скорость бега
##   E  Игла            — (пассивная) шанс усиленного удара кинжалом (крит)
##   R  Тысяча лиц      — метка на несколько секунд; если за это время добить
##                        вражеского героя — его Q/W/E на время заменяют её собственные
##
## Звуки — assets/heroes/arya/sounds (SoundFx, порядок — в README пака): шаги в такт бегу,
## свист кинжала летит вместе с ним, звон — в точке попадания; у крита — свой призвук.
##
## Файлы героя: arya.gd — характеристики и способности (логика); arya_model.gd — модель
## и анимация Арьи и волкодава (AryaModel); arya_fx.gd — эффекты способностей (AryaFx).

const SKIN_COLOR := Color(0.84, 0.64, 0.52)
const HAIR_COLOR := Color(0.20, 0.14, 0.10)
const CLOAK_COLOR := Color(0.5, 0.43, 0.34)
const TUNIC_COLOR := Color(0.46, 0.44, 0.40)
const LEATHER_COLOR := Color(0.26, 0.19, 0.14)
const STEEL_COLOR := Color(0.80, 0.82, 0.86)
const MASK_COLOR := Color(0.88, 0.86, 0.80)
const DAGGER_COLOR := Color(0.85, 0.88, 0.95)
const CRIT_COLOR := Color(1.0, 0.25, 0.2)
## Сколько способностей забирает ульта (Q, W, E).
const STOLEN_SLOTS := 3

const ICON_SUMMON_WOLFHOUND := preload("res://assets/heroes/arya/summon_wolfhound.png")
const ICON_WATER_DANCE := preload("res://assets/heroes/arya/water_dance.png")
const ICON_NEEDLE := preload("res://assets/heroes/arya/needle.png")
const ICON_THOUSAND_FACES := preload("res://assets/heroes/arya/thousand_faces.png")

const SOUNDS := "res://assets/heroes/arya/sounds/"
const SOUND_DEATH := preload(SOUNDS + "death.wav")
const SOUND_NEEDLE_THROW := preload(SOUNDS + "e_needle_throw.wav")
const SOUND_NEEDLE_HIT := preload(SOUNDS + "e_needle_hit.wav")
const SOUND_SUMMON := preload(SOUNDS + "q_summon.wav")
const SOUND_WOLF_DEATH := preload(SOUNDS + "q_wolf_death.wav")
const SOUND_WOLF_LEAVE := preload(SOUNDS + "q_wolf_leave.wav")
const SOUND_R_CAST := preload(SOUNDS + "r_cast.wav")
const SOUND_MARK_LOOP := preload(SOUNDS + "r_mark_loop.wav")
const SOUND_MARK_EXPIRE := preload(SOUNDS + "r_mark_expire.wav")
const SOUND_STEAL := preload(SOUNDS + "r_steal.wav")
const SOUND_RESTORE := preload(SOUNDS + "r_restore.wav")
static var SOUND_STEP := SoundFx.variants([preload(SOUNDS + "walk_step_1.wav"),
	preload(SOUNDS + "walk_step_2.wav"), preload(SOUNDS + "walk_step_3.wav"),
	preload(SOUNDS + "walk_step_4.wav")])
static var SOUND_THROW := SoundFx.variants([preload(SOUNDS + "attack_throw_1.wav"),
	preload(SOUNDS + "attack_throw_2.wav"), preload(SOUNDS + "attack_throw_3.wav")])
static var SOUND_HIT := SoundFx.variants([preload(SOUNDS + "attack_hit_1.wav"),
	preload(SOUNDS + "attack_hit_2.wav"), preload(SOUNDS + "attack_hit_3.wav")])
static var SOUND_WOLF_HEAL := SoundFx.variants([preload(SOUNDS + "q_wolf_heal_1.wav"),
	preload(SOUNDS + "q_wolf_heal_2.wav"), preload(SOUNDS + "q_wolf_heal_3.wav")])
## За сколько гаснет петля метки, когда маску сняли.
const MARK_LOOP_FADE := 0.2

var needle: Needle = null
var faces: ThousandFaces = null

## Свои Q/W/E, пока на их месте украденные (null — слот не украден).
var _own_abilities: Array[Ability] = []
## Брызги «Водяного танца» (AryaFx.water_dance), пока пассивка изучена (своя или украденная).
var _water_dance_fx: Fx = null
var _stolen_time_left := 0.0
var stolen_from := ""

## Модель и анимация (arya_model.gd).
var model: AryaModel = null


func _init() -> void:
	super()
	unit_name = "Арья Старк"
	primary_attribute = Attribute.AGILITY
	base_strength = 18.0
	base_agility = 23.0
	base_intelligence = 16.0
	strength_gain = 1.9
	agility_gain = 3.0
	intelligence_gain = 1.6
	base_damage_min = 21.0
	base_damage_max = 25.0
	base_armor = 0.0
	base_attack_range = 6.0
	base_attack_time = 1.6
	attack_point = 0.35
	is_ranged = true
	projectile_speed = 15.0
	projectile_color = DAGGER_COLOR
	base_move_speed = 2.95

	model = use_model(AryaModel.new(self)) as AryaModel
	add_ability(SummonWolfhound.new())
	add_ability(WaterDance.new())
	needle = add_ability(Needle.new()) as Needle
	faces = add_ability(ThousandFaces.new()) as ThousandFaces
	_own_abilities.resize(STOLEN_SLOTS)


func _physics_process(delta: float) -> void:
	super(delta)
	_sync_water_dance()
	if is_dead:
		return
	# Свои способности, убранные на время кражи, тоже перезаряжаются.
	for own in _own_abilities:
		if own != null:
			own.tick(delta)
	if _stolen_time_left > 0.0:
		_stolen_time_left -= delta
		if _stolen_time_left <= 0.0:
			restore_abilities()


# --- Пассивные бонусы ------------------------------------------------------------
# Пассивки вроде «Водяного танца» сами являются источниками бонусов (как предметы):
# так они не пропадают после смерти и действуют, даже пока слот занят украденной.

func get_bonus_sources() -> Array:
	var sources := super()
	for ability in _get_all_abilities():
		if ability.is_learned() and ability.has_method("get_bonus"):
			sources.append(ability)
	return sources


## Брызги живут, пока «Водяной танец» изучен: свой (даже под украденным W) или украденный.
## Проверка каждый кадр дешёвая и ловит любой путь: изучение, кражу, возврат, отладочный --time.
func _sync_water_dance() -> void:
	var has := _has_learned_water_dance(abilities) or _has_learned_water_dance(_own_abilities)
	var alive := is_instance_valid(_water_dance_fx) and not _water_dance_fx.is_stopping()
	if has and not alive:
		_water_dance_fx = AryaFx.water_dance(self)
	elif not has and alive:
		_water_dance_fx.stop()
		_water_dance_fx = null


static func _has_learned_water_dance(list: Array[Ability]) -> bool:
	for ability in list:
		if ability is WaterDance and ability.is_learned():
			return true
	return false


func _get_all_abilities() -> Array[Ability]:
	var result: Array[Ability] = abilities.duplicate()
	for own in _own_abilities:
		if own != null:
			result.append(own)
	return result


# --- Кража способностей (R) ----------------------------------------------------------

func is_disguised() -> bool:
	return _stolen_time_left > 0.0


## Q/W/E жертвы (того же уровня) заменяют свои на duration секунд.
func steal_abilities(victim: Hero, duration: float) -> void:
	restore_abilities(false)
	for i in STOLEN_SLOTS:
		var source := victim.get_ability(i)
		if source == null:
			continue
		var copy: Ability = source.get_script().new()
		copy.owner = self
		copy.level = maxi(source.level, 1)
		copy._on_level_changed()
		copy.cast.connect(func(a: Ability) -> void: ability_cast.emit(a))
		_cancel_cast_of(abilities[i])
		_own_abilities[i] = abilities[i]
		abilities[i] = copy
	_stolen_time_left = duration
	stolen_from = victim.unit_name
	invalidate_stats()
	var badge := Modifier.new(&"stolen_faces", self, duration).named("Чужое лицо: " + victim.unit_name)
	badge.icon_color = Color(0.55, 0.35, 0.75)
	badge.icon = ICON_THOUSAND_FACES
	badge.with_fx(AryaFx.faces_borrowed).apply_to(self)
	model.set_disguise(AryaModel.guess_hero_color(victim))


## Вернуть свои Q/W/E.
func restore_abilities(with_sound := true) -> void:
	if with_sound and not is_dead and _own_abilities.any(func(own: Ability) -> bool: return own != null):
		SoundFx.play(self, SOUND_RESTORE)
		AryaFx.faces_restore(self)
	for i in STOLEN_SLOTS:
		if _own_abilities[i] == null:
			continue
		_cancel_cast_of(abilities[i])
		abilities[i] = _own_abilities[i]
		_own_abilities[i] = null
	_stolen_time_left = 0.0
	stolen_from = ""
	invalidate_stats()
	var badge := Modifier.find_on(self, &"stolen_faces", self)
	if badge != null:
		remove_modifier(badge)
	model.set_disguise(null)


func _cancel_cast_of(ability: Ability) -> void:
	if current_cast != null and current_cast == ability:
		current_cast = null
		order_stop()


## Очки навыков во время кражи идут в свои способности, а не в украденные.
func can_learn(index: int) -> bool:
	var ability := _learn_target(index)
	return ability != null and skill_points > 0 and ability.can_level_up(level)


func learn_ability(index: int) -> bool:
	if not can_learn(index):
		return false
	skill_points -= 1
	_learn_target(index).level_up()
	return true


func _learn_target(index: int) -> Ability:
	if index >= 0 and index < STOLEN_SLOTS and _own_abilities[index] != null:
		return _own_abilities[index]
	return get_ability(index)


# --- Атака: метательные кинжалы ----------------------------------------------------

func _release_attack(target: Unit) -> void:
	var damage := _compute_attack_damage(target)
	var crit := _consume_crit()
	var projectile := Projectile.launch(self, target, projectile_speed, 0.0, DamageType.PHYSICAL,
		func(hit: Unit, _projectile: Projectile) -> void:
			_play_hit_sound(hit, crit)
			_land_attack(hit, damage, crit),
		CRIT_COLOR if crit else DAGGER_COLOR, 0.12)
	AryaFx.dress_dagger(projectile, crit)
	# Свист летит вместе с кинжалом.
	SoundFx.play_following(projectile, SOUND_THROW)
	if crit:
		SoundFx.play_following(projectile, SOUND_NEEDLE_THROW)
	# Снаряд и кинжал в руке меняются местами в один игровой кадр.
	model.release_dagger()


func _play_hit_sound(hit: Unit, crit: bool) -> void:
	if hit == null or not is_instance_valid(hit):
		return
	SoundFx.play_at(hit, hit.global_position, SOUND_HIT)
	if crit:
		SoundFx.play_at(hit, hit.global_position, SOUND_NEEDLE_HIT)


# =====================================================================================
# Q — Волкодав
# =====================================================================================

class SummonWolfhound extends Ability:
	var wolf: Wolfhound = null

	func _init() -> void:
		id = &"summon_wolfhound"
		icon = ICON_SUMMON_WOLFHOUND
		display_name = "Волкодав"
		icon_color = Color(0.55, 0.57, 0.60)
		target_type = TargetType.NO_TARGET
		cast_point = 0.3
		mana_costs = [75.0, 80.0, 85.0, 90.0]
		cooldowns = [45.0, 40.0, 35.0, 30.0]
		values = {
			"duration": [30.0, 40.0, 50.0, 60.0],
			"health": [350.0, 500.0, 650.0, 800.0],
			"armor": [2.0, 3.0, 4.0, 5.0],
			"heal": [8.0, 12.0, 16.0, 20.0],
			"heal_radius": [7.0],
		}
		description = "Призывает волкодава на {duration} сек. Он ходит следом и, пока рядом " \
			+ "(до {heal_radius} м), лечит хозяина на {heal} здоровья в секунду. Сам не дерётся, " \
			+ "у него {health} здоровья — враги могут его убить. Новый призыв заменяет старого волка."

	func _on_cast(_unit: Unit, _point: Vector3) -> void:
		SoundFx.play(owner, SOUND_SUMMON)
		if wolf != null and is_instance_valid(wolf) and not wolf.is_dead:
			wolf.expire()
		wolf = Wolfhound.new()
		wolf.setup(owner, get_value("duration"), get_value("health"), get_value("armor"),
			get_value("heal"), get_value("heal_radius"))
		var behind := owner.global_basis.z.normalized() * 1.4
		wolf.position = owner.global_position + behind
		owner.get_parent().add_child(wolf)
		wolf.rotation.y = owner.rotation.y
		AryaFx.wolf_summon(wolf)


## Волкодав: следует за хозяином и лечит его. Не атакует.
class Wolfhound extends Actor:
	const FOLLOW_DISTANCE := 2.2
	const STOP_DISTANCE := 1.6
	const THINK_INTERVAL := 0.2
	const HEAL_INTERVAL := 1.0

	var master: Hero = null
	var heal_per_second := 0.0
	var heal_radius := 7.0
	var time_left := 0.0
	var _think_timer := 0.0
	var _heal_timer := 0.0
	## Тело, лапы и хвост (AryaModel.WolfModel).
	var model: AryaModel.WolfModel = null
	var _expired := false

	func _init() -> void:
		unit_name = "Волкодав"
		kind = Kind.CREEP
		auto_attack = false
		is_ranged = false
		base_damage_min = 0.0
		base_damage_max = 0.0
		base_health_regen = 1.0
		base_move_speed = 3.2
		collision_radius = 0.45
		acquisition_range = 0.0
		bounty_gold_min = 30
		bounty_gold_max = 40
		bounty_xp = 40

	func setup(p_master: Hero, duration: float, health_value: float, armor_value: float,
			heal: float, radius: float) -> void:
		master = p_master
		team = p_master.team
		time_left = duration
		base_max_health = health_value
		base_armor = armor_value
		heal_per_second = heal
		heal_radius = radius

	func _ready() -> void:
		super()
		model = AryaModel.WolfModel.new(self)
		add_child(model.build())

	## Срок вышел — уходит без награды врагам.
	func expire() -> void:
		_expired = true
		bounty_gold_min = 0
		bounty_gold_max = 0
		bounty_xp = 0
		die(null)

	func _physics_process(delta: float) -> void:
		super(delta)
		if is_dead:
			return
		time_left -= delta
		if time_left <= 0.0:
			expire()
			return
		if master == null or not is_instance_valid(master):
			expire()
			return
		# Не отстаёт от хозяина, даже если тот ускорен.
		base_move_speed = maxf(3.2, master.get_move_speed() + 0.15)

		_think_timer -= delta
		if _think_timer <= 0.0:
			_think_timer = THINK_INTERVAL
			_follow()

		_heal_timer -= delta
		if _heal_timer <= 0.0:
			_heal_timer = HEAL_INTERVAL
			_heal_master()

	func _follow() -> void:
		if master.is_dead:
			if order == Order.MOVE:
				order_stop()
			return
		var distance := flat_distance_to(master.global_position)
		if distance > FOLLOW_DISTANCE:
			# Держится чуть позади и сбоку.
			var spot := master.global_position + master.global_basis.z.normalized() * 1.2 \
				+ master.global_basis.x.normalized() * 0.8
			order_move(spot)
		elif distance < STOP_DISTANCE and order == Order.MOVE:
			order_stop()

	func _heal_master() -> void:
		if master.is_dead or flat_distance_to(master.global_position) > heal_radius:
			return
		# Значок у хозяина, пока волк рядом.
		var care := Modifier.new(&"wolfhound_care", self, HEAL_INTERVAL + 0.2).named("Волкодав рядом")
		care.icon_color = Color(0.55, 0.85, 0.55)
		care.icon = ICON_SUMMON_WOLFHOUND
		care.apply_to(master)
		if master.health < master.get_max_health():
			master.heal(heal_per_second * HEAL_INTERVAL, self)
			AryaFx.heal_flash(master)
			SoundFx.play(self, Arya.SOUND_WOLF_HEAL)

	func _on_death(killer: Unit) -> void:
		super(killer)
		SoundFx.play_at(self, global_position, SOUND_WOLF_LEAVE if _expired else SOUND_WOLF_DEATH)
		AryaFx.wolf_leave(self, not _expired)
		remove_from_group("units")
		model.play_death()

	func _process(delta: float) -> void:
		model.animate(delta)


# =====================================================================================
# W — Водяной танец (пассивная)
# =====================================================================================

class WaterDance extends Ability:
	func _init() -> void:
		id = &"water_dance"
		icon = ICON_WATER_DANCE
		display_name = "Водяной танец"
		icon_color = Color(0.35, 0.65, 0.85)
		target_type = TargetType.PASSIVE
		values = {
			"agility": [5.0, 10.0, 15.0, 20.0],
			"speed": [4.0, 6.0, 8.0, 10.0],
		}
		description = "Лёгкий шаг танцора: +{agility} к ловкости и +{speed}% к скорости бега."

	# Способность работает как источник бонусов (см. Arya.get_bonus_sources).
	func get_bonus(stat: int) -> float:
		return get_value("agility") if stat == Unit.Stat.AGILITY else 0.0

	func get_percent(stat: int) -> float:
		return get_value("speed") / 100.0 if stat == Unit.Stat.MOVE_SPEED else 0.0

	func has_state(_state: int) -> bool:
		return false


# =====================================================================================
# E — Игла (пассивная)
# =====================================================================================

class Needle extends Ability:
	var _crit_pending := false

	func _init() -> void:
		id = &"needle"
		icon = ICON_NEEDLE
		display_name = "Игла"
		icon_color = Color(0.80, 0.82, 0.90)
		target_type = TargetType.PASSIVE
		values = {
			"chance": [20.0],
			"multiplier": [160.0, 190.0, 220.0, 250.0],
		}
		description = "С шансом {chance}% удар кинжалом наносит {multiplier}% урона."

	func modify_attack_damage(_target: Unit, damage: float) -> float:
		if randf() * 100.0 < get_value("chance"):
			_crit_pending = true
			return damage * get_value("multiplier") / 100.0
		return damage

	## Был ли крит у последней рассчитанной атаки (вид кинжала, цифра крита). Сбрасывает флаг.
	func consume_crit() -> bool:
		var result := _crit_pending
		_crit_pending = false
		return result


# =====================================================================================
# R — Тысяча лиц
# =====================================================================================

class ThousandFaces extends Ability:
	var _mark: Modifier = null
	var _watched: Array[Hero] = []
	var _mark_loop: AudioStreamPlayer3D = null

	func _init() -> void:
		id = &"thousand_faces"
		icon = ICON_THOUSAND_FACES
		display_name = "Тысяча лиц"
		icon_color = Color(0.55, 0.35, 0.75)
		target_type = TargetType.NO_TARGET
		is_ultimate = true
		max_level = ULTIMATE_MAX_LEVEL
		cast_point = 0.2
		mana_costs = [100.0, 150.0, 200.0]
		cooldowns = [80.0, 70.0, 60.0]
		values = {
			"mark_duration": [6.0],
			"steal_duration": [30.0, 40.0, 50.0],
		}
		description = "На {mark_duration} сек получает метку. Если за это время добить " \
			+ "вражеского героя — его Q, W и E на {steal_duration} сек заменяют её собственные " \
			+ "(того же уровня, что были у врага)."

	func is_marked() -> bool:
		return _mark != null and not _mark.is_expired() and owner.modifiers.has(_mark)

	func _on_cast(_unit: Unit, _point: Vector3) -> void:
		_mark = Modifier.new(&"thousand_faces_mark", owner, get_value("mark_duration")) \
			.named("Метка безликих")
		_mark.icon_color = icon_color
		_mark.icon = icon
		_mark.with_fx(AryaFx.faces_mark).apply_to(owner)
		_watch_enemy_heroes()
		(owner as Arya).model.show_mask(true)
		SoundFx.play(owner, SOUND_R_CAST)
		stop_mark_loop()
		_mark_loop = SoundFx.play_loop(owner, SOUND_MARK_LOOP)

	func _on_tick(_delta: float) -> void:
		if not _watched.is_empty() and not is_marked():
			# Метка истекла без добивания.
			_stop_watching()
			(owner as Arya).model.show_mask(false)
			if _mark_loop != null and not owner.is_dead:
				SoundFx.play(owner, SOUND_MARK_EXPIRE)
			stop_mark_loop()

	func stop_mark_loop() -> void:
		SoundFx.fade_out(_mark_loop, MARK_LOOP_FADE)
		_mark_loop = null

	func _watch_enemy_heroes() -> void:
		_stop_watching()
		for node in owner.get_tree().get_nodes_in_group("heroes"):
			var hero := node as Hero
			if hero != null and owner.is_enemy_of(hero):
				hero.died.connect(_on_enemy_died)
				_watched.append(hero)

	func _stop_watching() -> void:
		for hero in _watched:
			if is_instance_valid(hero) and hero.died.is_connected(_on_enemy_died):
				hero.died.disconnect(_on_enemy_died)
		_watched.clear()

	func _on_enemy_died(victim: Unit, killer: Unit) -> void:
		if killer != owner or not is_marked() or not (victim is Hero):
			return
		owner.remove_modifier(_mark)
		_stop_watching()
		(owner as Arya).model.show_mask(false)
		stop_mark_loop()
		(owner as Arya).steal_abilities(victim as Hero, get_value("steal_duration"))
		SoundFx.play(owner, SOUND_STEAL)
		AryaFx.faces_steal(owner, victim)


# =====================================================================================
# Внешний вид — AryaModel (arya_model.gd), эффекты — AryaFx (arya_fx.gd)
# =====================================================================================

## Для чужого «Под камнем»: прячется под камень.
func set_hidden(hidden: bool) -> void:
	model.set_hidden(hidden)


func _on_death(killer: Unit) -> void:
	super(killer)
	SoundFx.play_at(self, global_position, SOUND_DEATH)
	if faces != null:
		faces.stop_mark_loop()
