extends SceneTree
## Стенд движения юнитов: встречные, крест-накрест, сквозь пачку крипов, вокруг стенки
## из крипов, мимо башен мида. Карта настоящая (с навигацией), юниты — крипы Зари
## (одной команды, чтобы не дрались); «герой» — крип с параметрами героя.
##
##   Godot --headless --fixed-fps 60 --path . --script res://tools/bench/move_bench.gd
##
## На каждого идущего юнита меряем: время в пути / время по прямой, «скольжение боком»
## (кадры, где идёт, а смотрит в сторону больше чем на 35°), «стоит» (почти не двигается),
## наибольший уход вбок от прямой. Пороги — в SCENARIOS; не прошёл — код выхода 1.

## Ровный участок верхней линии между Т1 и Т2 Зари: x = LANE_X, z от 2 до −22.
const LANE_X := -66.0
## Сколько раз гоняем каждый сценарий (сдвигая внутренние номера объектов —
## раньше от их чётности зависело, в какую сторону обходить).
const REPEATS := 2
const SLIDE_ANGLE := deg_to_rad(35.0)
const TIME_LIMIT := 20.0

## [название, идущие, стоящие, пороги [время, уход вбок, скольжение]].
## Идущий: [x от LANE_X, z начала, z конца, &"hero"/&"creep", x конца (если не тот же)].
## Стоящий крип: [x от LANE_X, z].
const SCENARIOS := [
	["head-on creeps", [[0.0, 0.0, -20.0, &"creep"], [0.0, -20.0, 0.0, &"creep"]], [], [1.1, 1.5, 5]],
	["head-on creeps 0.3m apart", [[0.0, 0.0, -20.0, &"creep"], [0.3, -20.0, 0.0, &"creep"]], [], [1.1, 1.5, 5]],
	["head-on heroes", [[0.0, 0.0, -20.0, &"hero"], [0.0, -20.0, 0.0, &"hero"]], [], [1.1, 1.5, 5]],
	["head-on heroes 0.4m apart", [[0.0, 0.0, -20.0, &"hero"], [0.4, -20.0, 0.0, &"hero"]], [], [1.1, 1.5, 5]],
	["head-on heroes from 2.5m", [[0.0, -8.0, -20.0, &"hero"], [0.0, -10.5, 0.0, &"hero"]], [], [1.1, 1.5, 5]],
	["hero vs creep head-on", [[0.0, 0.0, -20.0, &"hero"], [0.0, -20.0, 0.0, &"creep"]], [], [1.1, 1.5, 5]],
	["heroes cross 90deg", [[-6.0, -10.0, -10.0, &"hero", 6.0], [0.0, -4.0, -16.0, &"hero"]], [], [1.2, 3.0, 5]],
	["4 heroes swap corners", [[-3.0, -7.0, -13.0, &"hero", 3.0], [3.0, -7.0, -13.0, &"hero", -3.0],
		[-3.0, -13.0, -7.0, &"hero", 3.0], [3.0, -13.0, -7.0, &"hero", -3.0]], [], [1.4, 3.0, 5]],
	["hero through standing wave", [[0.0, 0.0, -20.0, &"hero"]],
		[[0.0, -9.0], [1.0, -9.5], [-1.0, -9.5], [0.5, -10.5], [-0.5, -10.5]], [1.15, 3.0, 5]],
	["hero through oncoming wave", [[0.0, 0.0, -20.0, &"hero"],
		[0.0, -18.0, 2.0, &"creep"], [1.0, -18.5, 2.0, &"creep"], [-1.0, -18.5, 2.0, &"creep"],
		[0.5, -19.5, 4.0, &"creep"], [-0.5, -19.5, 4.0, &"creep"]], [], [1.3, 3.0, 5]],
	["hero into creep 1.2m ahead", [[0.0, -8.0, -14.0, &"hero"]], [[0.0, -9.2]], [1.25, 2.0, 5]],
	["hero squeeze past 2 creeps", [[0.0, -6.0, -14.0, &"hero"]], [[0.55, -9.0], [-0.55, -9.0]], [1.2, 2.5, 5]],
	["hero around creep wall", [[0.0, -4.0, -12.0, &"hero"]],
		[[-2.2, -8.0], [-1.1, -8.0], [0.0, -8.0], [1.1, -8.0], [2.2, -8.0]], [1.5, 4.0, 5]],
	["hero out of creep pocket", [[0.0, -7.8, -14.0, &"hero"]],
		[[-1.1, -9.0], [0.0, -9.0], [1.1, -9.0], [-1.1, -7.9], [1.1, -7.9], [-1.1, -6.8], [1.1, -6.8]],
		[2.5, 3.5, 5]],
	# Мимо башен мида (на навигационной сетке они — препятствия): Т2 (−31, 31), Т3 (−45, 45).
	["hero past mid T2", [[30.0, 36.0, 26.0, &"hero", 40.0]], [], [1.1, 2.5, 5]],
	["creep past mid T2", [[30.0, 36.0, 26.0, &"creep", 40.0]], [], [1.1, 2.5, 5]],
	["hero past mid T3", [[16.0, 50.0, 38.0, &"hero", 28.0]], [], [1.1, 2.5, 5]],
]

