class_name Inkwell
extends Hero
## Inkwell — осьминог-саппорт с чернильницей вместо шляпы и пером за «ухом».
## Интеллект, дальний бой: плюётся сгустками чернил из сифона.
##
##   Q  Объятия щупалец   — щупальце хватает врага и подтягивает; его можно сломать 4 атаками
##   W  Чернильное облако — враги в облаке промахиваются и замедлены
##   E  Отрезать щупальце — лечение за каждое щупальце, но медленнее ходишь; отрастают сами
##   R  Обвиться          — обвивает союзного героя: урон по нему идёт в Inkwell
##
## Щупальца — ресурс: их 8. Отрезанное (E) или сломанное врагом (Q) отрастает за
## REGROW_TIME сек; за каждое недостающее Inkwell ходит медленнее.
##
## Звуки — assets/heroes/inkwell/sounds (SoundFx, порядок — в README пака): шлепки щупалец
## в такт ползанию, плевок из сифона, всплеск в точке попадания; петли — на своих проигрывателях.
##
## Файлы героя: inkwell.gd — характеристики и способности (логика);
## inkwell_model.gd — модель и анимация (InkwellModel); inkwell_fx.gd — эффекты способностей (InkwellFx).

const TENTACLE_COUNT := 8
## За сколько секунд отрастает одно щупальце.
const REGROW_TIME := 20.0
## Насколько медленнее ходит за каждое недостающее щупальце.
const SLOW_PER_MISSING := 0.07

const SKIN_COLOR := Color(0.5, 0.3, 0.64)
const SKIN_DARK := Color(0.36, 0.2, 0.48)
const SPOT_COLOR := Color(0.68, 0.48, 0.82)
const SUCKER_COLOR := Color(0.95, 0.74, 0.8)
const INK_COLOR := Color(0.08, 0.07, 0.2)
const EYE_COLOR := Color(0.97, 0.96, 0.92)
const PUPIL_COLOR := Color(0.05, 0.05, 0.08)
const GLASS_COLOR := Color(0.2, 0.27, 0.5)
const CORK_COLOR := Color(0.62, 0.45, 0.28)
const QUILL_COLOR := Color(0.96, 0.94, 0.88)
const SHAFT_COLOR := Color(0.55, 0.4, 0.25)
## Сгусток чернил: фиолетовый, чтобы вспышка попадания была видна.
const SPIT_COLOR := Color(0.34, 0.2, 0.75)

const ICON_GRAB := preload("res://assets/heroes/inkwell/tentacle_grab.png")
const ICON_INK_CLOUD := preload("res://assets/heroes/inkwell/ink_cloud.png")
const ICON_CUT := preload("res://assets/heroes/inkwell/cut_tentacle.png")
const ICON_WRAP := preload("res://assets/heroes/inkwell/wrap_ally.png")

const SOUNDS := "res://assets/heroes/inkwell/sounds/"
const SOUND_DEATH := preload(SOUNDS + "death.wav")
const SOUND_LASH := preload(SOUNDS + "q_lash.wav")
const SOUND_GRAB := preload(SOUNDS + "q_grab.wav")
const SOUND_PULL_LOOP := preload(SOUNDS + "q_pull_loop.wav")
const SOUND_TENTACLE_BREAK := preload(SOUNDS + "q_break.wav")
const SOUND_TENTACLE_RELEASE := preload(SOUNDS + "q_release.wav")
const SOUND_CLOUD_THROW := preload(SOUNDS + "w_throw.wav")
const SOUND_CLOUD_LAND := preload(SOUNDS + "w_land.wav")
const SOUND_CLOUD_LOOP := preload(SOUNDS + "w_cloud_loop.wav")
const SOUND_CLOUD_MISS := preload(SOUNDS + "w_miss.wav")
const SOUND_CUT := preload(SOUNDS + "e_cut.wav")
const SOUND_CUT_HEAL := preload(SOUNDS + "e_heal.wav")
const SOUND_REGROW := preload(SOUNDS + "e_regrow.wav")
const SOUND_WRAP := preload(SOUNDS + "r_wrap.wav")
const SOUND_WRAP_LOOP := preload(SOUNDS + "r_wrap_loop.wav")
const SOUND_UNWRAP := preload(SOUNDS + "r_unwrap.wav")
static var SOUND_CRAWL := SoundFx.variants([preload(SOUNDS + "crawl_1.wav"),
	preload(SOUNDS + "crawl_2.wav"), preload(SOUNDS + "crawl_3.wav"), preload(SOUNDS + "crawl_4.wav")])
