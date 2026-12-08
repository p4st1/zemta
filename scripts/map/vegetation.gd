class_name Vegetation
extends Node3D
## Вся растительность и мелкие детали карты — только для красоты, на проходимость не влияют.
##
##   деревья  — ели (ярусами), дубы (шапкой из комков), тополя (высокие свечи);
##   кусты    — по опушкам леса;
##   трава    — пучки травинок на открытых лужайках и вдоль линий;
##   цветы    — полянками; у Мглы — светящиеся огоньки;
##   камни    — вдоль линий, на берегах реки и в лесу; со мхом.
##
## Листва и трава качаются на ветру (shaders/foliage.gdshader).
## Всё рисуется через MultiMesh: один вызов отрисовки на вид объекта.
##
## Использование (после расстановки деревьев):
##   var vegetation := Vegetation.new()
##   add_child(vegetation)
##   vegetation.build(tree_positions, tree_scales, seed)

const FOLIAGE_SHADER := preload("res://shaders/foliage.gdshader")

## Шаг сетки разметки (метров на клетку).
const CELL := 0.5

# Что лежит в клетке разметки — битовые флаги.
const F_LANE := 1
const F_LANE_EDGE := 2
const F_PATH := 4
const F_WATER := 8
const F_BANK := 16
const F_BASE := 32
const F_FOREST := 64
const F_FOREST_EDGE := 128

## Плотность (вероятность на клетку 0.5×0.5 м).
const GRASS_DENSITY := 0.35
const GRASS_DENSITY_LANE_EDGE := 0.45
const BUSH_DENSITY := 0.03
const FLOWER_DENSITY := 0.12
const ROCK_DENSITY_LANE_EDGE := 0.012
const ROCK_DENSITY_BANK := 0.03
const ROCK_DENSITY_FOREST := 0.004

const COLOR_BARK := Color(0.36, 0.25, 0.17)
const COLOR_BARK_LIGHT := Color(0.72, 0.68, 0.60)

const DAWN_FLOWERS := [Color(0.98, 0.95, 0.85), Color(1.0, 0.85, 0.35), Color(0.95, 0.55, 0.70),
		Color(0.85, 0.45, 0.30)]
## Альфа < 1 — светятся.
const DUSK_FLOWERS := [Color(0.55, 0.75, 1.0, 0.55), Color(0.75, 0.55, 1.0, 0.5),
		Color(0.45, 0.95, 0.85, 0.6)]

var _rng := RandomNumberGenerator.new()
var _size := 0
var _flags := PackedByteArray()
var _half := MapLayout.MAP_HALF


func build(tree_positions: Array[Vector3], tree_scales: Array[float], p_seed: int) -> void:
	_rng.seed = p_seed + 77
	_build_flags(tree_positions)
	_build_trees(tree_positions, tree_scales)
	_build_ground_cover()


# --- Разметка ---------------------------------------------------------------------------

## Сетка флагов «что где»: линии, тропы, вода, базы, лес. Заполняется растеризацией
## отрезков и кругов, а не проверкой каждой клетки, — так быстро.
func _build_flags(tree_positions: Array[Vector3]) -> void:
	_size = int(_half * 2.0 / CELL)
	_flags = PackedByteArray()
	_flags.resize(_size * _size)

	var lane_half := MapLayout.LANE_WIDTH * 0.5
	for lane in [MapLayout.Lane.TOP, MapLayout.Lane.MID, MapLayout.Lane.BOT]:
		var points := MapLayout.get_lane_points(lane)
		for i in points.size() - 1:
			_mark_capsule(points[i], points[i + 1], lane_half + 2.5, F_LANE_EDGE)
			_mark_capsule(points[i], points[i + 1], lane_half + 0.3, F_LANE)
	for path in MapLayout.get_jungle_paths():
		for i in path.size() - 1:
			_mark_capsule(path[i], path[i + 1], MapLayout.JUNGLE_PATH_WIDTH * 0.5 + 0.2, F_PATH)
	var river := MapLayout.get_river_points()
	_mark_capsule(river[0], river[1], MapLayout.RIVER_WIDTH * 0.5 + 2.6, F_BANK)
	_mark_capsule(river[0], river[1], MapLayout.RIVER_WIDTH * 0.5 - 0.3, F_WATER)
	for team in [Unit.Team.DAWN, Unit.Team.DUSK]:
		var core := MapLayout.get_core_position(team)
		var fountain := MapLayout.get_fountain_position(team)
		_mark_capsule(core, core, MapLayout.BASE_RADIUS + 0.6, F_BASE)
		_mark_capsule(fountain, fountain, MapLayout.FOUNTAIN_CLEAR_RADIUS + 0.6, F_BASE)
		_mark_capsule(fountain, core, 4.6, F_BASE)
	for p in tree_positions:
		_mark_capsule(p, p, 3.2, F_FOREST_EDGE)
	for p in tree_positions:
		_mark_capsule(p, p, 1.3, F_FOREST)