## Схватки: [название, юниты, порог — за сколько секунд все идущие начинают бить].
## Ближний бой должен облеплять цель, а не ждать в очереди за спинами своих.
## Юнит: [x от LANE_X, z начала, z конца, &"hero"/&"creep", сторона (0 — Заря, 1 — Мгла)].
## Стоит на месте, если z конца = z начала. Все неубиваемые и бьют без урона.
const FIGHTS := [
	["5 creeps vs 1 creep", [[0.0, -9.0, -9.0, &"creep", 1],
		[-0.5, 0.0, -20.0, &"creep", 0], [0.5, 0.0, -20.0, &"creep", 0], [-0.5, 1.0, -20.0, &"creep", 0],
		[0.5, 1.0, -20.0, &"creep", 0], [0.0, 2.0, -20.0, &"creep", 0]], 5.0],
	["6 creeps vs 1 hero", [[0.0, -9.0, -9.0, &"hero", 1],
		[-0.5, 0.0, -20.0, &"creep", 0], [0.5, 0.0, -20.0, &"creep", 0], [-0.5, 1.0, -20.0, &"creep", 0],
		[0.5, 1.0, -20.0, &"creep", 0], [-0.5, 2.0, -20.0, &"creep", 0], [0.5, 2.0, -20.0, &"creep", 0]], 5.0],
	["wave vs wave 4x4", [
		[-0.5, 0.0, -24.0, &"creep", 0], [0.5, 0.0, -24.0, &"creep", 0], [-0.5, 1.0, -24.0, &"creep", 0],
		[0.5, 1.0, -24.0, &"creep", 0],
		[-0.5, -20.0, 4.0, &"creep", 1], [0.5, -20.0, 4.0, &"creep", 1], [-0.5, -21.0, 4.0, &"creep", 1],
		[0.5, -21.0, 4.0, &"creep", 1]], 7.0],
]

## Приказы герою (Actor без ИИ): [название, старт [x, z], цель [x, z] или &"trees",
## стоящие крипы, повторять приказ (как при зажатой ПКМ), порог — когда герой
## окончательно встал (запас в секундах сверх пути по прямой), сколько кадров можно
## скользить боком, как далеко от точки клика можно встать (м)].
## &"trees" — точка в 2 м за кромкой леса сбоку от линии (туда не пройти).
const ORDERS := [
	["click into trees", [0.0, -10.0], &"trees", [], false, [1.0, 8, 2.5]],
	["click onto standing creep", [0.0, -6.0], [0.0, -12.0], [[0.0, -12.0]], false, [1.0, 3, 1.2]],
	["click behind creep wall", [0.0, -4.0], [0.0, -12.0],
		[[-2.2, -8.0], [-1.1, -8.0], [0.0, -8.0], [1.1, -8.0], [2.2, -8.0]], false, [2.0, 3, 0.3]],
	["hold RMB behind creep wall", [0.0, -4.0], [0.0, -12.0],
		[[-2.2, -8.0], [-1.1, -8.0], [0.0, -8.0], [1.1, -8.0], [2.2, -8.0]], true, [2.0, 3, 0.3]],
	["hold RMB into trees", [0.0, -10.0], &"trees", [], true, [1.0, 8, 2.5]],
]
## Сколько гоняем сценарий приказа (с).
const ORDER_TIME := 8.0
## Повтор приказа при зажатой ПКМ (как PlayerController.HOLD_MOVE_INTERVAL).
const HOLD_INTERVAL := 0.12

var _failed := 0