static var SOUND_SPIT := SoundFx.variants([preload(SOUNDS + "attack_spit_1.wav"),
	preload(SOUNDS + "attack_spit_2.wav"), preload(SOUNDS + "attack_spit_3.wav")])
static var SOUND_SPLAT := SoundFx.variants([preload(SOUNDS + "attack_splat_1.wav"),
	preload(SOUNDS + "attack_splat_2.wav"), preload(SOUNDS + "attack_splat_3.wav")])
static var SOUND_STRUCK := SoundFx.variants([preload(SOUNDS + "q_struck_1.wav"),
	preload(SOUNDS + "q_struck_2.wav")])
static var SOUND_ABSORB := SoundFx.variants([preload(SOUNDS + "r_absorb_1.wav"),
	preload(SOUNDS + "r_absorb_2.wav"), preload(SOUNDS + "r_absorb_3.wav")])
## Шлепки щупалец — тихо и «из-под ног» (SoundFx.play_near).
const CRAWL_VOLUME_DB := -4.0
## Щупальце долетает до врага — тогда звучит захват.
const GRAB_DELAY := 0.15

## Какие щупальца пропадают первыми, когда их отрезают: сначала задние.
const CUT_ORDER := [3, 4, 2, 5, 1, 6, 0, 7]

## Модель и анимация (inkwell_model.gd).
var model: InkwellModel = null
## Сколько щупалец на месте (остальные — обрубки).
var tentacles_left := TENTACLE_COUNT
## Щупальца, которые сейчас держат врага (Q): их индексы. На теле они спрятаны.
var _held: Array[int] = []
## Сколько осталось до отрастания каждого недостающего щупальца.
var _regrow: Array[float] = []
var _missing_modifier: Modifier = null
var grab: TentacleGrab = null
var wrap: WrapAlly = null


func _init() -> void:
	super()
	unit_name = "Inkwell"
	primary_attribute = Attribute.INTELLIGENCE
	base_strength = 19.0
	base_agility = 15.0
	base_intelligence = 22.0
	strength_gain = 2.0
	agility_gain = 1.4
	intelligence_gain = 3.1
	base_damage_min = 22.0
	base_damage_max = 28.0
	base_armor = 1.0
	base_attack_range = 5.5
	base_attack_time = 1.7
	attack_point = 0.4
	is_ranged = true
	projectile_speed = 12.0
	projectile_color = SPIT_COLOR
	base_move_speed = 2.9

	model = InkwellModel.new(self)
	grab = add_ability(TentacleGrab.new()) as TentacleGrab
	add_ability(InkCloud.new())
	add_ability(CutTentacle.new())
	wrap = add_ability(WrapAlly.new()) as WrapAlly


func _ready() -> void:
	super()
	attack_started.connect(func(_target: Unit) -> void: model.play_spit())
	attack_landed.connect(func(target: Unit, _damage: float) -> void:
		if is_instance_valid(target):
			SoundFx.play_at(self, target.global_position, SOUND_SPLAT))
	ability_cast.connect(func(_ability: Ability) -> void: model.play_cast())
	respawned.connect(_on_respawned_tentacles)


## Плевок звучит в момент выстрела из сифона.
func _release_attack(target: Unit) -> void:
	SoundFx.play(self, SOUND_SPIT)
	super(target)


func _process(delta: float) -> void:
	model.animate(delta)


func _physics_process(delta: float) -> void:
	super(delta)
	if is_dead or _regrow.is_empty():
		return
	for i in _regrow.size():
		_regrow[i] -= delta
	while not _regrow.is_empty() and _regrow[0] <= 0.0:
		_regrow.pop_front()
		tentacles_left = mini(tentacles_left + 1, TENTACLE_COUNT)
		_refresh_tentacles()
		SoundFx.play(self, SOUND_REGROW)
		var tip := get_tentacle_tip(get_back_tentacle(true))
		CombatFx.impact(get_parent() as Node3D, tip, SPOT_COLOR, 0.16)


