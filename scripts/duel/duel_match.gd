class_name DuelMatch
extends RefCounted
## Бой мини-файтинга без графики: два бойца, снаряды, хит-стоп, толкание, стены,
## столкновения, таймер и итог (DESIGN.md 2.1, 2.3, 2.5, 2.6).
##
## Каждый глобальный тик (60 Гц) — step([ввод A, ввод B]). Окно (DuelWindow) рисует
## состояние, ИИ подаёт ввод так же, как игрок. Бой ИИ против ИИ — тот же step без окна.
##
## Стадии: вступление [0, 36) — intro, [36, 54) — «БОЙ!», затем бой до fight_ticks
## (40 с по решению заказчика вместо 20 с ТЗ), затем завершение 90 тиков.
## Итог — result: {winner: 0/1/-1, cause, hp: [A, B], ticks, perfect}.

signal finished(result: Dictionary)

enum Stage { INTRO, FIGHT, OUTRO, DONE }

const INTRO_TICKS := 36
const ANNOUNCE_TICKS := 18
const OUTRO_TICKS := 90
const OUTRO_FREEZE := 12
const DEFAULT_FIGHT_TICKS := 2400
const ARENA_WIDTH := 480.0
const X_MIN := 10.0
const X_MAX := 470.0
const MAX_DISTANCE := 240.0
const START_A := 184.0
const START_B := 296.0
const HITSTOP_LIGHT := 4
const HITSTOP_HEAVY := 6
const HITSTOP_BLOCK := 3
const HITSTOP_PROJECTILE := 4
const HEAVY_STOP_MOVES := ["punch_high", "kick_high", "crouch_punch_high", "crouch_kick_high",
	"uppercut", "sweep", "special_2"]
const CANCEL_RESET_TICKS := 12
const TECH_PUSH := 6.0

## Снаряд: центр в 36 px впереди и 47 px выше стоп, 3 px/тик, живёт 90 тиков.
const PROJECTILE_OFFSET := Vector2(36.0, -47.0)
const PROJECTILE_SPEED := 3.0
const PROJECTILE_LIFETIME := 90

var fighters: Array[DuelFighter] = []
var projectiles: Array[Dictionary] = []
var global_tick := 0
var fight_tick := 0
var fight_ticks := DEFAULT_FIGHT_TICKS
var stage := Stage.INTRO
var hitstop := 0
var outro_tick := 0
var result := {}
var camera_x := 80.0
## Зерно случайности ИИ (DESIGN 2.8); попадает в result для отладки.
var match_seed := 0
## События этого тика для окна (эффекты, тряска): [{type, x, y, heavy}].
var events: Array[Dictionary] = []

var _left_id := 0


func _init() -> void:
	var a := DuelFighter.new(0, START_A, 1)
	var b := DuelFighter.new(1, START_B, -1)
	a.opponent = b
	b.opponent = a
	fighters = [a, b]


## Бойцы ссылаются друг на друга (opponent, thrown_by) — разрываем цикл, иначе
## RefCounted не освободит их после боя.
func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for f in fighters:
			f.opponent = null
			f.thrown_by = null


func is_done() -> bool:
	return stage == Stage.DONE


## Показывать «БОЙ!» сейчас.
func is_announcing() -> bool:
	return stage == Stage.INTRO and global_tick >= INTRO_TICKS


## Сколько секунд показывает таймер.
func timer_seconds() -> int:
	if stage == Stage.INTRO:
		return ceili(fight_ticks / 60.0)
	return maxi(ceili((fight_ticks - fight_tick) / 60.0), 0)


# =====================================================================================
# Тик
# =====================================================================================

func step(inputs: Array) -> void:
	events.clear()
	match stage:
		Stage.INTRO:
			_step_intro()
		Stage.FIGHT:
			for i in 2:
				fighters[i].feed_input(int(inputs[i]), global_tick)
			if hitstop > 0:
				hitstop -= 1
			else:
				_combat_tick()
			if stage == Stage.FIGHT:
				fight_tick += 1
				if fight_tick >= fight_ticks:
					_finish_timeout()
		Stage.OUTRO:
			_step_outro()
	global_tick += 1


