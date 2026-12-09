class_name Authority
extends Hero
## Authority — акула в кандалах: белая майка в пятнах, кепка, чёрные штаны с полосками.
## Сила, ближний бой. Бьёт двумя руками сразу — они скованы цепью.
##
##   Q  Загадать загадку   — враг выбирает один из двух стульев: урон или
##                           снижение лечения от союзников
##   W  Загнать под шконку — союзника (или себя) прячет и спасает,
##                           врага — выводит из боя (оглушение)
##   E  Погонять чефир     — вдвоём с союзным героем: 2 сек ничего не делаете, но
##                           неуязвимы к негативным эффектам, получаете меньше урона и лечитесь
##   R  Унизить            — притягивается к врагу цепью, наносит урон, снимает с него
##                           положительные эффекты и запрещает союзникам его лечить
##
## Звуки — assets/heroes/authority/sounds (SoundFx, порядок — в README пака): шаги в такт
## ходьбе, замах в начале удара, удар — в точке контакта; петли — на своих проигрывателях.
##
## Файлы героя: authority.gd — характеристики и способности (логика);
## authority_model.gd — модель и анимация (AuthorityModel); authority_fx.gd — эффекты способностей (AuthorityFx).

const SKIN_COLOR := Color(0.44, 0.52, 0.6)
const IRON_COLOR := Color(0.42, 0.42, 0.44)
const ICON_RIDDLE := preload("res://assets/heroes/authority/riddle.png")
const ICON_UNDER_THE_BUNK := preload("res://assets/heroes/authority/under_the_bunk.png")
const ICON_CHIFIR := preload("res://assets/heroes/authority/chifir.png")
const ICON_HUMILIATE := preload("res://assets/heroes/authority/humiliate.png")

const SOUNDS := "res://assets/heroes/authority/sounds/"
const SOUND_DEATH := preload(SOUNDS + "death.wav")
const SOUND_CHAIRS_APPEAR := preload(SOUNDS + "q_chairs_appear.wav")
const SOUND_THINK_LOOP := preload(SOUNDS + "q_think_loop.wav")
const SOUND_CHAIR_DAMAGE := preload(SOUNDS + "q_chair_damage.wav")
const SOUND_CHAIR_NO_HEAL := preload(SOUNDS + "q_chair_no_heal.wav")
const SOUND_RIDDLE_CANCEL := preload(SOUNDS + "q_cancel.wav")
const SOUND_BUNK_DROP := preload(SOUNDS + "w_bunk_drop.wav")
const SOUND_BUNK_LOCK := preload(SOUNDS + "w_lock_enemy.wav")
const SOUND_BUNK_EXIT := preload(SOUNDS + "w_bunk_exit.wav")
const SOUND_BUNK_ESCAPE := preload(SOUNDS + "w_escape.wav")
const SOUND_CHIFIR_CAST := preload(SOUNDS + "e_cast.wav")
const SOUND_CHIFIR_BREW := preload(SOUNDS + "e_brew.wav")
const SOUND_CHIFIR_END := preload(SOUNDS + "e_end.wav")
const SOUND_CHAIN_THROW := preload(SOUNDS + "r_chain_throw.wav")
const SOUND_CHAIN_WRAP := preload(SOUNDS + "r_chain_wrap.wav")
const SOUND_PULL_LOOP := preload(SOUNDS + "r_pull_loop.wav")
const SOUND_SLAM := preload(SOUNDS + "r_slam.wav")
const SOUND_HUMILIATED := preload(SOUNDS + "r_humiliated.wav")
const SOUND_SHAME_SPREAD := preload(SOUNDS + "r_shame_spread.wav")
const SOUND_CHAIN_BREAK := preload(SOUNDS + "r_chain_break.wav")
static var SOUND_STEP := SoundFx.variants([preload(SOUNDS + "walk_step_1.wav"),
	preload(SOUNDS + "walk_step_2.wav"), preload(SOUNDS + "walk_step_3.wav"),
	preload(SOUNDS + "walk_step_4.wav")])
static var SOUND_SWING := SoundFx.variants([preload(SOUNDS + "attack_swing_1.wav"),
	preload(SOUNDS + "attack_swing_2.wav")])