func _mark_capsule(a: Vector3, b: Vector3, radius: float, flag: int) -> void:
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	var lo := Vector2(minf(a2.x, b2.x), minf(a2.y, b2.y)) - Vector2.ONE * radius
	var hi := Vector2(maxf(a2.x, b2.x), maxf(a2.y, b2.y)) + Vector2.ONE * radius
	var x0 := clampi(int((lo.x + _half) / CELL), 0, _size - 1)
	var x1 := clampi(int((hi.x + _half) / CELL), 0, _size - 1)
	var z0 := clampi(int((lo.y + _half) / CELL), 0, _size - 1)
	var z1 := clampi(int((hi.y + _half) / CELL), 0, _size - 1)
	var ab := b2 - a2
	var ab_len2 := maxf(ab.length_squared(), 0.0001)
	var r2 := radius * radius
	for z in range(z0, z1 + 1):
		var cz := -_half + (z + 0.5) * CELL
		for x in range(x0, x1 + 1):
			var p := Vector2(-_half + (x + 0.5) * CELL, cz)
			var t := clampf((p - a2).dot(ab) / ab_len2, 0.0, 1.0)
			if p.distance_squared_to(a2 + ab * t) <= r2:
				_flags[z * _size + x] |= flag


func _cell_center(x: int, z: int) -> Vector3:
	return Vector3(-_half + (x + 0.5) * CELL, 0.0, -_half + (z + 0.5) * CELL)


# --- Деревья ----------------------------------------------------------------------------

enum TreeKind { PINE, OAK, POPLAR }


func _build_trees(positions: Array[Vector3], scales: Array[float]) -> void:
	var groups := {TreeKind.PINE: [], TreeKind.OAK: [], TreeKind.POPLAR: []}
	for i in positions.size():
		groups[_tree_kind(positions[i])].append(i)

	var bark := _bark_material(COLOR_BARK)
	var birch_bark := _bark_material(COLOR_BARK_LIGHT)
	var crown := _foliage_material(0.035, 1.3)
	_add_tree_layer("Pines", _make_pine(), crown, bark, groups[TreeKind.PINE], positions, scales)
	_add_tree_layer("Oaks", _make_oak(), crown, bark, groups[TreeKind.OAK], positions, scales)
	_add_tree_layer("Poplars", _make_poplar(), crown, birch_bark, groups[TreeKind.POPLAR], positions, scales)


## Вид дерева зависит от позиции (а не от случайности): зеркальные деревья совпадают.
static func _tree_kind(p: Vector3) -> TreeKind:
	var key := absi(int(floor(p.x * 0.37) * 31 + floor(p.z * 0.37) * 17 + floor(absf(p.x - p.z))))
	match key % 7:
		0, 3, 5:
			return TreeKind.OAK
		6:
			return TreeKind.POPLAR
	return TreeKind.PINE