func _on_death(killer: Unit) -> void:
	SoundFx.play_at(self, global_position, SOUND_DEATH)
	if grab != null:
		grab.finish(false)
	if wrap != null:
		wrap.finish()
	super(killer)


func is_wrapping() -> bool:
	return wrap != null and wrap.ally != null


## Откуда вылетают чернила (сифон).
func get_siphon_position() -> Vector3:
	return model.get_siphon_position()


## Поза «обвил союзника»: тело выше и меньше, щупальца поджаты, на союзнике — кольца.
func set_wrapped(on: bool, ally: Unit = null) -> void:
	model.set_wrapped(on, ally)


func _on_respawned_tentacles(_hero: Hero) -> void:
	tentacles_left = TENTACLE_COUNT
	_regrow.clear()
	_held.clear()
	_missing_modifier = null  # все эффекты снялись при смерти
	_refresh_tentacles()


# =====================================================================================
# Q — Объятия щупалец
# =====================================================================================
# Щупальце тянется к врагу, обвивает его и подтягивает к Inkwell. Цель не может
# двигаться, но может атаковать и колдовать. Щупальце — отдельная цель: 4 любых
# удара врагов (самой цели или её союзников) его ломают, и Inkwell его теряет.

class TentacleGrab extends Ability:
	const PULL_SPEED := 1.6
	## На каком расстоянии (между краями) цель перестаёт подтягиваться.
	const HOLD_DISTANCE := 0.8
	const BREAK_DISTANCE := 12.0
	const DAMAGE_INTERVAL := 0.5
	const HITS_TO_BREAK := 4

	var target: Unit = null
	var link: TentacleLink = null
	var _grip: Modifier = null
	var _line: InkwellFx.TentacleLine = null
	var _index := -1
	var _damage_timer := 0.0
	var _pull_sound: AudioStreamPlayer3D = null

	func _init() -> void:
		id = &"tentacle_grab"
		icon = ICON_GRAB
		display_name = "Объятия щупалец"
		icon_color = Color(0.6, 0.35, 0.75)
		target_type = TargetType.UNIT
		target_team = TargetTeam.ENEMY
		cast_point = 0.3
		mana_costs = [90.0, 100.0, 110.0, 120.0]
		cooldowns = [16.0, 14.0, 12.0, 10.0]
		cast_ranges = [5.5, 6.0, 6.5, 7.0]
		values = {
			"duration": [1.8, 2.2, 2.6, 3.0],
			"dps": [20.0, 30.0, 40.0, 50.0],
		}
		description = "Щупальце обвивает врага и тянет к Inkwell до {duration} сек, нанося " \
			+ "{dps} магического урона в секунду. Цель не может двигаться, но может бить и колдовать. " \
			+ "4 удара по щупальцу его ломают — оно отрастёт позже."

	func _unavailable_reason() -> String:
		if is_holding():
			return "Щупальце уже держит врага"
		var ink := owner as Inkwell
		if ink != null and ink.get_free_tentacles() <= 0:
			return "Нет свободных щупалец"
		return ""

	func is_holding() -> bool:
		return link != null

	func _on_cast(unit: Unit, _point: Vector3) -> void:
		var ink := owner as Inkwell
		SoundFx.play(owner, SOUND_LASH)
		_grip = Modifier.new(&"tentacle_grip", owner, get_value("duration")) \
			.named("Объятия щупалец: не может двигаться").as_debuff(Color(0.6, 0.35, 0.75)) \
			.with_state(Unit.State.ROOTED)
		_grip.icon = ICON_GRAB
		_grip.apply_to(unit)
		if not unit.modifiers.has(_grip):  # иммунитет к негативным эффектам
			_grip = null
			return
		target = unit
		_index = ink.hold_tentacle()
		link = TentacleLink.new()
		link.setup(owner, HITS_TO_BREAK)
		owner.get_parent().add_child(link)
		_place_link()
		link.died.connect(func(_dead: Unit, _killer: Unit) -> void: finish(true))
		link.hit.connect(func() -> void:
			if is_instance_valid(link):
				SoundFx.play_at(link, link.global_position, Inkwell.SOUND_STRUCK))
		_pull_sound = SoundFx.play_loop(unit, SOUND_PULL_LOOP)
		owner.get_tree().create_timer(GRAB_DELAY).timeout.connect(func() -> void:
			if is_instance_valid(unit) and unit.is_inside_tree():
				SoundFx.play(unit, SOUND_GRAB))
		_line = InkwellFx.TentacleLine.new()
		_line.setup(ink, _index, link, unit)
		owner.get_parent().add_child(_line)
		_damage_timer = DAMAGE_INTERVAL

	func _on_tick(delta: float) -> void:
		if link == null:
			return
		if not is_instance_valid(target) or target.is_dead or target.is_invulnerable() \
				or not target.modifiers.has(_grip) \
				or owner.flat_distance_to(target.global_position) > BREAK_DISTANCE:
			finish(false)
			return
		var gap := target.edge_distance_to(owner)
		if gap > HOLD_DISTANCE:
			var to_owner := owner.global_position - target.global_position
			to_owner.y = 0.0
			target.global_position += to_owner.normalized() * minf(PULL_SPEED * delta, gap - HOLD_DISTANCE)
		_place_link()
		_damage_timer -= delta
		if _damage_timer <= 0.0:
			_damage_timer += DAMAGE_INTERVAL
			deal_damage(target, get_value("dps") * DAMAGE_INTERVAL)

	## Щупальце-цель — сбоку от врага, со стороны Inkwell (чтобы по нему можно было кликнуть).
	func _place_link() -> void:
		var to_owner := owner.global_position - target.global_position
		to_owner.y = 0.0
		var side := to_owner.normalized() if to_owner.length() > 0.01 else Vector3.FORWARD
		link.global_position = target.global_position + side * (target.collision_radius + 0.45)

	## Конец хватки: broken — щупальце сломали (Inkwell его теряет), иначе оно втягивается.
	func finish(broken: bool) -> void:
		if link == null:
			return
		var old_link := link
		link = null
		SoundFx.fade_out(_pull_sound, 0.1)
		_pull_sound = null
		if is_instance_valid(old_link) and old_link.is_inside_tree():
			SoundFx.play_at(old_link, old_link.global_position,
				SOUND_TENTACLE_BREAK if broken else SOUND_TENTACLE_RELEASE)
		if _grip != null and is_instance_valid(target) and target.modifiers.has(_grip):
			target.remove_modifier(_grip)
		_grip = null
		var ink := owner as Inkwell
		if broken:
			ink.lose_tentacle(_index)
			CombatFx.impact(owner.get_parent() as Node3D, old_link.global_position + Vector3(0, 0.6, 0),
				Inkwell.SPIT_COLOR, 0.3)
		else:
			ink.release_tentacle(_index)
		if is_instance_valid(_line):
			_line.vanish(broken)
		_line = null
		if is_instance_valid(old_link):
			old_link.retire()
		target = null