static var SOUND_HIT := SoundFx.variants([preload(SOUNDS + "attack_hit_1.wav"),
	preload(SOUNDS + "attack_hit_2.wav"), preload(SOUNDS + "attack_hit_3.wav")])
## За сколько гаснут петли: скрип стульев — после ответа, цепь — при ударе или обрыве.
const THINK_LOOP_FADE := 0.1
const PULL_LOOP_FADE := 0.08

var riddle: Riddle = null
var humiliate: Humiliate = null

## Модель и анимация (authority_model.gd).
var model: AuthorityModel = null


func _init() -> void:
	super()
	unit_name = "Authority"
	primary_attribute = Attribute.STRENGTH
	base_strength = 25.0
	base_agility = 14.0
	base_intelligence = 17.0
	strength_gain = 3.2
	agility_gain = 1.5
	intelligence_gain = 1.7
	base_damage_min = 29.0
	base_damage_max = 35.0
	base_armor = 1.5
	base_attack_range = 1.6
	base_attack_time = 1.7
	attack_point = 0.45
	base_move_speed = 3.0
	is_ranged = false

	model = AuthorityModel.new(self)
	riddle = add_ability(Riddle.new()) as Riddle
	add_ability(UnderTheBunk.new())
	add_ability(Chifir.new())
	humiliate = add_ability(Humiliate.new()) as Humiliate


func _ready() -> void:
	super()
	attack_started.connect(func(_target: Unit) -> void: model.play_attack())
	attack_started.connect(func(_target: Unit) -> void: SoundFx.play(self, SOUND_SWING))
	attack_landed.connect(_on_attack_landed_sound)
	ability_cast.connect(func(ability: Ability) -> void: model.play_cast(ability))
	respawned.connect(func(_hero: Hero) -> void: model.on_respawned())


func _physics_process(delta: float) -> void:
	super(delta)
	# Пока Authority мёртв, способности не тикают — но загадка, заданная до смерти,
	# всё равно решается вовремя (иначе стулья и их скрип висели бы до возрождения).
	if is_dead and riddle != null:
		riddle._on_tick(delta)


func _process(delta: float) -> void:
	model.animate(delta)


func _on_attack_landed_sound(target: Unit, _damage: float) -> void:
	if is_instance_valid(target):
		SoundFx.play_at(self, target.global_position, SOUND_HIT)


# =====================================================================================
# Q — Загадать загадку
# =====================================================================================
# Над головой цели появляются два стула. Цель выбирает: стул «урон» или стул
# «без лечения». Кто отвечает — решают «отвечающие» (Riddle.answerers): окно игрока,
# бот. Если никто не взялся — стул выбирается случайно после короткой паузы.

