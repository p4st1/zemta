class_name Hummingbird
extends Hero
## Колибри — маленькая птичка-рапира. Ловкость, ближний бой: колет длинным клювом.
## Мало здоровья, много урона, самая быстрая из героев. Всё время висит в воздухе
## (но ходит по карте как все: над деревьями не летает).
##
##   Q  Цветник            — сажает цветы: враг, наступив, замирает на месте, союзник
##                           получает скорость атаки и броню
##   W  Стремительный рывок — два заряда: рывок вперёд, куда смотрит, и лечение
##   E  Нектарный прилив    — скорость бега и атаки себе и союзникам рядом
##   R  Неистовство         — выбирает врага и колет только его: скорость атаки и сильный
##                           вампиризм, в конце живого врага оглушает
##
## Звуки — assets/heroes/hummingbird/sounds (SoundFx, порядок — в README пака): жужжание
## крыльев всё время, пока жива; свист замаха и удар клюва; Q — россыпь семян, раскрытие
## цветов, захват и бонус; W — свист рывка и лечение; смерть.
##
## Модель — assets/heroes/hummingbird/hummingbird.glb (собирает tools/blender/hummingbird.py
## по заданию tasks/gpt_model_hummingbird.md).


var dash: SwiftDash = null
var frenzy: Frenzy = null

const ICON_FLOWER_BED := preload("res://assets/heroes/hummingbird/flower_bed.png")
const ICON_SWIFT_DASH := preload("res://assets/heroes/hummingbird/swift_dash.png")
const ICON_NECTAR_RUSH := preload("res://assets/heroes/hummingbird/nectar_rush.png")
const ICON_FRENZY := preload("res://assets/heroes/hummingbird/frenzy.png")

const SOUNDS := "res://assets/heroes/hummingbird/sounds/"
const SOUND_WING_HUM := preload(SOUNDS + "wing_hum_loop.wav")
const SOUND_DEATH := preload(SOUNDS + "death.wav")
const SOUND_Q_CAST := preload(SOUNDS + "q_cast.wav")
const SOUND_FLOWER_ROOT := preload(SOUNDS + "q_flower_root.wav")
const SOUND_FLOWER_BUFF := preload(SOUNDS + "q_flower_buff.wav")
const SOUND_W_HEAL := preload(SOUNDS + "w_heal.wav")
const SOUND_E_CAST := preload(SOUNDS + "e_cast.wav")
const SOUND_E_BUFF := preload(SOUNDS + "e_buff_apply.wav")
const SOUND_R_START := preload(SOUNDS + "r_start.wav")
const SOUND_R_LOOP := preload(SOUNDS + "r_frenzy_loop.wav")
const SOUND_R_END := preload(SOUNDS + "r_end.wav")
const SOUND_R_END_STUN := preload(SOUNDS + "r_end_stun.wav")
static var SOUND_WHOOSH := SoundFx.variants([preload(SOUNDS + "attack_whoosh_1.wav"),
	preload(SOUNDS + "attack_whoosh_2.wav"), preload(SOUNDS + "attack_whoosh_3.wav")])
static var SOUND_HIT := SoundFx.variants([preload(SOUNDS + "attack_hit_1.wav"),
	preload(SOUNDS + "attack_hit_2.wav"), preload(SOUNDS + "attack_hit_3.wav"),
	preload(SOUNDS + "attack_hit_4.wav")])
static var SOUND_BLOOM := SoundFx.variants([preload(SOUNDS + "q_flower_bloom_1.wav"),
	preload(SOUNDS + "q_flower_bloom_2.wav")])
static var SOUND_DASH := SoundFx.variants([preload(SOUNDS + "w_dash_1.wav"),
	preload(SOUNDS + "w_dash_2.wav")])
static var SOUND_LIFESTEAL := SoundFx.variants([preload(SOUNDS + "r_lifesteal_1.wav"),
	preload(SOUNDS + "r_lifesteal_2.wav"), preload(SOUNDS + "r_lifesteal_3.wav")])
## Жужжание — тихо и «из-под крыльев» (SoundFx near); в полёте громче и выше, чем в покое.
const HUM_VOLUME_DB := -5.0
const HUM_FLY_VOLUME_DB := -2.0
const HUM_FLY_PITCH := 1.12

## Петля жужжания (заводится в _process: у «манекена» в меню её нет).
var _hum: AudioStreamPlayer3D = null


func _init() -> void:
	super()
	unit_name = "Колибри"
	primary_attribute = Attribute.AGILITY
	base_strength = 15.0
	base_agility = 26.0
	base_intelligence = 15.0
	strength_gain = 1.6
	agility_gain = 3.2
	intelligence_gain = 1.5
	base_damage_min = 34.0
	base_damage_max = 40.0
	base_armor = 1.0
	base_attack_range = 1.5
	base_attack_time = 1.6
	attack_point = 0.3
	is_ranged = false
	base_move_speed = 3.15

	add_ability(FlowerBed.new())
	dash = add_ability(SwiftDash.new()) as SwiftDash
	add_ability(NectarRush.new())
	frenzy = add_ability(Frenzy.new()) as Frenzy


