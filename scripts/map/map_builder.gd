class_name MapBuilder
extends Node3D
## Строит 3D-карту по данным MapLayout: землю, линии, реку, базы, лес —
## и запекает навигационную сетку, по которой ходят юниты.
##
## Использование:
##   var map := MapBuilder.new()
##   add_child(map)
##   map.navigation_baked.connect(_on_map_ready)
##   map.build()
##
## Навигационный регион добавляется в сцену только после запекания:
## до этого юниты ходят напрямую (см. Actor._has_navigation).

signal navigation_baked

## Детерминированная генерация: одинаковый лес при каждом запуске
## (важно и для будущей сетевой игры).
@export var tree_seed := 1337

const TREE_SPACING := 2.8
const TREE_JITTER := 0.9
## Радиус «ствола» как препятствия для навигации.
const TREE_OBSTACLE_RADIUS := 0.7
## Доля шума, ниже которой в лесу появляются маленькие прогалины.
const CLEARING_THRESHOLD := -0.35

## Размеры зданий как препятствий (визуальные модели зданий должны им соответствовать).
const TOWER_FOOTPRINT := 1.3
const CORE_FOOTPRINT := 3.2
const FOUNTAIN_FOOTPRINT := 1.8

## Параметры навигации (cell_size должен совпадать с ячейкой карты навигации = 0.25).
const NAV_CELL_SIZE := 0.25
const NAV_AGENT_RADIUS := 0.5

## Уровень воды: над дном реки (MapLayout.RIVER_BED) — юниты бредут по колено.
const Y_RIVER := MapLayout.RIVER_BED + 0.35

const GROUND_SHADER := preload("res://shaders/ground.gdshader")
const WATER_SHADER := preload("res://shaders/water.gdshader")
## Должны совпадать с MAX_LANES / MAX_PATHS в ground.gdshader.
const MAX_LANE_SEGMENTS := 24
const MAX_PATH_SEGMENTS := 40


var navigation_region: NavigationRegion3D = null
var tree_positions: Array[Vector3] = []
var is_navigation_ready := false

var _rng := RandomNumberGenerator.new()
var vegetation: Vegetation = null
var _tree_scales: Array[float] = []


## bake_navigation = false — только визуал и деревья, без навмеша (для tools/map/bake_map.gd).
func build(bake_navigation := true) -> void:
	_rng.seed = tree_seed
	Terrain.build()
	_build_ground()
	_build_river()
	_place_trees()
	_build_tree_visuals()
	if bake_navigation:
		_bake_navigation()


# --- Земля и река ----------------------------------------------------------------

## Вся земля — одна плоскость с шейдером ground.gdshader: трава, тропы, линии,
## берега и каменные базы рисуются по отрезкам и кругам из MapLayout.
func _build_ground() -> void:
	var material := ShaderMaterial.new()
	material.shader = GROUND_SHADER

	var lanes := PackedVector4Array()
	for lane in [MapLayout.Lane.TOP, MapLayout.Lane.MID, MapLayout.Lane.BOT]:
		lanes.append_array(_segments(MapLayout.get_lane_points(lane)))
	var paths := PackedVector4Array()
	for path in MapLayout.get_jungle_paths():
		paths.append_array(_segments(path))
	assert(lanes.size() <= MAX_LANE_SEGMENTS and paths.size() <= MAX_PATH_SEGMENTS,
			"Увеличь MAX_LANES / MAX_PATHS в ground.gdshader")

	var circles := PackedVector4Array()
	var base_paths := PackedVector4Array()
	for team in [Unit.Team.DAWN, Unit.Team.DUSK]:
		var core := MapLayout.get_core_position(team)
		var fountain := MapLayout.get_fountain_position(team)
		var team_value := 0.0 if team == Unit.Team.DAWN else 1.0
		circles.append(Vector4(core.x, core.z, MapLayout.BASE_RADIUS, team_value))
		circles.append(Vector4(fountain.x, fountain.z, MapLayout.FOUNTAIN_CLEAR_RADIUS, team_value))
		base_paths.append(Vector4(fountain.x, fountain.z, core.x, core.z))

	material.set_shader_parameter("lane_segments", lanes)
	material.set_shader_parameter("lane_count", lanes.size())
	material.set_shader_parameter("path_segments", paths)
	material.set_shader_parameter("path_count", paths.size())
	material.set_shader_parameter("river_segment", _river_segment())
	material.set_shader_parameter("base_circles", circles)
	material.set_shader_parameter("base_paths", base_paths)
	material.set_shader_parameter("lane_width", MapLayout.LANE_WIDTH)
	material.set_shader_parameter("path_width", MapLayout.JUNGLE_PATH_WIDTH)
	material.set_shader_parameter("river_width", MapLayout.RIVER_WIDTH)
	material.set_shader_parameter("map_half", MapLayout.MAP_HALF)
	material.set_shader_parameter("border_width", MapLayout.BORDER_WIDTH)

	var ground := _add_flat_mesh("Ground", Terrain.build_mesh(), material, Transform3D.IDENTITY)
	# Обрывы плато и берегов отбрасывают тень.
	ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


