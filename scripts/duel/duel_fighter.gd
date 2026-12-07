class_name DuelFighter
extends RefCounted
## Боец мини-файтинга: состояние, ввод, выбор приёма, движение (DESIGN.md 2.1–2.2, 2.4–2.6).
##
## Координаты арены: x вправо, y вниз, пол y = 164, точка опоры — стопы. Всё в тиках 60 Гц.
## Столкновения, толкание и стены считает DuelMatch, он же зовёт шаги бойца по порядку:
##   feed_input (каждый глобальный тик, даже в хит-стопе) → decide → select_frame → move
##   → [толкание, столкновения в DuelMatch] → advance.
##
## Ввод — битовая маска IN_* (U/J/I/K/L из ТЗ — это HP/LP/HK/LK/BL). F/B считаются от
## направления взгляда в начале тика.

const IN_LEFT := 1
const IN_RIGHT := 2
const IN_UP := 4
const IN_DOWN := 8
const IN_HP := 16
const IN_LP := 32
const IN_HK := 64
const IN_LK := 128
const IN_BL := 256
## Атакующие кнопки в порядке приоритета при одновременном нажатии.
const ATTACK_BUTTONS: Array[int] = [IN_HP, IN_HK, IN_LP, IN_LK]

const FLOOR_Y := 164.0
const HP_BASE := 1000
const WALK_F := 1.4
const WALK_B := 1.1
const JUMP_VY := -4.5
const GRAVITY := 0.18
const JUMP_VX_F := 1.8
const JUMP_VX_B := -1.3
const LAND_TICKS := 6
const CROUCH_TICKS := 6
const GUARD_EDGE_TICKS := 2
const BUFFER_TICKS := 6
const SPECIAL_WINDOW := 18
const SPECIAL_BUTTON_WINDOW := 3
const FRESH_DOWN_TICKS := 6
const THROW_RANGE := 24.0
const CANCEL_WINDOW := 4
const MAX_CANCELS := 2
const KNOCKDOWN_TICKS := 18
const LYING_TICKS := 30
const GET_UP_TICKS := 12
const GET_UP_INVULNERABLE := 6
const THROW_PROTECT_AFTER := 8
const THROWN_TICKS := 12
const TECH_TICKS := 12
const AIR_VY_MIN := -4.8
const AIR_VY_MAX := 5.0
const AIR_HIT_VY := -1.8
const HIT_FRICTION := 0.1
## Рывок special_2: 2.5 px в тики разгона [4, 12) — всего 20 px при скорости 1.0.
const DASH_TOTAL := 20.0
const DASH_FROM := 4
## Бомба Дернула (special_1): перезарядка 5 с вместо 90 тиков из ТЗ (решение заказчика).
const BOMB_COOLDOWN := 300

const HEAVY_MOVES := ["punch_high", "kick_high", "crouch_punch_high", "crouch_kick_high", "uppercut", "sweep"]
const SPECIAL_MOVES := ["special_1", "special_2"]
## Состояния, из которых боец свободен на земле (разворот к сопернику, ходьба, атаки).
const GROUND_FREE := ["idle", "walk_f", "walk_b", "crouch_in", "crouch", "crouch_out", "guard",
	"crouch_guard", "guard_out", "crouch_guard_out"]

var id := 0
var data: DuelData = null
var opponent: DuelFighter = null
## Может ли метать бомбу (special_1). У соперника Дернула снаряда нет.
var has_bomb := false

var hp_max := HP_BASE
var hp := HP_BASE
var damage_mult := 1.0
var speed := 1.0

var x := 0.0
var y := FLOOR_Y
var vx := 0.0
var vy := 0.0
## +1 — смотрит вправо, -1 — влево.
var facing := 1

var state := "intro"
## Свободных боевых тиков в состоянии: 0 — первый тик (вход в decide); вход от удара
## ставит -1, и отсчёт начинается со следующего тика.
var state_tick := 0
var anim := "intro"
var frame := 0

# Текущий приём.
var move := {}
var move_id := ""
var phase_ticks: Array[int] = [0, 0, 0]
var frame_ticks: Array[int] = []
var move_hit := false        # этот экземпляр уже задел соперника (повторно не задевает)
var move_connected := false  # попал или в блок — можно отменять в восстановлении
var cancels := 0
var calm_ticks := 0