class Riddle extends Ability:
	enum Chair { DAMAGE, NO_HEAL }
	## Сколько секунд у цели на ответ (дальше — случайный стул).
	const ANSWER_TIME := 3.0
	## Пауза «на подумать», если отвечать некому.
	const THINK_TIME := 0.7

	## Отвечающие: func(question: RiddleQuestion) -> bool. true — «отвечу сам».
	static var answerers: Array[Callable] = []

	var _open: Array[RiddleQuestion] = []

	func _init() -> void:
		id = &"riddle"
		icon = ICON_RIDDLE
		display_name = "Загадать загадку"
		icon_color = Color(0.85, 0.7, 0.35)
		target_type = TargetType.UNIT
		target_team = TargetTeam.ENEMY
		cast_point = 0.3
		mana_costs = [90.0, 100.0, 110.0, 120.0]
		cooldowns = [16.0, 14.0, 12.0, 10.0]
		cast_ranges = [6.0]
		values = {
			"damage": [90.0, 150.0, 210.0, 270.0],
			"heal_reduction": [30.0, 40.0, 50.0, 60.0],
			"duration": [6.0, 7.0, 8.0, 9.0],
		}
		description = "Загадывает врагу загадку про два стула. Враг сам выбирает: " \
			+ "первый стул — {damage} магического урона, второй — лечение от союзников " \
			+ "слабее на {heal_reduction}% на {duration} сек."

	## Открытый вопрос для этой цели (или null).
	func get_question_for(unit: Unit) -> RiddleQuestion:
		for question in _open:
			if question.target == unit:
				return question
		return null

	func _on_cast(unit: Unit, _point: Vector3) -> void:
		var old := get_question_for(unit)
		if old != null:
			_resolve(old, randi() % 2)
		var question := RiddleQuestion.new()
		question.riddle = self
		question.target = unit
		question.damage = get_value("damage")
		question.heal_reduction = get_value("heal_reduction") / 100.0
		question.duration = get_value("duration")
		_open.append(question)
		question.display = AuthorityFx.ChairsDisplay.new()
		question.display.setup(question)
		unit.get_parent().add_child(question.display)
		SoundFx.play(unit, SOUND_CHAIRS_APPEAR)
		question.think_sound = SoundFx.play_loop(unit, SOUND_THINK_LOOP)
		var claimed := false
		for answerer in answerers.duplicate():
			if answerer.is_valid() and answerer.call(question):
				claimed = true
				break
		question.time_left = ANSWER_TIME if claimed else THINK_TIME

	func _on_tick(delta: float) -> void:
		for question in _open.duplicate():
			if not is_instance_valid(question.target) or question.target.is_dead:
				_open.erase(question)
				question.chair = -2
				question.stop_thinking()
				if is_instance_valid(question.display):
					SoundFx.play_at(question.display, question.display.global_position, SOUND_RIDDLE_CANCEL)
					question.display.vanish()
				continue
			question.time_left -= delta
			if question.time_left <= 0.0:
				_resolve(question, randi() % 2)

	func _resolve(question: RiddleQuestion, chair: int) -> void:
		if not question.is_open():
			return
		question.chair = chair
		_open.erase(question)
		question.stop_thinking()
		var target := question.target
		if is_instance_valid(target):
			SoundFx.play(target, SOUND_CHAIR_DAMAGE if chair == Chair.DAMAGE else SOUND_CHAIR_NO_HEAL)
		if Unit.is_valid_target(target):
			if chair == Chair.DAMAGE:
				deal_damage(target, question.damage)
			else:
				RiddleCurse.new(owner, question.duration, question.heal_reduction).apply_to(target)
		if is_instance_valid(question.display):
			question.display.show_choice(chair)
		question.resolved.emit(chair)


## Загадка, на которую цель ещё не ответила.
class RiddleQuestion extends RefCounted:
	signal resolved(chair: int)
	var riddle: Riddle = null
	var target: Unit = null
	var damage := 0.0
	var heal_reduction := 0.0
	var duration := 0.0
	var time_left := 0.0
	## -1 — ещё думает, -2 — отменена (цель умерла), иначе Riddle.Chair.
	var chair := -1
	var display: AuthorityFx.ChairsDisplay = null
	## Скрип стульев над целью, пока она думает.
	var think_sound: AudioStreamPlayer3D = null

	func is_open() -> bool:
		return chair == -1

	func stop_thinking() -> void:
		SoundFx.fade_out(think_sound, THINK_LOOP_FADE)
		think_sound = null

	## Ответ цели: Riddle.Chair.DAMAGE или Riddle.Chair.NO_HEAL.
	func answer(p_chair: int) -> void:
		if is_open() and riddle != null:
			riddle._resolve(self, clampi(p_chair, 0, 1))

	func get_time_fraction() -> float:
		return clampf(time_left / Riddle.ANSWER_TIME, 0.0, 1.0)


## Второй стул: лечение от союзников слабее.
class RiddleCurse extends Modifier:
	var reduction := 0.0

	func _init(p_source: Unit, p_duration: float, p_reduction: float) -> void:
		super(&"riddle_no_heal", p_source, p_duration)
		reduction = p_reduction
		named("Второй стул: лечение от союзников −%d%%" % roundi(p_reduction * 100.0))
		icon = ICON_RIDDLE
		as_debuff(Color(0.45, 0.75, 0.3))

	func modify_incoming_heal(amount: float, healer: Unit, unit: Unit) -> float:
		return amount * (1.0 - reduction) if unit.is_ally_helper(healer) else amount


# =====================================================================================
# W — Загнать под шконку
# =====================================================================================