func _ready() -> void:
	super()
	attack_started.connect(_on_attack_started_anim)
	attack_started.connect(func(_target: Unit) -> void: SoundFx.play(self, SOUND_WHOOSH))
	attack_landed.connect(_on_attack_landed_sound)
	ability_cast.connect(_on_ability_cast_anim)
	respawned.connect(_on_respawned_anim)
	_animation.animation_finished.connect(_on_visual_animation_finished)
	_play_visual(&"idle")
	# Сразу в позу idle: в меню герой стоит «манекеном» без обработки, и поза покоя
	# модели (размах крыльев для рига) там выглядит странно.
	_animation.seek(0.0, true)


func _on_attack_landed_sound(target: Unit, _damage: float) -> void:
	SoundFx.play(self, SOUND_HIT)
	# Глоток нектара поверх удара — пока ульта пьёт цель.
	if frenzy.active and target == frenzy.target:
		SoundFx.play(self, SOUND_LIFESTEAL)


func _process(delta: float) -> void:
	_animate(delta)
	_update_hum(delta)


## Жужжание крыльев: пока жива — всегда, в полёте громче и выше.
func _update_hum(delta: float) -> void:
	if is_dead:
		return
	if _hum == null or not is_instance_valid(_hum):
		_hum = SoundFx.play_loop(self, SOUND_WING_HUM, HUM_VOLUME_DB, true)
		if _hum == null:
			return
	var flying := 1.0 if is_walking() else 0.0
	var blend := 1.0 - exp(-6.0 * delta)
	_hum.volume_db = lerpf(_hum.volume_db, lerpf(HUM_VOLUME_DB, HUM_FLY_VOLUME_DB, flying), blend)
	_hum.pitch_scale = lerpf(_hum.pitch_scale, lerpf(1.0, HUM_FLY_PITCH, flying), blend)


func _physics_process(delta: float) -> void:
	super(delta)
	# Оглушение или смерть обрывают рывок.
	if dash.is_dashing and not can_act():
		dash.stop_dash()


func _on_death(killer: Unit) -> void:
	dash.stop_dash()
	frenzy.finish(false, true)
	super(killer)
	SoundFx.fade_out(_hum, 0.05)
	_hum = null
	SoundFx.play_at(self, global_position, SOUND_DEATH)
	_play_death()


# --- Приказы во время рывка -------------------------------------------------------
# Рывок не прерывается: новый приказ запоминается и выполняется сразу после него.

var _after_dash: Callable = Callable()


func is_dashing() -> bool:
	return dash != null and dash.is_dashing


func on_dash_finished() -> void:
	var queued := _after_dash
	_after_dash = Callable()
	# Отложенно: когда рывок закончился, герой сам сбрасывает приказ применения (order_stop),
	# и запомненный приказ должен прийти уже после этого.
	if queued.is_valid():
		queued.call_deferred()


func order_move(point: Vector3) -> void:
	if is_dashing():
		_after_dash = order_move.bind(point)
		return
	if _frenzy_redirect():
		return
	super(point)


func order_attack(target: Unit) -> void:
	if is_dashing():
		_after_dash = order_attack.bind(target)
		return
	if _frenzy_redirect():
		return
	super(target)


func order_attack_move(point: Vector3) -> void:
	if is_dashing():
		_after_dash = order_attack_move.bind(point)
		return
	if _frenzy_redirect():
		return
	super(point)


func order_stop() -> void:
	if is_dashing():
		_after_dash = order_stop
		return
	if _frenzy_redirect():
		return
	super()


func order_hold() -> void:
	if is_dashing():
		_after_dash = order_hold
		return
	if _frenzy_redirect():
		return
	super()


# --- Приказы во время ульты -------------------------------------------------------
# «Неистовство»: Колибри бьёт только свою цель. Любой приказ движения/атаки (и сброс
# приказа после применения способности) превращается в «атаковать цель». Способности и
# предметы применять можно — после них Колибри возвращается к цели.

func _frenzy_redirect() -> bool:
	if frenzy == null or not frenzy.engage():
		return false
	if order != Order.ATTACK or order_target != frenzy.target:
		super.order_attack(frenzy.target)
	return true


func order_cast(index: int, target_unit: Unit = null, target_point := Vector3.ZERO) -> bool:
	if is_dashing():
		if get_ability(index) == null or not get_ability(index).can_cast():
			return super(index, target_unit, target_point)
		_after_dash = func() -> void: order_cast(index, target_unit, target_point)
		return true
	return super(index, target_unit, target_point)


# =====================================================================================
# Способности. Пока только описания: эффекты появятся по шагам (Q, W, E, R).
# =====================================================================================