## Щупальце-цель: 4 удара врага ломают его (урон не важен). Своими не бьётся.
class TentacleLink extends Unit:
	signal hit
	const RETIRE_DELAY := 3.0

	func setup(p_owner: Unit, hits: int) -> void:
		unit_name = "Щупальце"
		team = p_owner.team
		kind = Kind.WARD
		base_max_health = float(hits)
		base_health_regen = 0.0
		base_max_mana = 0.0
		base_armor = 0.0
		collision_radius = 0.35

	func take_damage(amount: float, source: Unit, damage_type: DamageType = DamageType.PHYSICAL) -> float:
		if is_dead or amount <= 0.0 or is_invulnerable():
			return 0.0
		if source != null and is_instance_valid(source) and source.team == team:
			return 0.0
		health -= 1.0
		if source != null and is_instance_valid(source):
			last_attacker = source
		damaged.emit(self, 1.0, source, damage_type)
		health_changed.emit(health, get_max_health())
		hit.emit()
		if health <= 0.0:
			die(source)
		return 1.0

	## Убрать щупальце. Как с крипами: сначала «мёртвое» (кто его бил — бросит),
	## удаляется позже, чтобы ни у кого не осталось ссылки на удалённый узел.
	func retire() -> void:
		is_dead = true
		health = 0.0
		remove_from_group("units")
		if is_inside_tree():
			get_tree().create_timer(RETIRE_DELAY).timeout.connect(queue_free)
		else:
			queue_free()