# Прыжок.
var jump_tick := 0
var jump_anim := "jump_up"
var air_attack_used := false
var need_w_release := false

# Реакции.
var stun := 0
var stun_anim := "hit_high"
var block_low := false
var air_hits := 0
var throw_protect := 0
var thrown_by: DuelFighter = null
var lost_hp := 0

# Снаряд.
var bomb_cooldown := 0
## Запрос на выпуск снаряда в этом тике (забирает DuelMatch).
var wants_projectile := false

# Ввод.
var held := 0
var _prev_held := 0
var _rel_dir := 0
var _buffer: Array = []  # [кнопка, глобальный тик нажатия]
var _down_since := -1000
var _b_tick := -1000
var _f_tick := -1000
var _used_b_tick := -1000


func _init(p_id: int, p_x: float, p_facing: int) -> void:
	id = p_id
	x = p_x
	facing = p_facing
	data = DuelData.get_shared()


## Множители MOBA (каждый в [0.7, 1.5]).
func set_multipliers(hp_mult: float, dmg_mult: float, speed_mult: float) -> void:
	hp_max = roundi(HP_BASE * clampf(hp_mult, 0.7, 1.5))
	hp = hp_max
	damage_mult = clampf(dmg_mult, 0.7, 1.5)
	speed = clampf(speed_mult, 0.7, 1.5)


# =====================================================================================
# Ввод
# =====================================================================================

## Каждый глобальный тик (в том числе в хит-стопе): нажатия попадают в буфер.
func feed_input(bits: int, global_tick: int) -> void:
	_prev_held = held
	held = bits
	for button in ATTACK_BUTTONS:
		if _pressed(button):
			_buffer.append([button, global_tick])
	_buffer = _buffer.filter(func(entry: Array) -> bool: return global_tick - entry[1] < BUFFER_TICKS)
	if _is_held(IN_DOWN) and not (_prev_held & IN_DOWN):
		_down_since = global_tick
	var dir := _relative_dir()
	if dir == -1 and _rel_dir != -1:
		_b_tick = global_tick
	if dir == 1 and _rel_dir != 1:
		_f_tick = global_tick
	_rel_dir = dir
	if not _is_held(IN_UP):
		need_w_release = false


func _is_held(button: int) -> bool:
	return held & button != 0


func _pressed(button: int) -> bool:
	return held & button != 0 and _prev_held & button == 0


## -1 назад, +1 вперёд, 0 — ничего или оба сразу.
func _relative_dir() -> int:
	var left := _is_held(IN_LEFT)
	var right := _is_held(IN_RIGHT)
	if left == right:
		return 0
	return (1 if right else -1) * facing


func _down() -> bool:
	return _is_held(IN_DOWN)


# =====================================================================================
# Решение (шаг 1 тика)
# =====================================================================================