func _add_tree_layer(node_name: String, meshes: Array, crown_material: Material, bark_material: Material,
		indices: Array, positions: Array[Vector3], scales: Array[float]) -> void:
	var mesh := ArrayMesh.new()
	_commit(mesh, meshes[0], bark_material)
	_commit(mesh, meshes[1], crown_material)
	var transforms: Array[Transform3D] = []
	var colors: Array[Color] = []
	for i in indices:
		var p := Terrain.on_ground(positions[i])
		var s := scales[i]
		var yaw := fmod(p.x * 12.9898 + p.z * 78.233, TAU)
		var stretch := 0.9 + 0.25 * absf(sin(p.x * 4.3 - p.z * 2.1))
		# Лёгкий наклон — лес не выглядит отпечатанным по линейке.
		var tilt := Basis(Vector3(cos(yaw), 0.0, sin(yaw)), 0.05 * sin(p.x * 1.7 + p.z))
		transforms.append(Transform3D(tilt * Basis(Vector3.UP, yaw).scaled(Vector3(s, s * stretch, s)), p))
		colors.append(_tree_color(p, node_name))
	_add_multimesh(node_name, mesh, transforms, colors, true)


## Лес Зари — сочно-зелёный, лес Мглы — тёмный, сине-фиолетовый. Ели темнее дубов.
static func _tree_color(p: Vector3, kind: String) -> Color:
	var dawn := Color(0.26, 0.52, 0.18)
	var dusk := Color(0.16, 0.27, 0.32)
	match kind:
		"Pines":
			dawn = Color(0.16, 0.40, 0.20)
			dusk = Color(0.12, 0.22, 0.30)
		"Poplars":
			dawn = Color(0.34, 0.52, 0.17)
			dusk = Color(0.24, 0.24, 0.38)
	var side := clampf((p.z - p.x) / 40.0 * 0.5 + 0.5, 0.0, 1.0)
	var base := dusk.lerp(dawn, side)
	var variation := sin(p.x * 3.1 + p.z * 1.7) * 0.05 + sin(p.x * 0.43 - p.z * 0.61) * 0.04
	return Color(base.r + variation, base.g + variation * 1.4, base.b + variation * 0.5)


## Ель: ствол + три яруса неровных конусов. Возвращает [ствол, крона].
func _make_pine() -> Array:
	var trunk := _Geo.new()
	trunk.cylinder(Vector3.ZERO, 0.24, 0.16, 1.5, 6, 0.0, 0.5)
	var crown := _Geo.new()
	var tiers := [[0.9, 1.65, 1.9], [1.85, 1.3, 1.75], [2.75, 0.9, 1.6]]
	for i in tiers.size():
		var tier: Array = tiers[i]
		crown.cone(Vector3(0.0, tier[0], 0.0), tier[1], tier[2], 8, _rng, 0.14, i * 0.4, 0.25 + i * 0.15, 0.9 + i * 0.05)
	return [trunk, crown]


## Дуб: ствол с развилкой + шапка из нескольких неровных комков.
func _make_oak() -> Array:
	var trunk := _Geo.new()
	trunk.cylinder(Vector3.ZERO, 0.30, 0.2, 1.7, 6, 0.0, 0.5)
	trunk.cylinder(Vector3(0.0, 1.3, 0.0), 0.13, 0.08, 0.9, 5, 0.6, 0.5, Vector3(0.45, 0.0, 0.2))
	var crown := _Geo.new()
	var blobs := [[Vector3(0.0, 2.65, 0.0), 1.25], [Vector3(0.75, 2.35, 0.3), 0.9],
			[Vector3(-0.65, 2.4, -0.4), 0.95], [Vector3(0.15, 3.35, -0.15), 0.85],
			[Vector3(-0.3, 2.3, 0.7), 0.8]]
	for i in blobs.size():
		crown.blob(blobs[i][0], blobs[i][1], 0.8, _rng, 0.12, 1.6, 4.2, 1, i == 0)
	return [trunk, crown]


