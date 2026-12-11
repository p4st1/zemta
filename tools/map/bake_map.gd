extends SceneTree
## Запекает процедурную карту (MapBuilder) один раз в сцену, которую потом правят
## руками в редакторе и где заглушки меняют на свои модели.
##
##   Godot --path . --script res://tools/map/bake_map.gd            — запечь
##   Godot --path . --script res://tools/map/bake_map.gd -- --force — перезаписать
##
## Без --headless (на секунду откроется окно): данные MultiMesh хранит рендерер,
## а в --headless он пустой — трава и деревья потерялись бы.
##
## Что получается в scenes/map/:
##   map.tscn          — карта:
##     Ground          — земля (меш ground_mesh.res + шейдер ground.gdshader)
##     River           — вода
##     Trees/Dawn      — деревья Зари, каждое — экземпляр сцены из trees/
##     Trees/Dusk      — деревья Мглы
##     Decor/…         — трава, кусты, цветы, камни (MultiMesh в decor/*.res, руками не правятся)
##     Navigation      — навмеш navmesh.res
##     Environment     — окружение environment.tres (небо, тонмаппинг, SSAO, свечение,
##                       дымка): в редакторе карта выглядит как в игре днём
##   trees/<сторона>_<вид>.tscn — заглушки деревьев (dawn_pine, dusk_oak, …).
##     Поменять модель в такой сцене = поменять все деревья этого вида на стороне.
##
## Сцены деревьев, которые уже есть, НЕ перезаписываются даже с --force: в них могут
## лежать свои модели. Чтобы пересоздать заглушку — удали её файл.
## map.tscn без --force не перезаписывается: в нём могут быть ручные правки.
## После правок деревьев в редакторе — перезапечь навмеш: tools/map/rebake_navmesh.gd.

const OUT_DIR := "res://scenes/map"
const MAP_SCENE := OUT_DIR + "/map.tscn"
const TREES_DIR := OUT_DIR + "/trees"
const DECOR_DIR := OUT_DIR + "/decor"
const GROUND_MESH := OUT_DIR + "/ground_mesh.res"
const NAVMESH := OUT_DIR + "/navmesh.res"

## Слой деревьев в Vegetation → вид дерева в именах файлов и узлов.
const TREE_KINDS := {"Pines": "pine", "Oaks": "oak", "Poplars": "poplar"}
## Слои подлеска в Vegetation.
const DECOR_LAYERS := ["Grass", "Bushes", "Flowers", "Rocks"]
## Точка глубоко на стороне: оттуда берётся цвет кроны заглушки.
const SIDE_SAMPLE := {"dawn": Vector3(-40.0, 0.0, 40.0), "dusk": Vector3(40.0, 0.0, -40.0)}


func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Запускай без --headless: в нём MultiMesh не хранит данных")
		quit(1)
		return
	var force := "--force" in OS.get_cmdline_user_args()
	if ResourceLoader.exists(MAP_SCENE) and not force:
		push_error("%s уже есть (в нём могут быть ручные правки). Перезаписать: -- --force" % MAP_SCENE)
		quit(1)
		return
	for dir in [OUT_DIR, TREES_DIR, DECOR_DIR]:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))

	var started := Time.get_ticks_msec()
	var builder := MapBuilder.new()
	builder.generate()

	var map := Node3D.new()
	map.name = "Map"
	_take(builder, "Ground", map)
	_save_external(map.get_node("Ground").mesh, GROUND_MESH)
	_take(builder, "River", map)

	var counts := _bake_trees(builder.vegetation, map)
	_bake_decor(builder.vegetation, map)
	_bake_navigation(builder.tree_positions, map)
	var environment := WorldEnvironment.new()
	environment.name = "Environment"
	environment.environment = WorldLighting.ENVIRONMENT
	map.add_child(environment)

	_set_owner(map, map)
	var scene := PackedScene.new()
	var error := scene.pack(map)
	if error == OK:
		error = ResourceSaver.save(scene, MAP_SCENE)
	if error != OK:
		push_error("Не удалось сохранить %s: %s" % [MAP_SCENE, error_string(error)])
		quit(1)
		return

	print("Карта запечена в %s за %.1f с: деревьев Зари %d, Мглы %d" % [MAP_SCENE,
		(Time.get_ticks_msec() - started) / 1000.0, counts["dawn"], counts["dusk"]])
	map.free()
	builder.free()
	Terrain.clear()
	quit()


# --- Деревья ---------------------------------------------------------------------------