class FlowerBed extends Ability:
	## Цветы: один в центре и кольцо вокруг на таком расстоянии (м).
	const RING_RADIUS := 1.8

	func _init() -> void:
		id = &"flower_bed"
		display_name = "Цветник"
		icon = ICON_FLOWER_BED
		icon_color = Color(0.95, 0.5, 0.7)
		target_type = TargetType.POINT
		cast_ranges = [7.0]
		aoe_radius = 3.0
		cast_point = 0.25
		mana_costs = [90.0, 100.0, 110.0, 120.0]
		cooldowns = [18.0, 16.0, 14.0, 12.0]
		values = {
			"flowers": [5.0],
			"lifetime": [20.0],
			"root": [1.2, 1.5, 1.8, 2.1],
			"attack_speed": [30.0, 45.0, 60.0, 75.0],
			"armor": [3.0, 4.0, 5.0, 6.0],
			"buff_duration": [6.0],
		}
		description = "Сажает {flowers} цветов в точке, они живут {lifetime} сек. Вражеский " \
			+ "герой, наступив на цветок, замирает на месте на {root} сек. Союзный герой " \
			+ "получает +{attack_speed} к скорости атаки и +{armor} брони на {buff_duration} сек. " \
			+ "Каждый цветок срабатывает один раз."

	func _on_cast(_unit: Unit, point: Vector3) -> void:
		SoundFx.play(owner, SOUND_Q_CAST)
		var count := int(get_value("flowers"))
		var map := owner.get_world_3d().navigation_map
		# Кольцо развёрнуто по взгляду Колибри, чтобы раскладка не была всегда одинаковой.
		var start_angle := owner.rotation.y + PI * 0.25
		for i in count:
			var spot := point
			if i > 0:
				var angle := start_angle + TAU * (i - 1) / maxf(count - 1, 1)
				spot += Vector3(cos(angle), 0.0, sin(angle)) * RING_RADIUS
			spot = Terrain.on_ground(NavigationServer3D.map_get_closest_point(map, Terrain.on_ground(spot)))
			var flower := Flower.new()
			flower.caster = owner
			flower.duration = get_value("lifetime")
			flower.root_time = get_value("root")
			flower.attack_speed = get_value("attack_speed")
			flower.armor = get_value("armor")
			flower.buff_duration = get_value("buff_duration")
			flower.place(owner.get_parent(), spot)


## Цветок из «Цветника». Срабатывает один раз на первого героя, который на него наступил
## (крипы цветы не трогают, иначе на линии их сразу бы растоптали). Пока распускается
## (ARM_TIME), не срабатывает: врагу под ногами можно успеть отойти. Картинка — FlowerFx.
class Flower extends AreaEffect:
	const TRIGGER_RADIUS := 0.55
	const ARM_TIME := 0.4

	var root_time := 1.2
	var attack_speed := 30.0
	var armor := 3.0
	var buff_duration := 6.0

	func _init() -> void:
		radius = TRIGGER_RADIUS
		arm_time = ARM_TIME
		affects = Affects.ALL
		heroes_only = true
		duration = 20.0
		with_fx(Hummingbird.flower_fx)

	func _on_start() -> void:
		SoundFx.play(self, Hummingbird.SOUND_BLOOM)

	func _on_tick(units: Array[Unit]) -> void:
		if not units.is_empty():
			trigger(units[0] as Hero)

	## Наступили: враг замирает, союзник получает бонусы. Цветок разлетается.
	func trigger(hero: Hero) -> void:
		if hero == null or not is_armed():
			return
		var enemy := hero.team != team
		# Цветок сейчас исчезнет — звук остаётся в его точке.
		SoundFx.play_at(self, global_position, SOUND_FLOWER_ROOT if enemy else SOUND_FLOWER_BUFF)
		if enemy:
			var root := Modifier.root(get_caster(), root_time)
			root.icon = Hummingbird.ICON_FLOWER_BED
			root.apply_to(hero)
		else:
			var buff := Modifier.new(&"flower_bed", get_caster(), buff_duration).named("Цветник")
			buff.icon = Hummingbird.ICON_FLOWER_BED
			buff \
				.with_bonus(Unit.Stat.ATTACK_SPEED, attack_speed) \
				.with_bonus(Unit.Stat.ARMOR, armor).apply_to(hero)
		var color: Color = FlowerFx.PETAL_TINT.get(team, Color.WHITE) * Color(1.0, 0.6, 0.8)
		CombatFx.impact(get_parent() as Node3D, global_position + Vector3.UP * 0.5, color, 0.35, get_caster())
		if fx is FlowerFx:
			(fx as FlowerFx).burst()
		end()

	func _fx_fade_time(_expired: bool) -> float:
		return FlowerFx.WILT_TIME


