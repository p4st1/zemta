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

## Центр мантии (головы-тела) и её радиусы.
const MANTLE_CENTER := Vector3(0.0, 1.18, 0.06)
const MANTLE_RADIUS := 0.5
const MANTLE_SCALE := Vector3(1.0, 1.22, 1.05)
## Где растут щупальца: кольцо под мантией.
const TENTACLE_RING_Y := 0.6
const TENTACLE_RING_RADIUS := 0.27
const SEGMENT_LENGTHS := [0.32, 0.3, 0.27, 0.24]
const SEGMENT_RADII := [0.11, 0.085, 0.062, 0.04, 0.02]
## Изгиб щупальца в покое (каждый сустав относительно предыдущего).
const SEGMENT_PITCH := [-0.95, 0.35, 0.4, 0.6]
## Какие щупальца пропадают первыми, когда их отрезают: сначала задние.
const CUT_ORDER := [3, 4, 2, 5, 1, 6, 0, 7]

static var _material_cache := {}

var _body: Node3D = null
var _mantle: Node3D = null
var _face: Node3D = null
var _siphon: Node3D = null
## Щупальца: у каждого — список шарниров от основания к кончику.
var _tentacles: Array[Array] = []
## Последний шарнир каждого щупальца — к нему крепится кончик.
var _tips: Array[Node3D] = []
## Сколько щупалец на месте (остальные — обрубки).
var tentacles_left := TENTACLE_COUNT
## Щупальца, которые сейчас держат врага (Q): их индексы. На теле они спрятаны.
var _held: Array[int] = []
## Сколько осталось до отрастания каждого недостающего щупальца.
var _regrow: Array[float] = []
var _missing_modifier: Modifier = null
var grab: TentacleGrab = null
var wrap: WrapAlly = null
## Обвил союзника (R): поза «в обнимку», кольца щупалец вокруг союзника.
var _wrapping := false
var _wrap_coils: Node3D = null
## Насколько тело поднято и уменьшено, когда сидит на союзнике.
const WRAP_LIFT := 0.75
const WRAP_SCALE := 0.75
var _walk_phase := 0.0
var _anim_time := 0.0
## Плевок: -1..0 — набирает чернила (мантия сжимается), 0..1 — выплёвывает.
var _spit := 0.0
var _spit_tween: Tween = null
## Колдует: щупальца поднимаются веером (0..1).
var _cast := 0.0
var _cast_tween: Tween = null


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

	grab = add_ability(TentacleGrab.new()) as TentacleGrab
	add_ability(InkCloud.new())
	add_ability(CutTentacle.new())
	wrap = add_ability(WrapAlly.new()) as WrapAlly


func _ready() -> void:
	super()
	attack_started.connect(_on_attack_started_anim)
	attack_landed.connect(func(target: Unit, _damage: float) -> void:
		if is_instance_valid(target):
			SoundFx.play_at(self, target.global_position, SOUND_SPLAT))
	ability_cast.connect(_on_ability_cast_anim)
	respawned.connect(_on_respawned_tentacles)


## Плевок звучит в момент выстрела из сифона.
func _release_attack(target: Unit) -> void:
	SoundFx.play(self, SOUND_SPIT)
	super(target)


func _process(delta: float) -> void:
	_animate(delta)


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
	if _siphon != null and _siphon.is_inside_tree():
		return _siphon.global_position
	return global_position + Vector3(0.0, 1.0, 0.0)


## Поза «обвил союзника»: тело выше и меньше, щупальца поджаты, на союзнике — кольца.
func set_wrapped(on: bool, ally: Unit = null) -> void:
	_wrapping = on
	if is_instance_valid(_wrap_coils):
		_wrap_coils.queue_free()
	_wrap_coils = null
	if on and ally != null:
		_wrap_coils = Node3D.new()
		_wrap_coils.name = "InkwellCoils"
		var size := ally.collision_radius / 0.5
		for k in 3:
			var torus := TorusMesh.new()
			torus.inner_radius = 0.44 * size
			torus.outer_radius = 0.6 * size
			torus.rings = 20
			torus.ring_segments = 8
			var coil := MeshInstance3D.new()
			coil.mesh = torus
			coil.material_override = _material(SKIN_COLOR, 0.6)
			coil.position = Vector3(0, 0.45 + k * 0.38, 0)
			coil.rotation = Vector3(0.25 * (1.0 if k % 2 == 0 else -1.0), 0.0, 0.18 * (k - 1))
			_wrap_coils.add_child(coil)
			# Присоски по кольцу.
			for m in 6:
				var angle := m * TAU / 6.0
				var sucker := _part(coil, _sphere(0.035), SUCKER_COLOR,
					Vector3(cos(angle), 0.0, sin(angle)) * 0.6 * size)
				sucker.scale = Vector3(1.0, 0.5, 1.0)
		ally.add_child(_wrap_coils)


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
	var _line: TentacleLine = null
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
		_line = TentacleLine.new()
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