# =====================================================================================
# W — Чернильное облако
# =====================================================================================
# Сгусток чернил летит в точку и растекается облаком. Враги внутри (и полсекунды
# после выхода) промахиваются атаками и ходят медленнее.

class InkCloud extends Ability:
	func _init() -> void:
		id = &"ink_cloud"
		icon = ICON_INK_CLOUD
		display_name = "Чернильное облако"
		icon_color = Color(0.3, 0.24, 0.62)
		target_type = TargetType.POINT
		target_team = TargetTeam.ENEMY
		aoe_radius = 2.4
		cast_point = 0.3
		mana_costs = [80.0, 90.0, 100.0, 110.0]
		cooldowns = [18.0, 16.0, 14.0, 12.0]
		cast_ranges = [7.0]
		values = {
			"duration": [4.0, 5.0, 6.0, 7.0],
			"miss": [25.0, 35.0, 45.0, 55.0],
			"slow": [15.0, 20.0, 25.0, 30.0],
		}
		description = "Выпускает облако чернил на {duration} сек. Враги в нём промахиваются " \
			+ "атаками с шансом {miss}% и ходят на {slow}% медленнее."

	func _on_cast(_unit: Unit, point: Vector3) -> void:
		var cloud := InkCloudArea.new()
		cloud.caster = owner
		cloud.radius = aoe_radius
		cloud.duration = get_value("duration")
		cloud.miss = get_value("miss") / 100.0
		cloud.slow = get_value("slow") / 100.0
		cloud.from = (owner as Inkwell).get_siphon_position()
		cloud.place(owner.get_parent(), point)
		SoundFx.play(owner, SOUND_CLOUD_THROW)


## Само облако: пока летит сгусток, зона взводится; потом враги в облаке
## промахиваются и ходят медленнее. Картинка — InkwellFx.CloudFx.
class InkCloudArea extends AreaEffect:
	const TICK := 0.2
	## Сколько держится эффект после выхода из облака.
	const LINGER := 0.5
	const FLIGHT_TIME := 0.35
	const FADE_TIME := 0.6

	var miss := 0.25
	var slow := 0.15
	## Откуда вылетает сгусток (сифон Inkwell).
	var from := Vector3.ZERO
	## Чьи промахи уже слушаем (звук промаха в облаке).
	var _listening := {}

	func _init() -> void:
		arm_time = FLIGHT_TIME
		tick_interval = TICK
		# В облаке — если в нём хотя бы половина тела.
		edge_overlap = 0.5
		with_fx(InkwellFx.ink_cloud)

	func _on_start() -> void:
		add_to_group("ink_clouds")

	func _on_armed() -> void:
		if fx is InkwellFx.CloudFx:
			(fx as InkwellFx.CloudFx).land()
		CombatFx.impact(get_parent() as Node3D, global_position + Vector3(0, 0.4, 0), Inkwell.SPIT_COLOR,
			0.35, get_caster())
		SoundFx.play_at(self, global_position, SOUND_CLOUD_LAND)

	func _on_tick(units: Array[Unit]) -> void:
		var attacker := get_caster()
		if attacker == null:
			return
		for unit in units:
			var blind := Modifier.new(&"ink_blind", attacker, LINGER) \
				.named("Чернила: промах %d%%, скорость −%d%%" % [roundi(miss * 100.0), roundi(slow * 100.0)]) \
				.as_debuff(Color(0.3, 0.24, 0.62)) \
				.with_bonus(Unit.Stat.MISS_CHANCE, miss) \
				.with_percent(Unit.Stat.MOVE_SPEED, -slow)
			blind.icon = Inkwell.ICON_INK_CLOUD
			blind.apply_to(unit)
			# Промахиваются только те, кто атакует (Actor); у щупалец и т.п. сигнала нет.
			if not _listening.has(unit) and unit.has_signal(&"attack_missed"):
				_listening[unit] = true
				unit.attack_missed.connect(_on_blinded_miss.bind(unit))

	func _fx_fade_time(_expired: bool) -> float:
		return FADE_TIME

	## Промах ослеплённого врага — глухой «пф» у него.
	func _on_blinded_miss(_target: Unit, unit: Unit) -> void:
		if is_instance_valid(unit) and Modifier.find_on(unit, &"ink_blind") != null:
			SoundFx.play(unit, SOUND_CLOUD_MISS)


