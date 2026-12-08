class_name WalkGrid
extends RefCounted
## Сетка проходимости: навигационная сетка карты, растеризованная в клетки по 0,25 м.
##
## Запрос к NavigationServer3D «ближайшая точка сетки» стоит ~80 мкс, а юниты делают их
## сотни за кадр (каждый шаг, каждая проверка обхода). Сетка отвечает за пару обращений
## к массиву. Точно на кромке проходимой земли она не уверена — там спрашиваем сервер:
##
##   WalkGrid.state(point)            — INSIDE (заведомо проходимо), OUTSIDE (заведомо нет)
##                                      или EDGE (у кромки / сетки ещё нет — нужен точный запрос);
##   WalkGrid.closest_point(map, p)   — как NavigationServer3D.map_get_closest_point, но внутри
##                                      проходимой земли — сразу p (на высоте рельефа, Terrain).
##
## Навмеш печётся один раз при постройке карты (MapBuilder) и дальше не меняется;
## тогда же сетка и строится (build). До этого все запросы идут на сервер.

enum { OUTSIDE, INSIDE, EDGE }

const CELL := 0.25
const ORIGIN := -MapLayout.MAP_HALF
const SIZE := int(MapLayout.MAP_HALF * 2.0 / CELL)
const FULL := 9 * 255

## Клетка проходима (255), если её центр лежит внутри многоугольника навмеша.
static var _cells := PackedByteArray()


static func is_ready() -> bool:
	return not _cells.is_empty()


static func clear() -> void:
	_cells = PackedByteArray()


## Растеризовать навмеш: каждый выпуклый многоугольник — строками, от кромки до кромки.
static func build(navmesh: NavigationMesh) -> void:
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_L8)
	var vertices := navmesh.get_vertices()
	for i in navmesh.get_polygon_count():
		var polygon := navmesh.get_polygon(i)
		var count := polygon.size()
		if count < 3:
			continue
		var min_z := INF
		var max_z := -INF
		for index in polygon:
			min_z = minf(min_z, vertices[index].z)
			max_z = maxf(max_z, vertices[index].z)
		var row_from := maxi(ceili((min_z - ORIGIN) / CELL - 0.5), 0)
		var row_to := mini(floori((max_z - ORIGIN) / CELL - 0.5), SIZE - 1)
		for row in range(row_from, row_to + 1):
			var z := ORIGIN + (row + 0.5) * CELL
			var min_x := INF
			var max_x := -INF
			for k in count:
				var a := vertices[polygon[k]]
				var b := vertices[polygon[(k + 1) % count]]
				if (a.z < z and b.z < z) or (a.z > z and b.z > z):
					continue
				if is_equal_approx(a.z, b.z):
					min_x = minf(min_x, minf(a.x, b.x))
					max_x = maxf(max_x, maxf(a.x, b.x))
				else:
					var x := a.x + (z - a.z) / (b.z - a.z) * (b.x - a.x)
					min_x = minf(min_x, x)
					max_x = maxf(max_x, x)
			var col_from := maxi(ceili((min_x - ORIGIN) / CELL - 0.5), 0)
			var col_to := mini(floori((max_x - ORIGIN) / CELL - 0.5), SIZE - 1)
			if col_to >= col_from:
				image.fill_rect(Rect2i(col_from, row, col_to - col_from + 1, 1), Color.WHITE)
	_cells = image.get_data()


## INSIDE — клетка точки и все 8 соседей проходимы (до кромки не меньше клетки);
## OUTSIDE — все девять непроходимы; иначе EDGE.
static func state(point: Vector3) -> int:
	if _cells.is_empty():
		return EDGE
	var col := floori((point.x - ORIGIN) / CELL)
	var row := floori((point.z - ORIGIN) / CELL)
	if col < 1 or row < 1 or col >= SIZE - 1 or row >= SIZE - 1:
		return EDGE
	var i := row * SIZE + col
	var sum := _cells[i - SIZE - 1] + _cells[i - SIZE] + _cells[i - SIZE + 1] \
		+ _cells[i - 1] + _cells[i] + _cells[i + 1] \
		+ _cells[i + SIZE - 1] + _cells[i + SIZE] + _cells[i + SIZE + 1]
	if sum == FULL:
		return INSIDE
	if sum == 0:
		return OUTSIDE
	return EDGE


## Проходима ли клетка точки (её центр на навмеше). Грубее state() у кромки (до полклетки),
## зато без запроса к серверу — для прикидок вроде «есть ли дорога в эту сторону».
static func cell_walkable(point: Vector3) -> bool:
	if _cells.is_empty():
		return true
	var col := floori((point.x - ORIGIN) / CELL)
	var row := floori((point.z - ORIGIN) / CELL)
	if col < 0 or row < 0 or col >= SIZE or row >= SIZE:
		return false
	return _cells[row * SIZE + col] != 0


## Ближайшая к point точка проходимой земли (на высоте рельефа).
static func closest_point(map: RID, point: Vector3) -> Vector3:
	if state(point) == INSIDE:
		return Terrain.on_ground(point)
	# Сервер ищет ближайшее в 3D: спрашиваем с высоты рельефа, чтобы у обрыва не
	# «перескочить» на другой ярус.
	var closest := NavigationServer3D.map_get_closest_point(map, Terrain.on_ground(point))
	return Terrain.on_ground(closest)