## Картинка цветка: распускается, покачивается; при срабатывании разлетается,
## по времени — вянет (уходит в землю).
class FlowerFx extends Fx:
	const MODEL := preload("res://assets/heroes/hummingbird/flower.glb")
	const WILT_TIME := 0.35
	const MODEL_SCALE := 2.0
	## Светящееся кольцо под цветком — где он сработает (и что это не простой цветок карты).
	const RING_COLOR := Color(1.0, 0.55, 0.8, 0.55)
	## Лепестки по команде: у Зари белые с розовым, у Мглы — сиреневые.
	const PETAL_TINT := {
		Unit.Team.DAWN: Color(1.0, 1.0, 1.0),
		Unit.Team.DUSK: Color(0.62, 0.55, 1.0),
	}

	var team: Unit.Team = Unit.Team.DAWN
	var _model: Node3D = null
	var _ring: MeshInstance3D = null
	var _animation: AnimationPlayer = null
	var _bursting := false

	func _ready() -> void:
		_model = MODEL.instantiate() as Node3D
		_model.scale = Vector3.ONE * MODEL_SCALE
		_model.rotation.y = randf() * TAU
		add_child(_model)
		var mesh := _model.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		Hummingbird._use_vertex_colors(mesh)
		for surface in mesh.mesh.get_surface_count():
			var material := mesh.mesh.surface_get_material(surface) as StandardMaterial3D
			if material != null and material.resource_name == "Petals":
				var petals := material.duplicate() as StandardMaterial3D
				petals.albedo_color = PETAL_TINT.get(team, Color.WHITE)
				mesh.set_surface_override_material(surface, petals)
		_add_ring()
		_animation = _model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
		_animation.get_animation(&"idle").loop_mode = Animation.LOOP_LINEAR
		_animation.play(&"bloom")
		_animation.queue(&"idle")

	## Цветок сработал: кольцо пропадает, лепестки разлетаются (анимация burst).
	func burst() -> void:
		if is_stopping():
			return
		_bursting = true
		if _ring != null:
			_ring.queue_free()
			_ring = null
		_animation.play(&"burst")
		stop(0.0, _animation.get_animation(&"burst").length)

	## Время вышло: цветок уходит в землю.
	func _on_stop(fade_time: float) -> void:
		if _bursting:
			return
		var tween := create_tween().set_parallel(true)
		tween.tween_property(_model, "scale", Vector3.ONE * 0.01, fade_time) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
		if _ring != null:
			tween.tween_property(_ring, "scale", Vector3(0.01, 0.15, 0.01), fade_time)

	func _add_ring() -> void:
		var torus := TorusMesh.new()
		torus.inner_radius = Flower.TRIGGER_RADIUS + 0.35
		torus.outer_radius = Flower.TRIGGER_RADIUS + 0.45
		torus.rings = 32
		torus.ring_segments = 6
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.albedo_color = RING_COLOR * PETAL_TINT.get(team, Color.WHITE)
		_ring = MeshInstance3D.new()
		_ring.name = "Ring"
		_ring.mesh = torus
		_ring.material_override = material
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ring.position.y = 0.03
		add_child(_ring)
		_ring.scale = Vector3(0.01, 0.15, 0.01)
		create_tween().tween_property(_ring, "scale", Vector3(1.0, 0.15, 1.0), Flower.ARM_TIME) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func flower_fx(area: AreaEffect) -> Fx:
	var fx := FlowerFx.new()
	fx.name = "FlowerFx"
	fx.team = area.team
	fx.source = area.get_caster()
	return fx.place(area.get_parent(), area.global_position)