class UnderTheBunk extends Ability:
	func _init() -> void:
		id = &"under_the_bunk"
		icon = ICON_UNDER_THE_BUNK
		display_name = "Загнать под шконку"
		icon_color = Color(0.5, 0.42, 0.32)
		target_type = TargetType.UNIT
		target_team = TargetTeam.ANY
		cast_point = 0.2
		mana_costs = [80.0, 90.0, 100.0, 110.0]
		cooldowns = [20.0, 18.0, 16.0, 14.0]
		cast_ranges = [5.0]
		values = {
			"ally_duration": [1.5, 2.0, 2.5, 3.0],
			"speed_bonus": [20.0, 25.0, 30.0, 35.0],
			"enemy_duration": [1.2, 1.6, 2.0, 2.4],
		}
		description = "Загоняет под шконку. Себя или союзника — прячет на {ally_duration} сек: " \
			+ "неуязвим и недоступен, а потом выбегает на {speed_bonus}% быстрее. " \
			+ "Врага — выводит из боя на {enemy_duration} сек: ничего не может делать. " \
			+ "Двойное нажатие — на себя."

	func _on_cast(unit: Unit, _point: Vector3) -> void:
		var enemy := owner.is_enemy_of(unit)
		var duration := get_value("enemy_duration" if enemy else "ally_duration")
		var speed := 0.0 if enemy else get_value("speed_bonus") / 100.0
		BunkModifier.new(owner, duration, enemy, speed).apply_to(unit)


## Юнит под шконкой: неуязвим и ничего не может делать, модель спрятана.
## У врага это негативный эффект (его снимает иммунитет), у своих — спасение.
class BunkModifier extends Modifier:
	var speed_bonus := 0.0
	var _bunk: Node3D = null
	var _on_enemy := false

	func _init(p_source: Unit, p_duration: float, on_enemy: bool, p_speed_bonus: float) -> void:
		super(&"under_the_bunk", p_source, p_duration)
		speed_bonus = p_speed_bonus
		_on_enemy = on_enemy
		with_state(Unit.State.STUNNED)
		with_state(Unit.State.INVULNERABLE)
		icon = ICON_UNDER_THE_BUNK
		if on_enemy:
			named("Под шконкой")
			as_debuff(Color(0.55, 0.45, 0.35))
		else:
			named("Отсиживается под шконкой")
			icon_color = Color(0.55, 0.45, 0.35)

	func on_applied(unit: Unit) -> void:
		super(unit)
		AuthorityFx.set_model_visible(unit, false)
		SoundFx.play_at(unit, unit.global_position, SOUND_BUNK_DROP)
		if _on_enemy:
			SoundFx.play_at(unit, unit.global_position, SOUND_BUNK_LOCK)
		var parent := unit.get_parent() as Node3D
		if parent != null:
			_bunk = AuthorityFx.make_bunk()
			parent.add_child(_bunk)
			_bunk.global_position = unit.global_position
			_bunk.rotation.y = unit.rotation.y
			# Шконка падает сверху.
			var ground := unit.global_position
			_bunk.position.y += 2.2
			var tween := _bunk.create_tween()
			tween.tween_property(_bunk, "position:y", ground.y, 0.28) \
				.set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
			tween.tween_callback(func() -> void:
				if is_instance_valid(parent):
					BuildingKit.spawn_dust(parent, ground + Vector3(0, 0.2, 0), Color(0.7, 0.64, 0.55), 0.9, 18))

	func on_removed(unit: Unit) -> void:
		super(unit)
		if is_instance_valid(unit) and unit.is_inside_tree():
			SoundFx.play_at(unit, _bunk.global_position if is_instance_valid(_bunk) else unit.global_position,
				SOUND_BUNK_EXIT)
		if is_instance_valid(unit):
			AuthorityFx.set_model_visible(unit, true)
			if speed_bonus > 0.0 and not unit.is_dead:
				SoundFx.play(unit, SOUND_BUNK_ESCAPE)
				Modifier.new(&"bunk_escape", source, 2.5).named("Выбежал из-под шконки") \
					.with_percent(Unit.Stat.MOVE_SPEED, speed_bonus).apply_to(unit)
		if is_instance_valid(_bunk):
			var bunk := _bunk
			var tween := bunk.create_tween()
			tween.tween_property(bunk, "position:y", bunk.position.y + 0.4, 0.15)
			tween.tween_property(bunk, "scale", Vector3.ONE * 0.01, 0.2)
			tween.tween_callback(bunk.queue_free)
		_bunk = null


# =====================================================================================
# E — Погонять чефир
# =====================================================================================