func _initialize() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	await process_frame
	var map := MapBuilder.new()
	world.add_child(map)
	map.build()
	await map.navigation_baked
	for scenario: Array in SCENARIOS:
		for repeat in REPEATS:
			await _run(world, scenario, repeat)
	for order: Array in ORDERS:
		await _run_order(world, order)
	for fight: Array in FIGHTS:
		for repeat in REPEATS:
			await _run_fight(world, fight, repeat)
	print("move_bench: %s" % ("OK" if _failed == 0 else "%d FAILED" % _failed))
	quit(1 if _failed > 0 else 0)


func _make(world: Node3D, kind: StringName, from: Vector3, to: Vector3) -> Actor:
	var route: Array[Vector3] = [from, to]
	var unit := Creep.create(Unit.Team.DAWN, Creep.CreepType.MELEE, route)
	if kind == &"hero":
		unit.acceleration_time = 0.0
		unit.base_move_speed = 3.0
		unit.collision_radius = 0.5
	world.add_child(unit)
	unit.global_position = from
	if MapLayout.flat_distance(from, to) > 0.1:
		unit.look_at(Vector3(to.x, from.y, to.z))
	return unit


func _run(world: Node3D, scenario: Array, repeat: int) -> void:
	var limits: Array = scenario[3]
	var spawned: Array[Node] = []
	for i in repeat:
		spawned.append(Node.new())
	var walkers := []
	for m: Array in scenario[1]:
		var from := Terrain.on_ground(Vector3(LANE_X + m[0], 0.0, m[1]))
		var to := Terrain.on_ground(Vector3(LANE_X + (m[4] if m.size() > 4 else m[0]), 0.0, m[2]))
		var unit := _make(world, m[3], from, to)
		spawned.append(unit)
		walkers.append({"unit": unit, "from": from, "to": to, "time": -1.0, "slide": 0, "stuck": 0, "dev": 0.0})
	for p: Array in scenario[2]:
		var at := Terrain.on_ground(Vector3(LANE_X + p[0], 0.0, p[1]))
		spawned.append(_make(world, &"creep", at, at))
	var frames := 0
	while frames < TIME_LIMIT * 60.0:
		await physics_frame
		frames += 1
		var walking := false
		for w: Dictionary in walkers:
			if w.time >= 0.0:
				continue
			_measure(w, frames)
			walking = walking or w.time < 0.0
		if not walking:
			break
	var line := "%-28s r%d |" % [scenario[0], repeat]
	var ok := true
	for w: Dictionary in walkers:
		var ideal: float = MapLayout.flat_distance(w.from, w.to) / (w.unit as Actor).get_move_speed()
		var ratio: float = w.time / ideal if w.time >= 0.0 else INF
		ok = ok and ratio <= limits[0] and w.dev <= limits[1] and w.slide <= limits[2]
		line += " t=%s slide=%d stuck=%d dev=%.1f |" % ["%.2fx" % ratio if w.time >= 0.0 else "NEVER",
			w.slide, w.stuck, w.dev]
	if not ok:
		_failed += 1
	print(("  " if ok else "! ") + line)
	for node in spawned:
		if node is Node3D:
			node.queue_free()
		else:
			node.free()
	await physics_frame
	await physics_frame


func _measure(w: Dictionary, frames: int) -> void:
	var unit: Actor = w.unit
	var position := unit.global_position
	var line_dir: Vector3 = (w.to - w.from).normalized()
	var offset: Vector3 = position - w.from
	var lateral: Vector3 = offset - line_dir * offset.dot(line_dir)
	w.dev = maxf(w.dev, Vector2(lateral.x, lateral.z).length())
	if MapLayout.flat_distance(position, w.to) < 0.4:
		w.time = frames / 60.0
		return
	var velocity := Vector3(unit.actual_velocity.x, 0.0, unit.actual_velocity.z)
	var facing := Vector3(-sin(unit.rotation.y), 0.0, -cos(unit.rotation.y))
	if velocity.length() > 0.8 and facing.angle_to(velocity.normalized()) > SLIDE_ANGLE:
		w.slide += 1
	if velocity.length() < 0.5 and frames > 20:
		w.stuck += 1


