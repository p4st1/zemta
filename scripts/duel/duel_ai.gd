class_name DuelAI
extends RefCounted
## ИИ бойца мини-файтинга (DESIGN.md 2.8). Подаёт ввод так же, как игрок с клавиатуры.
##
## Каждый глобальный тик, ДО DuelMatch.step(), вызвать next_input() — он вернёт биты
## DuelFighter.IN_*. ИИ видит соперника с задержкой (публичный «снимок экрана»: позиция,
## показанная анимация и кадр, HP, снаряды), себя — без задержки. Раз в period свободных
## боевых тиков выбирает действие по таблице условий; вероятности и задержки
## интерполируются по сложности level ∈ [0, 1]. Случайность — свой xorshift32.
##
##   var ai := DuelAI.new(duel, 1, 0.5)
##   window.input_sources[1] = ai.next_input

## Сложность 0.0 / 0.5 / 1.0: задержка снимка (глобальные тики), период решения
## (свободные боевые тики).
const DELAY_POINTS := [21.0, 15.0, 9.0]
const PERIOD_POINTS := [18.0, 12.0, 6.0]

## Дистанции.
const CLOSE := 24.0
const NEAR := 54.0
const MEDIUM := 120.0
const CORNER := 36.0
const AIR_HEIGHT := 8.0
const THREAT_RANGE := 60.0
const PROJECTILE_HORIZON := 24.0
## Ходьба и блок держатся до следующего решения, но не дольше.
const HOLD_MAX := 30
## Прыжок с HK: HK на этом свободном тике прыжка, если цель впереди не дальше JUMP_HK_RANGE.
const JUMP_HK_TICK := 20
const JUMP_HK_RANGE := 70.0
## Особые правила.
const LONG_BLOCK := 30
const IDLE_LIMIT := 45
const IDLE_WALK := 12

## Действия.
const BLOCK := "block"
const BLOCK_LOW := "block_low"
const BLOCK_FIT := "block_fit"
const WALK_F := "walk_f"
const WALK_B := "walk_b"
const JUMP := "jump"
const JUMP_F := "jump_f"
const JUMP_HK := "jump_hk"
const LP := "lp"
const HP := "hp"
const LK := "lk"
const HK := "hk"
const UPPERCUT := "uppercut"
const SWEEP := "sweep"
const CROUCH_KICK := "crouch_kick"
const THROW := "throw"
const SPECIAL_1 := "special_1"
const SPECIAL_2 := "special_2"

const ATTACKS := [LP, HP, LK, HK, UPPERCUT, SWEEP, CROUCH_KICK, THROW, SPECIAL_1, SPECIAL_2, JUMP_HK]
const DEFENSIVE := [BLOCK, BLOCK_LOW, BLOCK_FIT]

## Таблица условий: [условие, действия, проценты при 0.0, 0.5, 1.0].
const RULES := [
	["projectile", [BLOCK, JUMP, WALK_F], [25, 15, 60], [50, 25, 25], [65, 30, 5]],
	["air", [UPPERCUT, BLOCK, WALK_B], [15, 25, 60], [45, 35, 20], [70, 25, 5]],
	["attack_seen", [BLOCK_FIT, LP, WALK_B], [25, 35, 40], [55, 25, 20], [75, 15, 10]],
	["cornered", [JUMP_HK, UPPERCUT, LP, BLOCK], [15, 10, 45, 30], [25, 20, 30, 25], [35, 25, 20, 20]],
	["recovery", [HP, LP, SWEEP, WALK_F], [10, 25, 15, 50], [30, 35, 20, 15], [40, 35, 20, 5]],
	["point_blank", [THROW, LP, HP, CROUCH_KICK, BLOCK], [10, 30, 15, 20, 25], [20, 25, 20, 20, 15],
		[25, 25, 20, 20, 10]],
	["near", [LK, HK, SWEEP, SPECIAL_2, WALK_F], [30, 15, 10, 10, 35], [25, 20, 20, 20, 15],
		[20, 25, 20, 25, 10]],
	["medium", [WALK_F, SPECIAL_2, JUMP_HK, SPECIAL_1], [60, 10, 15, 15], [40, 25, 15, 20], [30, 30, 20, 20]],
	["far", [WALK_F, SPECIAL_1, JUMP_F], [75, 10, 15], [60, 25, 15], [45, 35, 20]],
]
const LONG_BLOCK_RULE := [[LP, WALK_B, JUMP_F], [40, 30, 30]]