## Тополь: тонкий светлый ствол и высокая узкая крона-свеча.
func _make_poplar() -> Array:
	var trunk := _Geo.new()
	trunk.cylinder(Vector3.ZERO, 0.17, 0.11, 1.4, 6, 0.0, 0.5)
	var crown := _Geo.new()
	crown.blob(Vector3(0.0, 2.9, 0.0), 0.85, 2.2, _rng, 0.1, 1.0, 4.8)
	crown.blob(Vector3(0.15, 4.1, 0.05), 0.55, 1.6, _rng, 0.1, 1.0, 4.8)
	return [trunk, crown]


# --- Подлесок, трава, цветы, камни -----------------------------------------------------

func _build_ground_cover() -> void:
	var grass_t: Array[Transform3D] = []
	var grass_c: Array[Color] = []
	var bush_t: Array[Transform3D] = []
	var bush_c: Array[Color] = []
	var flower_t: Array[Transform3D] = []
	var flower_c: Array[Color] = []
	var rock_t: Array[Transform3D] = []
	var rock_c: Array[Color] = []

	var patches := FastNoiseLite.new()
	patches.seed = _rng.seed
	patches.frequency = 0.06

	for z in _size:
		for x in _size:
			var f := _flags[z * _size + x]
			if f & (F_BASE | F_WATER | F_LANE | F_PATH):
				continue
			var p := _cell_center(x, z) + Vector3(_rng.randf_range(-0.25, 0.25), 0.0, _rng.randf_range(-0.25, 0.25))
			if MapLayout.is_border(p):
				continue
			# На обрывах и крутых склонах ярусов ничего не растёт.
			var ground := Terrain.height_at(p)
			if absf(Terrain.height_at(p + Vector3(0.4, 0.0, 0.0)) - ground) \
					+ absf(Terrain.height_at(p + Vector3(0.0, 0.0, 0.4)) - ground) > 0.15:
				continue
			p.y = ground
			var side := clampf((p.z - p.x) / 30.0 * 0.5 + 0.5, 0.0, 1.0)
			var roll := _rng.randf()
			var in_forest := (f & F_FOREST) != 0
			var on_bank := (f & F_BANK) != 0

			# Камни.
			var rock_chance := ROCK_DENSITY_FOREST if in_forest else 0.0
			if on_bank:
				rock_chance = ROCK_DENSITY_BANK
			elif f & F_LANE_EDGE:
				rock_chance = ROCK_DENSITY_LANE_EDGE
			if roll < rock_chance:
				var size := _rng.randf_range(0.35, 1.0) * (0.6 if on_bank else 1.0)
				rock_t.append(_random_transform(p, size, size * _rng.randf_range(0.5, 0.8)))
				var grey := _rng.randf_range(0.42, 0.58)
				rock_c.append(Color(grey, grey * 0.97, grey * 0.93).lerp(Color(grey * 0.8, grey * 0.8, grey), 1.0 - side))
				continue
			if in_forest or on_bank:
				continue
			roll = _rng.randf()

			# Кусты по опушкам.
			if f & F_FOREST_EDGE and roll < BUSH_DENSITY:
				var size := _rng.randf_range(0.7, 1.25)
				bush_t.append(_random_transform(p, size, size * _rng.randf_range(0.8, 1.1)))
				bush_c.append(_tree_color(p, "Oaks").lightened(_rng.randf_range(0.0, 0.12)))
				continue

			# Цветы — полянками.
			var patch := patches.get_noise_2d(p.x, p.z)
			if patch > 0.2 and roll < FLOWER_DENSITY * (patch - 0.1) * 3.0:
				var size := _rng.randf_range(1.2, 1.8)
				flower_t.append(_random_transform(p, size, size))
				var palette: Array = DAWN_FLOWERS if _rng.randf() < side else DUSK_FLOWERS
				flower_c.append(palette[_rng.randi() % palette.size()])
				continue

			# Трава: гуще вдоль линий, реже в тени леса.
			var density := GRASS_DENSITY_LANE_EDGE if f & F_LANE_EDGE else GRASS_DENSITY
			if f & F_FOREST_EDGE:
				density *= 0.6
			if roll < density:
				var size := _rng.randf_range(1.1, 1.8)
				grass_t.append(_random_transform(p, size, size * _rng.randf_range(0.8, 1.3)))
				var dawn_grass := Color(0.52, 0.72, 0.26).lerp(Color(0.74, 0.76, 0.34), _rng.randf() * 0.5)
				var dusk_grass := Color(0.30, 0.50, 0.40).lerp(Color(0.42, 0.46, 0.60), _rng.randf() * 0.5)
				grass_c.append(dusk_grass.lerp(dawn_grass, side))

	var grass_mesh := ArrayMesh.new()
	_commit(grass_mesh, _make_tuft(), _foliage_material(0.2, 0.0, 0.45, 1.25))
	_add_multimesh("Grass", grass_mesh, grass_t, grass_c, false)

	var bush_mesh := ArrayMesh.new()
	_commit(bush_mesh, _make_bush(), _foliage_material(0.03, 0.3))
	_add_multimesh("Bushes", bush_mesh, bush_t, bush_c, true)

	var flower_material := _foliage_material(0.2, 0.0, 0.5, 1.1)
	flower_material.set_shader_parameter("stem_color", Color(0.30, 0.48, 0.20))
	var flower_mesh := ArrayMesh.new()
	_commit(flower_mesh, _make_flower(), flower_material)
	_add_multimesh("Flowers", flower_mesh, flower_t, flower_c, false)

	var rock_material := _foliage_material(0.0, 100.0, 0.55, 1.05)
	rock_material.set_shader_parameter("moss_amount", 0.75)
	rock_material.set_shader_parameter("roughness_value", 0.95)
	rock_material.set_shader_parameter("backlight", 0.0)
	var rock_mesh := ArrayMesh.new()
	var rock := _Geo.new()
	rock.blob(Vector3(0.0, 0.15, 0.0), 0.5, 0.75, _rng, 0.3, -0.2, 0.6)
	_commit(rock_mesh, rock, rock_material)
	_add_multimesh("Rocks", rock_mesh, rock_t, rock_c, true)