## Длинное щупальце от тела Inkwell к цели: дуга из сегментов и кольца вокруг цели.
## Мигает белым, когда по нему бьют; втягивается или рвётся в конце.
class TentacleLine extends Node3D:
	const SEGMENTS := 14
	const ROOT_RADIUS := 0.13
	const TIP_RADIUS := 0.07

	var inkwell: Inkwell = null
	var index := -1
	var link: Unit = null
	var target: Unit = null
	var _segments: Array[MeshInstance3D] = []
	var _suckers: Array[MeshInstance3D] = []
	var _coils: Node3D = null
	var _material: StandardMaterial3D = null
	var _sucker_material: StandardMaterial3D = null
	var _flash := 0.0
	var _time := 0.0
	## Насколько щупальце вытянуто: 0 — у тела, 1 — дотянулось до цели.
	var _reach := 0.0
	var _retracting := false

	func setup(p_inkwell: Inkwell, p_index: int, p_link: Unit, p_target: Unit) -> void:
		inkwell = p_inkwell
		index = p_index
		link = p_link
		target = p_target

	func _ready() -> void:
		top_level = true
		_material = StandardMaterial3D.new()
		_material.albedo_color = Inkwell.SKIN_COLOR
		_material.roughness = 0.6
		_sucker_material = StandardMaterial3D.new()
		_sucker_material.albedo_color = Inkwell.SUCKER_COLOR
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = 1.0
		cylinder.bottom_radius = 1.0
		cylinder.height = 1.0
		cylinder.radial_segments = 10
		cylinder.rings = 1
		var ball := SphereMesh.new()
		ball.radius = 1.0
		ball.height = 2.0
		ball.radial_segments = 10
		ball.rings = 5
		for i in SEGMENTS:
			var part := MeshInstance3D.new()
			part.mesh = cylinder
			part.material_override = _material
			add_child(part)
			_segments.append(part)
			if i % 2 == 1:
				var sucker := MeshInstance3D.new()
				sucker.mesh = ball
				sucker.material_override = _sucker_material
				add_child(sucker)
				_suckers.append(sucker)
		# Кольца вокруг цели.
		_coils = Node3D.new()
		add_child(_coils)
		for k in 2:
			var torus := TorusMesh.new()
			torus.inner_radius = 0.4 + k * 0.04
			torus.outer_radius = 0.58 + k * 0.04
			torus.rings = 20
			torus.ring_segments = 8
			var coil := MeshInstance3D.new()
			coil.mesh = torus
			coil.material_override = _material
			coil.position = Vector3(0, 0.55 + k * 0.42, 0)
			coil.rotation = Vector3(0.22 if k == 0 else -0.18, 0.0, 0.15 if k == 0 else -0.2)
			_coils.add_child(coil)
		_coils.scale = Vector3.ONE * 0.01
		if link != null:
			link.connect(&"hit", func() -> void: _flash = 1.0)
		_update(0.0)

	func _process(delta: float) -> void:
		_update(delta)

	func _update(delta: float) -> void:
		if not is_instance_valid(inkwell):
			queue_free()
			return
		_time += delta
		_reach = move_toward(_reach, 0.0 if _retracting else 1.0, delta * (5.0 if _retracting else 7.0))
		if _retracting and _reach <= 0.0:
			queue_free()
			return
		_flash = maxf(0.0, _flash - delta * 5.0)
		_material.albedo_color = Inkwell.SKIN_COLOR.lerp(Color(1, 1, 1), _flash * 0.7)

		var start := inkwell.get_tentacle_root(index)
		var grip := start
		if is_instance_valid(target):
			var from_target := start - target.global_position
			from_target.y = 0.0
			var side := from_target.normalized() if from_target.length() > 0.01 else Vector3.FORWARD
			grip = target.global_position + Vector3(0, 0.75, 0) + side * (target.collision_radius * 0.9)
			_coils.global_position = target.global_position
			_coils.rotation.y = _time * 1.5
			var squeeze := 1.0 + _flash * 0.15 + sin(_time * 7.0) * 0.03
			var coil_scale := maxf(0.01, smoothstep(0.75, 1.0, _reach)) * target.collision_radius / 0.5
			_coils.scale = Vector3(coil_scale * squeeze, coil_scale, coil_scale * squeeze)
		var end := start.lerp(grip, _reach)
		var span := start.distance_to(end)
		# Дуга: середина приподнята, щупальце чуть извивается.
		var across := (end - start).cross(Vector3.UP).normalized() if span > 0.01 else Vector3.RIGHT
		var control := (start + end) * 0.5 + Vector3(0, 0.35 + span * 0.12, 0) + across * sin(_time * 5.0) * 0.12
		var sucker_i := 0
		for i in SEGMENTS:
			var a := float(i) / SEGMENTS
			var b := float(i + 1) / SEGMENTS
			var p0 := _bezier(start, control, end, a)
			var p1 := _bezier(start, control, end, b)
			var radius := lerpf(ROOT_RADIUS, TIP_RADIUS, a)
			_place(_segments[i], p0, p1, radius)
			if i % 2 == 1:
				var mid := (p0 + p1) * 0.5 + Vector3(0, -radius * 0.85, 0)
				_suckers[sucker_i].global_position = mid
				_suckers[sucker_i].scale = Vector3(radius * 0.45, radius * 0.25, radius * 0.45)
				sucker_i += 1

	static func _bezier(a: Vector3, c: Vector3, b: Vector3, t: float) -> Vector3:
		return a.lerp(c, t).lerp(c.lerp(b, t), t)

	## Цилиндр единичного размера — растянуть между двумя точками.
	static func _place(part: MeshInstance3D, p0: Vector3, p1: Vector3, radius: float) -> void:
		var dir := p1 - p0
		var length := dir.length()
		if length < 0.001:
			part.visible = false
			return
		part.visible = true
		var basis := Basis(Quaternion(Vector3.UP, dir / length)).scaled_local(Vector3(radius, length * 1.15, radius))
		part.global_transform = Transform3D(basis, (p0 + p1) * 0.5)

	## Конец: втягивается к телу; если его сломали — сначала чернильная вспышка.
	func vanish(broken: bool) -> void:
		_retracting = true
		target = null if broken else target
		if broken:
			_reach = minf(_reach, 0.55)
			_flash = 1.0
		_coils.visible = false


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
## промахиваются и ходят медленнее. Картинка — InkCloudFx.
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
		with_fx(Inkwell.ink_cloud_fx)

	func _on_start() -> void:
		add_to_group("ink_clouds")

	func _on_armed() -> void:
		if fx is InkCloudFx:
			(fx as InkCloudFx).land()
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