## Каждое дерево из MultiMesh-слоёв Vegetation → экземпляр сцены своей стороны и вида.
## Возвращает {"dawn": число, "dusk": число}.
func _bake_trees(vegetation: Vegetation, map: Node3D) -> Dictionary:
	var trees := _add_node(map, "Trees")
	var sides := {"dawn": _add_node(trees, "Dawn"), "dusk": _add_node(trees, "Dusk")}
	var counts := {"dawn": 0, "dusk": 0}
	for layer_name in TREE_KINDS:
		var kind: String = TREE_KINDS[layer_name]
		var multimesh := (vegetation.get_node(layer_name) as MultiMeshInstance3D).multimesh
		var scenes := {}
		for side in sides:
			scenes[side] = _tree_scene(side, kind, layer_name, multimesh.mesh)
		for i in multimesh.instance_count:
			var xform := multimesh.get_instance_transform(i)
			var side := _side_of(xform.origin)
			var tree: Node3D = scenes[side].instantiate(PackedScene.GEN_EDIT_STATE_INSTANCE)
			counts[side] += 1
			tree.name = "%s_%04d" % [kind.capitalize(), counts[side]]
			tree.transform = xform
			sides[side].add_child(tree)
	return counts


## Половина Зари — выше диагонали z = x (см. MapBuilder._place_trees).
static func _side_of(p: Vector3) -> String:
	return "dawn" if p.z > p.x else "dusk"


## Сцена-заглушка trees/<side>_<kind>.tscn. Если файл уже есть — берём его как есть.
func _tree_scene(side: String, kind: String, layer_name: String, mesh: ArrayMesh) -> PackedScene:
	var path := "%s/%s_%s.tscn" % [TREES_DIR, side, kind]
	if ResourceLoader.exists(path):
		return load(path)

	var root := Node3D.new()
	root.name = (side + "_" + kind).to_pascal_case()
	var model := MeshInstance3D.new()
	model.name = "Model"
	model.mesh = _tinted(mesh, Vegetation._tree_color(SIDE_SAMPLE[side], layer_name))
	root.add_child(model)
	model.owner = root
	var scene := PackedScene.new()
	scene.pack(root)
	root.free()
	var error := ResourceSaver.save(scene, path)
	assert(error == OK, "Не удалось сохранить %s" % path)
	print("  заглушка: ", path)
	return load(path)


## Копия меша дерева, где крона окрашена цветом вершин: в MultiMesh цвет давал экземпляр,
## у отдельного дерева его нет (шейдер листвы берёт COLOR).
static func _tinted(mesh: ArrayMesh, color: Color) -> ArrayMesh:
	var result := ArrayMesh.new()
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var material := mesh.surface_get_material(surface)
		if material is ShaderMaterial:
			var colors := PackedColorArray()
			colors.resize((arrays[Mesh.ARRAY_VERTEX] as PackedVector3Array).size())
			colors.fill(color)
			arrays[Mesh.ARRAY_COLOR] = colors
		result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		result.surface_set_material(surface, material)
	return result


# --- Подлесок ---------------------------------------------------------------------------

## Трава, кусты, цветы, камни остаются MultiMesh (их десятки тысяч), данные — в decor/*.res.
func _bake_decor(vegetation: Vegetation, map: Node3D) -> void:
	var decor := _add_node(map, "Decor")
	for layer_name in DECOR_LAYERS:
		var layer := _take(vegetation, layer_name, decor) as MultiMeshInstance3D
		_save_external(layer.multimesh, "%s/%s.res" % [DECOR_DIR, layer_name.to_snake_case()])


# --- Навигация --------------------------------------------------------------------------

func _bake_navigation(trees: Array[Vector3], map: Node3D) -> void:
	var navmesh := MapBuilder.new_navmesh()
	NavigationServer3D.bake_from_source_geometry_data(navmesh, MapBuilder.navigation_source(trees))
	assert(navmesh.get_polygon_count() > 0, "Навмеш пустой")
	_save_external(navmesh, NAVMESH)
	var region := NavigationRegion3D.new()
	region.name = "Navigation"
	region.navigation_mesh = navmesh
	map.add_child(region)
	print("  навмеш: %d полигонов" % navmesh.get_polygon_count())


# --- Вспомогательное --------------------------------------------------------------------

## Переносит дочерний узел from/<node_name> в to.
func _take(from: Node, node_name: String, to: Node) -> Node:
	var node := from.get_node(node_name)
	from.remove_child(node)
	to.add_child(node)
	return node


func _add_node(parent: Node, node_name: String) -> Node3D:
	var node := Node3D.new()
	node.name = node_name
	parent.add_child(node)
	return node


## Сохраняет ресурс отдельным файлом, чтобы сцена ссылалась на него, а не встраивала.
func _save_external(resource: Resource, path: String) -> void:
	var error := ResourceSaver.save(resource, path)
	assert(error == OK, "Не удалось сохранить %s" % path)
	resource.take_over_path(path)


## Владелец — корень карты. Внутрь экземпляров сцен не заходим: их узлы принадлежат им.
func _set_owner(node: Node, owner: Node) -> void:
	for child in node.get_children():
		child.owner = owner
		if child.scene_file_path.is_empty():
			_set_owner(child, owner)