func _random_transform(p: Vector3, width: float, height: float) -> Transform3D:
	var basis := Basis(Vector3.UP, _rng.randf() * TAU).scaled(Vector3(width, height, width))
	return Transform3D(basis, p)


## Пучок травы: 7 травинок, расходящихся от центра.
func _make_tuft() -> _Geo:
	var geo := _Geo.new()
	for i in 7:
		var angle := TAU * i / 7.0 + _rng.randf_range(-0.3, 0.3)
		var out := Vector3(cos(angle), 0.0, sin(angle))
		var base := out * _rng.randf_range(0.0, 0.12)
		var height := _rng.randf_range(0.32, 0.6)
		var lean := out * _rng.randf_range(0.12, 0.28)
		geo.blade(base, base + lean + Vector3.UP * height, 0.05, out)
	return geo


## Цветок: стебель-травинка и головка-комочек.
func _make_flower() -> _Geo:
	var geo := _Geo.new()
	for i in 3:
		var angle := TAU * i / 3.0 + 0.4
		var out := Vector3(cos(angle), 0.0, sin(angle)) * 0.1
		geo.blade(out * 0.3, out + Vector3.UP * 0.3, 0.035, out.normalized(), 0.0)
		geo.blob(out + Vector3.UP * 0.34, 0.1, 0.8, _rng, 0.15, 0.2, 0.4, 1, false)
	return geo


## Куст: несколько комков у земли.
func _make_bush() -> _Geo:
	var geo := _Geo.new()
	geo.blob(Vector3(0.0, 0.35, 0.0), 0.6, 0.75, _rng, 0.15, -0.1, 0.9)
	geo.blob(Vector3(0.45, 0.28, 0.15), 0.42, 0.7, _rng, 0.15, -0.1, 0.9, 1, false)
	geo.blob(Vector3(-0.35, 0.3, -0.25), 0.45, 0.7, _rng, 0.15, -0.1, 0.9, 1, false)
	return geo


