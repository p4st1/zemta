class_name UnitDetour
extends RefCounted
## Короткий путь в обход стоящих юнитов (как в Dota: упёрся в пачку — прокладывает
## путь вокруг неё). Навигационная сетка юнитов не знает, а взгляд вперёд (Actor._steer)
## видит только на пару метров — стенку из стоящих крипов он не обойдёт.
##
## Ищем A* по клеткам (CELL — мельче юнита, чтобы видеть щели между соседями) в окне
## RADIUS×2 вокруг юнита: непроходимы клетки вне проходимой земли
## (WalkGrid) и клетки, куда не встать из-за стоящего соседа. Идущих соседей не
## учитываем — их обходит Actor._steer по их скорости.

## Полуразмер окна поиска и размер клетки (м).
const RADIUS := 5.0
const CELL := 0.25
const SIZE := int(RADIUS * 2.0 / CELL)
## Соседи по сетке: 4 прямых и 4 диагональных хода (смещение, цена).
const STEPS := [
	[Vector2i(1, 0), 1.0], [Vector2i(-1, 0), 1.0], [Vector2i(0, 1), 1.0], [Vector2i(0, -1), 1.0],
	[Vector2i(1, 1), 1.4142], [Vector2i(-1, 1), 1.4142], [Vector2i(1, -1), 1.4142], [Vector2i(-1, -1), 1.4142],
]
## Шаг проверки прямой видимости при спрямлении пути (м).
const SIGHT_STEP := 0.25


## Точки пути от unit к goal (goal — в пределах окна) в обход стоящих юнитов, без
## начальной. Если до goal не дойти — путь к ближайшей к нему доступной клетке.
## Пусто — обхода нет (или он не нужен: прямо к цели и так свободно).
static func find(unit: Actor, goal: Vector3) -> PackedVector3Array:
	var origin := Vector2(unit.global_position.x - RADIUS, unit.global_position.z - RADIUS)
	var blocked := _blocked_cells(unit, origin)
	var start := _cell_of(origin, unit.global_position)
	var target := _cell_of(origin, goal)
	target = Vector2i(clampi(target.x, 0, SIZE - 1), clampi(target.y, 0, SIZE - 1))
	blocked[_index(start)] = 0
	var came := PackedInt32Array()
	came.resize(SIZE * SIZE)
	came.fill(-1)
	var cost := PackedFloat32Array()
	cost.resize(SIZE * SIZE)
	cost.fill(INF)
	var closed := PackedByteArray()
	closed.resize(SIZE * SIZE)
	var open := _Heap.new()
	open.push(_index(start), _distance(start, target))
	cost[_index(start)] = 0.0
	var best := _index(start)
	var best_left := _distance(start, target)
	while not open.is_empty():
		var current := open.pop()
		if closed[current]:
			continue
		closed[current] = 1
		var cell := _cell(current)
		var left := _distance(cell, target)
		if left < best_left:
			best_left = left
			best = current
		if cell == target:
			break
		for step: Array in STEPS:
			var next: Vector2i = cell + step[0]
			if next.x < 0 or next.y < 0 or next.x >= SIZE or next.y >= SIZE:
				continue
			var index := _index(next)
			if blocked[index] or closed[index]:
				continue
			# По диагонали — только если оба прямых соседа свободны (не режем углы).
			if step[1] > 1.0 and (blocked[_index(Vector2i(next.x, cell.y))] or blocked[_index(Vector2i(cell.x, next.y))]):
				continue
			var through: float = cost[current] + step[1]
			if through < cost[index]:
				cost[index] = through
				came[index] = current
				open.push(index, through + _distance(next, target))
	# До цели не дойти — ведём к ближайшей доступной клетке, но только если это заметно
	# ближе к цели, чем стоим сейчас: иначе обход завёл бы в тупик и там бы и оставил.
	if best != _index(target) and best_left > _distance(start, target) - 1.0 / CELL:
		return PackedVector3Array()
	var cells: Array[int] = []
	var at := best
	while at != -1:
		cells.push_front(at)
		at = came[at]
	return _smooth(cells, blocked, origin, unit.global_position, goal if best == _index(target) else Vector3.INF)


