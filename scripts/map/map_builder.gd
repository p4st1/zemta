class_name MapBuilder
extends Node3D
## 3D-карта: земля, линии, река, базы, лес и навигационная сетка, по которой ходят юниты.
##
## Если есть запечённая сцена scenes/map/map.tscn (tools/map/bake_map.gd), карта грузится
## из неё: деревья — её узлы Trees/Dawn и Trees/Dusk, навмеш — её узел Navigation.
## Нет сцены — карта строится кодом по данным MapLayout (generate) и навмеш печётся на лету.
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

## Запечённая карта (см. tools/map/bake_map.gd).
const BAKED_SCENE := "res://scenes/map/map.tscn"

const GROUND_SHADER := preload("res://shaders/ground.gdshader")
const WATER_SHADER := preload("res://shaders/water.gdshader")
## Текстуры земли: параметр шейдера ground.gdshader → файл.
const GROUND_TEXTURES := {
	"grass_texture": preload("res://assets/environment/ground/grass_albedo.png"),
	"dusk_grass_texture": preload("res://assets/environment/ground/grass_dusk_albedo.png"),
	"dirt_texture": preload("res://assets/environment/ground/dirt_albedo.png"),
	"dawn_stone_texture": preload("res://assets/environment/ground/stone_dawn_albedo.png"),
	"dusk_stone_texture": preload("res://assets/environment/ground/stone_dusk_albedo.png"),
	"cliff_texture": preload("res://assets/environment/ground/cliff_albedo.png"),
}
## Должны совпадать с MAX_LANES / MAX_PATHS в ground.gdshader.
const MAX_LANE_SEGMENTS := 24
const MAX_PATH_SEGMENTS := 40


var navigation_region: NavigationRegion3D = null
var tree_positions: Array[Vector3] = []
var is_navigation_ready := false

var _rng := RandomNumberGenerator.new()
var vegetation: Vegetation = null
var _tree_scales: Array[float] = []


func build() -> void:
	Terrain.build()
	if ResourceLoader.exists(BAKED_SCENE):
		_load_baked()
	else:
		generate()
		_bake_navigation()


## Строит карту кодом, без навмеша. Так её и запекает tools/map/bake_map.gd.
func generate() -> void:
	_rng.seed = tree_seed
	Terrain.build()
	_build_ground()
	_build_river()
	_place_trees()
	_build_tree_visuals()


# --- Запечённая карта ------------------------------------------------------------

## Узлы сцены становятся детьми MapBuilder. Деревья опускаются на землю (в редакторе
## их можно двигать, не думая о высоте) и собираются в MultiMesh — см. _batch_trees.
func _load_baked() -> void:
	var baked: Node3D = (load(BAKED_SCENE) as PackedScene).instantiate()
	# Окружение на карте — для вида в редакторе; в игре его ведёт WorldLighting
	# (тот же environment.tres плюс смена настроения и ночи).
	var preview := baked.get_node_or_null("Environment")
	if preview != null:
		baked.remove_child(preview)
		preview.free()
	for node in baked.find_children("*", "", true, false):
		if node.owner == baked:
			node.owner = null
	for child in baked.get_children():
		baked.remove_child(child)
		add_child(child)
	baked.free()

	tree_positions.clear()
	for side: Node3D in get_node("Trees").get_children():
		for tree: Node3D in side.get_children():
			var p := side.transform * tree.position
			tree.position.y += Terrain.height_at(p) - p.y
			tree_positions.append(Vector3(p.x, 0.0, p.z))
	_batch_trees(get_node("Trees"))

	var region := get_node("Navigation") as NavigationRegion3D
	navigation_region = region
	_on_navigation_ready.call_deferred(region.navigation_mesh)