class Chifir extends Ability:
	const TICK := 0.25

	func _init() -> void:
		id = &"chifir"
		icon = ICON_CHIFIR
		display_name = "Погонять чефир"
		icon_color = Color(0.55, 0.32, 0.18)
		target_type = TargetType.UNIT
		target_team = TargetTeam.ALLY
		cast_point = 0.2
		mana_costs = [70.0, 80.0, 90.0, 100.0]
		cooldowns = [24.0, 21.0, 18.0, 15.0]
		cast_ranges = [3.0]
		values = {
			"duration": [2.0],
			"heal": [100.0, 150.0, 200.0, 250.0],
			"damage_reduction": [30.0, 40.0, 50.0, 60.0],
		}
		description = "Гоняет чефир с союзным героем. {duration} сек оба ничего не делают, " \
			+ "но на них не действуют негативные эффекты, урон по ним меньше на " \
			+ "{damage_reduction}%, и каждый лечится на {heal} здоровья. Нужен союзный герой."

	## Только другой союзный герой — одному чефир не гонят.
	func is_valid_target(unit: Unit) -> bool:
		return super(unit) and unit is Hero and unit != owner

	func _on_cast(unit: Unit, _point: Vector3) -> void:
		var duration := get_value("duration")
		var reduction := get_value("damage_reduction") / 100.0
		var heal := get_value("heal")
		var kettle_at := (owner.global_position + unit.global_position) * 0.5
		SoundFx.play_at(owner, kettle_at, SOUND_CHIFIR_CAST)
		SoundFx.play_at(owner, kettle_at, SOUND_CHIFIR_BREW)
		for drinker: Unit in [owner, unit]:
			ChifirModifier.new(owner, duration, reduction, heal * TICK / duration, TICK).apply_to(drinker)
			CombatFx.cast_burst(drinker, Color(1.0, 0.72, 0.3))
		var parent := owner.get_parent() as Node3D
		if parent != null:
			var kettle := AuthorityFx.make_kettle()
			parent.add_child(kettle)
			kettle.global_position = kettle_at
			var tween := kettle.create_tween()
			tween.tween_interval(duration)
			tween.tween_callback(func() -> void: SoundFx.play_at(kettle, kettle_at, SOUND_CHIFIR_END))
			tween.tween_property(kettle, "scale", Vector3.ONE * 0.01, 0.25)
			tween.tween_callback(kettle.queue_free)


## Гоняет чефир: ничего не делает, но иммунитет к негативным эффектам,
## меньше урона и лечение. Существующие негативные эффекты снимаются.
class ChifirModifier extends Modifier:
	var _mug: Node3D = null

	func _init(p_source: Unit, p_duration: float, reduction: float, heal_per_tick: float, interval: float) -> void:
		super(&"chifir", p_source, p_duration)
		icon = ICON_CHIFIR
		icon_color = Color(0.85, 0.6, 0.3)
		named("Гоняет чефир")
		with_state(Unit.State.STUNNED)
		with_state(Unit.State.DEBUFF_IMMUNE)
		with_bonus(Unit.Stat.DAMAGE_REDUCTION, reduction)
		with_periodic_heal(heal_per_tick, interval)

	func on_applied(unit: Unit) -> void:
		super(unit)
		unit.purge(false, true)
		_mug = AuthorityFx.make_mug()
		# Authority держит кружку в руке, остальным она висит перед лицом.
		var holder := (unit as Authority).get_mug_holder() if unit is Authority else null
		if holder != null:
			holder.add_child(_mug)
		else:
			_mug.position = Vector3(0, 1.35, -0.5)
			unit.add_child(_mug)
		_mug.scale = Vector3.ONE * 0.05
		_mug.create_tween().tween_property(_mug, "scale", Vector3.ONE, 0.2) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)

	func on_removed(unit: Unit) -> void:
		super(unit)
		if is_instance_valid(_mug):
			var mug := _mug
			var tween := mug.create_tween()
			tween.tween_property(mug, "scale", Vector3.ONE * 0.01, 0.2)
			tween.tween_callback(mug.queue_free)
		_mug = null


# =====================================================================================
# R — Унизить
# =====================================================================================
# Цепь летит к врагу, Authority подтягивается по ней, бьёт, снимает с врага
# положительные эффекты и вешает «унижение»: союзники не могут его лечить, а кто
# полезет помогать (лечение, способность на него) — получит унижение и часть урона.