func _step_intro() -> void:
	if global_tick == INTRO_TICKS:
		for f in fighters:
			f._enter("idle")
	for f in fighters:
		if f.state == "intro":
			f.state_tick = global_tick
		f.select_frame()
	if global_tick + 1 >= INTRO_TICKS + ANNOUNCE_TICKS:
		stage = Stage.FIGHT


func _step_outro() -> void:
	outro_tick += 1
	if outro_tick == OUTRO_FREEZE:
		var winner: int = result["winner"]
		for f in fighters:
			if winner < 0:
				f._enter("idle")
			else:
				f._enter("win" if f.id == winner else "lose")
	if outro_tick > OUTRO_FREEZE:
		for f in fighters:
			f.state_tick = outro_tick - OUTRO_FREEZE
			f.select_frame()
	if outro_tick >= OUTRO_TICKS:
		stage = Stage.DONE
		finished.emit(result)


func _combat_tick() -> void:
	# 1. Ввод и переходы. 2. Кадры.
	for f in fighters:
		f.decide(global_tick)
	for f in fighters:
		f.select_frame()
	# 3. Движение бойцов и снарядов.
	for f in fighters:
		if f.wants_projectile:
			_spawn_projectile(f)
	for f in fighters:
		f.move_step()
	_move_projectiles()
	# 4. Стены, толкание, предельное расстояние.
	_resolve_space()
	for f in fighters:
		f.select_frame()
	# 5–6. Столкновения по одному снимку и их последствия.
	_resolve_contacts()
	# 7. Счётчики.
	for f in fighters:
		f.advance()
	if fighters[0].calm_ticks >= CANCEL_RESET_TICKS and fighters[1].calm_ticks >= CANCEL_RESET_TICKS:
		for f in fighters:
			f.cancels = 0
	_update_camera()
	# 8. Нокаут.
	var ko_a := fighters[0].hp <= 0
	var ko_b := fighters[1].hp <= 0
	if ko_a or ko_b:
		if ko_a and ko_b:
			_finish(-1, "double_ko")
		else:
			_finish(1 if ko_a else 0, "knockout")
			events.append({"type": "knockout", "x": fighters[0 if ko_a else 1].x,
				"y": fighters[0 if ko_a else 1].y - 50.0})


# =====================================================================================
# Пространство
# =====================================================================================

func _resolve_space() -> void:
	var a := fighters[0]
	var b := fighters[1]
	for f in fighters:
		f.x = clampf(f.x, X_MIN, X_MAX)
	# Порядок слева направо: при совпадении центров — как в прошлом тике.
	if not is_equal_approx(a.x, b.x):
		_left_id = 0 if a.x < b.x else 1
	var left := fighters[_left_id]
	var right := fighters[1 - _left_id]
	var push_l := left.world_boxes("push")
	var push_r := right.world_boxes("push")
	if not push_l.is_empty() and not push_r.is_empty() and push_l[0].intersects(push_r[0]):
		var overlap := minf(push_l[0].end.x, push_r[0].end.x) - maxf(push_l[0].position.x, push_r[0].position.x)
		# Если боец перелетел за соперника, разводим по фактическому порядку центров.
		_separate(left, right, overlap)
	var distance := absf(a.x - b.x)
	if distance > MAX_DISTANCE:
		var excess := (distance - MAX_DISTANCE) * 0.5
		left.x += excess
		right.x -= excess


## Развести left влево и right вправо на total поровну; что не пускает стена — второму.
func _separate(left: DuelFighter, right: DuelFighter, total: float) -> void:
	var half := total * 0.5
	var left_room := left.x - X_MIN
	var right_room := X_MAX - right.x
	var left_move := minf(half, left_room)
	var right_move := minf(half, right_room)
	left_move = minf(left_move + (half - right_move), left_room)
	right_move = minf(right_move + (half - minf(half, left_room)), right_room)
	left.x -= left_move
	right.x += right_move


## Отодвинуть defender от attacker на distance; остаток у стены — атакующему назад.
func _push_apart(attacker: DuelFighter, defender: DuelFighter, distance: float) -> void:
	var dir := 1.0 if defender.x >= attacker.x else -1.0
	var target := clampf(defender.x + dir * distance, X_MIN, X_MAX)
	var moved := absf(target - defender.x)
	defender.x = target
	attacker.x = clampf(attacker.x - dir * (distance - moved), X_MIN, X_MAX)