class SwiftDash extends Ability:
	## Время рывка (сек): 5 м за 0,2 — почти мгновенно, но видно полёт.
	const DASH_TIME := 0.2
	## Пауза между рывками, чтобы двойное нажатие не тратило оба заряда разом.
	const CHARGE_GAP := 0.3
	## Шаг проверки пути: где путь упрётся в дерево или край, там рывок и закончится.
	const PROBE_STEP := 0.25

	var charges := 2
	var is_dashing := false
	var _recharge_left := 0.0
	var _from := Vector3.ZERO
	var _to := Vector3.ZERO
	var _dash_time := 0.0

	func _init() -> void:
		id = &"swift_dash"
		display_name = "Стремительный рывок"
		icon = ICON_SWIFT_DASH
		icon_color = Color(0.3, 0.85, 0.6)
		target_type = TargetType.NO_TARGET
		cast_point = 0.0
		mana_costs = [40.0]
		cooldowns = [0.0]
		values = {
			"charges": [2.0],
			"charge_time": [14.0],
			"distance": [5.0],
			"heal": [60.0, 90.0, 120.0, 150.0],
		}
		description = "Рывок на {distance} м вперёд, куда смотрит Колибри, сквозь врагов " \
			+ "(но не сквозь деревья), и +{heal} здоровья. {charges} заряда, каждый " \
			+ "восстанавливается {charge_time} сек."

	func get_max_charges() -> int:
		return int(get_value("charges"))

	func get_charges() -> int:
		return charges

	## Сколько готов следующий заряд (0..1); 1 — все заряды на месте.
	func get_charge_progress() -> float:
		if charges >= get_max_charges():
			return 1.0
		return 1.0 - _recharge_left / get_value("charge_time")

	## Без зарядов «перезарядка» — до следующего заряда (для циферблата на значке).
	func get_cooldown_fraction() -> float:
		if charges > 0:
			return clampf(cooldown_left / CHARGE_GAP, 0.0, 1.0)
		return clampf(_recharge_left / get_value("charge_time"), 0.0, 1.0)

	func _unavailable_reason() -> String:
		if owner != null and owner.has_state(Unit.State.ROOTED):
			return "Нельзя: обездвижен"
		return ""

	func _on_cast(_unit: Unit, _point: Vector3) -> void:
		charges -= 1
		if _recharge_left <= 0.0:
			_recharge_left = get_value("charge_time")
		cooldown_left = CHARGE_GAP if charges > 0 else _recharge_left
		var yaw := owner.rotation.y
		var direction := Vector3(-sin(yaw), 0.0, -cos(yaw))
		_from = owner.global_position
		_to = _find_end(_from, direction, get_value("distance"))
		_dash_time = 0.0
		is_dashing = true
		owner.heal(get_value("heal"), owner)
		(owner as Hummingbird).play_dash_animation()
		SoundFx.play(owner, Hummingbird.SOUND_DASH)
		SoundFx.play(owner, SOUND_W_HEAL)

	## Конец пути: идём шагами вперёд, пока точка остаётся на проходимой земле.
	func _find_end(from: Vector3, direction: Vector3, distance: float) -> Vector3:
		var map := owner.get_world_3d().navigation_map
		var end := from
		var travelled := PROBE_STEP
		while travelled <= distance + 0.001:
			var probe := from + direction * minf(travelled, distance)
			var closest := WalkGrid.closest_point(map, probe)
			probe = Terrain.on_ground(probe)
			if probe.distance_to(closest) > 0.15:
				break
			end = probe
			travelled += PROBE_STEP
		return end

	## Пока летим, «применение» продолжается: так герой не берёт другие приказы.
	func update_cast(delta: float) -> bool:
		if is_dashing:
			return _update_dash(delta)
		var continues := super(delta)
		return continues or is_dashing

	func _update_dash(delta: float) -> bool:
		_dash_time += delta
		var t := minf(_dash_time / DASH_TIME, 1.0)
		owner.global_position = _from.lerp(_to, t)
		if t >= 1.0:
			stop_dash()
			return false
		return true

	## Оглушение или смерть обрывают рывок там, где Колибри сейчас.
	func stop_dash() -> void:
		if not is_dashing:
			return
		is_dashing = false
		(owner as Hummingbird).on_dash_finished()

	## Заряды копятся по одному, даже пока способность не нужна.
	func _on_tick(delta: float) -> void:
		var max_charges := get_max_charges()
		if charges >= max_charges:
			_recharge_left = 0.0
			return
		_recharge_left -= delta
		if _recharge_left <= 0.0:
			charges += 1
			_recharge_left = get_value("charge_time") if charges < max_charges else 0.0
		if charges == 0:
			cooldown_left = _recharge_left


class NectarRush extends Ability:
	func _init() -> void:
		id = &"nectar_rush"
		display_name = "Нектарный прилив"
		icon = ICON_NECTAR_RUSH
		icon_color = Color(1.0, 0.78, 0.25)
		target_type = TargetType.NO_TARGET
		aoe_radius = 9.0
		cast_point = 0.1
		mana_costs = [50.0, 60.0, 70.0, 80.0]
		cooldowns = [20.0]
		values = {
			"radius": [9.0],
			"move_speed": [12.0, 16.0, 20.0, 24.0],
			"attack_speed": [20.0, 35.0, 50.0, 65.0],
			"duration": [6.0],
		}
		description = "Колибри и союзники в радиусе {radius} м получают +{move_speed}% " \
			+ "к скорости бега и +{attack_speed} к скорости атаки на {duration} сек."

	func _on_cast(_unit: Unit, _point: Vector3) -> void:
		SoundFx.play(owner, SOUND_E_CAST)
		CombatFx.cast_burst(owner, NectarModifier.COLOR)
		var radius := get_value("radius")
		for node in owner.get_tree().get_nodes_in_group("heroes"):
			var hero := node as Hero
			if hero == null or hero.team != owner.team or not Unit.is_valid_target(hero):
				continue
			if hero != owner and hero.flat_distance_to(owner.global_position) > radius:
				continue
			NectarModifier.new(owner, get_value("duration"), get_value("move_speed") / 100.0,
				get_value("attack_speed")).apply_to(hero)
			if hero != owner:
				SoundFx.play(hero, SOUND_E_BUFF)


