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

const SKIN_COLOR := Color(0.44, 0.52, 0.6)
const IRON_COLOR := Color(0.42, 0.42, 0.44)
const CHAIN_LINKS := 9

## Модель (tools/blender/authority.py): скелет и клипы idle, walk, attack, cast, pull,
## sit, hide, death; сокеты cuff.L/R, head_socket, mug_socket; shape key Blink.
const AUTHORITY_MODEL := preload("res://assets/heroes/authority/authority.glb")
const ANIMATION_BLEND := 0.15
## Кадр удара в клипе attack (12 из 30 в секунду) — совпадает с концом игрового замаха.
const ATTACK_CONTACT_TIME := 12.0 / 30.0
## При какой скорости бега клип walk идёт с обычной скоростью.
const WALK_REFERENCE_SPEED := 3.0
const LOOPED_CLIPS: Array[StringName] = [&"idle", &"walk", &"pull", &"sit"]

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
## Касание земли в клипе walk (сек): левая и правая нога в самой нижней точке.
const STEP_TIMES: Array[float] = [0.02, 0.42]
## Шаги — тихо и «из-под ног» (SoundFx.play_near).
const STEP_VOLUME_DB := -4.0
## За сколько гаснут петли: скрип стульев — после ответа, цепь — при ударе или обрыве.
const THINK_LOOP_FADE := 0.1
const PULL_LOOP_FADE := 0.08

static var _material_cache := {}

var riddle: Riddle = null
var humiliate: Humiliate = null

var _body: Node3D = null
var _animation: AnimationPlayer = null
var _mesh: MeshInstance3D = null
var _blink_index := -1
var _blink_time := 0.0
var _blink_tween: Tween = null
## Точки на наручниках, между которыми висит цепь.
var _cuff_left: Node3D = null
var _cuff_right: Node3D = null
## Сокет в правой руке — туда ставится кружка чифира.
var _mug_holder: Node3D = null
var _chain: Array[Node3D] = []
## Тянет цепь (ульта): клип pull.
var _pulling := false
## Позиция клипа walk в прошлом кадре (-1 — клип не играл): для шагов.
var _walk_position := -1.0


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

	riddle = add_ability(Riddle.new()) as Riddle
	add_ability(UnderTheBunk.new())
	add_ability(Chifir.new())
	humiliate = add_ability(Humiliate.new()) as Humiliate


func _ready() -> void:
	super()
	attack_started.connect(_on_attack_started_anim)
	attack_started.connect(func(_target: Unit) -> void: SoundFx.play(self, SOUND_SWING))
	attack_landed.connect(_on_attack_landed_sound)
	ability_cast.connect(_on_ability_cast_anim)
	respawned.connect(_on_respawned_anim)
	_animation.animation_finished.connect(_on_visual_animation_finished)


func _physics_process(delta: float) -> void:
	super(delta)
	# Пока Authority мёртв, способности не тикают — но загадка, заданная до смерти,
	# всё равно решается вовремя (иначе стулья и их скрип висели бы до возрождения).
	if is_dead and riddle != null:
		riddle._on_tick(delta)


func _process(delta: float) -> void:
	_animate(delta)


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
		question.display = ChairsDisplay.new()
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
	var display: ChairsDisplay = null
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