## Вода — одна полоса вдоль русла с шейдером water.gdshader (кромку он вырезает сам).
func _build_river() -> void:
	var points := MapLayout.get_river_points()
	assert(points.size() == 2, "water.gdshader рассчитан на прямое русло из одного отрезка")
	var material := ShaderMaterial.new()
	material.shader = WATER_SHADER
	material.set_shader_parameter("river_segment", _river_segment())
	material.set_shader_parameter("river_width", MapLayout.RIVER_WIDTH)
	_add_strip("River", points[0], points[1], MapLayout.RIVER_WIDTH + 1.0, Y_RIVER, Color.WHITE, material)


func _river_segment() -> Vector4:
	var points := MapLayout.get_river_points()
	return Vector4(points[0].x, points[0].z, points[1].x, points[1].z)


## Ломаная → отрезки (ax, az, bx, bz) для шейдера.
func _segments(points: Array) -> PackedVector4Array:
	var result := PackedVector4Array()
	for i in points.size() - 1:
		result.append(Vector4(points[i].x, points[i].z, points[i + 1].x, points[i + 1].z))
	return result


# --- Лес -------------------------------------------------------------------------

## Раскидывает деревья по сетке с дрожанием. Генерирует только половину Зари
## и зеркалит её на сторону Мглы, чтобы карта была честной.
func _place_trees() -> void:
	var noise := FastNoiseLite.new()
	noise.seed = tree_seed + 1
	noise.frequency = 0.08

	tree_positions.clear()
	_tree_scales.clear()
	var half := MapLayout.MAP_HALF
	var steps := int(half * 2.0 / TREE_SPACING)
	for ix in steps + 1:
		for iz in steps + 1:
			var p := Vector3(
				-half + ix * TREE_SPACING + _rng.randf_range(-TREE_JITTER, TREE_JITTER),
				0.0,
				-half + iz * TREE_SPACING + _rng.randf_range(-TREE_JITTER, TREE_JITTER))
			# Половина Зари — ниже диагонали z = x.
			if p.z <= p.x:
				continue
			if not MapLayout.is_tree_allowed(p, 1.0):
				continue
			if not MapLayout.is_border(p) and noise.get_noise_2d(p.x, p.z) < CLEARING_THRESHOLD:
				continue
			var tree_scale := _rng.randf_range(0.85, 1.3)
			tree_positions.append(p)
			_tree_scales.append(tree_scale)
			tree_positions.append(MapLayout.mirror(p))
			_tree_scales.append(tree_scale)


## Деревья, кусты, трава, цветы и камни — см. Vegetation.
func _build_tree_visuals() -> void:
	vegetation = Vegetation.new()
	vegetation.name = "Vegetation"
	add_child(vegetation)
	vegetation.build(tree_positions, _tree_scales, tree_seed)


# --- Навигация ---------------------------------------------------------------------

func _bake_navigation() -> void:
	WalkGrid.clear()
	var navmesh := new_navmesh()
	NavigationServer3D.bake_from_source_geometry_data_async(navmesh, navigation_source(tree_positions),
		func() -> void: _on_navigation_baked.call_deferred(navmesh))