## Видимые позы соперника, в которых он «свободен».
const FREE_ANIMS := ["idle", "walk_f", "walk_b", "crouch_in", "crouch", "crouch_out", "block", "crouch_block"]

var duel: DuelMatch = null
var me: DuelFighter = null
var side := 0
var level := 0.5
var delay := 15
var period := 12

var _rng := 0
## Снимки соперника по глобальным тикам (последний — свежий).
var _snapshots: Array[Dictionary] = []
var _sequence: Array[int] = []
var _hold := 0
var _hold_left := 0
var _jump_hk := false
var _until_decision := 0
var _last_input := 0
var _recent_attacks: Array[String] = []
var _block_ticks := 0
var _idle_ticks := 0
## Последняя различимая поза атаки соперника (для подходящего блока).
var _last_attack_anim := ""
## Что выбрано последним (для отладки).
var last_action := ""


func _init(p_duel: DuelMatch, p_side: int, p_level := 0.5) -> void:
	duel = p_duel
	side = p_side
	me = duel.fighters[side]
	level = clampf(p_level, 0.0, 1.0)
	delay = roundi(_interpolate(DELAY_POINTS))
	period = roundi(_interpolate(PERIOD_POINTS))
	_seed_rng(duel.match_seed)


# =====================================================================================
# Ввод на тик
# =====================================================================================

func next_input() -> int:
	_remember()
	if duel.stage != DuelMatch.Stage.FIGHT:
		_last_input = 0
		return 0
	if duel.hitstop == 0:
		_free_tick()
	var bits := 0
	if not _sequence.is_empty():
		bits = _sequence.pop_front()
	elif _hold_left > 0:
		bits = _hold
	if _jump_hk and me.state == "jump" and me.jump_tick == JUMP_HK_TICK:
		_jump_hk = false
		var view := _view()
		var ahead: float = (view["x"] - me.x) * me.facing
		if ahead > 0.0 and ahead <= JUMP_HK_RANGE:
			bits |= DuelFighter.IN_HK
	if me.state == "land":
		_jump_hk = false
	_last_input = bits
	return bits


## Один свободный боевой тик: счётчики, особые правила, плановое решение.
func _free_tick() -> void:
	if _hold_left > 0:
		_hold_left -= 1
	var blocking := _last_input & DuelFighter.IN_BL != 0 and me.state in ["guard", "crouch_guard", "blockstun"]
	_block_ticks = _block_ticks + 1 if blocking else 0
	var still := not (me.state in ["walk_f", "walk_b", "jump", "air_attack", "attack"])
	_idle_ticks = _idle_ticks + 1 if still else 0

	if _block_ticks >= LONG_BLOCK:
		_block_ticks = 0
		var options: Array = LONG_BLOCK_RULE[0]
		var weights: Array = LONG_BLOCK_RULE[1]
		_perform(_choose(options, weights.map(func(w: int) -> float: return float(w))))
		_until_decision = period
		return
	if _idle_ticks >= IDLE_LIMIT and _is_free():
		_idle_ticks = 0
		if absf(_view()["x"] - me.x) <= CLOSE:
			_perform(LP)
		else:
			_perform(WALK_F, IDLE_WALK)
		_until_decision = period
		return

	_until_decision -= 1
	# В своём прыжке решать нечего (атака прыжка уже запланирована) — ждём земли.
	if me.state in ["jump", "air_attack"]:
		return
	if _until_decision <= 0:
		_until_decision = period
		_decide()


# =====================================================================================
# Решение
# =====================================================================================

func _decide() -> void:
	var view := _view()
	var d := absf(view["x"] - me.x)
	for rule: Array in RULES:
		if not _matches(rule[0], view, d):
			continue
		var actions: Array = rule[1]
		var weights: Array[float] = []
		for i in actions.size():
			weights.append(_interpolate([float(rule[2][i]), float(rule[3][i]), float(rule[4][i])]))
		var action := _choose(actions, weights)
		_perform(action)
		return
	_perform(WALK_F)