## Картинка облака: летящий сгусток, затем пятно, кайма и клубы чернил; гаснет плавно.
class InkCloudFx extends Fx:
	const PUFFS := 11
	const CLOUD_COLOR := Color(0.07, 0.05, 0.16, 0.5)

	var radius := 2.4
	## Откуда летит сгусток (в мире).
	var from := Vector3.ZERO

	var _glob: MeshInstance3D = null
	var _cloud: Node3D = null
	var _puffs: Array[MeshInstance3D] = []
	var _puff_seeds: Array[Vector3] = []
	var _material: StandardMaterial3D = null
	var _flight := 0.0
	var _time := 0.0
	var _landed := false
	var _sound: AudioStreamPlayer3D = null

	func _ready() -> void:
		_material = StandardMaterial3D.new()
		_material.albedo_color = CLOUD_COLOR
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_material.roughness = 1.0
		_material.cull_mode = BaseMaterial3D.CULL_DISABLED
		_glob = MeshInstance3D.new()
		_glob.mesh = Inkwell._sphere(0.22)
		_glob.material_override = Inkwell._material(Inkwell.INK_COLOR, 0.3)
		add_child(_glob)

	func _process(delta: float) -> void:
		if not _landed:
			# Сгусток летит дугой; садится, когда зона скажет land().
			_flight = minf(1.0, _flight + delta / InkCloudArea.FLIGHT_TIME)
			var arc := sin(_flight * PI) * 1.4
			_glob.global_position = from.lerp(global_position + Vector3(0, 0.2, 0), _flight) + Vector3(0, arc, 0)
			_glob.scale = Vector3.ONE * (1.0 + _flight * 0.4)
			return
		_time += delta
		for i in _puffs.size():
			var seed := _puff_seeds[i]
			_puffs[i].position.y = seed.y + sin(_time * 1.3 + seed.x * 3.0) * 0.12
			_puffs[i].rotation.y += delta * (0.2 + 0.1 * (i % 3))
		# Облако расползается в первые доли секунды.
		_cloud.scale = _cloud.scale.lerp(Vector3.ONE, minf(1.0, delta * 8.0))

	## Сгусток упал: пятно на земле, светлая кайма по границе и клубы.
	func land() -> void:
		if _landed:
			return
		_landed = true
		_glob.queue_free()
		_cloud = Node3D.new()
		_cloud.scale = Vector3.ONE * 0.2
		add_child(_cloud)
		var stain := MeshInstance3D.new()
		var disk := CylinderMesh.new()
		disk.top_radius = radius
		disk.bottom_radius = radius
		disk.height = 0.02
		disk.radial_segments = 32
		stain.mesh = disk
		stain.material_override = _material
		stain.position = Vector3(0, 0.03, 0)
		_cloud.add_child(stain)
		var edge := CombatFx.part(_cloud, CombatFx.plane(), CombatFx.glow_material(Color(0.45, 0.3, 0.9), 0.6, "ring"),
			Vector3(0, 0.05, 0))
		edge.scale = Vector3.ONE * radius * 2.15
		for i in PUFFS:
			var angle := randf() * TAU
			var dist := sqrt(randf()) * radius * 0.8
			var seed := Vector3(cos(angle) * dist, randf_range(0.35, 1.2), sin(angle) * dist)
			var puff := MeshInstance3D.new()
			puff.mesh = Inkwell._sphere(randf_range(0.55, 0.85))
			puff.material_override = _material
			puff.position = seed
			puff.scale = Vector3(1.0, randf_range(0.55, 0.75), 1.0)
			_cloud.add_child(puff)
			_puffs.append(puff)
			_puff_seeds.append(seed)
		_sound = SoundFx.play_loop(_cloud, SOUND_CLOUD_LOOP)

	func _on_stop(fade_time: float) -> void:
		var tween := create_tween()
		tween.tween_property(_material, "albedo_color:a", 0.0, fade_time)
		if _cloud != null:
			for child in _cloud.get_children():
				if child is GeometryInstance3D and child.material_override is ShaderMaterial:
					CombatFx.fade(child, fade_time, 0.0)
		SoundFx.fade_out(_sound, fade_time)
		_sound = null