# =====================================================================================
# R — Обвиться
# =====================================================================================
# Inkwell обвивается вокруг союзного героя и едет на нём. Весь урон по союзнику
# получает Inkwell (со своей бронёй и сопротивлением). Колдовать можно, «Отрезать
# щупальце» перезаряжается быстрее. По окончании — отцепляется рядом.

class WrapAlly extends Ability:
	## Где сидит Inkwell: чуть позади союзника.
	const BACK_OFFSET := 0.3

	var ally: Hero = null
	var _ally_mod: Modifier = null
	var _self_mod: Modifier = null
	var _sound: AudioStreamPlayer3D = null

	func _init() -> void:
		id = &"wrap_ally"
		icon = ICON_WRAP
		display_name = "Обвиться"
		icon_color = Color(0.55, 0.75, 0.9)
		target_type = TargetType.UNIT
		target_team = TargetTeam.ALLY
		is_ultimate = true
		max_level = ULTIMATE_MAX_LEVEL
		cast_point = 0.2
		mana_costs = [125.0, 175.0, 225.0]
		cooldowns = [90.0, 75.0, 60.0]
		cast_ranges = [3.0]
		values = {
			"duration": [6.0, 8.0, 10.0],
			"e_cooldown": [50.0, 40.0, 30.0],
		}
		description = "Обвивается вокруг союзного героя на {duration} сек: весь урон по нему " \
			+ "получает Inkwell. Можно колдовать; «Отрезать щупальце» перезаряжается " \
			+ "за {e_cooldown}% от обычного."

	func is_valid_target(unit: Unit) -> bool:
		return super(unit) and unit is Hero and unit != owner

	func _unavailable_reason() -> String:
		return "Уже обвил союзника" if ally != null else ""

	## Во сколько раз короче перезарядка E (1 — обычная).
	func get_e_cooldown_factor() -> float:
		return get_value("e_cooldown") / 100.0 if ally != null else 1.0

	func _on_cast(unit: Unit, _point: Vector3) -> void:
		var duration := get_value("duration")
		_ally_mod = WrappedModifier.new(owner, duration).apply_to(unit)
		if _ally_mod == null or not unit.modifiers.has(_ally_mod):
			_ally_mod = null
			return
		ally = unit as Hero
		# Сидит на спине союзника — с ним не сталкивается (PHASED).
		_self_mod = Modifier.new(&"wrapping", owner, duration).named("Обвил союзника") \
			.with_state(Unit.State.ROOTED).with_state(Unit.State.PHASED)
		_self_mod.icon_color = icon_color
		_self_mod.icon = ICON_WRAP
		_self_mod.apply_to(owner)
		var ink := owner as Inkwell
		ink.set_wrapped(true, ally)
		# Уже идущая перезарядка E тоже ускоряется.
		var cut := owner.get_ability(2)
		if cut != null:
			cut.cooldown_left *= get_e_cooldown_factor()
		_attach()
		CombatFx.impact(owner.get_parent() as Node3D, ally.global_position + Vector3(0, 1.0, 0), icon_color, 0.3)
		SoundFx.play(ally, SOUND_WRAP)
		_sound = SoundFx.play_loop(ally, SOUND_WRAP_LOOP)
		if not ally.damage_redirected.is_connected(_on_damage_redirected):
			ally.damage_redirected.connect(_on_damage_redirected)

	## Урон по союзнику ушёл в Inkwell — мягкий толчок у союзника.
	func _on_damage_redirected(unit: Unit, amount: float, redirect_to: Unit) -> void:
		if redirect_to == owner and amount > 0.0:
			SoundFx.play(unit, Inkwell.SOUND_ABSORB)

	func _on_tick(_delta: float) -> void:
		if ally == null:
			return
		if owner.is_dead or not is_instance_valid(ally) or ally.is_dead \
				or not ally.modifiers.has(_ally_mod) or not owner.modifiers.has(_self_mod):
			finish()
			return
		_attach()

	## Inkwell едет на союзнике: позиция — за спиной, поворот свой (чтобы колдовать).
	func _attach() -> void:
		owner.global_position = ally.global_position + ally.global_basis.z.normalized() * BACK_OFFSET

	func finish() -> void:
		if ally == null:
			return
		var old_ally := ally
		ally = null
		SoundFx.fade_out(_sound, 0.2)
		_sound = null
		if is_instance_valid(old_ally):
			if old_ally.damage_redirected.is_connected(_on_damage_redirected):
				old_ally.damage_redirected.disconnect(_on_damage_redirected)
			SoundFx.play(old_ally, SOUND_UNWRAP)
		if is_instance_valid(old_ally) and old_ally.modifiers.has(_ally_mod):
			old_ally.remove_modifier(_ally_mod)
		if owner.modifiers.has(_self_mod):
			owner.remove_modifier(_self_mod)
		_ally_mod = null
		_self_mod = null
		(owner as Inkwell).set_wrapped(false)
		if is_instance_valid(old_ally) and not owner.is_dead:
			owner.global_position = old_ally.global_position + old_ally.global_basis.z.normalized() * 1.1