func _matches(condition: String, view: Dictionary, d: float) -> bool:
	match condition:
		"projectile":
			return _projectile_threat()
		"air":
			return view["airborne"] and d <= THREAT_RANGE
		"attack_seen":
			return view["ground_attack"] and d <= THREAT_RANGE
		"cornered":
			var wall := minf(me.x - DuelMatch.X_MIN, DuelMatch.X_MAX - me.x)
			return wall <= CORNER and me.hp < view["hp"] and d <= NEAR
		"recovery":
			return view["recovery"] and d <= NEAR
		"point_blank":
			return d <= CLOSE and view["free"]
		"near":
			return d > CLOSE and d <= NEAR
		"medium":
			return d > NEAR and d <= MEDIUM
		"far":
			return d > MEDIUM
	return false


## Летит ли к нам снаряд соперника с пересечением не позже чем через 24 тика.
func _projectile_threat() -> bool:
	var now := _view()
	var before := _view(1)
	for p: Dictionary in now["projectiles"]:
		var speed := 3.0
		for q: Dictionary in before["projectiles"]:
			if q["id"] == p["id"]:
				speed = absf(p["x"] - q["x"])
		var gap: float = (me.x - p["x"]) * p["dir"]
		if gap >= -8.0 and gap <= speed * PROJECTILE_HORIZON + 10.0:
			return true
	return false


## Выбор по распределению: недоступные удаляются, остальные нормируются.
func _choose(actions: Array, weights: Array) -> String:
	var allowed: Array[String] = []
	var allowed_weights: Array[float] = []
	var total := 0.0
	for i in actions.size():
		var action: String = actions[i]
		if not _available(action) or float(weights[i]) <= 0.0:
			continue
		allowed.append(action)
		allowed_weights.append(float(weights[i]))
		total += float(weights[i])
	if allowed.is_empty():
		return WALK_F
	var u := _random() * total
	var edge := 0.0
	for i in allowed.size():
		edge += allowed_weights[i]
		if u < edge:
			return allowed[i]
	return allowed[allowed.size() - 1]


func _available(action: String) -> bool:
	var free := _is_free()
	if action in DEFENSIVE:
		return true
	if not free:
		return false
	if action in ATTACKS:
		# Две одинаковые атаки подряд — третью не берём до другой атаки.
		if _recent_attacks.size() >= 2 and _recent_attacks[-1] == action and _recent_attacks[-2] == action:
			return false
		if action == SPECIAL_1:
			if not me.has_bomb or me.bomb_cooldown > 0:
				return false
			for p in duel.projectiles:
				if int(p["owner"]) == side:
					return false
	return true


## Свободен ли ИИ для нового действия (не в принудительном состоянии).
func _is_free() -> bool:
	return me.state in DuelFighter.GROUND_FREE and me.state_tick >= 0


# --- Исполнение: перевод действия в ввод ------------------------------------------------

func _perform(action: String, hold_ticks := HOLD_MAX) -> void:
	last_action = action
	_sequence.clear()
	_hold = 0
	_hold_left = 0
	_jump_hk = false
	var f := _forward()
	var b := _back()
	match action:
		BLOCK:
			_hold_input(DuelFighter.IN_BL, hold_ticks)
		BLOCK_LOW:
			_hold_input(DuelFighter.IN_BL | DuelFighter.IN_DOWN, hold_ticks)
		BLOCK_FIT:
			var low := _attack_is_low(_last_attack_anim)
			_hold_input(DuelFighter.IN_BL | (DuelFighter.IN_DOWN if low else 0), hold_ticks)
		WALK_F:
			_hold_input(f, hold_ticks)
		WALK_B:
			_hold_input(b, hold_ticks)
		JUMP:
			_press([DuelFighter.IN_UP])
		JUMP_F:
			_press([DuelFighter.IN_UP | f])
		JUMP_HK:
			_press([DuelFighter.IN_UP | f])
			_jump_hk = true
		LP:
			_press([DuelFighter.IN_LP])
		HP:
			_press([DuelFighter.IN_HP])
		LK:
			_press([DuelFighter.IN_LK])
		HK:
			_press([DuelFighter.IN_HK])
		UPPERCUT:
			_press([DuelFighter.IN_DOWN | DuelFighter.IN_HP])
		SWEEP:
			_press([b | DuelFighter.IN_LK])
		CROUCH_KICK:
			_press([DuelFighter.IN_DOWN | DuelFighter.IN_LK])
		THROW:
			_press([f | DuelFighter.IN_LP])
		SPECIAL_1:
			_press([b, 0, f | DuelFighter.IN_HP])
		SPECIAL_2:
			_press([b, 0, f | DuelFighter.IN_HK])
	if action in ATTACKS:
		_recent_attacks.append(action)
		if _recent_attacks.size() > 2:
			_recent_attacks.pop_front()