## Два стула над головой цели: висят, пока она думает; выбранный падает на неё.
class ChairsDisplay extends Node3D:
	const HEIGHT := 3.6
	const SPREAD := 0.85
	const CHAIR_SCALE := 1.6
	const COLORS := [Color(0.95, 0.3, 0.25), Color(0.45, 0.85, 0.35)]
	const LABELS := ["Урон", "Без лечения"]
	var question: RiddleQuestion = null
	var _chairs: Array[Node3D] = []
	var _labels: Array[Label3D] = []
	var _time := 0.0
	var _done := false

	func setup(p_question: RiddleQuestion) -> void:
		question = p_question

	func _ready() -> void:
		top_level = true
		for i in 2:
			var chair := Authority._make_chair(COLORS[i])
			chair.position = Vector3((i * 2 - 1) * SPREAD, HEIGHT, 0)
			chair.scale = Vector3.ONE * 0.05
			add_child(chair)
			_chairs.append(chair)
			chair.create_tween().tween_property(chair, "scale", Vector3.ONE * CHAIR_SCALE, 0.25) \
				.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
			var label := Label3D.new()
			label.text = "%d · %s" % [i + 1, LABELS[i]]
			label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
			label.font_size = 64
			label.outline_size = 16
			label.pixel_size = 0.005
			label.modulate = COLORS[i].lightened(0.3)
			# Левая подпись прижата вправо, правая — влево: не наезжают друг на друга.
			label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT if i == 0 else HORIZONTAL_ALIGNMENT_LEFT
			label.position = Vector3((i * 2 - 1) * 0.3, HEIGHT + 0.9, 0)
			label.no_depth_test = true
			add_child(label)
			_labels.append(label)
		_follow()

	func _process(delta: float) -> void:
		_time += delta
		_follow()
		if _done:
			return
		for i in _chairs.size():
			_chairs[i].rotation.y = sin(_time * 2.0 + i * PI) * 0.35
			_chairs[i].position.y = HEIGHT + sin(_time * 3.0 + i * 1.7) * 0.06

	func _follow() -> void:
		if question != null and is_instance_valid(question.target):
			global_position = question.target.global_position

	## Выбранный стул падает на цель со вспышкой, второй исчезает.
	func show_choice(chair: int) -> void:
		_done = true
		for label in _labels:
			label.queue_free()
		_labels.clear()
		for i in _chairs.size():
			var node := _chairs[i]
			var tween := node.create_tween()
			if i == chair:
				tween.tween_property(node, "position", Vector3(0, 1.3, 0), 0.18).set_ease(Tween.EASE_IN)
				tween.tween_callback(func() -> void:
					if is_instance_valid(question.target) and question.target.get_parent() is Node3D:
						CombatFx.impact(question.target.get_parent() as Node3D,
							question.target.global_position + Vector3(0, 1.3, 0), COLORS[i], 0.32))
				tween.tween_property(node, "scale", Vector3.ONE * 0.01, 0.2)
			else:
				tween.tween_property(node, "scale", Vector3.ONE * 0.01, 0.2)
		var cleanup := create_tween()
		cleanup.tween_interval(0.5)
		cleanup.tween_callback(queue_free)

	## Загадка отменена (цель умерла) — стулья просто исчезают.
	func vanish() -> void:
		_done = true
		var tween := create_tween()
		tween.tween_property(self, "scale", Vector3.ONE * 0.01, 0.2)
		tween.tween_callback(queue_free)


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
		Authority._set_model_visible(unit, false)
		SoundFx.play_at(unit, unit.global_position, SOUND_BUNK_DROP)
		if _on_enemy:
			SoundFx.play_at(unit, unit.global_position, SOUND_BUNK_LOCK)
		var parent := unit.get_parent() as Node3D
		if parent != null:
			_bunk = Authority._make_bunk()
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
			Authority._set_model_visible(unit, true)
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


## Середина между наручниками — откуда летит цепь ульты.
func get_chain_anchor() -> Vector3:
	if _cuff_left != null and _cuff_left.is_inside_tree():
		return (_cuff_left.global_position + _cuff_right.global_position) * 0.5
	return global_position + Vector3(0, 1.2, 0)


static var _link_mesh: TorusMesh = null

## Одно звено цепи (как у кандалов).
static func _chain_link() -> MeshInstance3D:
	if _link_mesh == null:
		_link_mesh = TorusMesh.new()
		_link_mesh.inner_radius = 0.02
		_link_mesh.outer_radius = 0.042
		_link_mesh.rings = 8
		_link_mesh.ring_segments = 6
	var link := MeshInstance3D.new()
	link.mesh = _link_mesh
	link.material_override = _material(IRON_COLOR.lightened(0.1), 0.35)
	link.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return link