static func ink_cloud_fx(area: AreaEffect) -> Fx:
	var cloud := area as InkCloudArea
	var fx := InkCloudFx.new()
	fx.name = "InkCloudFx"
	fx.radius = cloud.radius
	fx.from = cloud.from
	fx.source = cloud.get_caster()
	return fx.place(cloud.get_parent(), cloud.global_position)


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
		Inkwell.drop_severed(parent, at, yaw)
		CombatFx.impact(parent, at + Vector3(0, 0.4, 0), Color(0.45, 1.0, 0.55), 0.28)


## Отрезанный кусок щупальца: падает, дёргается и тает.
static func drop_severed(parent: Node3D, at: Vector3, yaw: float) -> void:
	if parent == null:
		return
	var piece := Node3D.new()
	parent.add_child(piece)
	var out := Vector3(-sin(yaw), 0.0, -cos(yaw))
	piece.global_position = Vector3(at.x, 0.0, at.z) + out * 0.45
	piece.rotation.y = yaw
	var lengths := [0.3, 0.27, 0.22]
	var radii := [0.075, 0.058, 0.04, 0.02]
	var joint := Node3D.new()
	joint.position = Vector3(0, 0.08, 0)
	piece.add_child(joint)
	var joints: Array[Node3D] = []
	for j in lengths.size():
		if j > 0:
			var next := Node3D.new()
			next.position = Vector3(0, 0, -lengths[j - 1])
			joint.add_child(next)
			joint = next
		joint.rotation.x = 0.25
		var mesh := MeshInstance3D.new()
		mesh.mesh = _cylinder(radii[j + 1], radii[j], lengths[j])
		mesh.material_override = _material(SKIN_COLOR, 0.6)
		mesh.rotation.x = -PI * 0.5
		mesh.position = Vector3(0, 0, -lengths[j] * 0.5)
		joint.add_child(mesh)
		var sucker := MeshInstance3D.new()
		sucker.mesh = _sphere(radii[j] * 0.4)
		sucker.material_override = _material(SUCKER_COLOR, 0.8)
		sucker.position = Vector3(0, -radii[j] * 0.8, -lengths[j] * 0.5)
		joint.add_child(sucker)
		joints.append(joint)
	# Обрубленный конец — тёмный срез.
	var cut := MeshInstance3D.new()
	cut.mesh = _cylinder(radii[0], radii[0], 0.02)
	cut.material_override = _material(INK_COLOR.lightened(0.15), 0.8)
	cut.rotation.x = -PI * 0.5
	cut.position = Vector3(0, 0.08, 0.0)
	piece.add_child(cut)
	var tween := piece.create_tween()
	# Дёргается: кончик сворачивается и разворачивается.
	for k in 3:
		for jt in joints:
			tween.parallel().tween_property(jt, "rotation:x", 0.9 if k % 2 == 0 else 0.1, 0.22)
		tween.tween_interval(0.02)
	tween.tween_interval(0.9)
	tween.tween_property(piece, "scale", Vector3(1.0, 0.01, 1.0), 0.5)
	tween.tween_callback(piece.queue_free)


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


