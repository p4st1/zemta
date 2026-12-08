class_name Terrain
extends RefCounted
## Рельеф карты: высоты MapLayout.height_at, посчитанные один раз в сетку 0,5 м.
##
##   Terrain.height_at(p)        — высота земли (билинейно по сетке; без сетки — 0)
##   Terrain.on_ground(p)        — та же точка, опущенная на землю
##   Terrain.level_at(p)         — ярус (река / земля / хай-граунд)
##   Terrain.intersect_ray(o, d) — где луч (из камеры) встречает землю
##
## Сетку строит MapBuilder при постройке карты и убирает, когда карта уходит со сцены:
## вне матча (меню, представление команд) земля плоская.

const CELL := 0.5
const ORIGIN := -MapLayout.MAP_HALF
## Вершин сетки на сторону.
const COUNT := int(MapLayout.MAP_HALF * 2.0 / CELL) + 1
## Плоская «юбка» вокруг карты, чтобы за стеной леса не было края мира.
const SKIRT := 30.0

static var _heights := PackedFloat32Array()


static func is_ready() -> bool:
	return not _heights.is_empty()


static func build() -> void:
	var heights := PackedFloat32Array()
	heights.resize(COUNT * COUNT)
	for z in COUNT:
		for x in COUNT:
			heights[z * COUNT + x] = MapLayout.height_at(Vector3(ORIGIN + x * CELL, 0.0, ORIGIN + z * CELL))
	_heights = heights


static func clear() -> void:
	_heights = PackedFloat32Array()


static func height_at(p: Vector3) -> float:
	if _heights.is_empty():
		return 0.0
	var fx := (p.x - ORIGIN) / CELL
	var fz := (p.z - ORIGIN) / CELL
	if fx < 0.0 or fz < 0.0 or fx >= COUNT - 1 or fz >= COUNT - 1:
		return 0.0
	var x := int(fx)
	var z := int(fz)
	var tx := fx - x
	var tz := fz - z
	var i := z * COUNT + x
	return lerpf(lerpf(_heights[i], _heights[i + 1], tx),
		lerpf(_heights[i + COUNT], _heights[i + COUNT + 1], tx), tz)


static func on_ground(p: Vector3) -> Vector3:
	return Vector3(p.x, height_at(p), p.z)


static func level_at(p: Vector3) -> MapLayout.Level:
	return MapLayout.level_of(height_at(p))


## Точка, где луч впервые уходит под землю, или null. Шагаем по лучу от высоты чуть
## выше плато вниз до дна реки и уточняем пересечение делением пополам.
static func intersect_ray(origin: Vector3, direction: Vector3) -> Variant:
	if direction.y >= -0.0001:
		return null
	var top := MapLayout.HIGH_GROUND + 0.5
	var bottom := MapLayout.RIVER_BED - 0.5
	var t := maxf(0.0, (origin.y - top) / -direction.y)
	var t_end := (origin.y - bottom) / -direction.y
	var step := CELL * 0.5 / maxf(Vector2(direction.x, direction.z).length(), 0.1)
	var previous := t
	while t <= t_end:
		var p := origin + direction * t
		if p.y <= height_at(p):
			var lo := previous
			var hi := t
			for i in 8:
				var mid := (lo + hi) * 0.5
				var q := origin + direction * mid
				if q.y <= height_at(q):
					hi = mid
				else:
					lo = mid
			return on_ground(origin + direction * hi)
		previous = t
		t += step
	return Plane(Vector3.UP, 0.0).intersects_ray(origin, direction)


## Сетка земли: рельеф карты и плоская юбка вокруг. UV не нужны — шейдер земли красит
## по мировым координатам и по наклону.
static func build_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	vertices.resize(COUNT * COUNT)
	normals.resize(COUNT * COUNT)
	for z in COUNT:
		for x in COUNT:
			var i := z * COUNT + x
			vertices[i] = Vector3(ORIGIN + x * CELL, _heights[i], ORIGIN + z * CELL)
			var left := _heights[i - 1] if x > 0 else _heights[i]
			var right := _heights[i + 1] if x < COUNT - 1 else _heights[i]
			var up := _heights[i - COUNT] if z > 0 else _heights[i]
			var down := _heights[i + COUNT] if z < COUNT - 1 else _heights[i]
			normals[i] = Vector3(left - right, 2.0 * CELL, up - down).normalized()
	indices.resize((COUNT - 1) * (COUNT - 1) * 6)
	var k := 0
	for z in COUNT - 1:
		for x in COUNT - 1:
			# Клетка режется по диагонали z = x — вдоль реки, иначе берег идёт зубцами.
			var i := z * COUNT + x
			indices[k] = i
			indices[k + 1] = i + 1
			indices[k + 2] = i + COUNT + 1
			indices[k + 3] = i
			indices[k + 4] = i + COUNT + 1
			indices[k + 5] = i + COUNT
			k += 6
	# Юбка: четыре полосы от края сетки наружу.
	var inner := MapLayout.MAP_HALF
	var outer := inner + SKIRT
	for quad in [
		[Vector3(-outer, 0, -outer), Vector3(outer, 0, -outer), Vector3(outer, 0, -inner), Vector3(-outer, 0, -inner)],
		[Vector3(-outer, 0, inner), Vector3(outer, 0, inner), Vector3(outer, 0, outer), Vector3(-outer, 0, outer)],
		[Vector3(-outer, 0, -inner), Vector3(-inner, 0, -inner), Vector3(-inner, 0, inner), Vector3(-outer, 0, inner)],
		[Vector3(inner, 0, -inner), Vector3(outer, 0, -inner), Vector3(outer, 0, inner), Vector3(inner, 0, inner)],
	]:
		var base := vertices.size()
		for v: Vector3 in quad:
			vertices.append(v)
			normals.append(Vector3.UP)
		indices.append_array(PackedInt32Array([base, base + 1, base + 3, base + 1, base + 2, base + 3]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


## Треугольники проходимой земли (внутри стены леса) — источник для запекания навмеша.
## Обрывы попадают туда же: навмеш выкидывает их сам как слишком крутые.
static func navigation_faces(half: float) -> PackedVector3Array:
	var from := clampi(int((-half - ORIGIN) / CELL), 0, COUNT - 1)
	var to := clampi(int(ceil((half - ORIGIN) / CELL)), 0, COUNT - 1)
	var faces := PackedVector3Array()
	faces.resize((to - from) * (to - from) * 6)
	var k := 0
	for z in range(from, to):
		for x in range(from, to):
			var i := z * COUNT + x
			var a := Vector3(ORIGIN + x * CELL, _heights[i], ORIGIN + z * CELL)
			var b := Vector3(a.x + CELL, _heights[i + 1], a.z)
			var c := Vector3(a.x, _heights[i + COUNT], a.z + CELL)
			var d := Vector3(a.x + CELL, _heights[i + COUNT + 1], a.z + CELL)
			faces[k] = a
			faces[k + 1] = b
			faces[k + 2] = d
			faces[k + 3] = a
			faces[k + 4] = d
			faces[k + 5] = c
			k += 6
	return faces