## Железная кружка с чефиром и паром над ней.
static func _make_mug() -> Node3D:
	var mug := Node3D.new()
	_bunk_part(mug, _cylinder(0.075, 0.07, 0.15), Color(0.55, 0.55, 0.58), Vector3.ZERO, 0.35)
	_bunk_part(mug, _cylinder(0.066, 0.066, 0.01), Color(0.2, 0.09, 0.03), Vector3(0, 0.07, 0), 0.2)
	var handle := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.035
	torus.outer_radius = 0.05
	handle.mesh = torus
	handle.material_override = _material(Color(0.55, 0.55, 0.58), 0.35)
	handle.position = Vector3(0.085, 0.0, 0)
	handle.rotation.x = PI * 0.5
	mug.add_child(handle)
	_add_steam(mug, Vector3(0, 0.1, 0), 0.6)
	return mug


## Закопчённый чайник на земле между двумя «собеседниками».
static func _make_kettle() -> Node3D:
	var kettle := Node3D.new()
	var metal := Color(0.22, 0.22, 0.24)
	var body := MeshInstance3D.new()
	body.mesh = _sphere(0.2)
	body.material_override = _material(metal, 0.35)
	body.position = Vector3(0, 0.17, 0)
	body.scale = Vector3(1.0, 0.8, 1.0)
	kettle.add_child(body)
	_bunk_part(kettle, _cylinder(0.08, 0.1, 0.06), metal, Vector3(0, 0.33, 0), 0.35)
	var spout := MeshInstance3D.new()
	spout.mesh = _cylinder(0.025, 0.045, 0.22)
	spout.material_override = _material(metal, 0.35)
	spout.position = Vector3(0.2, 0.22, 0)
	spout.rotation.z = -0.9
	kettle.add_child(spout)
	var handle := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.13
	torus.outer_radius = 0.155
	handle.mesh = torus
	handle.material_override = _material(metal.darkened(0.2), 0.4)
	handle.position = Vector3(0, 0.34, 0)
	handle.rotation.x = PI * 0.5
	kettle.add_child(handle)
	_add_steam(kettle, Vector3(0.29, 0.33, 0), 1.0)
	return kettle


## Пар: полупрозрачные клубы поднимаются и тают по кругу.
static func _add_steam(parent: Node3D, at: Vector3, size: float) -> void:
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(1, 1, 1, 0.35)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for i in 3:
		var puff := MeshInstance3D.new()
		puff.mesh = _sphere(0.05 * size)
		puff.material_override = material
		puff.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(puff)
		var tween := puff.create_tween().set_loops()
		tween.tween_interval(i * 0.4)
		tween.tween_property(puff, "position", at + Vector3(0.03 * (i - 1), 0.45 * size, 0), 1.2) \
			.from(at).set_ease(Tween.EASE_OUT)
		tween.parallel().tween_property(puff, "scale", Vector3.ONE * 2.2, 1.2).from(Vector3.ONE * 0.6)
		tween.tween_interval(maxf(0.0, 0.8 - i * 0.4))


## Аура унижения: тёмно-красное кольцо у ног и звенья, кружащие вокруг цели.
static func _make_shame_aura() -> Node3D:
	var aura := Node3D.new()
	aura.name = "ShameAura"
	var ring := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(1.9, 1.9)
	ring.mesh = plane
	ring.material_override = CombatFx.glow_material(Color(0.9, 0.12, 0.1), 2.2, "ring")
	ring.position.y = 0.06
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	aura.add_child(ring)
	var orbit := Node3D.new()
	orbit.position.y = 1.1
	aura.add_child(orbit)
	for i in 8:
		var link := _chain_link()
		var angle := TAU * i / 8.0
		link.position = Vector3(cos(angle) * 0.55, 0.05 * sin(angle * 2.0), sin(angle) * 0.55)
		link.rotation.y = -angle
		if i % 2 == 1:
			link.rotation.z = PI * 0.5
		orbit.add_child(link)
	var spin := orbit.create_tween().set_loops()
	spin.tween_property(orbit, "rotation:y", TAU, 2.5).from(0.0)
	return aura


## Спрятать/показать модель юнита (узел "Visual" есть у героев и крипов).
static func _set_model_visible(unit: Unit, shown: bool) -> void:
	var visual := unit.get_node_or_null("Visual") as Node3D
	if visual != null:
		visual.visible = shown


