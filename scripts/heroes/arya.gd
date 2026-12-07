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
## Касание земли в клипе run (сек): правая и левая нога в самой нижней точке.
const STEP_TIMES: Array[float] = [0.01, 0.31]
## Шаги — тихо и «из-под ног» (SoundFx.play_near).
const STEP_VOLUME_DB := -4.0
## За сколько гаснет петля метки, когда маску сняли.
const MARK_LOOP_FADE := 0.2

var needle: Needle = null
var faces: ThousandFaces = null

## Свои Q/W/E, пока на их месте украденные (null — слот не украден).
var _own_abilities: Array[Ability] = []
var _stolen_time_left := 0.0
var stolen_from := ""

var _body: Node3D = null
var _rock: Node3D = null
var _cloak: MeshInstance3D = null
var _mask: Node3D = null
var _face_ring: MeshInstance3D = null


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

	add_ability(SummonWolfhound.new())
	add_ability(WaterDance.new())
	needle = add_ability(Needle.new()) as Needle
	faces = add_ability(ThousandFaces.new()) as ThousandFaces
	_own_abilities.resize(STOLEN_SLOTS)


func _ready() -> void:
	super()
	attack_started.connect(_on_attack_started_anim)
	ability_cast.connect(_on_ability_cast_anim)
	respawned.connect(_on_respawned_anim)
	_animation.animation_finished.connect(_on_visual_animation_finished)
	_play_visual(&"idle")


func _physics_process(delta: float) -> void:
	super(delta)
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


func _process(delta: float) -> void:
	_animate(delta)


# --- Пассивные бонусы ------------------------------------------------------------
# Пассивки вроде «Водяного танца» сами являются источниками бонусов (как предметы):
# так они не пропадают после смерти и действуют, даже пока слот занят украденной.

func get_bonus_sources() -> Array:
	var sources := super()
	for ability in _get_all_abilities():
		if ability.is_learned() and ability.has_method("get_bonus"):
			sources.append(ability)
	return sources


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
	badge.apply_to(self)
	_set_disguise(_guess_hero_color(victim))


## Вернуть свои Q/W/E.
func restore_abilities(with_sound := true) -> void:
	if with_sound and not is_dead and _own_abilities.any(func(own: Ability) -> bool: return own != null):
		SoundFx.play(self, SOUND_RESTORE)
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
	_set_disguise(null)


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
	_dress_dagger(projectile, crit)
	# Свист летит вместе с кинжалом.
	SoundFx.play_following(projectile, SOUND_THROW)
	if crit:
		SoundFx.play_following(projectile, SOUND_NEEDLE_THROW)
	# Снаряд и кинжал в руке меняются местами в один игровой кадр.
	if _animation != null and _animation.current_animation == &"attack_throw":
		_throw_released = true
		_hand_dagger.hide()


func _play_hit_sound(hit: Unit, crit: bool) -> void:
	if hit == null or not is_instance_valid(hit):
		return
	SoundFx.play_at(hit, hit.global_position, SOUND_HIT)
	if crit:
		SoundFx.play_at(hit, hit.global_position, SOUND_NEEDLE_HIT)


## Шарик-снаряд превращаем в кувыркающийся кинжал (усиленный — крупный и красный).
func _dress_dagger(projectile: Projectile, crit: bool) -> void:
	var sphere := projectile.get_node_or_null("Visual") as Node3D
	if sphere != null:
		sphere.visible = false
	var dagger := Node3D.new()
	var blade := _mesh(_box(Vector3(0.05, 0.02, 0.32)), CRIT_COLOR if crit else DAGGER_COLOR, Vector3(0, 0, -0.12), crit)
	var hilt := _mesh(_box(Vector3(0.12, 0.03, 0.04)), LEATHER_COLOR, Vector3(0, 0, 0.04))
	var grip := _mesh(_box(Vector3(0.035, 0.035, 0.12)), LEATHER_COLOR, Vector3(0, 0, 0.11))
	dagger.add_child(blade)
	dagger.add_child(hilt)
	dagger.add_child(grip)
	if crit:
		dagger.scale = Vector3.ONE * 1.7
	projectile.add_child(dagger)
	var tween := dagger.create_tween().set_loops()
	tween.tween_property(dagger, "rotation:x", -TAU, 0.25).from(0.0)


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