## ~1600 деревьев отдельными узлами — тысячи вызовов отрисовки. Поэтому одинаковые меши
## всех деревьев одной сцены рисуем MultiMesh'ами, а сами узлы деревьев убираем.
## MultiMesh — по одному на клетку карты TREE_BATCH_CELL: один на всю карту отсекать
## по кадру нечем, и видеокарта считала бы каждое дерево (и в тенях тоже).
## Дерево, в сцене которого есть что-то кроме мешей (анимация, частицы…), остаётся как есть.
const TREE_BATCH_CELL := 24.0

func _batch_trees(trees_root: Node3D) -> void:
	# ключ (сцена + путь меша внутри неё + клетка) → {mesh, material, shadow, transforms}
	var batches := {}
	var meshes := {}  # сцена + путь меша → меш (один на все клетки)
	for side: Node3D in trees_root.get_children():
		for tree: Node3D in side.get_children():
			var parts: Array[MeshInstance3D] = []
			if not _static_meshes(tree, parts):
				continue
			for part in parts:
				var mesh_key := tree.scene_file_path + ":" + str(tree.get_path_to(part))
				if not meshes.has(mesh_key):
					meshes[mesh_key] = _with_overrides(part)
				var xform := side.transform * tree.transform * _relative_transform(tree, part)
				var cell := Vector2i(floori(xform.origin.x / TREE_BATCH_CELL), floori(xform.origin.z / TREE_BATCH_CELL))
				var key := mesh_key + "@" + str(cell)
				if not batches.has(key):
					batches[key] = {mesh = meshes[mesh_key], material = part.material_override,
						shadow = part.cast_shadow, transforms = []}
				batches[key].transforms.append(xform)
			side.remove_child(tree)
			tree.free()

	for key in batches:
		var batch: Dictionary = batches[key]
		var multimesh := MultiMesh.new()
		multimesh.transform_format = MultiMesh.TRANSFORM_3D
		multimesh.mesh = batch.mesh
		multimesh.instance_count = batch.transforms.size()
		for i in batch.transforms.size():
			multimesh.set_instance_transform(i, batch.transforms[i])
		var instance := MultiMeshInstance3D.new()
		instance.name = "Batch"
		instance.multimesh = multimesh
		instance.material_override = batch.material
		instance.cast_shadow = batch.shadow
		trees_root.add_child(instance, true)


## Все меши внутри дерева (в parts). false — если в дереве есть что-то кроме Node3D и мешей.
static func _static_meshes(node: Node, parts: Array[MeshInstance3D]) -> bool:
	for child in node.get_children():
		if child.get_class() == "MeshInstance3D":
			var part := child as MeshInstance3D
			if part.skin != null:
				return false  # скиннинг — MultiMesh его не умеет
			if part.mesh != null:
				parts.append(part)
		elif child.get_class() != "Node3D":
			return false
		if not _static_meshes(child, parts):
			return false
	return true


## Положение part относительно корня дерева tree.
static func _relative_transform(tree: Node3D, part: Node3D) -> Transform3D:
	var result := Transform3D.IDENTITY
	var node: Node = part
	while node != tree:
		result = (node as Node3D).transform * result
		node = node.get_parent()
	return result


## MultiMesh не знает материалов «на поверхность» — переносим их в копию меша.
static func _with_overrides(part: MeshInstance3D) -> Mesh:
	var mesh := part.mesh
	for surface in mesh.get_surface_count():
		var material := part.get_surface_override_material(surface)
		if material == null:
			continue
		if mesh == part.mesh:
			mesh = mesh.duplicate()
		mesh.surface_set_material(surface, material)
	return mesh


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
	for parameter: String in GROUND_TEXTURES:
		material.set_shader_parameter(parameter, GROUND_TEXTURES[parameter])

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
	navigation_region = NavigationRegion3D.new()
	navigation_region.name = "Navigation"
	navigation_region.navigation_mesh = navmesh
	add_child(navigation_region)
	_on_navigation_ready(navmesh)


## Регион с навмешем уже в сцене: строим WalkGrid и ждём, пока карта навигации его примет.
func _on_navigation_ready(navmesh: NavigationMesh) -> void:
	var map := get_world_3d().navigation_map
	WalkGrid.build(navmesh)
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