## Деревянный стул; цветная подсветка сиденья показывает, что он сулит.
static func _make_chair(glow: Color) -> Node3D:
	var chair := Node3D.new()
	var wood := Color(0.5, 0.33, 0.2)
	var seat := MeshInstance3D.new()
	seat.mesh = _box(Vector3(0.42, 0.06, 0.42))
	seat.position = Vector3(0, 0.0, 0)
	var seat_material := StandardMaterial3D.new()
	seat_material.albedo_color = wood
	seat_material.emission_enabled = true
	seat_material.emission = glow
	seat_material.emission_energy_multiplier = 0.9
	seat.material_override = seat_material
	chair.add_child(seat)
	for x in [-0.18, 0.18]:
		for z in [-0.18, 0.18]:
			var leg := MeshInstance3D.new()
			leg.mesh = _cylinder(0.022, 0.022, 0.42)
			leg.material_override = _material(wood.darkened(0.15), 0.8)
			leg.position = Vector3(x, -0.22, z)
			chair.add_child(leg)
	for x in [-0.18, 0.18]:
		var post := MeshInstance3D.new()
		post.mesh = _cylinder(0.022, 0.022, 0.46)
		post.material_override = _material(wood.darkened(0.15), 0.8)
		post.position = Vector3(x, 0.24, 0.19)
		chair.add_child(post)
	for y in [0.2, 0.38]:
		var slat := MeshInstance3D.new()
		slat.mesh = _box(Vector3(0.38, 0.07, 0.03))
		slat.material_override = _material(wood, 0.8)
		slat.position = Vector3(0, y, 0.19)
		chair.add_child(slat)
	var halo := MeshInstance3D.new()
	var quad := QuadMesh.new()
	quad.size = Vector2(0.9, 0.9)
	halo.mesh = quad
	halo.material_override = CombatFx.glow_material(glow, 1.4, "dot", true)
	halo.position = Vector3(0, 0.05, 0.05)
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	chair.add_child(halo)
	return chair


## Тюремная шконка: железная рама на ножках, полосатый матрас, подушка, одеяло,
## а из-под неё выглядывают глаза спрятанного.
static func _make_bunk() -> Node3D:
	var bunk := Node3D.new()
	bunk.name = "Bunk"
	var frame := Color(0.32, 0.4, 0.36)
	const LENGTH := 2.0
	const WIDTH := 0.95
	const HEIGHT := 0.55
	for x in [-1.0, 1.0]:
		for z in [-1.0, 1.0]:
			_bunk_part(bunk, _cylinder(0.035, 0.035, HEIGHT), frame, Vector3(x * LENGTH * 0.5, HEIGHT * 0.5, z * WIDTH * 0.5), 0.4)
	for z in [-1.0, 1.0]:
		_bunk_part(bunk, _box(Vector3(LENGTH, 0.06, 0.05)), frame, Vector3(0, HEIGHT - 0.06, z * WIDTH * 0.5), 0.4)
	for x in [-1.0, 1.0]:
		_bunk_part(bunk, _box(Vector3(0.05, 0.06, WIDTH)), frame, Vector3(x * LENGTH * 0.5, HEIGHT - 0.06, 0), 0.4)
		# Спинка в изголовье и в ногах.
		_bunk_part(bunk, _box(Vector3(0.04, 0.35, WIDTH)), frame, Vector3(x * LENGTH * 0.5, HEIGHT + 0.15, 0), 0.4)
	# Матрас в полоску.
	_bunk_part(bunk, _box(Vector3(LENGTH - 0.08, 0.12, WIDTH - 0.08)), Color(0.82, 0.82, 0.78), Vector3(0, HEIGHT + 0.03, 0))
	for i in 6:
		var z := -0.36 + i * 0.145
		_bunk_part(bunk, _box(Vector3(LENGTH - 0.07, 0.122, 0.04)), Color(0.36, 0.42, 0.55), Vector3(0, HEIGHT + 0.031, z))
	_bunk_part(bunk, _box(Vector3(0.35, 0.09, WIDTH - 0.25)), Color(0.93, 0.93, 0.9), Vector3(-LENGTH * 0.5 + 0.28, HEIGHT + 0.13, 0))
	_bunk_part(bunk, _box(Vector3(1.0, 0.05, WIDTH - 0.04)), Color(0.42, 0.4, 0.36), Vector3(0.35, HEIGHT + 0.11, 0))
	# Глаза из-под шконки.
	for side in [-1.0, 1.0]:
		_bunk_part(bunk, _sphere(0.05), Color(0.95, 0.95, 0.9), Vector3(side * 0.09, 0.14, -WIDTH * 0.5 + 0.02), 0.3)
		_bunk_part(bunk, _sphere(0.025), Color(0.05, 0.05, 0.05), Vector3(side * 0.09, 0.14, -WIDTH * 0.5 - 0.02), 0.3)
	return bunk


