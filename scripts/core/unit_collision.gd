class_name UnitCollision
extends RefCounted
## Твёрдые столкновения юнитов, как в Dota: каждый ходячий юнит — круг (collision_radius),
## который другие не пересекают. Никто никого не толкает: идущий упирается в соседа и
## скользит вдоль него, стоящий остаётся на месте. Поэтому крипов можно подстопить телом,
## а в пачке крипов — зацепиться.
##
## Здесь — быстрый поиск соседей: сетка клеток, пересобирается раз за физический кадр.
## Сами столкновения разрешает Actor (_resolve_move).

## Размер клетки сетки (м): больше самого крупного юнита и шага за кадр.
const CELL := 2.0

static var _frame := -1
static var _grid := {}  # Vector2i -> Array[Actor]


## Юниты, которые могут оказаться ближе reach к точке (кроме самого unit).
static func nearby(unit: Actor, point: Vector3, reach: float) -> Array[Actor]:
	_ensure_grid(unit.get_tree())
	var result: Array[Actor] = []
	var low := _cell(point - Vector3(reach, 0.0, reach))
	var high := _cell(point + Vector3(reach, 0.0, reach))
	for x in range(low.x, high.x + 1):
		for y in range(low.y, high.y + 1):
			var key := Vector2i(x, y)
			if not _grid.has(key):
				continue
			for other: Actor in _grid[key]:
				if other != unit and is_instance_valid(other) and other.blocks_movement():
					result.append(other)
	return result


static func _ensure_grid(tree: SceneTree) -> void:
	var frame := Engine.get_physics_frames()
	if frame == _frame:
		return
	_frame = frame
	_grid.clear()
	for node in tree.get_nodes_in_group("units"):
		var actor := node as Actor
		if actor == null or not actor.blocks_movement():
			continue
		var key := _cell(actor.global_position)
		if not _grid.has(key):
			_grid[key] = []
		_grid[key].append(actor)


static func _cell(point: Vector3) -> Vector2i:
	return Vector2i(floori(point.x / CELL), floori(point.z / CELL))