## Целые — спереди, обрубки — сзади; занятые хватанием спрятаны целиком.
func _update_tentacle_visuals() -> void:
	for order in CUT_ORDER.size():
		var index: int = CUT_ORDER[order]
		if index >= _tentacles.size():
			continue
		var whole := order >= TENTACLE_COUNT - tentacles_left
		var chain: Array = _tentacles[index]
		var root: Node3D = chain[0]
		(chain[1] as Node3D).visible = whole
		root.scale = Vector3.ONE if whole else Vector3(1.0, 1.0, 0.45)
		root.get_node("Stump").visible = not whole
		root.visible = not _held.has(index)


func _is_free_tentacle(index: int) -> bool:
	return index < _tentacles.size() and (_tentacles[index][1] as Node3D).visible and not _held.has(index)


## Самое заднее свободное щупальце — его не жалко отрезать (any — и занятые, и обрубки).
func get_back_tentacle(any := false) -> int:
	for index: int in CUT_ORDER:
		if any or _is_free_tentacle(index):
			return index
	return CUT_ORDER[0]


## Где растёт щупальце (мировые координаты).
func get_tentacle_root(index: int) -> Vector3:
	if index < 0 or index >= _tentacles.size():
		return global_position + Vector3(0.0, TENTACLE_RING_Y, 0.0)
	return (_tentacles[index][0] as Node3D).global_position


## Мировая позиция кончика щупальца (для хватания, эффектов).
func get_tentacle_tip(index: int) -> Vector3:
	if index < 0 or index >= _tips.size():
		return global_position + Vector3(0.0, 0.6, 0.0)
	return _tips[index].global_position


## Переднее свободное щупальце — им удобно хватать.
func get_front_tentacle() -> int:
	for i in [0, 7, 1, 6, 2, 5, 3, 4]:
		if _is_free_tentacle(i):
			return i
	return 0


# =====================================================================================
# Внешний вид
# =====================================================================================
# Вперёд — это -Z. Мантия (голова-тело) висит над кольцом из 8 щупалец; каждое
# щупальце — цепочка из 4 шарниров, смотрит наружу и изгибается к земле.

func _build_visual() -> Node3D:
	var root := Node3D.new()
	_body = Node3D.new()
	_body.name = "Body"
	root.add_child(_body)
	_mantle = _pivot(_body, MANTLE_CENTER)
	_build_mantle()
	_face = _pivot(_mantle, Vector3(0.0, -0.18, 0.0))
	_build_face()
	_build_inkwell_hat()
	for i in TENTACLE_COUNT:
		_build_tentacle(i)
	_update_tentacle_visuals()
	return root


## Мантия: вытянутый купол с пятнами и чернильными потёками.
func _build_mantle() -> void:
	var dome := _part(_mantle, _sphere(MANTLE_RADIUS), SKIN_COLOR, Vector3.ZERO, Vector3.ZERO, 0.55)
	dome.scale = MANTLE_SCALE
	# Светлое брюшко под глазами.
	var belly := _part(_mantle, _sphere(MANTLE_RADIUS * 0.82), SKIN_COLOR.lightened(0.18), Vector3(0, -0.3, -0.1))
	belly.scale = Vector3(1.0, 0.7, 0.95)
	# Пятна по куполу.
	var spots := [Vector3(0.55, 0.45, 0.3), Vector3(-0.6, 0.3, 0.35), Vector3(0.2, 0.75, 0.55),
		Vector3(-0.25, 0.6, -0.5), Vector3(0.7, 0.1, -0.3), Vector3(-0.75, 0.05, -0.1),
		Vector3(0.05, 0.35, 0.9), Vector3(0.45, -0.05, 0.85), Vector3(-0.45, 0.2, 0.75)]
	for i in spots.size():
		var size := 0.07 if i % 3 == 0 else 0.05
		_surface_blob(_mantle, spots[i], SPOT_COLOR, size, 0.3)
	# Чернила, пролившиеся из чернильницы: клякса на макушке и потёки вниз.
	_surface_blob(_mantle, Vector3(0.05, 1.0, 0.1), INK_COLOR, 0.2, 0.25)
	for drip: Vector3 in [Vector3(0.35, 0.8, 0.15), Vector3(-0.3, 0.82, 0.3), Vector3(0.1, 0.78, -0.45)]:
		# Потёк — одна вытянутая капля, сужающаяся книзу, и круглая капелька на конце.
		var streak := _surface_blob(_mantle, drip * Vector3(1.04, 0.86, 1.04), INK_COLOR, 0.055, 0.3)
		streak.scale *= Vector3(0.8, 2.4, 1.0)
		_surface_blob(_mantle, drip * Vector3(1.1, 0.62, 1.1), INK_COLOR, 0.05, 0.45)