func decide(global_tick: int) -> void:
	wants_projectile = false
	if state in GROUND_FREE and state_tick >= 0:
		_face_opponent()
	match state:
		"intro":
			return
		"idle", "walk_f", "walk_b":
			if _try_attack(global_tick) or _try_guard() or _try_crouch() or _try_jump():
				return
			_walk()
		"crouch_in":
			if _try_attack(global_tick):
				return
			if _is_held(IN_BL):
				_enter("crouch_guard")
			elif state_tick >= CROUCH_TICKS:
				_enter("crouch" if _down() else "crouch_out")
		"crouch":
			if _try_attack(global_tick):
				return
			if not _down():
				_enter("crouch_out")
			elif _is_held(IN_BL):
				_enter("crouch_guard")
		"crouch_out":
			if _down():
				_enter("crouch_in")
			elif _is_held(IN_BL):
				_enter("guard")
			elif state_tick >= CROUCH_TICKS:
				_enter("idle")
				decide(global_tick)
		"guard", "crouch_guard":
			if _try_attack(global_tick):
				return
			if not _is_held(IN_BL):
				_enter(state + "_out")
			elif state == "guard" and _down():
				_enter("crouch_guard")
			elif state == "crouch_guard" and not _down():
				_enter("guard")
		"guard_out", "crouch_guard_out":
			if _try_attack(global_tick):
				return
			if _is_held(IN_BL):
				_enter("crouch_guard" if _down() else "guard")
			elif state_tick >= GUARD_EDGE_TICKS:
				_enter("crouch" if state == "crouch_guard_out" and _down() else "idle")
		"jump":
			if not air_attack_used:
				var button := _take_buffered()
				if button != 0:
					_start_move(_air_move(button), true)
		"land":
			if state_tick >= LAND_TICKS:
				_enter("crouch_in" if _down() else "idle")
				decide(global_tick)
		"attack":
			var total := phase_ticks[0] + phase_ticks[1] + phase_ticks[2]
			if _try_cancel(global_tick):
				return
			if state_tick >= total:
				_enter("crouch" if _down() and _is_crouch_move() else "idle")
				decide(global_tick)
			elif move_id == "special_1" and state_tick == phase_ticks[0]:
				wants_projectile = true
		"air_attack":
			if state_tick >= phase_ticks[0] + phase_ticks[1] + phase_ticks[2]:
				state = "jump"
				state_tick = jump_tick
				move = {}
				move_id = ""
		"hit":
			if state_tick >= stun:
				vx = 0.0
				_enter("crouch" if _down() else "idle")
				decide(global_tick)
		"blockstun":
			if state_tick >= stun:
				if _is_held(IN_BL):
					_enter("crouch_guard" if _down() else "guard")
				else:
					_enter("crouch" if _down() else "idle")
					decide(global_tick)
		"knockdown":
			if state_tick >= KNOCKDOWN_TICKS:
				_enter("lying")
		"lying":
			if state_tick >= LYING_TICKS:
				_enter("get_up")
				throw_protect = GET_UP_TICKS + THROW_PROTECT_AFTER
		"get_up":
			if state_tick >= GET_UP_TICKS:
				air_hits = 0
				_enter("crouch" if _down() else "idle")
				decide(global_tick)
		"recover":
			if state_tick >= TECH_TICKS:
				_enter("idle")
		"thrown":
			if state_tick >= THROWN_TICKS:
				release_from_throw()


func _enter(new_state: String, from_hit := false) -> void:
	state = new_state
	state_tick = -1 if from_hit else 0
	if new_state != "attack" and new_state != "air_attack":
		move = {}
		move_id = ""


func _face_opponent() -> void:
	if opponent != null and not is_equal_approx(opponent.x, x):
		facing = 1 if opponent.x > x else -1
		_rel_dir = _relative_dir()


func _walk() -> void:
	var dir := _relative_dir()
	if dir == 1:
		if state != "walk_f":
			_enter("walk_f")
	elif dir == -1:
		if state != "walk_b":
			_enter("walk_b")
	elif state != "idle":
		_enter("idle")


func _try_guard() -> bool:
	if not _is_held(IN_BL):
		return false
	_enter("crouch_guard" if _down() else "guard")
	return true


func _try_crouch() -> bool:
	if not _down():
		return false
	_enter("crouch_in")
	return true


func _try_jump() -> bool:
	if not _is_held(IN_UP) or need_w_release or _down():
		return false
	need_w_release = true
	var dir := _relative_dir()
	jump_anim = "jump_f" if dir == 1 else ("jump_b" if dir == -1 else "jump_up")
	vx = (JUMP_VX_F if dir == 1 else (JUMP_VX_B if dir == -1 else 0.0)) * facing * speed
	vy = JUMP_VY * speed
	jump_tick = 0
	air_attack_used = false
	air_hits = 0
	_enter("jump")
	return true


# --- Выбор приёма ---------------------------------------------------------------------

## Самая приоритетная атакующая кнопка из буфера (0 — нет), буфер очищается.
func _take_buffered() -> int:
	var best := 0
	for button in ATTACK_BUTTONS:
		for entry: Array in _buffer:
			if entry[0] == button:
				best = button
				break
		if best != 0:
			break
	if best != 0:
		_buffer.clear()
	return best


func _buffered_tick(button: int) -> int:
	for entry: Array in _buffer:
		if entry[0] == button:
			return entry[1]
	return -1