## Волкодав: следует за хозяином и лечит его. Не атакует.
class Wolfhound extends Actor:
	const FOLLOW_DISTANCE := 2.2
	const STOP_DISTANCE := 1.6
	const THINK_INTERVAL := 0.2
	const HEAL_INTERVAL := 1.0
	const FUR_COLOR := Color(0.47, 0.47, 0.49)
	const FUR_DARK := Color(0.30, 0.30, 0.32)

	var master: Hero = null
	var heal_per_second := 0.0
	var heal_radius := 7.0
	var time_left := 0.0
	var _think_timer := 0.0
	var _heal_timer := 0.0
	var _visual: Node3D = null
	var _legs: Array[Node3D] = []
	var _tail: Node3D = null
	var _walk_phase := 0.0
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
		_visual = _build_wolf()
		add_child(_visual)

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
			_heal_flash()
			SoundFx.play(self, Arya.SOUND_WOLF_HEAL)

	func _on_death(killer: Unit) -> void:
		super(killer)
		SoundFx.play_at(self, global_position, SOUND_WOLF_LEAVE if _expired else SOUND_WOLF_DEATH)
		remove_from_group("units")
		var tween := create_tween()
		tween.tween_property(_visual, "rotation:z", PI * 0.5, 0.35)
		tween.tween_interval(0.8)
		tween.tween_property(_visual, "position:y", -1.0, 0.8)
		tween.tween_callback(queue_free)

	# --- Внешний вид ---

	func _process(delta: float) -> void:
		if is_dead or _visual == null:
			return
		if is_walking():
			_walk_phase += delta * 14.0 * clampf(visual_speed / maxf(get_move_speed(), 0.1), 0.4, 1.5)
			for i in _legs.size():
				var phase := _walk_phase + (PI if i % 3 == 0 else 0.0)
				_legs[i].rotation.x = sin(phase) * 0.6
		else:
			for leg in _legs:
				leg.rotation.x = lerpf(leg.rotation.x, 0.0, delta * 10.0)
		_tail.rotation.y = sin(Time.get_ticks_msec() * 0.008) * 0.4

	func _heal_flash() -> void:
		var ring := MeshInstance3D.new()
		var mesh := TorusMesh.new()
		mesh.inner_radius = 0.55
		mesh.outer_radius = 0.65
		ring.mesh = mesh
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.4, 1.0, 0.5, 0.8)
		material.emission_enabled = true
		material.emission = Color(0.4, 1.0, 0.5)
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		ring.material_override = material
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		master.add_child(ring)
		ring.position.y = 0.2
		var tween := ring.create_tween().set_parallel()
		tween.tween_property(ring, "position:y", 1.6, 0.6)
		tween.tween_property(ring, "scale", Vector3.ONE * 0.4, 0.6)
		tween.tween_property(material, "albedo_color:a", 0.0, 0.6)
		tween.chain().tween_callback(ring.queue_free)

	func _build_wolf() -> Node3D:
		var root := Node3D.new()
		root.name = "Visual"
		# Туловище вдоль оси -Z (вперёд).
		var body := Arya._mesh(Arya._capsule(0.26, 1.05), FUR_COLOR, Vector3(0, 0.62, 0.05))
		body.rotation.x = PI * 0.5
		root.add_child(body)
		var chest := Arya._mesh(Arya._sphere(0.3), FUR_COLOR, Vector3(0, 0.68, -0.32))
		chest.scale = Vector3(1.0, 1.05, 0.9)
		root.add_child(chest)
		var head := Arya._mesh(Arya._sphere(0.2), FUR_COLOR, Vector3(0, 0.92, -0.58))
		root.add_child(head)
		var snout := Arya._mesh(Arya._box(Vector3(0.14, 0.12, 0.22)), FUR_DARK, Vector3(0, 0.86, -0.78))
		root.add_child(snout)
		root.add_child(Arya._mesh(Arya._sphere(0.04), Color(0.05, 0.05, 0.05), Vector3(0, 0.9, -0.9)))
		for side in [-1.0, 1.0]:
			var ear := Arya._mesh(Arya._cone(0.06, 0.16), FUR_DARK, Vector3(side * 0.1, 1.12, -0.55))
			root.add_child(ear)
			var eye := Arya._mesh(Arya._sphere(0.035), Color(1.0, 0.85, 0.2), Vector3(side * 0.08, 0.97, -0.74), true)
			root.add_child(eye)
		for x in [-0.15, 0.15]:
			for z in [-0.3, 0.38]:
				var pivot := Node3D.new()
				pivot.position = Vector3(x, 0.5, z)
				var leg := Arya._mesh(Arya._cylinder(0.06, 0.05, 0.5), FUR_DARK, Vector3(0, -0.25, 0))
				pivot.add_child(leg)
				root.add_child(pivot)
				_legs.append(pivot)
		_tail = Node3D.new()
		_tail.position = Vector3(0, 0.7, 0.62)
		var tail_mesh := Arya._mesh(Arya._capsule(0.06, 0.45), FUR_COLOR, Vector3(0, 0.05, 0.2))
		tail_mesh.rotation.x = PI * 0.35
		_tail.add_child(tail_mesh)
		root.add_child(_tail)
		return root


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
		_mark.apply_to(owner)
		_watch_enemy_heroes()
		(owner as Arya)._show_mask(true)
		SoundFx.play(owner, SOUND_R_CAST)
		stop_mark_loop()
		_mark_loop = SoundFx.play_loop(owner, SOUND_MARK_LOOP)

	func _on_tick(_delta: float) -> void:
		if not _watched.is_empty() and not is_marked():
			# Метка истекла без добивания.
			_stop_watching()
			(owner as Arya)._show_mask(false)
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
		(owner as Arya)._show_mask(false)
		stop_mark_loop()
		(owner as Arya).steal_abilities(victim as Hero, get_value("steal_duration"))
		SoundFx.play(owner, SOUND_STEAL)