# --- Материалы и сборка ------------------------------------------------------------------

func _foliage_material(wind: float, sway_start: float, shade_min := 0.5, shade_max := 1.12) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.shader = FOLIAGE_SHADER
	material.set_shader_parameter("wind_strength", wind)
	material.set_shader_parameter("sway_start", sway_start)
	material.set_shader_parameter("shade_min", shade_min)
	material.set_shader_parameter("shade_max", shade_max)
	return material


func _bark_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	return material


func _commit(mesh: ArrayMesh, geo: _Geo, material: Material) -> void:
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, geo.to_arrays())
	mesh.surface_set_material(mesh.get_surface_count() - 1, material)


func _add_multimesh(node_name: String, mesh: Mesh, transforms: Array[Transform3D], colors: Array[Color],
		shadows: bool) -> void:
	var multimesh := MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.mesh = mesh
	multimesh.instance_count = transforms.size()
	for i in transforms.size():
		multimesh.set_instance_transform(i, transforms[i])
		multimesh.set_instance_color(i, colors[i])
	var instance := MultiMeshInstance3D.new()
	instance.name = node_name
	instance.multimesh = multimesh
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadows \
			else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)


# --- Геометрия ---------------------------------------------------------------------------

## Набор треугольников с плоскими нормалями (гранёный низкополигональный вид).
## UV.x — освещённость (0 — низ/глубина, 1 — верх), UV.y — красится ли цветом экземпляра.
class _Geo:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()

	## Вершины a, b, c — против часовой, если смотреть снаружи (нормаль наружу).
	## В Godot лицевая сторона — по часовой, поэтому записываем в порядке a, c, b.
	func tri(a: Vector3, b: Vector3, c: Vector3, sa: float, sb: float, sc: float, colored := 1.0) -> void:
		var n := (b - a).cross(c - a).normalized()
		vertices.append_array(PackedVector3Array([a, c, b]))
		normals.append_array(PackedVector3Array([n, n, n]))
		uvs.append_array(PackedVector2Array([Vector2(sa, colored), Vector2(sc, colored), Vector2(sb, colored)]))

	## Конус-ярус ели: неровный край, тень снизу, светлая верхушка.
	func cone(base: Vector3, radius: float, height: float, segments: int, rng: RandomNumberGenerator,
			jitter: float, angle_offset: float, shade_low: float, shade_high: float) -> void:
		var ring: Array[Vector3] = []
		for i in segments:
			var angle := angle_offset + TAU * i / segments
			var r := radius * (1.0 + rng.randf_range(-jitter, jitter))
			var droop := rng.randf_range(-0.12, 0.05) * radius
			ring.append(base + Vector3(cos(angle) * r, droop, sin(angle) * r))
		var tip := base + Vector3(rng.randf_range(-0.05, 0.05), height, rng.randf_range(-0.05, 0.05))
		# Под ярусом — тёмная «юбка» к стволу.
		var under := base + Vector3.UP * height * 0.18
		for i in segments:
			var a := ring[i]
			var b := ring[(i + 1) % segments]
			tri(a, tip, b, shade_low, shade_high, shade_low)
			tri(a, b, under, shade_low * 0.6, shade_low * 0.6, 0.0)

	## Цилиндр-ствол (без крышек). lean — смещение верха (ветка).
	func cylinder(base: Vector3, r_bottom: float, r_top: float, height: float, segments: int,
			shade_low: float, shade_high: float, lean := Vector3.ZERO) -> void:
		var top := base + Vector3.UP * height + lean
		for i in segments:
			var a0 := TAU * i / segments
			var a1 := TAU * (i + 1) / segments
			var d0 := Vector3(cos(a0), 0.0, sin(a0))
			var d1 := Vector3(cos(a1), 0.0, sin(a1))
			var p0 := base + d0 * r_bottom
			var p1 := base + d1 * r_bottom
			var q0 := top + d0 * r_top
			var q1 := top + d1 * r_top
			tri(p0, q0, p1, shade_low, shade_high, shade_low)
			tri(p1, q0, q1, shade_low, shade_high, shade_high)

	## Неровный комок (икосфера, 80 граней). squash — сплющивание по высоте.
	## Освещённость — по высоте вершины: от y_dark (0) до y_light (1).
	## detailed = false — 20 граней вместо 80 (для мелких комков).
	func blob(center: Vector3, radius: float, squash: float, rng: RandomNumberGenerator, jitter: float,
			y_dark: float, y_light: float, colored := 1, detailed := true) -> void:
		var sphere := _icosphere(detailed)
		var points: Array = sphere[0]
		var faces: PackedInt32Array = sphere[1]
		var moved := PackedVector3Array()
		for v in points:
			var r := radius * (1.0 + rng.randf_range(-jitter, jitter))
			moved.append(center + Vector3(v.x * r, v.y * r * squash, v.z * r))
		for i in range(0, faces.size(), 3):
			var a := moved[faces[i]]
			var b := moved[faces[i + 1]]
			var c := moved[faces[i + 2]]
			tri(a, b, c, _shade(a.y, y_dark, y_light), _shade(b.y, y_dark, y_light),
					_shade(c.y, y_dark, y_light), float(colored))

	## Травинка: треугольник от основания к кончику, развёрнутый поперёк направления out.
	func blade(base: Vector3, tip: Vector3, width: float, out: Vector3, colored := 1.0) -> void:
		var side := out.cross(Vector3.UP).normalized() * width
		tri(base - side, tip, base + side, 0.0, 1.0, 0.0, colored)

	static func _shade(y: float, y_dark: float, y_light: float) -> float:
		return clampf(inverse_lerp(y_dark, y_light, y), 0.0, 1.0)

	func to_arrays() -> Array:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = vertices
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		return arrays

	## Икосаэдр, разбитый один раз: [вершины на единичной сфере, индексы граней].
	static func _icosphere(subdivide := true) -> Array:
		var t := (1.0 + sqrt(5.0)) / 2.0
		var points: Array = [
			Vector3(-1, t, 0), Vector3(1, t, 0), Vector3(-1, -t, 0), Vector3(1, -t, 0),
			Vector3(0, -1, t), Vector3(0, 1, t), Vector3(0, -1, -t), Vector3(0, 1, -t),
			Vector3(t, 0, -1), Vector3(t, 0, 1), Vector3(-t, 0, -1), Vector3(-t, 0, 1)]
		for i in points.size():
			points[i] = (points[i] as Vector3).normalized()
		var faces := PackedInt32Array([0, 11, 5, 0, 5, 1, 0, 1, 7, 0, 7, 10, 0, 10, 11, 1, 5, 9, 5, 11, 4,
			11, 10, 2, 10, 7, 6, 7, 1, 8, 3, 9, 4, 3, 4, 2, 3, 2, 6, 3, 6, 8, 3, 8, 9, 4, 9, 5,
			2, 4, 11, 6, 2, 10, 8, 6, 7, 9, 8, 1])
		if not subdivide:
			return [points, faces]
		var cache := {}
		var result := PackedInt32Array()
		for i in range(0, faces.size(), 3):
			var a := faces[i]
			var b := faces[i + 1]
			var c := faces[i + 2]
			var ab := _midpoint(points, cache, a, b)
			var bc := _midpoint(points, cache, b, c)
			var ca := _midpoint(points, cache, c, a)
			result.append_array(PackedInt32Array([a, ab, ca, b, bc, ab, c, ca, bc, ab, bc, ca]))
		return [points, result]

	static func _midpoint(points: Array, cache: Dictionary, a: int, b: int) -> int:
		var key := mini(a, b) * 1000 + maxi(a, b)
		if cache.has(key):
			return cache[key]
		points.append(((points[a] as Vector3) + (points[b] as Vector3)) * 0.5)
		points[points.size() - 1] = (points[points.size() - 1] as Vector3).normalized()
		cache[key] = points.size() - 1
		return points.size() - 1