static func _bunk_part(parent: Node3D, mesh: Mesh, color: Color, at: Vector3, roughness := 0.85) -> void:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = _material(color, roughness)
	part.position = at
	parent.add_child(part)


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
			var kettle := Authority._make_kettle()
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
		_mug = Authority._make_mug()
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
	var _chain: ChainLine = null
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
		(owner as Authority)._pulling = true
		_chain = ChainLine.new()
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
		(owner as Authority)._on_attack_started_anim(victim)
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
			(owner as Authority)._pulling = false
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
	var _aura: Node3D = null

	func _init(p_source: Unit, p_duration: float, p_damage: float, p_transfer: float, p_helpers: Dictionary) -> void:
		super(&"humiliated", p_source, p_duration)
		damage = p_damage
		transfer = p_transfer
		helpers = p_helpers
		icon = ICON_HUMILIATE
		named("Унижен: союзники не могут лечить")
		as_debuff(Color(0.8, 0.15, 0.15))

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

	func on_applied(unit: Unit) -> void:
		super(unit)
		_aura = Authority._make_shame_aura()
		unit.add_child(_aura)

	func on_removed(unit: Unit) -> void:
		super(unit)
		if is_instance_valid(_aura):
			_aura.queue_free()
		_aura = null


## Цепь от наручников Authority к врагу: вылетает (reach 0 → 1), потом
## обматывается вокруг цели (wrapped) и укорачивается, пока Authority подтягивается.
class ChainLine extends Node3D:
	const LINK_STEP := 0.11
	const MAX_LINKS := 120
	var from_hero: Authority = null
	var to_unit: Unit = null
	var reach := 0.0
	var wrapped := false
	var _links: Array[MeshInstance3D] = []
	var _wrap: Array[MeshInstance3D] = []
	var _done := false

	func _ready() -> void:
		top_level = true
		for i in 10:
			var link := Authority._chain_link()
			link.visible = false
			add_child(link)
			_wrap.append(link)

	func _process(_delta: float) -> void:
		if _done:
			return
		if not is_instance_valid(from_hero) or not is_instance_valid(to_unit):
			vanish()
			return
		var start := from_hero.get_chain_anchor()
		var end := to_unit.global_position + Vector3(0, 1.1, 0)
		var tip := start.lerp(end, reach)
		var length := start.distance_to(tip)
		var count := mini(int(length / LINK_STEP), MAX_LINKS)
		while _links.size() < count:
			var link := Authority._chain_link()
			add_child(link)
			_links.append(link)
		var direction := (tip - start).normalized() if length > 0.001 else Vector3.FORWARD
		var up := Vector3.UP if absf(direction.y) < 0.95 else Vector3.FORWARD
		for i in _links.size():
			var link := _links[i]
			link.visible = i < count
			if not link.visible:
				continue
			var k := (i + 0.5) / maxf(count, 1)
			var basis := Basis.looking_at(direction, up)
			if i % 2 == 1:
				basis = basis * Basis(Vector3.BACK, PI * 0.5)
			link.global_transform = Transform3D(basis.scaled_local(Vector3(1.0, 1.0, 1.4)),
				start.lerp(tip, k) + Vector3(0, -0.08 * sin(k * PI), 0))
		# Петля цепи вокруг груди цели.
		for i in _wrap.size():
			var link := _wrap[i]
			link.visible = wrapped
			if wrapped:
				var angle := TAU * i / _wrap.size()
				var at := end + Vector3(cos(angle) * 0.42, -0.05 + 0.03 * sin(angle * 3.0), sin(angle) * 0.42)
				var tangent := Vector3(-sin(angle), 0, cos(angle))
				var basis := Basis.looking_at(tangent, Vector3.UP)
				if i % 2 == 1:
					basis = basis * Basis(Vector3.BACK, PI * 0.5)
				link.global_transform = Transform3D(basis.scaled_local(Vector3(1.0, 1.0, 1.4)), at)

	func vanish() -> void:
		if _done:
			return
		_done = true
		var tween := create_tween()
		tween.tween_property(self, "scale", Vector3.ONE * 0.01, 0.2)
		tween.tween_callback(queue_free)