func _update_camera() -> void:
	var target := clampf((fighters[0].x + fighters[1].x) * 0.5 - 160.0, 0.0, 160.0)
	camera_x = move_toward(camera_x, target, 2.0)


# =====================================================================================
# Снаряды
# =====================================================================================

func _spawn_projectile(owner: DuelFighter) -> void:
	for p in projectiles:
		if p["owner"] == owner.id:
			return
	owner.bomb_cooldown = ceili(DuelFighter.BOMB_COOLDOWN / owner.speed)
	projectiles.append({
		"owner": owner.id, "dir": owner.facing, "age": 0, "frame": 0,
		"x": owner.x + PROJECTILE_OFFSET.x * owner.facing, "y": owner.y + PROJECTILE_OFFSET.y,
		"speed": PROJECTILE_SPEED * owner.speed,
	})


func _move_projectiles() -> void:
	for p in projectiles:
		p["x"] += p["speed"] * p["dir"]
		p["age"] += 1
		p["frame"] = (p["age"] / 4) % 4
	projectiles.assign(projectiles.filter(func(p: Dictionary) -> bool:
		var alive: bool = p["age"] < PROJECTILE_LIFETIME and p["x"] >= 0.0 and p["x"] <= ARENA_WIDTH
		if not alive:
			events.append({"type": "projectile_hit", "x": p["x"], "y": p["y"]})
		return alive))


## Красная зона снаряда: [7,8)–[19,16) на холсте 24×24 с осью (12,12).
static func projectile_box(p: Dictionary) -> Rect2:
	var x0 := -5.0 if p["dir"] == 1 else -7.0
	return Rect2(p["x"] + x0, p["y"] - 4.0, 12.0, 8.0)


# =====================================================================================
# Столкновения
# =====================================================================================