## На союзнике: урон по нему уходит в Inkwell.
class WrappedModifier extends Modifier:
	func _init(p_source: Unit, p_duration: float) -> void:
		super(&"wrapped_by_inkwell", p_source, p_duration)
		named("Inkwell обвил: урон получает он")
		icon_color = Color(0.55, 0.75, 0.9)
		icon = ICON_WRAP

	func redirect_damage(_unit: Unit) -> Unit:
		if source != null and is_instance_valid(source) and not source.is_dead:
			return source
		return null


# =====================================================================================
# E — Отрезать щупальце
# =====================================================================================

class CutTentacle extends Ability:
	func _init() -> void:
		id = &"cut_tentacle"
		icon = ICON_CUT
		display_name = "Отрезать щупальце"
		icon_color = Color(0.9, 0.55, 0.6)
		target_type = TargetType.NO_TARGET
		cast_point = 0.1
		mana_costs = [20.0]
		cooldowns = [7.0, 6.0, 5.0, 4.0]
		values = {
			"heal": [70.0, 100.0, 130.0, 160.0],
		}
		description = "Отрезает своё щупальце и лечится на {heal}. Пока щупальце не отрастёт " \
			+ "(%d сек), Inkwell ходит на %d%% медленнее за каждое недостающее." \
			% [roundi(Inkwell.REGROW_TIME), roundi(Inkwell.SLOW_PER_MISSING * 100.0)]

	func _unavailable_reason() -> String:
		var ink := owner as Inkwell
		if ink != null and ink.get_free_tentacles() <= 0:
			return "Нет свободных щупалец"
		return ""

	## Обвив союзника (R), Inkwell режет щупальца чаще.
	func get_cooldown(for_level := -1) -> float:
		var base := super(for_level)
		var ink := owner as Inkwell
		if ink != null and ink.wrap != null:
			base *= ink.wrap.get_e_cooldown_factor()
		return base

	func _on_cast(_unit: Unit, _point: Vector3) -> void:
		var ink := owner as Inkwell
		var index := ink.get_back_tentacle()
		var at := ink.get_tentacle_root(index)
		var yaw := ink.global_rotation.y + (index + 0.5) * TAU / Inkwell.TENTACLE_COUNT
		if not ink.lose_tentacle():
			return
		owner.heal(get_value("heal"), owner)
		SoundFx.play(owner, SOUND_CUT)
		SoundFx.play(owner, SOUND_CUT_HEAL)
		var parent := owner.get_parent() as Node3D
		InkwellFx.drop_severed(parent, at, yaw)
		CombatFx.impact(parent, at + Vector3(0, 0.4, 0), Color(0.45, 1.0, 0.55), 0.28)