# =====================================================================================
# Внешний вид
# =====================================================================================
# Модель из Blender (tools/blender/authority.py) со скелетом и клипами. Поверх неё — цепь
# между наручниками (звенья из кода: её длина меняется вместе с позой рук).

func _build_visual() -> Node3D:
	var root := Node3D.new()
	_body = AUTHORITY_MODEL.instantiate() as Node3D
	_body.name = "Body"
	root.add_child(_body)

	_animation = _body.find_children("*", "AnimationPlayer", true, false)[0] as AnimationPlayer
	for clip in LOOPED_CLIPS:
		_animation.get_animation(clip).loop_mode = Animation.LOOP_LINEAR
	_mesh = _body.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	# Импорт Godot может пропустить цвет вершин у первого материала GLB (пятна на майке).
	var mesh := _mesh.mesh
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as BaseMaterial3D
		if material != null:
			material.vertex_color_use_as_albedo = (mesh.surface_get_format(surface) & Mesh.ARRAY_FORMAT_COLOR) != 0
	_blink_index = _mesh.find_blend_shape_by_name(&"Blink")
	_blink_time = randf_range(2.5, 5.0)

	var skeleton := _body.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	_cuff_left = _socket(skeleton, &"cuff.L")
	_cuff_right = _socket(skeleton, &"cuff.R")
	_mug_holder = _socket(skeleton, &"mug_socket")
	_build_chain()
	_animation.play(&"idle")
	return root


func _socket(skeleton: Skeleton3D, bone: StringName) -> BoneAttachment3D:
	var socket := BoneAttachment3D.new()
	socket.name = String(bone).replace(".", "_")
	socket.bone_name = bone
	skeleton.add_child(socket)
	return socket


func get_mug_holder() -> Node3D:
	return _mug_holder


func _build_chain() -> void:
	var link_mesh := TorusMesh.new()
	link_mesh.inner_radius = 0.016
	link_mesh.outer_radius = 0.034
	link_mesh.rings = 8
	link_mesh.ring_segments = 6
	for i in CHAIN_LINKS:
		var link := MeshInstance3D.new()
		link.mesh = link_mesh
		link.material_override = _material(IRON_COLOR, 0.35)
		_body.add_child(link)
		_chain.append(link)


# --- Анимация -----------------------------------------------------------------------

## Удар двумя руками сразу (цепь!): кадр удара совпадает с концом игрового замаха.
func _on_attack_started_anim(_target: Unit) -> void:
	if _animation == null or is_dead:
		return
	_play_visual(&"attack", ATTACK_CONTACT_TIME / maxf(get_attack_point_time(), 0.001), true)


func _on_ability_cast_anim(ability: Ability) -> void:
	if not is_dead and (ability is Riddle or ability is UnderTheBunk):
		_play_visual(&"cast", 1.0, true)


func _animate(delta: float) -> void:
	if _animation == null or is_dead:
		return
	var clip := _animation.current_animation
	if _pulling:
		_play_visual(&"pull")
	elif Modifier.find_on(self, &"chifir") != null:
		# Сидит на корточках и гоняет чефир.
		_play_visual(&"sit")
	elif (clip == &"attack" or clip == &"cast") and not is_walking():
		pass  # даём доиграть удар или жест
	else:
		_play_locomotion()
	_update_blink(delta)
	_update_chain()
	_update_steps()


## Шаги: звук, когда клип walk проходит касание земли ногой.
func _update_steps() -> void:
	if _animation.current_animation != &"walk":
		_walk_position = -1.0
		return
	var now := _animation.current_animation_position
	var before := _walk_position
	_walk_position = now
	if before < 0.0:
		return
	for time in STEP_TIMES:
		# Клип зациклен: после конца позиция начинается заново.
		var crossed := (before < time and now >= time) if now >= before else (before < time or now >= time)
		if crossed:
			SoundFx.play_near(self, SOUND_STEP, STEP_VOLUME_DB)