## Пятно, прижатое к поверхности мантии; direction — откуда смотрит (не обязательно единичный).
func _surface_blob(parent: Node3D, direction: Vector3, color: Color, size: float, flatness: float) -> MeshInstance3D:
	var normal := direction.normalized()
	var at := Vector3(normal.x * MANTLE_SCALE.x, normal.y * MANTLE_SCALE.y, normal.z * MANTLE_SCALE.z) \
		* MANTLE_RADIUS * 0.985
	var blob := _part(parent, _sphere(size), color, at)
	var up := Vector3.UP if absf(normal.y) < 0.95 else Vector3.FORWARD
	blob.basis = Basis.looking_at(normal, up).scaled_local(Vector3(1.0, 1.0, flatness))
	return blob


## Большие глаза с бровями, щёки и сифон сбоку — им он плюётся.
func _build_face() -> void:
	for side in [-1.0, 1.0]:
		var eye := _pivot(_face, Vector3(side * 0.2, 0.06, -0.44))
		var white := _part(eye, _sphere(0.13), EYE_COLOR, Vector3.ZERO, Vector3.ZERO, 0.3)
		white.scale = Vector3(1.0, 1.1, 0.8)
		_part(eye, _sphere(0.068), PUPIL_COLOR, Vector3(side * -0.015, -0.01, -0.085), Vector3.ZERO, 0.3)
		_part(eye, _sphere(0.022), Color(1, 1, 1), Vector3(side * -0.04, 0.03, -0.14), Vector3.ZERO, 0.3)
		# Веко сверху — взгляд спокойный, чуть хитрый.
		var lid := _part(eye, _sphere(0.135), SKIN_DARK, Vector3(0, 0.045, 0.005))
		lid.scale = Vector3(1.04, 0.62, 0.84)
		var brow := _part(eye, _capsule(0.022, 0.2), SKIN_DARK.darkened(0.2), Vector3(0, 0.16, -0.06))
		brow.rotation = Vector3(0.0, 0.0, PI * 0.5 + side * 0.25)
		# Розовые щёки.
		var cheek := _part(_face, _sphere(0.055), SUCKER_COLOR, Vector3(side * 0.32, -0.08, -0.36))
		cheek.scale = Vector3(1.0, 0.6, 0.5)
	# Улыбка-полоска.
	var smile := _part(_face, _capsule(0.016, 0.14), SKIN_DARK.darkened(0.35), Vector3(0, -0.12, -0.47))
	smile.rotation = Vector3(0.0, 0.0, PI * 0.5)
	# Сифон справа: трубочка, смотрит вперёд.
	_siphon = _pivot(_face, Vector3(0.36, -0.2, -0.28))
	var tube := _part(_siphon, _cylinder(0.05, 0.075, 0.2), SKIN_DARK, Vector3(0, 0, -0.06))
	tube.rotation.x = -PI * 0.5 + 0.3
	_part(_siphon, _cylinder(0.035, 0.035, 0.02), INK_COLOR, Vector3(0, -0.03, -0.16), Vector3(-PI * 0.5 + 0.3, 0, 0))


## Чернильница набекрень на макушке, из неё торчит гусиное перо.
func _build_inkwell_hat() -> void:
	var top_y := MANTLE_RADIUS * MANTLE_SCALE.y
	var hat := _pivot(_mantle, Vector3(0.08, top_y - 0.04, 0.05))
	hat.rotation = Vector3(0.12, 0.0, -0.22)
	_part(hat, _cylinder(0.15, 0.17, 0.2), GLASS_COLOR, Vector3(0, 0.1, 0), Vector3.ZERO, 0.55)
	_part(hat, _cylinder(0.1, 0.15, 0.06), GLASS_COLOR.lightened(0.1), Vector3(0, 0.23, 0), Vector3.ZERO, 0.55)
	_part(hat, _cylinder(0.075, 0.075, 0.07), GLASS_COLOR, Vector3(0, 0.29, 0), Vector3.ZERO, 0.55)
	# Чернила внутри, видные сквозь «стекло» сверху, и наплыв по краю.
	_part(hat, _cylinder(0.065, 0.065, 0.01), INK_COLOR, Vector3(0, 0.325, 0), Vector3.ZERO, 0.3)
	var spill := _part(hat, _sphere(0.05), INK_COLOR, Vector3(0.07, 0.31, -0.02))
	spill.scale = Vector3(1.0, 0.5, 1.2)
	# Перо: светлое опахало на тёмном стержне, наклонено назад.
	var quill := _pivot(hat, Vector3(-0.02, 0.3, 0.0))
	quill.rotation = Vector3(0.45, 0.0, 0.35)
	_part(quill, _cylinder(0.012, 0.012, 0.6), SHAFT_COLOR, Vector3(0, 0.3, 0))
	var vane := _part(quill, _sphere(0.1), QUILL_COLOR, Vector3(0.02, 0.4, 0))
	vane.scale = Vector3(0.55, 2.3, 0.12)
	var vane_tip := _part(quill, _sphere(0.05), QUILL_COLOR, Vector3(0.01, 0.62, 0))
	vane_tip.scale = Vector3(0.6, 1.6, 0.15)