func _hold_input(bits: int, ticks: int) -> void:
	_hold = bits
	_hold_left = ticks


## Последовательность нажатий; перед ней — пустой тик, если нужное уже было зажато
## (кнопка, D или направление должны нажаться заново).
func _press(sequence: Array) -> void:
	if _last_input != 0:
		_sequence.append(0)
	for bits: int in sequence:
		_sequence.append(bits)


func _forward() -> int:
	return DuelFighter.IN_RIGHT if _facing() == 1 else DuelFighter.IN_LEFT


func _back() -> int:
	return DuelFighter.IN_LEFT if _facing() == 1 else DuelFighter.IN_RIGHT


## Куда будет смотреть боец, когда прочтёт ввод: на земле свободный разворачивается к сопернику.
func _facing() -> int:
	if _is_free() and not is_equal_approx(me.x, me.opponent.x):
		return 1 if me.opponent.x > me.x else -1
	return me.facing


func _attack_is_low(animation: String) -> bool:
	var move := DuelData.get_shared().get_move(animation)
	return move.get("level", "") == "low"


# =====================================================================================
# Публичный снимок соперника
# =====================================================================================

func _remember() -> void:
	var other := me.opponent
	var projectiles: Array[Dictionary] = []
	for p in duel.projectiles:
		if int(p["owner"]) != side:
			# id — тик выпуска (у одного владельца одновременно один снаряд).
			projectiles.append({"id": duel.global_tick - int(p["age"]), "x": float(p["x"]), "dir": int(p["dir"])})
	var move := DuelData.get_shared().get_move(other.anim)
	var attack := not move.is_empty()
	var frames := DuelData.get_shared().get_ticks(other.anim).size()
	var recovery_frames := 3 if other.anim == "throw" else 1
	var in_recovery := attack and other.frame >= frames - recovery_frames
	var airborne := other.y < DuelFighter.FLOOR_Y - AIR_HEIGHT
	_snapshots.append({
		"x": other.x, "y": other.y, "hp": other.hp, "anim": other.anim, "frame": other.frame,
		"airborne": airborne,
		"ground_attack": attack and not airborne and not in_recovery and not other.anim.begins_with("jump_"),
		"recovery": in_recovery and not airborne,
		"free": other.anim in FREE_ANIMS,
		"projectiles": projectiles,
	})
	var limit := delay + 2
	while _snapshots.size() > limit:
		_snapshots.pop_front()
	# Подходящий блок — по последней различимой позе атаки.
	var seen := _view()
	if not DuelData.get_shared().get_move(seen["anim"]).is_empty():
		_last_attack_anim = seen["anim"]


## Снимок, который ИИ «видит» сейчас: delay тиков назад (older — ещё на столько раньше).
func _view(older := 0) -> Dictionary:
	var index := clampi(_snapshots.size() - 1 - delay - older, 0, _snapshots.size() - 1)
	return _snapshots[index]


# =====================================================================================
# Сложность и случайность
# =====================================================================================

## Линейная интерполяция по трём точкам сложности 0.0 / 0.5 / 1.0.
func _interpolate(points: Array) -> float:
	if level <= 0.5:
		return lerpf(float(points[0]), float(points[1]), level / 0.5)
	return lerpf(float(points[1]), float(points[2]), (level - 0.5) / 0.5)


## xorshift32 по DESIGN 2.8: s = seed ^ 0x9E3779B9 ^ (id * 0x85EBCA6B), всё в 32 битах.
func _seed_rng(match_seed: int) -> void:
	var s := (match_seed ^ 0x9E3779B9 ^ ((side * 0x85EBCA6B) & 0xFFFFFFFF)) & 0xFFFFFFFF
	_rng = s if s != 0 else 0x6D2B79F5


func _random() -> float:
	var s := _rng
	s = (s ^ (s << 13)) & 0xFFFFFFFF
	s = (s ^ (s >> 17)) & 0xFFFFFFFF
	s = (s ^ (s << 5)) & 0xFFFFFFFF
	_rng = s
	return float(s) / 4294967296.0