## Пустой навмеш с параметрами карты (запекать — через navigation_source).
static func new_navmesh() -> NavigationMesh:
	var navmesh := NavigationMesh.new()
	navmesh.cell_size = NAV_CELL_SIZE
	navmesh.cell_height = 0.25
	navmesh.agent_radius = NAV_AGENT_RADIUS
	navmesh.agent_height = 1.5
	navmesh.agent_max_climb = 0.25
	navmesh.agent_max_slope = 30.0
	return navmesh


## Что запекать: рельеф, деревья (кроме стены по краю) и здания как препятствия.
## Рельеф (Terrain) должен быть уже построен.
static func navigation_source(trees: Array[Vector3]) -> NavigationMeshSourceGeometryData3D:
	var source := NavigationMeshSourceGeometryData3D.new()
	# Проходимая земля — рельеф внутри стены деревьев по краю. Обрывы круче agent_max_slope,
	# навмеш их не берёт: между ярусами ходят только по пандусам.
	source.add_faces(Terrain.navigation_faces(MapLayout.MAP_HALF - MapLayout.BORDER_WIDTH),
		Transform3D.IDENTITY)

	for p in trees:
		if not MapLayout.is_border(p):
			source.add_projected_obstruction(_circle(p, TREE_OBSTACLE_RADIUS), -3.0, 9.0, false)

	for team in [Unit.Team.DAWN, Unit.Team.DUSK]:
		for tower in MapLayout.get_towers(team):
			source.add_projected_obstruction(_circle(tower.position, TOWER_FOOTPRINT), -3.0, 9.0, false)
		source.add_projected_obstruction(_circle(MapLayout.get_core_position(team), CORE_FOOTPRINT), -3.0, 9.0, false)
		source.add_projected_obstruction(_circle(MapLayout.get_fountain_position(team), FOUNTAIN_FOOTPRINT), -3.0, 9.0, false)
	return source


func _exit_tree() -> void:
	Terrain.clear()


func _on_navigation_baked(navmesh: NavigationMesh) -> void:
	var map := get_world_3d().navigation_map
	WalkGrid.build(navmesh)
	navigation_region = NavigationRegion3D.new()
	navigation_region.name = "Navigation"
	navigation_region.navigation_mesh = navmesh
	add_child(navigation_region)
	# Регион и карта навигации собираются асинхронно (в фоновых потоках) —
	# ждём, пока заведомо проходимая точка (центр мида) начнёт находиться на карте,
	# иначе запросы пути вернут пустоту.
	var probe := Terrain.on_ground(Vector3(1.0, 0.0, -1.0))
	for i in 600:
		await get_tree().physics_frame
		# Сравниваем по плоскости: поверхность сетки чуть приподнята над землёй.
		if NavigationServer3D.map_get_iteration_id(map) > 0 \
				and MapLayout.flat_distance(NavigationServer3D.map_get_closest_point(map, probe), probe) < 0.5:
			break
	is_navigation_ready = true
	navigation_baked.emit()


## Восьмиугольник вокруг точки — контур препятствия.
static func _circle(center: Vector3, radius: float, segments := 8) -> PackedVector3Array:
	var points := PackedVector3Array()
	for i in segments:
		var angle := TAU * i / segments
		points.append(center + Vector3(cos(angle), 0.0, sin(angle)) * radius)
	return points


# --- Вспомогательное ---------------------------------------------------------------

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.95
	return material


func _add_flat_mesh(node_name: String, mesh: Mesh, material: Material, xform: Transform3D) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = material
	instance.transform = xform
	instance.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(instance)
	return instance


## Прямоугольная полоса от a до b (дорожка, река).
func _add_strip(node_name: String, a: Vector3, b: Vector3, width: float, y: float,
		color: Color, material: Material = null) -> void:
	var flat_a := Vector3(a.x, y, a.z)
	var flat_b := Vector3(b.x, y, b.z)
	var length := flat_a.distance_to(flat_b)
	if length < 0.01:
		return
	var mesh := PlaneMesh.new()
	mesh.size = Vector2(width, length)
	var basis := Basis.looking_at(flat_b - flat_a, Vector3.UP)
	_add_flat_mesh(node_name, mesh, material if material else _material(color),
		Transform3D(basis, (flat_a + flat_b) * 0.5))