## Клетки, где центру юнита не стоять: вне проходимой земли или впритык к стоящему.
static func _blocked_cells(unit: Actor, origin: Vector2) -> PackedByteArray:
	var blocked := PackedByteArray()
	blocked.resize(SIZE * SIZE)
	if WalkGrid.is_ready():
		for y in SIZE:
			for x in SIZE:
				if not WalkGrid.cell_walkable(_center(origin, Vector2i(x, y))):
					blocked[y * SIZE + x] = 1
	var center := unit.global_position
	for other in UnitCollision.nearby(unit, center, RADIUS * 1.5 + Actor.MAX_COLLISION_RADIUS):
		if other == unit.attack_target or other == unit.order_target:
			continue
		if Vector2(other.actual_velocity.x, other.actual_velocity.z).length() > 0.3:
			continue
		var reach := unit.collision_radius + other.collision_radius
		var low := _cell_of(origin, other.global_position - Vector3(reach, 0.0, reach))
		var high := _cell_of(origin, other.global_position + Vector3(reach, 0.0, reach))
		for y in range(maxi(low.y, 0), mini(high.y, SIZE - 1) + 1):
			for x in range(maxi(low.x, 0), mini(high.x, SIZE - 1) + 1):
				var c := _center(origin, Vector2i(x, y))
				if Vector2(c.x - other.global_position.x, c.z - other.global_position.z).length() < reach:
					blocked[y * SIZE + x] = 1
	return blocked


## Спрямляем путь по клеткам: от каждой точки идём к самой дальней видимой напрямую.
static func _smooth(cells: Array[int], blocked: PackedByteArray, origin: Vector2, from: Vector3,
		exact_goal: Vector3) -> PackedVector3Array:
	var points: Array[Vector3] = [from]
	for index in cells.slice(1):
		points.append(_center(origin, _cell(index)))
	if exact_goal != Vector3.INF:
		points[points.size() - 1] = exact_goal
	var result := PackedVector3Array()
	var at := 0
	while at < points.size() - 1:
		var next := at + 1
		for far in range(points.size() - 1, at + 1, -1):
			if _clear_line(points[at], points[far], blocked, origin):
				next = far
				break
		result.append(points[next])
		at = next
	return result


static func _clear_line(a: Vector3, b: Vector3, blocked: PackedByteArray, origin: Vector2) -> bool:
	var length := Vector2(b.x - a.x, b.z - a.z).length()
	var samples := maxi(1, ceili(length / SIGHT_STEP))
	for i in range(1, samples + 1):
		var cell := _cell_of(origin, a.lerp(b, float(i) / samples))
		if cell.x < 0 or cell.y < 0 or cell.x >= SIZE or cell.y >= SIZE or blocked[_index(cell)]:
			return false
	return true


static func _cell_of(origin: Vector2, p: Vector3) -> Vector2i:
	return Vector2i(floori((p.x - origin.x) / CELL), floori((p.z - origin.y) / CELL))


static func _center(origin: Vector2, cell: Vector2i) -> Vector3:
	return Vector3(origin.x + (cell.x + 0.5) * CELL, 0.0, origin.y + (cell.y + 0.5) * CELL)


static func _index(cell: Vector2i) -> int:
	return cell.y * SIZE + cell.x


static func _cell(index: int) -> Vector2i:
	return Vector2i(index % SIZE, index / SIZE)


static func _distance(a: Vector2i, b: Vector2i) -> float:
	var d := (a - b).abs()
	return maxi(d.x, d.y) + 0.4142 * mini(d.x, d.y)


## Двоичная куча (минимум сверху) для открытого списка A*.
class _Heap:
	var _keys: Array[float] = []
	var _values: Array[int] = []

	func is_empty() -> bool:
		return _values.is_empty()

	func push(value: int, key: float) -> void:
		_keys.append(key)
		_values.append(value)
		var i := _keys.size() - 1
		while i > 0:
			var parent := (i - 1) / 2
			if _keys[parent] <= _keys[i]:
				break
			_swap(i, parent)
			i = parent

	func pop() -> int:
		var top := _values[0]
		var last := _keys.size() - 1
		_swap(0, last)
		_keys.pop_back()
		_values.pop_back()
		var i := 0
		while true:
			var smallest := i
			for child in [2 * i + 1, 2 * i + 2]:
				if child < _keys.size() and _keys[child] < _keys[smallest]:
					smallest = child
			if smallest == i:
				break
			_swap(i, smallest)
			i = smallest
		return top

	func _swap(a: int, b: int) -> void:
		var key := _keys[a]
		_keys[a] = _keys[b]
		_keys[b] = key
		var value := _values[a]
		_values[a] = _values[b]
		_values[b] = value