## Бафф «Нектарного прилива»: пока висит, у ног героя золотое кольцо и вверх летит пыльца.
class NectarModifier extends AuraModifier:
	const COLOR := Color(1.0, 0.78, 0.25)

	func _init(p_source: Unit, p_duration: float, move_percent: float, attack_speed: float) -> void:
		super(&"nectar_rush", p_source, p_duration, COLOR, "NectarAura")
		named("Нектарный прилив")
		icon = ICON_NECTAR_RUSH
		with_percent(Unit.Stat.MOVE_SPEED, move_percent)
		with_bonus(Unit.Stat.ATTACK_SPEED, attack_speed)


## Видимая часть эффекта: пульсирующее кольцо у ног и искорки, поднимающиеся вверх.
## Золотое — «Нектарный прилив», красное — «Неистовство».
class BuffAura extends Node3D:
	const RING_RADIUS := 0.75
	const FADE_TIME := 0.3
	var color := Color(1.0, 0.78, 0.25)
	var node_name := "BuffAura"
	var _ring: MeshInstance3D = null
	var _material: StandardMaterial3D = null
	var _pollen: GPUParticles3D = null
	var _time := 0.0

	func _ready() -> void:
		name = node_name
		var torus := TorusMesh.new()
		torus.inner_radius = RING_RADIUS - 0.07
		torus.outer_radius = RING_RADIUS
		torus.rings = 32
		torus.ring_segments = 6
		_material = StandardMaterial3D.new()
		_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_material.albedo_color = Color(color, 0.7)
		_ring = MeshInstance3D.new()
		_ring.mesh = torus
		_ring.material_override = _material
		_ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_ring.position.y = 0.05
		add_child(_ring)
		_ring.scale = Vector3(0.2, 0.15, 0.2)
		create_tween().tween_property(_ring, "scale", Vector3(1.0, 0.15, 1.0), 0.25) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_pollen = _make_pollen()
		add_child(_pollen)

	func _process(delta: float) -> void:
		_time += delta
		if _ring != null:
			var pulse := 1.0 + 0.06 * sin(_time * 7.0)
			_ring.rotation.y += delta * 1.5
			_ring.scale.x = pulse
			_ring.scale.z = pulse

	## Бафф закончился: кольцо гаснет, пыльца долетает, узел удаляется.
	func fade() -> void:
		if not is_inside_tree():
			queue_free()
			return
		set_process(false)
		_pollen.emitting = false
		var tween := create_tween().set_parallel(true)
		tween.tween_property(_material, "albedo_color:a", 0.0, FADE_TIME)
		tween.tween_property(_ring, "scale", Vector3(1.4, 0.15, 1.4), FADE_TIME)
		tween.chain().tween_interval(_pollen.lifetime)
		tween.chain().tween_callback(queue_free)

	func _make_pollen() -> GPUParticles3D:
		var process := ParticleProcessMaterial.new()
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_RING
		process.emission_ring_axis = Vector3.UP
		process.emission_ring_radius = RING_RADIUS
		process.emission_ring_inner_radius = RING_RADIUS * 0.6
		process.emission_ring_height = 0.1
		process.direction = Vector3.UP
		process.spread = 12.0
		process.initial_velocity_min = 0.9
		process.initial_velocity_max = 1.5
		process.gravity = Vector3.ZERO
		process.scale_min = 0.6
		process.scale_max = 1.2
		var fade_out := Gradient.new()
		fade_out.set_color(0, Color(1, 1, 1, 1))
		fade_out.set_color(1, Color(1, 1, 1, 0))
		var ramp := GradientTexture1D.new()
		ramp.gradient = fade_out
		process.color_ramp = ramp
		var particles := GPUParticles3D.new()
		particles.amount = 24
		particles.lifetime = 0.9
		particles.local_coords = false
		particles.process_material = process
		var quad := QuadMesh.new()
		quad.size = Vector2(0.17, 0.17)
		particles.draw_pass_1 = quad
		particles.material_override = CombatFx.glow_material(color, 3.2, "dot", true)
		particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		particles.visibility_aabb = AABB(Vector3(-2, -1, -2), Vector3(4, 4, 4))
		particles.position.y = 0.1
		particles.emitting = true
		return particles