class Humiliate extends Ability:
	## Скорость полёта цепи и подтягивания (м/с).
	const CHAIN_SPEED := 30.0
	const PULL_SPEED := 22.0
	## Подтягивание обрывается, если цель убежала так далеко.
	const BREAK_DISTANCE := 16.0

	var _victim: Unit = null
	var _chain: AuthorityFx.ChainLine = null
	## 0 — ничего, 1 — цепь летит, 2 — подтягиваемся.
	var _phase := 0
	var _chain_length := 0.0
	var _damage := 0.0
	var _duration := 0.0
	var _transfer := 0.0
	var _pull_lock: Modifier = null
	var _pull_sound: AudioStreamPlayer3D = null
	## Где цепь держала цель в последний раз (там звучит обрыв).
	var _grab_point := Vector3.ZERO

	func _init() -> void:
		id = &"humiliate"
		icon = ICON_HUMILIATE
		display_name = "Унизить"
		icon_color = Color(0.55, 0.12, 0.12)
		target_type = TargetType.UNIT
		target_team = TargetTeam.ENEMY
		is_ultimate = true
		max_level = ULTIMATE_MAX_LEVEL
		cast_point = 0.3
		mana_costs = [150.0, 200.0, 250.0]
		cooldowns = [80.0, 70.0, 60.0]
		cast_ranges = [7.0, 8.0, 9.0]
		values = {
			"damage": [200.0, 300.0, 400.0],
			"duration": [5.0, 6.0, 7.0],
			"transfer": [40.0, 50.0, 60.0],
		}
		description = "Притягивается к вражескому герою цепью и наносит {damage} урона. Снимает с него " \
			+ "все положительные эффекты, и {duration} сек союзники не могут его лечить. Кто из " \
			+ "союзников попробует помочь — получит то же унижение и {transfer}% урона."

	func is_valid_target(unit: Unit) -> bool:
		return super(unit) and unit is Hero

	func is_pulling() -> bool:
		return _phase != 0

	func _on_cast(unit: Unit, _point: Vector3) -> void:
		_stop()
		_victim = unit
		_damage = get_value("damage")
		_duration = get_value("duration")
		_transfer = get_value("transfer") / 100.0
		_phase = 1
		_chain_length = 0.0
		# Пока тянется — ничего другого не делает.
		_pull_lock = Modifier.new(&"humiliate_pull", owner, 3.0).named("Тянет цепь")
		_pull_lock.icon = ICON_HUMILIATE
		_pull_lock.with_state(Unit.State.STUNNED)
		_pull_lock.apply_to(owner)
		(owner as Authority).model.pulling = true
		_chain = AuthorityFx.ChainLine.new()
		_chain.from_hero = owner as Authority
		_chain.to_unit = unit
		owner.get_parent().add_child(_chain)
		_grab_point = unit.global_position
		SoundFx.play(owner, SOUND_CHAIN_THROW)

	func _on_tick(delta: float) -> void:
		if _phase == 0:
			return
		if owner.is_dead or not Unit.is_valid_target(_victim) \
				or owner.flat_distance_to(_victim.global_position) > BREAK_DISTANCE:
			break_chain()
			return
		_grab_point = _victim.global_position
		var anchor := (owner as Authority).get_chain_anchor()
		var to_victim := _victim.global_position + Vector3(0, 1.1, 0) - anchor
		if _phase == 1:
			# Цепь летит к врагу.
			_chain_length += CHAIN_SPEED * delta
			_chain.reach = clampf(_chain_length / maxf(to_victim.length(), 0.01), 0.0, 1.0)
			if _chain.reach >= 1.0:
				_phase = 2
				_chain.wrapped = true
				SoundFx.play(_victim, SOUND_CHAIN_WRAP)
				_pull_sound = SoundFx.play_loop(owner, SOUND_PULL_LOOP)
				CombatFx.impact(_victim.get_parent() as Node3D, _victim.global_position + Vector3(0, 1.1, 0),
					Color(0.9, 0.2, 0.15), 0.25)
			return
		# Подтягиваемся по цепи.
		var flat := _victim.global_position - owner.global_position
		flat.y = 0.0
		var gap := owner.edge_distance_to(_victim)
		owner.rotation.y = atan2(-flat.x, -flat.z)
		var step := PULL_SPEED * delta
		if gap - step <= 0.25:
			owner.global_position += flat.normalized() * maxf(gap - 0.2, 0.0)
			_land()
			return
		owner.global_position += flat.normalized() * step

	## Долетели: удар, снятие баффов, унижение.
	func _land() -> void:
		var victim := _victim
		_stop()
		if not Unit.is_valid_target(victim):
			return
		SoundFx.play_at(owner, victim.global_position, SOUND_SLAM)
		victim.purge(true, false)
		deal_damage(victim, _damage)
		if victim.is_dead:
			return
		HumiliateModifier.new(owner, _duration, _damage, _transfer, {}).apply_to(victim)
		SoundFx.play(victim, SOUND_HUMILIATED)
		CombatFx.impact(victim.get_parent() as Node3D, victim.global_position + Vector3(0, 1.2, 0),
			Color(0.95, 0.2, 0.15), 0.45)
		(owner as Authority).model.play_attack()
		owner.order_attack(victim)

	## Цепь оборвалась: цель убежала, умерла или Authority погиб до удара.
	func break_chain() -> void:
		if _phase == 0:
			return
		if owner.is_inside_tree():
			SoundFx.play_at(owner, _grab_point, SOUND_CHAIN_BREAK)
		_stop()

	func _stop() -> void:
		_phase = 0
		_victim = null
		SoundFx.fade_out(_pull_sound, PULL_LOOP_FADE)
		_pull_sound = null
		if owner is Authority:
			(owner as Authority).model.pulling = false
		if _pull_lock != null:
			_pull_lock.expire()
			if is_instance_valid(owner):
				owner.remove_modifier(_pull_lock)
			_pull_lock = null
		if is_instance_valid(_chain):
			_chain.vanish()
		_chain = null