## Одно щупальце: цепочка сегментов, присоски снизу, обрубок на случай отрезания.
func _build_tentacle(index: int) -> void:
	var yaw := (index + 0.5) * TAU / TENTACLE_COUNT
	var out := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var root := _pivot(_body, out * TENTACLE_RING_RADIUS + Vector3(0, TENTACLE_RING_Y, 0))
	root.rotation.y = yaw
	var chain: Array[Node3D] = []
	var parent := root
	for j in SEGMENT_LENGTHS.size():
		var joint := parent if j == 0 else _pivot(parent, Vector3(0, 0, -SEGMENT_LENGTHS[j - 1]))
		joint.rotation.x = SEGMENT_PITCH[j]
		var length: float = SEGMENT_LENGTHS[j]
		var r_from: float = SEGMENT_RADII[j]
		var r_to: float = SEGMENT_RADII[j + 1]
		# Цилиндр вдоль -Z: верх (top) смотрит наружу.
		var segment := _part(joint, _cylinder(r_to, r_from, length), SKIN_COLOR, Vector3(0, 0, -length * 0.5))
		segment.rotation.x = -PI * 0.5
		_part(joint, _sphere(r_from), SKIN_COLOR, Vector3.ZERO)
		# Присоски снизу (локальный -Y смотрит к земле).
		if j < 3:
			var sucker := _part(joint, _sphere(r_from * 0.42), SUCKER_COLOR, Vector3(0, -r_from * 0.82, -length * 0.55))
			sucker.scale = Vector3(1.0, 0.55, 1.0)
		chain.append(joint)
		parent = joint
	var tip := _pivot(parent, Vector3(0, 0, -SEGMENT_LENGTHS[-1]))
	_part(tip, _sphere(SEGMENT_RADII[-1]), SKIN_COLOR, Vector3.ZERO)
	_tips.append(tip)
	# Обрубок: тёмный срез на конце укороченного основания.
	var stump := _part(root, _cylinder(SEGMENT_RADII[1] * 1.05, SEGMENT_RADII[1] * 1.05, 0.03), INK_COLOR.lightened(0.15),
		Vector3(0, 0, -SEGMENT_LENGTHS[0]))
	stump.name = "Stump"
	stump.rotation.x = -PI * 0.5
	stump.visible = false
	_tentacles.append(chain)


# --- Анимация -----------------------------------------------------------------------

## Плевок: мантия сжимается, набирая чернила, и резко подаётся вперёд.
func _on_attack_started_anim(_target: Unit) -> void:
	if _mantle == null:
		return
	var windup := get_attack_point_time()
	var set_spit := func(value: float) -> void: _spit = value
	if _spit_tween != null and _spit_tween.is_valid():
		_spit_tween.kill()
	_spit_tween = create_tween()
	_spit_tween.tween_method(set_spit, _spit, -1.0, windup * 0.8).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	_spit_tween.tween_method(set_spit, -1.0, 1.0, windup * 0.2).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_spit_tween.tween_interval(0.08)
	_spit_tween.tween_method(set_spit, 1.0, 0.0, 0.3).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


## Колдует: щупальца взлетают веером и опускаются.
func _on_ability_cast_anim(_ability: Ability) -> void:
	if _mantle == null:
		return
	var set_cast := func(value: float) -> void: _cast = value
	if _cast_tween != null and _cast_tween.is_valid():
		_cast_tween.kill()
	_cast_tween = create_tween()
	_cast_tween.tween_method(set_cast, _cast, 1.0, 0.12).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_cast_tween.tween_interval(0.15)
	_cast_tween.tween_method(set_cast, 1.0, 0.0, 0.45).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)