## Команда по буферу с учётом приоритета ТЗ: спецприём → свежий D+HP → B+LK → бросок →
## атака в приседе → атака стоя. Пусто — атаки нет. Буфер не трогает.
func _command(global_tick: int) -> String:
	if _buffer.is_empty():
		return ""
	# Спецприём: новый переход в B, затем новый в F, кнопка в тот же тик или 3 следующих.
	for button in [IN_HP, IN_HK]:
		var pressed := _buffered_tick(button)
		if pressed < 0:
			continue
		if _b_tick > _used_b_tick and _f_tick > _b_tick and pressed >= _f_tick \
				and pressed - _f_tick <= SPECIAL_BUTTON_WINDOW and pressed - _b_tick <= SPECIAL_WINDOW:
			_used_b_tick = _b_tick
			if button == IN_HK:
				return "special_2"
			return "special_1" if _can_bomb() else "punch_high"
	var button := 0
	for candidate in ATTACK_BUTTONS:
		if _buffered_tick(candidate) >= 0:
			button = candidate
			break
	var dir := _relative_dir()
	if button == IN_HP and _down() and global_tick - _down_since <= FRESH_DOWN_TICKS:
		return "uppercut"
	if button == IN_LK and dir == -1:
		return "sweep"
	if button == IN_LP and dir == 1 and not _down() and absf(opponent.x - x) <= THROW_RANGE:
		return "throw"
	if _down():
		match button:
			IN_HP: return "crouch_punch_high"
			IN_LP: return "crouch_punch"
			IN_HK: return "crouch_kick_high"
			IN_LK: return "crouch_kick"
	match button:
		IN_HP: return "punch_high"
		IN_LP: return "punch_low"
		IN_HK: return "kick_high"
		IN_LK: return "kick_low"
	return ""


func _can_bomb() -> bool:
	return has_bomb and bomb_cooldown <= 0


func _air_move(button: int) -> String:
	match button:
		IN_HP: return "jump_punch"
		IN_LP: return "jump_punch_low"
		IN_HK: return "jump_kick"
	return "jump_kick_low"


func _try_attack(global_tick: int) -> bool:
	var command := _command(global_tick)
	if command.is_empty():
		return false
	_buffer.clear()
	_start_move(command, false)
	return true


## Отмена в первые 4 тика восстановления после попадания или блока (не больше 2 за цепочку).
func _try_cancel(global_tick: int) -> bool:
	if not move_connected or cancels >= MAX_CANCELS:
		return false
	var recovery_tick := state_tick - phase_ticks[0] - phase_ticks[1]
	if recovery_tick < 0 or recovery_tick >= CANCEL_WINDOW:
		return false
	var rule: String = move.get("cancel", "none")
	if rule == "none":
		return false
	var command := _command(global_tick)
	if command.is_empty():
		return false
	var allowed := (rule.contains("heavy") and command in HEAVY_MOVES) or \
		(rule.contains("special") and command in SPECIAL_MOVES)
	if not allowed:
		return false
	_buffer.clear()
	cancels += 1
	_start_move(command, false)
	return true


func _start_move(id_: String, in_air: bool) -> void:
	move = data.get_move(id_)
	move_id = id_
	move_hit = false
	move_connected = false
	var frames := data.get_ticks(id_).size()
	# Фазы и кадры: у обычных приёмов кадр на фазу, у броска 2 / 1 / 3 кадра.
	var frames_per_phase := [2, 1, 3] if id_ == "throw" else [1, 1, 1]
	var base := [int(move["startup"]), int(move["active"]), int(move["recovery"])]
	var anim_ticks := data.get_ticks(id_)
	frame_ticks = []
	var offset := 0
	for p in 3:
		phase_ticks[p] = DuelData.scaled_phase(base[p], frames_per_phase[p], speed)
		var phase_base: Array[int] = []
		for f in frames_per_phase[p]:
			phase_base.append(anim_ticks[mini(offset + f, frames - 1)])
		frame_ticks.append_array(DuelData.distribute(phase_base, phase_ticks[p]))
		offset += frames_per_phase[p]
	if in_air:
		air_attack_used = true
		state = "air_attack"
		state_tick = 0
	else:
		vx = 0.0
		_enter("attack")


func _is_crouch_move() -> bool:
	return move_id.begins_with("crouch_")


# =====================================================================================
# Кадр, движение, счётчики
# =====================================================================================