## Унижен: союзники не могут лечить, снят иммунитет к «помощи» — кто поможет,
## тот получит такое же унижение и часть урона ульты.
class HumiliateModifier extends Modifier:
	var damage := 0.0
	var transfer := 0.0
	## Общий список всех, кто уже «помог» (на все копии унижения одной ульты).
	var helpers := {}

	func _init(p_source: Unit, p_duration: float, p_damage: float, p_transfer: float, p_helpers: Dictionary) -> void:
		super(&"humiliated", p_source, p_duration)
		damage = p_damage
		transfer = p_transfer
		helpers = p_helpers
		icon = ICON_HUMILIATE
		named("Унижен: союзники не могут лечить")
		as_debuff(Color(0.8, 0.15, 0.15))
		with_fx(AuthorityFx.shame)

	func modify_incoming_heal(amount: float, healer: Unit, unit: Unit) -> float:
		return 0.0 if unit.is_ally_helper(healer) else amount

	func on_ally_help(unit: Unit, ally: Unit) -> void:
		if ally.kind == Unit.Kind.BUILDING or helpers.has(ally) or ally.is_dead:
			return
		helpers[ally] = true
		helpers[unit] = true
		var attacker: Unit = source if source != null and is_instance_valid(source) else null
		HumiliateModifier.new(attacker, maxf(remaining, 0.5), damage, transfer, helpers).apply_to(ally)
		ally.take_damage(damage * transfer, attacker, Unit.DamageType.MAGICAL)
		SoundFx.play(ally, SOUND_SHAME_SPREAD)
		if ally.get_parent() is Node3D:
			CombatFx.impact(ally.get_parent() as Node3D, ally.global_position + Vector3(0, 1.2, 0),
				Color(0.95, 0.2, 0.15), 0.35)


# =====================================================================================
# Внешний вид — AuthorityModel (authority_model.gd), эффекты — AuthorityFx (authority_fx.gd)
# =====================================================================================

func _build_visual() -> Node3D:
	return model.build()


## Середина между наручниками — откуда летит цепь ульты.
func get_chain_anchor() -> Vector3:
	return model.get_chain_anchor()


## Сокет в правой руке — туда ставится кружка чифира.
func get_mug_holder() -> Node3D:
	return model.get_mug_holder()


func _on_death(killer: Unit) -> void:
	super(killer)
	SoundFx.play_at(self, global_position, SOUND_DEATH)
	# Способности мёртвого не тикают — цепь обрываем сразу.
	if humiliate != null:
		humiliate.break_chain()
	model.on_death()