# =====================================================================================
# Внешний вид
# =====================================================================================

const ARYA_MODEL := preload("res://assets/heroes/arya/arya.glb")
const ROCK_MODEL_PATH := "res://assets/heroes/rock_star/rock.glb"
const ANIMATION_BLEND := 0.16
const RELEASE_TIME := 11.0 / 30.0
const DAGGER_RETURN_TIME := 0.88
const RUN_REFERENCE_SPEED := 2.95

static var _material_cache := {}

var _animation: AnimationPlayer = null
var _hand_dagger: Node3D = null
var _cloak_base_color: Color = CLOAK_COLOR
var _throw_released := false
## Позиция клипа run в прошлом кадре (-1 — клип не играл): для шагов.
var _run_position := -1.0


## Для чужого «Под камнем»: прячется под камень.
func set_hidden(hidden: bool) -> void:
	if _body == null:
		return
	_body.visible = not hidden
	_rock.visible = hidden


func _build_visual() -> Node3D:
	var root := Node3D.new()
	_body = ARYA_MODEL.instantiate() as Node3D
	_body.name = "Body"
	root.add_child(_body)

	_animation = _body.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for clip: StringName in [&"idle", &"run"]:
		_animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR

	_cloak = _body.find_child("Cloak", true, false) as MeshInstance3D
	var cloth := _cloak.mesh.surface_get_material(0).duplicate() as StandardMaterial3D
	_cloak.material_override = cloth
	_cloak_base_color = cloth.albedo_color
	_hand_dagger = _body.find_child("HandDagger", true, false) as Node3D

	_rock = _build_hideout_rock()
	_rock.hide()
	root.add_child(_rock)

	# Маска над головой — пока действует метка ульты.
	_mask = Node3D.new()
	var skeleton := _body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var socket := BoneAttachment3D.new()
	socket.name = "MaskHolder"
	socket.bone_name = "mask_socket"
	skeleton.add_child(socket)
	var face := _mesh(_sphere(0.16), MASK_COLOR, Vector3.ZERO, true)
	face.scale = Vector3(0.8, 1.0, 0.35)
	_mask.add_child(face)
	for side in [-1.0, 1.0]:
		_mask.add_child(_mesh(_sphere(0.03), Color(0.05, 0.02, 0.08), Vector3(side * 0.05, 0.03, -0.05)))
	_mask.visible = false
	socket.add_child(_mask)

	# Кольцо у ног — пока у неё чужие способности (цвета жертвы).
	_face_ring = MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.55
	torus.outer_radius = 0.65
	_face_ring.mesh = torus
	_face_ring.position.y = 0.05
	_face_ring.visible = false
	_face_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(_face_ring)
	return root