func select_frame() -> void:
	var tick := maxi(state_tick, 0)
	match state:
		"attack", "air_attack":
			anim = move_id
			frame = _frame_for(frame_ticks, tick, false)
		"jump":
			anim = jump_anim
			frame = _frame_for(_scaled_anim(jump_anim, 1.0 / speed), jump_tick, false)
		"guard", "crouch_guard":
			anim = "block" if state == "guard" else "crouch_block"
			frame = 0 if tick < GUARD_EDGE_TICKS else 1
		"guard_out", "crouch_guard_out":
			anim = "block" if state == "guard_out" else "crouch_block"
			frame = 2
		"blockstun":
			anim = "crouch_block" if block_low else "block"
			frame = 1
		"hit":
			anim = stun_anim
			frame = _frame_for(DuelData.distribute(data.get_ticks(stun_anim), stun), tick, false)
		"hit_air":
			anim = "hit_air"
			frame = _frame_for(data.get_ticks("hit_air"), tick, true)
		"recover":
			anim = "idle"
			frame = 0
		_:
			anim = state
			frame = _frame_for(data.get_ticks(state), tick, data.is_loop(state))


func _scaled_anim(animation: String, factor: float) -> Array[int]:
	var base := data.get_ticks(animation)
	var total := 0
	for value in base:
		total += value
	return DuelData.distribute(base, roundi(total * factor))


static func _frame_for(ticks: Array[int], tick: int, loop: bool) -> int:
	var total := 0
	for value in ticks:
		total += value
	if total <= 0:
		return 0
	var t := tick % total if loop else mini(tick, total - 1)
	for i in ticks.size():
		if t < ticks[i]:
			return i
		t -= ticks[i]
	return ticks.size() - 1


## Шаг движения (шаг 3 тика). Возвращает true, если боец коснулся пола в этом тике.
func move_step() -> bool:
	match state:
		"walk_f":
			x += WALK_F * speed * facing
		"walk_b":
			x -= WALK_B * speed * facing
		"attack":
			if move_id == "special_2":
				var dash_from := roundi(DASH_FROM * phase_ticks[0] / 12.0)
				var dash_ticks := phase_ticks[0] - dash_from
				if state_tick >= dash_from and state_tick < phase_ticks[0] and dash_ticks > 0:
					x += DASH_TOTAL / dash_ticks * facing
		"hit":
			x += vx
			vx = move_toward(vx, 0.0, HIT_FRICTION)
		"jump", "air_attack", "hit_air":
			x += vx
			var g := GRAVITY * speed * speed
			y += vy + g * 0.5
			vy += g
			if state == "hit_air":
				vy = clampf(vy, AIR_VY_MIN, AIR_VY_MAX)
			if y >= FLOOR_Y and vy > 0.0:
				y = FLOOR_Y
				vy = 0.0
				vx = 0.0
				_enter("knockdown" if state == "hit_air" else "land", true)
				return true
		"thrown":
			if thrown_by != null:
				x = thrown_by.x + 22.0 * thrown_by.facing
				y = FLOOR_Y
	return false


## Шаг 7: счётчики состояний.
func advance() -> void:
	state_tick += 1
	if state in ["jump", "air_attack"]:
		jump_tick += 1
	if bomb_cooldown > 0:
		bomb_cooldown -= 1
	if throw_protect > 0 and state != "get_up" and state != "lying":
		throw_protect -= 1
	var busy := state in ["attack", "air_attack", "hit", "blockstun", "hit_air", "thrown"]
	calm_ticks = 0 if busy else calm_ticks + 1


# =====================================================================================
# Вопросы для столкновений
# =====================================================================================

func is_airborne() -> bool:
	return y < FLOOR_Y - 0.0001 or state in ["jump", "air_attack", "hit_air"]


func is_crouching() -> bool:
	if state == "hit":
		return stun_anim == "hit_crouch"
	if state in ["crouch", "crouch_guard", "crouch_guard_out"]:
		return true
	if state == "attack" and _is_crouch_move():
		return true
	if state == "blockstun":
		return block_low
	if state == "crouch_in":
		return _down() and frame == 2
	return false