class Frenzy extends Ability:
	func _init() -> void:
		id = &"frenzy"
		display_name = "Неистовство"
		icon = ICON_FRENZY
		icon_color = Color(0.9, 0.2, 0.3)
		target_type = TargetType.UNIT
		target_team = TargetTeam.ENEMY
		is_ultimate = true
		max_level = ULTIMATE_MAX_LEVEL
		cast_ranges = [6.0]
		cast_point = 0.2
		mana_costs = [100.0, 150.0, 200.0]
		cooldowns = [80.0, 70.0, 60.0]
		values = {
			"duration": [4.0],
			"attack_speed": [100.0, 150.0, 200.0],
			"lifesteal": [40.0, 55.0, 70.0],
			"stun": [1.0, 1.5, 2.0],
		}
		description = "Колибри набрасывается на врага и {duration} сек колет только его: " \
			+ "+{attack_speed} к скорости атаки и {lifesteal}% вампиризма. Если враг выжил, " \
			+ "в конце он оглушён на {stun} сек. Колибри пролетает сквозь крипов и героев, " \
			+ "способности применять можно. Оглушение Колибри прерывает ульту."

	## Цель убежала так далеко (телепорт, рывок) — ульта заканчивается.
	const LEASH := 12.0
	const LOOP_FADE := 0.25

	## Ульта идёт: Колибри бьёт только target, приказы игрока превращаются в «бить его».
	var active := false
	var target: Unit = null
	var _left := 0.0
	var _loop: AudioStreamPlayer3D = null
	var _mark: Modifier = null

	func _on_cast(unit: Unit, _point: Vector3) -> void:
		if unit == null or not Unit.is_valid_target(unit):
			return
		active = true
		target = unit
		_left = get_value("duration")
		var buff := AuraModifier.new(&"frenzy", owner, _left, FrenzyMark.COLOR, "FrenzyAura").named("Неистовство")
		buff.icon = ICON_FRENZY
		# Летит к цели над крипами и героями — никого не обходит.
		buff.with_state(Unit.State.PHASED) \
			.with_bonus(Unit.Stat.ATTACK_SPEED, get_value("attack_speed")) \
			.with_bonus(Unit.Stat.LIFESTEAL, get_value("lifesteal") / 100.0) \
			.apply_to(owner)
		_mark = FrenzyMark.new(owner, _left).apply_to(target)
		SoundFx.play(owner, SOUND_R_START)
		_loop = SoundFx.play_loop(owner, SOUND_R_LOOP)
		CombatFx.impact(owner.get_parent() as Node3D, target.global_position + Vector3.UP, FrenzyMark.COLOR, 0.5)

	## Пока ульта идёт, любой приказ — «бить цель». Если бить её уже нельзя, ульта кончается.
	func engage() -> bool:
		if not active:
			return false
		if not owner.can_attack_target(target):
			finish(false)
			return false
		return true

	func _on_tick(delta: float) -> void:
		if not active:
			return
		if owner.is_stunned():
			finish(false)
			return
		if not owner.can_attack_target(target) or owner.flat_distance_to(target.global_position) > LEASH:
			finish(false)
			return
		_left -= delta
		if _left <= 0.0:
			finish(true)

	## Конец ульты. with_stun — время вышло, цель жива: она оглушена.
	## silent — без звука спада (смерть Колибри).
	func finish(with_stun: bool, silent := false) -> void:
		if not active:
			return
		active = false
		var frenzy := Modifier.find_on(owner, &"frenzy", owner)
		if frenzy != null:
			frenzy.expire()
		if _mark != null:
			_mark.expire()
			_mark = null
		SoundFx.fade_out(_loop, LOOP_FADE)
		_loop = null
		var stunned := false
		if with_stun and Unit.is_valid_target(target):
			Modifier.stun(owner, get_value("stun")).apply_to(target)
			# Иммунитет к эффектам не даёт оглушить — тогда и звона нет.
			stunned = Modifier.find_on(target, &"stun", owner) != null
		if stunned:
			SoundFx.play_at(owner, target.global_position, SOUND_R_END_STUN)
			CombatFx.impact(owner.get_parent() as Node3D, target.global_position + Vector3.UP * 1.2,
				Color(1.0, 0.85, 0.3), 0.6)
		elif not silent:
			SoundFx.play(owner, SOUND_R_END)
		target = null


## Метка на цели «Неистовства»: красное кольцо под ней и значок в её эффектах.
class FrenzyMark extends AuraModifier:
	const COLOR := Color(1.0, 0.25, 0.3)

	func _init(p_source: Unit, p_duration: float) -> void:
		super(&"frenzy_mark", p_source, p_duration, COLOR, "FrenzyMarkAura")
		named("Неистовство Колибри")
		icon = ICON_FRENZY
		as_debuff(COLOR)


## Эффект с видимой аурой (BuffAura): она появляется вместе с эффектом и гаснет с ним.
class AuraModifier extends Modifier:
	var aura_color := Color.WHITE
	var aura_name := "BuffAura"
	var _aura: BuffAura = null

	func _init(p_id: StringName, p_source: Unit, p_duration: float, p_color: Color, p_aura_name: String) -> void:
		super(p_id, p_source, p_duration)
		aura_color = p_color
		aura_name = p_aura_name
		icon_color = p_color

	func on_applied(unit: Unit) -> void:
		super(unit)
		_aura = BuffAura.new()
		_aura.color = aura_color
		_aura.node_name = aura_name
		unit.add_child(_aura)

	func on_removed(unit: Unit) -> void:
		super(unit)
		if _aura != null and is_instance_valid(_aura):
			_aura.fade()
		_aura = null