func _build_hideout_rock() -> Node3D:
	if ResourceLoader.exists(ROCK_MODEL_PATH, "PackedScene"):
		var scene := load(ROCK_MODEL_PATH) as PackedScene
		if scene != null:
			var rock := scene.instantiate() as Node3D
			rock.position.y = 0.36
			rock.scale = Vector3(0.90, 0.72, 0.90)
			var instance := rock.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
			var mesh := instance.mesh as ArrayMesh
			# Импорт Godot может пропустить цвет вершин у первого материала GLB.
			for surface in mesh.get_surface_count():
				var material := mesh.surface_get_material(surface) as StandardMaterial3D
				material.vertex_color_use_as_albedo = (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0
			return rock

	var fallback := Node3D.new()
	var stone := _mesh(_sphere(0.75), RockStar.ROCK_COLOR, Vector3(0, 0.3, 0))
	stone.scale = Vector3(1.0, 0.65, 1.0)
	fallback.add_child(stone)
	return fallback


func _show_mask(enabled: bool) -> void:
	if _mask == null:
		return
	_mask.visible = enabled
	if enabled:
		var tween := _mask.create_tween()
		_mask.scale = Vector3.ONE * 0.2
		tween.tween_property(_mask, "scale", Vector3.ONE, 0.25).set_trans(Tween.TRANS_BACK)


func _set_disguise(color: Variant) -> void:
	if _face_ring == null:
		return
	_face_ring.visible = color != null
	if color != null:
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 1.2
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_face_ring.material_override = material
		(_cloak.material_override as StandardMaterial3D).albedo_color = _cloak_base_color.lerp(color, 0.45)
	elif _cloak != null:
		(_cloak.material_override as StandardMaterial3D).albedo_color = _cloak_base_color


static func _guess_hero_color(hero: Hero) -> Color:
	if hero is RockStar:
		return RockStar.SKIN_COLOR
	if hero is Arya:
		return CLOAK_COLOR.lightened(0.3)
	return Color(0.7, 0.7, 0.7)


# --- Анимация -----------------------------------------------------------------------

func _on_attack_started_anim(_target: Unit) -> void:
	if _animation == null or is_dead:
		return
	_throw_released = false
	_hand_dagger.show()
	_play_visual(&"attack_throw", RELEASE_TIME / maxf(get_attack_point_time(), 0.001), true)


func _on_ability_cast_anim(ability: Ability) -> void:
	if not is_dead and (ability is SummonWolfhound or ability is ThousandFaces):
		_hand_dagger.show()
		_play_visual(&"cast", 1.0, true)


func _animate(delta: float) -> void:
	if _animation == null or is_dead:
		return
	match _animation.current_animation:
		&"attack_throw":
			if _throw_released:
				if _animation.current_animation_position >= DAGGER_RETURN_TIME:
					_hand_dagger.show()
			elif not is_attacking():
				_play_locomotion()
		&"cast":
			pass
		_:
			_play_locomotion()

	_update_steps()
	if _mask.visible:
		_mask.rotation.y += delta * 2.0
	if _face_ring.visible:
		_face_ring.rotation.y += delta * 1.5


## Шаги: звук, когда клип run проходит касание земли ногой.
func _update_steps() -> void:
	if _animation.current_animation != &"run":
		_run_position = -1.0
		return
	var now := _animation.current_animation_position
	var before := _run_position
	_run_position = now
	if before < 0.0:
		return
	for time in STEP_TIMES:
		# Клип зациклен: после конца позиция начинается заново.
		var crossed := (before < time and now >= time) if now >= before else (before < time or now >= time)
		if crossed:
			SoundFx.play_near(self, SOUND_STEP, STEP_VOLUME_DB)


func _play_locomotion() -> void:
	if is_walking():
		_play_visual(&"run")
		_animation.speed_scale = maxf(visual_speed, 1.0) / RUN_REFERENCE_SPEED
	else:
		_play_visual(&"idle")


func _play_visual(clip: StringName, speed: float = 1.0, restart: bool = false) -> void:
	if _animation.current_animation == clip:
		if not restart:
			return
		_animation.stop(true)
	_animation.speed_scale = 1.0
	_animation.play(clip, ANIMATION_BLEND, speed)


func _on_death(killer: Unit) -> void:
	super(killer)
	SoundFx.play_at(self, global_position, SOUND_DEATH)
	if faces != null:
		faces.stop_mark_loop()
	if _animation != null:
		_visual.show()
		_show_mask(false)
		_play_visual(&"death")


func _on_visual_animation_finished(clip: StringName) -> void:
	if clip == &"death" and is_dead:
		_visual.hide()
	elif clip == &"attack_throw":
		_hand_dagger.show()


func _on_respawned_anim(_hero: Hero) -> void:
	_throw_released = false
	_hand_dagger.show()
	_animation.stop()
	_play_visual(&"idle")


# --- Помощники для простых мешей (используются и волкодавом) ---------------------------

static func _mesh(mesh: Mesh, color: Color, position := Vector3.ZERO, glow := false) -> MeshInstance3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.8
	if glow:
		material.emission_enabled = true
		material.emission = color
		material.emission_energy_multiplier = 0.8
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position
	return instance


static func _box(box_size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = box_size
	return mesh


static func _sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	return mesh


static func _capsule(radius: float, height: float) -> CapsuleMesh:
	var mesh := CapsuleMesh.new()
	mesh.radius = radius
	mesh.height = height
	mesh.radial_segments = 12
	mesh.rings = 4
	return mesh


static func _cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 12
	return mesh


static func _cone(radius: float, height: float) -> CylinderMesh:
	return _cylinder(0.0, radius, height)