## Блокирует ли сейчас: стоя (false) / присев (true); null — не блокирует.
func block_stance() -> Variant:
	match state:
		"guard":
			return false
		"crouch_guard":
			return true
		"blockstun":
			return block_low
		"get_up":
			if state_tick >= GET_UP_INVULNERABLE and _is_held(IN_BL):
				return _down()
	return null


## Уязвим ли для ударов (не для бросков).
func can_be_hit() -> bool:
	if state in ["knockdown", "lying", "thrown", "intro", "win", "lose"]:
		return false
	if state == "get_up" and state_tick < GET_UP_INVULNERABLE:
		return false
	if is_airborne() and air_hits >= 2:
		return false
	return true


func can_be_thrown() -> bool:
	return not is_airborne() and throw_protect <= 0 and not (state in \
		["thrown", "hit_air", "knockdown", "lying", "get_up", "hit", "blockstun", "intro", "win", "lose"])


## Активен ли удар приёма в этом тике (кадр с красной зоной).
func is_active() -> bool:
	if not (state in ["attack", "air_attack"]) or move_id == "special_1":
		return false
	return state_tick >= phase_ticks[0] and state_tick < phase_ticks[0] + phase_ticks[1]


## Прямоугольники зоны (hurt/hit/push) в координатах арены: Rect2 по полуоткрытым границам.
func world_boxes(kind: String) -> Array[Rect2]:
	var result: Array[Rect2] = []
	var list: Array = []
	if kind == "push":
		var push_anim := "idle" if state in ["jump", "air_attack"] else anim
		var push := data.get_push_box(push_anim)
		if not push.is_empty():
			list = [push]
	else:
		list = data.get_boxes(anim, frame)[kind]
	for r: Array in list:
		var x0: float = r[0] - DuelData.PIVOT.x if facing == 1 else DuelData.PIVOT.x - r[2]
		result.append(Rect2(x + x0, y + r[1] - DuelData.PIVOT.y, r[2] - r[0], r[3] - r[1]))
	return result


# =====================================================================================
# Последствия
# =====================================================================================

func scaled_damage(base: float) -> int:
	return maxi(1, roundi(base * damage_mult + 0.000001))


func lose_hp(amount: int) -> void:
	hp = maxi(hp - amount, 0)
	lost_hp += amount


## Получить удар приёма attacker_move от бойца с направлением away (+1 — отлёт вправо).
func take_hit(hit_move: Dictionary, damage: int, away: int) -> void:
	var launch: bool = bool(hit_move.get("knockdown", false)) and hit_move["id"] != "throw"
	if is_airborne():
		if air_hits == 1:
			damage = floori(damage * 0.7)
		air_hits += 1
	elif launch:
		air_hits = 1
	lose_hp(damage)
	if state == "thrown" or thrown_by != null:
		return
	if is_airborne() or launch:
		vx = float(hit_move["vx"]) * away
		vy = clampf(float(hit_move["vy"]) if launch else minf(vy, AIR_HIT_VY), AIR_VY_MIN, AIR_VY_MAX)
		if not is_airborne():
			y = FLOOR_Y - 0.001
		_enter("hit_air", true)
		return
	var crouching := is_crouching()
	var level: String = hit_move["level"]
	stun = int(hit_move["hitstun"])
	stun_anim = "hit_crouch" if crouching else ("hit_high" if level in ["high", "overhead"] else "hit_low")
	vx = float(hit_move["vx"]) * away
	_enter("hit", true)


func take_block(hit_move: Dictionary, damage: int) -> void:
	lose_hp(maxi(1, floori(damage * 0.1)))
	var low: Variant = block_stance()
	block_low = low == true
	stun = int(hit_move["blockstun"])
	_enter("blockstun", true)


func grabbed_by(thrower: DuelFighter, damage: int) -> void:
	lose_hp(damage)
	thrown_by = thrower
	vx = 0.0
	vy = 0.0
	_enter("thrown", true)


func release_from_throw() -> void:
	if thrown_by == null:
		return
	var away := thrown_by.facing
	var throw_move := data.get_move("throw")
	thrown_by = null
	vx = float(throw_move["vx"]) * away
	vy = float(throw_move["vy"])
	y = FLOOR_Y - 0.001
	air_hits = 1
	_enter("hit_air", true)