# =====================================================================================
# Щупальца: сколько их и где кончики
# =====================================================================================

## Свободные щупальца: целые и не занятые хватанием.
func get_free_tentacles() -> int:
	return tentacles_left - _held.size()


## Потерять щупальце (отрезал сам или сломали). held_index — если это было
## щупальце, которое держало врага. Отрастёт через REGROW_TIME.
func lose_tentacle(held_index := -1) -> bool:
	_held.erase(held_index)
	if tentacles_left <= 0:
		_refresh_tentacles()
		return false
	tentacles_left -= 1
	_regrow.append(REGROW_TIME)
	_refresh_tentacles()
	return true


## Занять переднее свободное щупальце (оно «уходит» хватать). Возвращает его индекс.
func hold_tentacle() -> int:
	var index := get_front_tentacle()
	_held.append(index)
	_update_tentacle_visuals()
	return index


## Щупальце вернулось на место.
func release_tentacle(index: int) -> void:
	_held.erase(index)
	_update_tentacle_visuals()


## Сколько щупалец оставить (для тестов и снимков).
func set_tentacles(count: int) -> void:
	tentacles_left = clampi(count, 0, TENTACLE_COUNT)
	_refresh_tentacles()


## Замедление за недостающие щупальца и вид модели.
func _refresh_tentacles() -> void:
	var missing := TENTACLE_COUNT - tentacles_left
	if missing <= 0:
		if _missing_modifier != null:
			remove_modifier(_missing_modifier)
			_missing_modifier = null
	elif not is_dead:
		if _missing_modifier == null or not modifiers.has(_missing_modifier):
			_missing_modifier = Modifier.new(&"missing_tentacles", self, -1.0)
			_missing_modifier.icon_color = Color(0.9, 0.55, 0.6)
			_missing_modifier.icon = ICON_CUT
			_missing_modifier.apply_to(self)
		_missing_modifier.percent_bonuses[Unit.Stat.MOVE_SPEED] = -SLOW_PER_MISSING * missing
		invalidate_stats()
		_missing_modifier.display_name = "Не хватает щупалец: %d (скорость −%d%%)" \
			% [missing, roundi(SLOW_PER_MISSING * missing * 100.0)]
	_update_tentacle_visuals()


## Показать на модели, сколько щупалец целы и какие заняты.
func _update_tentacle_visuals() -> void:
	model.update_tentacles(tentacles_left, _held)


## Щупальце index целое (не обрубок): обрубками становятся первые по CUT_ORDER.
func _is_whole_tentacle(index: int) -> bool:
	return CUT_ORDER.find(index) >= TENTACLE_COUNT - tentacles_left


func _is_free_tentacle(index: int) -> bool:
	return index >= 0 and index < TENTACLE_COUNT and _is_whole_tentacle(index) and not _held.has(index)


## Самое заднее свободное щупальце — его не жалко отрезать (any — и занятые, и обрубки).
func get_back_tentacle(any := false) -> int:
	for index: int in CUT_ORDER:
		if any or _is_free_tentacle(index):
			return index
	return CUT_ORDER[0]


## Где растёт щупальце (мировые координаты).
func get_tentacle_root(index: int) -> Vector3:
	return model.get_tentacle_root(index)


## Мировая позиция кончика щупальца (для хватания, эффектов).
func get_tentacle_tip(index: int) -> Vector3:
	return model.get_tentacle_tip(index)


## Переднее свободное щупальце — им удобно хватать.
func get_front_tentacle() -> int:
	for i in [0, 7, 1, 6, 2, 5, 3, 4]:
		if _is_free_tentacle(i):
			return i
	return 0


# =====================================================================================
# Внешний вид — InkwellModel (inkwell_model.gd), эффекты — InkwellFx (inkwell_fx.gd)
# =====================================================================================

func _build_visual() -> Node3D:
	var visual := model.build()
	_update_tentacle_visuals()
	return visual