func _animate(delta: float) -> void:
	if _body == null or is_dead:
		return
	_anim_time += delta
	var t := _anim_time
	var blend := minf(1.0, delta * 10.0)
	var moving := is_walking() and _body.visible

	var bob := 0.0
	var lean := 0.0
	var sway := 0.0
	var squash := 1.0
	var wave_speed := 1.6
	var wave_amp := 0.07
	if moving:
		# Ползёт: щупальца гребут волной, мантия покачивается вперёд-назад.
		var pace := clampf(visual_speed / 2.9, 0.6, 1.6)
		var stroke_before := floori(_walk_phase / PI)
		_walk_phase += delta * 6.5 * pace
		# Шлепок — на каждом нижнем положении мантии (|sin| проходит ноль), ~0,48 с.
		if floori(_walk_phase / PI) != stroke_before:
			SoundFx.play_near(self, SOUND_CRAWL, CRAWL_VOLUME_DB)
		bob = absf(sin(_walk_phase)) * 0.07
		lean = -0.16 + sin(_walk_phase * 2.0) * 0.04
		sway = sin(_walk_phase) * 0.06
		squash = 1.0 + sin(_walk_phase * 2.0) * 0.03
	else:
		var breathe := sin(t * 1.7)
		bob = breathe * 0.025
		lean = 0.03 + breathe * 0.02
		sway = sin(t * 0.6) * 0.04
		squash = 1.0 + breathe * 0.025

	# Плевок поверх позы.
	var wind := maxf(-_spit, 0.0)
	var hit := maxf(_spit, 0.0)
	lean += 0.18 * wind - 0.3 * hit
	squash *= 1.0 - 0.1 * wind + 0.08 * hit

	if _wrapping:
		lean = 0.15
		bob = WRAP_LIFT + sin(t * 2.0) * 0.03
	_body.position.y = lerpf(_body.position.y, bob + 0.08 * _cast, blend)
	_body.scale = _body.scale.lerp(Vector3.ONE * (WRAP_SCALE if _wrapping else 1.0), blend)
	if is_instance_valid(_wrap_coils):
		_wrap_coils.rotation.y += delta * 0.8
	var fast := minf(1.0, delta * 25.0)
	var mantle_blend := fast if _spit != 0.0 else blend
	_mantle.rotation.x = lerpf(_mantle.rotation.x, lean, mantle_blend)
	_mantle.rotation.z = lerpf(_mantle.rotation.z, sway, blend)
	var target_scale := Vector3(2.0 - squash, squash, 2.0 - squash)
	_mantle.scale = _mantle.scale.lerp(target_scale, mantle_blend)
	_face.rotation.y = lerpf(_face.rotation.y, sin(t * 0.45) * 0.15 if not moving else 0.0, blend)
	if _siphon != null:
		_siphon.scale = Vector3.ONE * (1.0 + 0.5 * hit + 0.15 * wind)

	for i in _tentacles.size():
		var chain: Array = _tentacles[i]
		var yaw := (i + 0.5) * TAU / TENTACLE_COUNT
		# Передние щупальца (у морды) — те, у кого направление ближе к -Z.
		var front := maxf(0.0, cos(yaw))
		var offset := i * 0.8
		for j in chain.size():
			var joint: Node3D = chain[j]
			var pitch: float = SEGMENT_PITCH[j]
			var curl := 0.0
			if moving:
				# Гребок: чётные и нечётные щупальца в противофазе, волна бежит к кончику.
				var stroke := sin(_walk_phase + (PI if i % 2 == 0 else 0.0) - j * 0.9)
				curl = stroke * 0.22 * (0.6 + 0.4 * j)
			else:
				curl = sin(t * wave_speed + offset - j * 0.7) * wave_amp * (1.0 + j * 0.6)
			# Плевок: передние щупальца поджимаются и выстреливают вверх-вперёд.
			if j == 0:
				pitch = lerpf(pitch, pitch + 0.55 * front, maxf(wind, hit))
			# Обвил союзника: щупальца уходят вниз и обнимают его (кольца — на союзнике).
			if _wrapping:
				pitch = -1.55 if j == 0 else 0.55
			# Колдовство: все щупальца поднимаются веером, кончики закручиваются.
			if _cast > 0.0:
				pitch = lerpf(pitch, -0.35 if j == 0 else 0.45 + j * 0.15, _cast)
			joint.rotation.x = lerpf(joint.rotation.x, pitch + curl, blend)
			if j == 1:
				joint.rotation.y = lerpf(joint.rotation.y, sin(t * 1.1 + offset) * 0.15, blend)


# --- Помощники ----------------------------------------------------------------------

func _pivot(parent: Node3D, at: Vector3) -> Node3D:
	var pivot := Node3D.new()
	pivot.position = at
	parent.add_child(pivot)
	return pivot


func _part(parent: Node3D, mesh: Mesh, color: Color, at: Vector3, rot := Vector3.ZERO,
		roughness := 0.8) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	instance.material_override = _material(color, roughness)
	instance.position = at
	instance.rotation = rot
	parent.add_child(instance)
	return instance


static func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var key := "%s|%.2f" % [color.to_html(), roughness]
	if not _material_cache.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = roughness
		_material_cache[key] = material
	return _material_cache[key]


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