func _run_fight(world: Node3D, fight: Array, repeat: int) -> void:
	var spawned: Array[Node] = []
	for i in repeat:
		spawned.append(Node.new())
	var engaged := {}
	var walkers: Array[Actor] = []
	for m: Array in fight[1]:
		var from := Terrain.on_ground(Vector3(LANE_X + m[0], 0.0, m[1]))
		var to := Terrain.on_ground(Vector3(LANE_X + m[0], 0.0, m[2]))
		var route: Array[Vector3] = [from, to]
		var unit := Creep.create(Unit.Team.DAWN if m[4] == 0 else Unit.Team.DUSK, Creep.CreepType.MELEE, route)
		if m[3] == &"hero":
			unit.acceleration_time = 0.0
			unit.base_move_speed = 3.0
			unit.collision_radius = 0.5
		unit.base_max_health = 1.0e6
		unit.base_damage_min = 0.0
		unit.base_damage_max = 0.0
		world.add_child(unit)
		unit.global_position = from
		if MapLayout.flat_distance(from, to) > 0.1:
			unit.look_at(Vector3(to.x, from.y, to.z))
			walkers.append(unit)
		spawned.append(unit)
		unit.attack_started.connect(func(_t: Unit) -> void:
			if not engaged.has(unit):
				engaged[unit] = Engine.get_physics_frames())
	var start := Engine.get_physics_frames()
	var frames := 0
	while frames < TIME_LIMIT * 60.0:
		await physics_frame
		frames += 1
		if walkers.all(func(u: Actor) -> bool: return engaged.has(u)):
			break
	var times: Array[float] = []
	for u in walkers:
		times.append((engaged[u] - start) / 60.0 if engaged.has(u) else INF)
	times.sort()
	var ok: bool = times.back() <= fight[2]
	if not ok:
		_failed += 1
	print(("  " if ok else "! ") + "%-28s r%d | engaged at: %s" % [fight[0], repeat,
		" ".join(times.map(func(t: float) -> String: return "%.1f" % t if t < INF else "NEVER"))])
	for node in spawned:
		if node is Node3D:
			node.queue_free()
		else:
			node.free()
	await physics_frame
	await physics_frame


func _run_order(world: Node3D, scenario: Array) -> void:
	var spawned: Array[Node] = []
	var hero := Actor.new()
	hero.kind = Unit.Kind.HERO
	hero.team = Unit.Team.DAWN
	hero.base_move_speed = 3.0
	hero.collision_radius = 0.5
	hero.auto_attack = false
	world.add_child(hero)
	spawned.append(hero)
	var start := Terrain.on_ground(Vector3(LANE_X + scenario[1][0], 0.0, scenario[1][1]))
	hero.global_position = start
	for p: Array in scenario[3]:
		var at := Terrain.on_ground(Vector3(LANE_X + p[0], 0.0, p[1]))
		spawned.append(_make(world, &"creep", at, at))
	var goal: Vector3
	if scenario[2] is StringName:
		# Вбок от линии до кромки леса и ещё 2 м вглубь.
		var x := 0.0
		while WalkGrid.cell_walkable(Vector3(LANE_X + x, 0.0, scenario[1][1])):
			x += 0.25
		goal = Vector3(LANE_X + x + 2.0, 0.0, scenario[1][1])
	else:
		goal = Vector3(LANE_X + scenario[2][0], 0.0, scenario[2][1])
	await physics_frame
	hero.order_move(goal)
	var frames := 0
	var last_moved := 0
	var slide := 0
	var hold := 0.0
	var previous := hero.global_position
	while frames < ORDER_TIME * 60.0:
		await physics_frame
		frames += 1
		if scenario[4]:
			hold += 1.0 / 60.0
			if hold >= HOLD_INTERVAL:
				hold = 0.0
				hero.order_move(goal)
		var moved := Vector2(hero.global_position.x - previous.x, hero.global_position.z - previous.z).length()
		previous = hero.global_position
		if moved > 0.01:
			last_moved = frames
		var velocity := Vector3(hero.actual_velocity.x, 0.0, hero.actual_velocity.z)
		var facing := Vector3(-sin(hero.rotation.y), 0.0, -cos(hero.rotation.y))
		if velocity.length() > 0.8 and facing.angle_to(velocity.normalized()) > SLIDE_ANGLE:
			slide += 1
	var settled := last_moved / 60.0
	var limits: Array = scenario[5]
	var left := MapLayout.flat_distance(hero.global_position, goal)
	var straight := MapLayout.flat_distance(start, goal) / hero.get_move_speed()
	var ok: bool = settled <= straight + limits[0] and slide <= limits[1] and left <= limits[2]
	if not ok:
		_failed += 1
	print(("  " if ok else "! ") + "%-28s    | settled at %.1f s (straight %.1f s), slide=%d, %.1f m from click" % [
		scenario[0], settled, straight, slide, left])
	for node in spawned:
		node.queue_free()
	await physics_frame
	await physics_frame