func _play_locomotion() -> void:
	# Шаги — по реальной скорости: упёрся в крипа — не шагает на месте.
	if is_walking():
		_play_visual(&"walk")
		_animation.speed_scale = maxf(visual_speed, 1.0) / WALK_REFERENCE_SPEED
	else:
		_play_visual(&"idle")


func _play_visual(clip: StringName, speed: float = 1.0, restart: bool = false) -> void:
	if _animation.current_animation == clip:
		if not restart:
			return
		_animation.stop(true)
	_animation.speed_scale = 1.0
	_animation.play(clip, ANIMATION_BLEND, speed)


func _update_blink(delta: float) -> void:
	if _blink_index < 0:
		return
	_blink_time -= delta
	if _blink_time <= 0.0:
		_blink_time = randf_range(2.5, 5.0)
		_blink_tween = create_tween()
		var value := NodePath("blend_shapes/Blink")
		_blink_tween.tween_property(_mesh, value, 1.0, 0.055)
		_blink_tween.tween_interval(0.03)
		_blink_tween.tween_property(_mesh, value, 0.0, 0.075)


func _on_death(killer: Unit) -> void:
	super(killer)
	SoundFx.play_at(self, global_position, SOUND_DEATH)
	# Способности мёртвого не тикают — цепь обрываем сразу.
	if humiliate != null:
		humiliate.break_chain()
	_pulling = false
	if _animation != null:
		_visual.show()
		_play_visual(&"death")


func _on_visual_animation_finished(clip: StringName) -> void:
	if clip == &"death" and is_dead:
		_visual.hide()


func _on_respawned_anim(_hero: Hero) -> void:
	if _blink_tween != null:
		_blink_tween.kill()
	if _blink_index >= 0:
		_mesh.set_blend_shape_value(_blink_index, 0.0)
	_animation.stop()
	_play_visual(&"idle")


## Цепь провисает между наручниками; соседние звенья повёрнуты на 90°.
func _update_chain() -> void:
	if _chain.is_empty() or not _cuff_left.is_inside_tree():
		return
	var a := _body.to_local(_cuff_left.global_position)
	var b := _body.to_local(_cuff_right.global_position)
	var span := a.distance_to(b)
	var sag := clampf(0.55 - span, 0.06, 0.4) * 0.6
	var points: Array[Vector3] = []
	for i in CHAIN_LINKS + 1:
		var k := float(i) / CHAIN_LINKS
		points.append(a.lerp(b, k) + Vector3(0, -sag * 4.0 * k * (1.0 - k), 0))
	for i in CHAIN_LINKS:
		var from := points[i]
		var to := points[i + 1]
		var direction := to - from
		if direction.length_squared() < 0.000001:
			continue
		var link := _chain[i]
		var up := Vector3.UP if absf(direction.normalized().y) < 0.95 else Vector3.FORWARD
		var basis := Basis.looking_at(direction, up)
		if i % 2 == 1:
			basis = basis * Basis(Vector3.BACK, PI * 0.5)
		link.basis = basis
		link.scale = Vector3(1.0, 1.0, 1.4)
		link.position = (from + to) * 0.5


# --- Помощники ----------------------------------------------------------------------

static func _material(color: Color, roughness: float) -> StandardMaterial3D:
	var key := "%s|%.2f" % [color.to_html(), roughness]
	if not _material_cache.has(key):
		var material := StandardMaterial3D.new()
		material.albedo_color = color
		material.roughness = roughness
		if roughness < 0.5:
			material.metallic = 0.6
		_material_cache[key] = material
	return _material_cache[key]


static func _box(size: Vector3) -> BoxMesh:
	var mesh := BoxMesh.new()
	mesh.size = size
	return mesh


static func _sphere(radius: float) -> SphereMesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2.0
	mesh.radial_segments = 16
	mesh.rings = 8
	return mesh





static func _cylinder(top: float, bottom: float, height: float) -> CylinderMesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = top
	mesh.bottom_radius = bottom
	mesh.height = height
	mesh.radial_segments = 14
	return mesh