# =====================================================================================
# Внешний вид
# =====================================================================================

const MODEL := preload("res://assets/heroes/hummingbird/hummingbird.glb")
## Сверху птица должна читаться не мельче других героев.
const VISUAL_SCALE := 1.35
const ANIMATION_BLEND := 0.12
## Кадр укола в клипах attack_1/attack_2 (9-й из 30 в секунду).
const STRIKE_TIME := 0.3
## При какой скорости клип fly идёт с обычной скоростью.
const FLY_REFERENCE_SPEED := 3.15

var _model: Node3D = null
var _animation: AnimationPlayer = null
var _mesh: MeshInstance3D = null
var _blink_index := -1
var _blink_time := 0.0
var _blink_tween: Tween = null
var _second_strike := false


func _build_visual() -> Node3D:
	var root := Node3D.new()
	_model = MODEL.instantiate() as Node3D
	_model.name = "Model"
	_model.scale = Vector3.ONE * VISUAL_SCALE
	root.add_child(_model)
	_animation = _model.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for clip: StringName in [&"idle", &"fly"]:
		_animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	for instance: MeshInstance3D in _model.find_children("*", "MeshInstance3D", true, false):
		_use_vertex_colors(instance)
		# Веера крыльев полупрозрачные: тень от них была бы сплошной.
		if instance.name.begins_with("WingBlur"):
			instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_mesh = _model.find_child("Hummingbird", true, false) as MeshInstance3D
	_blink_index = _mesh.find_blend_shape_by_name(&"Blink")
	_mesh.set_blend_shape_value(_blink_index, 0.0)
	_blink_time = randf_range(2.5, 5.0)
	return root


## В импорте glTF материал может не брать цвет вершин (атрибут Tint) — включаем.
static func _use_vertex_colors(instance: MeshInstance3D) -> void:
	var mesh := instance.mesh as ArrayMesh
	if mesh == null:
		return
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as StandardMaterial3D
		if material != null:
			material.vertex_color_use_as_albedo = (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0


## Точка кончика клюва в мире (для эффектов удара).
func get_beak_tip() -> Vector3:
	var skeleton := _model.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var bone := skeleton.find_bone("beak_tip")
	return skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin


# --- Анимация -----------------------------------------------------------------------

func _animate(delta: float) -> void:
	if _animation == null or is_dead:
		return
	var clip := _animation.current_animation
	if clip != &"attack_1" and clip != &"attack_2" and clip != &"cast" and clip != &"dash":
		_play_locomotion()
	_blink_time -= delta
	if _blink_time <= 0.0:
		_blink_time = randf_range(2.5, 5.0)
		_blink_tween = create_tween()
		var value := NodePath("blend_shapes/Blink")
		_blink_tween.tween_property(_mesh, value, 1.0, 0.055)
		_blink_tween.tween_interval(0.028)
		_blink_tween.tween_property(_mesh, value, 0.0, 0.075)


func _play_locomotion() -> void:
	if is_walking():
		_play_visual(&"fly")
		_animation.speed_scale = maxf(visual_speed, 1.0) / FLY_REFERENCE_SPEED
	else:
		_play_visual(&"idle")


func _play_visual(clip: StringName, speed: float = 1.0, restart := false) -> void:
	if _animation.current_animation != clip or restart:
		_animation.speed_scale = 1.0
		_animation.play(clip, ANIMATION_BLEND, speed)
		if restart:
			_animation.seek(0.0, true)


## Укол клювом: два клипа по очереди, кадр укола совпадает с концом игрового замаха.
func _on_attack_started_anim(_target: Unit) -> void:
	if _animation == null or is_dead:
		return
	var clip := &"attack_2" if _second_strike else &"attack_1"
	_second_strike = not _second_strike
	_play_visual(clip, STRIKE_TIME / maxf(get_attack_point_time(), 0.001), true)


func _on_ability_cast_anim(ability: Ability) -> void:
	# У рывка свой клип (play_dash_animation), его не перебиваем.
	if _animation != null and not is_dead and not ability is SwiftDash:
		_play_visual(&"cast", 1.0, true)


## Рывок (W): короткий клип «стрелой».
func play_dash_animation() -> void:
	if _animation != null and not is_dead:
		_play_visual(&"dash", 1.0, true)


func _play_death() -> void:
	if _animation == null:
		return
	_visual.show()
	_play_visual(&"death", 1.0, true)


func _on_visual_animation_finished(clip: StringName) -> void:
	if clip == &"death":
		if is_dead:
			_visual.hide()
	elif not is_dead:
		_play_locomotion()


func _on_respawned_anim(_hero: Hero) -> void:
	if _blink_tween != null:
		_blink_tween.kill()
	_mesh.set_blend_shape_value(_blink_index, 0.0)
	_blink_time = randf_range(2.5, 5.0)
	_animation.stop()
	_play_visual(&"idle")