func _resolve_contacts() -> void:
	var hits: Array[Dictionary] = []   # {attacker, defender, move, projectile}
	var throws: Array[DuelFighter] = []
	var stop := 0
	# Столкновение встречных снарядов — до контакта с телами.
	var removed: Array[Dictionary] = []
	for i in projectiles.size():
		for j in range(i + 1, projectiles.size()):
			var p: Dictionary = projectiles[i]
			var q: Dictionary = projectiles[j]
			if p["owner"] != q["owner"] and projectile_box(p).intersects(projectile_box(q)):
				removed.append_array([p, q])
				var clash := projectile_box(p).intersection(projectile_box(q)).get_center()
				events.append({"type": "projectile_clash", "x": clash.x, "y": clash.y})
	for p in projectiles:
		if p in removed:
			continue
		var defender := fighters[1 - int(p["owner"])]
		var body := defender.world_boxes("hurt")
		if defender.can_be_hit() and _touches([projectile_box(p)], body):
			hits.append({"attacker": fighters[p["owner"]], "defender": defender,
				"move": DuelData.get_shared().get_move("special_1"), "projectile": p,
				"spark": _contact_point([projectile_box(p)], body)})
			removed.append(p)
	projectiles.assign(projectiles.filter(func(p: Dictionary) -> bool: return not (p in removed)))

	for attacker in fighters:
		var defender := attacker.opponent
		if not attacker.is_active() or attacker.move_hit:
			continue
		if attacker.move_id == "throw":
			if not attacker.is_airborne() and absf(attacker.x - defender.x) <= DuelFighter.THROW_RANGE \
					and defender.can_be_thrown() \
					and _touches(attacker.world_boxes("hit"), defender.world_boxes("hurt")):
				throws.append(attacker)
			continue
		if not defender.can_be_hit():
			continue
		if attacker.move["level"] == "high" and defender.is_crouching():
			continue
		var strike := attacker.world_boxes("hit")
		var body := defender.world_boxes("hurt")
		if _touches(strike, body):
			hits.append({"attacker": attacker, "defender": defender, "move": attacker.move, "projectile": null,
				"spark": _contact_point(strike, body)})

	# Удар важнее броска: бойцы, получающие удар, не бросают.
	var struck: Array[DuelFighter] = []
	for h in hits:
		struck.append(h["defender"])
	throws.assign(throws.filter(func(t: DuelFighter) -> bool: return not (t in struck)))

	# Блок определяется по стойке защитника до всех последствий этого тика.
	var outcomes: Array[Dictionary] = []
	for h in hits:
		var defender: DuelFighter = h["defender"]
		outcomes.append({"hit": h, "blocked": _is_blocked(h["move"]["level"], defender)})
	for o in outcomes:
		var h: Dictionary = o["hit"]
		var attacker: DuelFighter = h["attacker"]
		var defender: DuelFighter = h["defender"]
		var hit_move: Dictionary = h["move"]
		var damage := attacker.scaled_damage(float(hit_move["damage"]))
		var away := 1 if defender.x >= attacker.x else -1
		if h["projectile"] == null:
			attacker.move_hit = true
			attacker.move_connected = true
		if o["blocked"]:
			defender.take_block(hit_move, damage)
			_push_apart(attacker, defender, float(hit_move["push"]))
			stop = maxi(stop, HITSTOP_BLOCK)
			events.append({"type": "block", "x": h["spark"].x, "y": h["spark"].y})
		else:
			var was_thrower := defender.state == "attack" and defender.move_id == "throw"
			defender.take_hit(hit_move, damage, away)
			# Бросающий получил удар после захвата — жертва вылетает сразу.
			if was_thrower and attacker.state == "thrown":
				attacker.release_from_throw()
			var heavy: bool = hit_move["id"] in HEAVY_STOP_MOVES
			if h["projectile"] != null:
				stop = maxi(stop, HITSTOP_PROJECTILE)
			else:
				stop = maxi(stop, HITSTOP_HEAVY if heavy else HITSTOP_LIGHT)
			events.append({"type": "hit_heavy" if heavy else "hit", "x": h["spark"].x, "y": h["spark"].y,
				"heavy": heavy})
		if h["projectile"] != null:
			events.append({"type": "projectile_hit", "x": h["projectile"]["x"], "y": h["projectile"]["y"]})

	# Броски: взаимный — срыв без урона.
	if throws.size() == 2:
		for f in fighters:
			f._enter("recover", true)
		_separate(fighters[_left_id], fighters[1 - _left_id], TECH_PUSH * 2.0)
	elif throws.size() == 1:
		var thrower: DuelFighter = throws[0]
		var victim := thrower.opponent
		thrower.move_hit = true
		thrower.move_connected = true
		victim.grabbed_by(thrower, thrower.scaled_damage(float(thrower.move["damage"])))
		stop = maxi(stop, HITSTOP_LIGHT)
	hitstop = maxi(hitstop, stop)


## Точка искры (FX README): центр прямоугольника, объединяющего все пересечения зон.
static func _contact_point(a: Array[Rect2], b: Array[Rect2]) -> Vector2:
	var merged := Rect2()
	var any := false
	for r in a:
		for s in b:
			if r.intersects(s):
				var part := r.intersection(s)
				merged = part if not any else merged.merge(part)
				any = true
	return merged.get_center()


static func _touches(a: Array[Rect2], b: Array[Rect2]) -> bool:
	for r in a:
		for s in b:
			if r.intersects(s):
				return true
	return false


## Таблица 2.3: блок по уровню удара и стойке защитника (в воздухе блока нет).
static func _is_blocked(level: String, defender: DuelFighter) -> bool:
	if defender.is_airborne():
		return false
	var stance: Variant = defender.block_stance()
	if stance == null:
		return false
	var crouched: bool = stance
	match level:
		"high", "overhead":
			return not crouched
		"mid":
			return true
		"low":
			return crouched
	return false


# =====================================================================================
# Итог
# =====================================================================================

func _finish_timeout() -> void:
	var a := fighters[0].hp
	var b := fighters[1].hp
	if a == b:
		_finish(-1, "draw_timeout")
	else:
		_finish(0 if a > b else 1, "timeout")


func _finish(winner: int, cause: String) -> void:
	projectiles.clear()
	var perfect := winner >= 0 and fighters[winner].lost_hp == 0
	result = {
		"winner": winner,
		"cause": cause,
		"hp": [fighters[0].hp, fighters[1].hp],
		"ticks": fight_tick + (0 if cause.ends_with("timeout") else 1),
		"perfect": perfect,
		"seed": match_seed,
	}
	stage = Stage.OUTRO
	outro_tick = 0
