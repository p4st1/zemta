extends SceneTree
## Перезапекает навмеш запечённой карты после правок в редакторе: деревья двигали,
## удаляли или добавляли — проходы между ними должны совпасть с тем, что видно.
##
##   Godot --headless --path . --script res://tools/map/rebake_navmesh.gd
##
## Сначала сохрани сцену в редакторе: читается файл scenes/map/map.tscn, а не открытая вкладка.
## Деревья — все узлы в Trees/Dawn и Trees/Dusk (кроме стены по краю карты, как и раньше).
## Перезаписывается только файл навмеша (scenes/map/navmesh.res); сама сцена не меняется.


func _initialize() -> void:
	var started := Time.get_ticks_msec()
	if not ResourceLoader.exists(MapBuilder.BAKED_SCENE):
		_fail("Нет %s — сначала запеки карту: tools/map/bake_map.gd" % MapBuilder.BAKED_SCENE)
		return
	var map: Node3D = (load(MapBuilder.BAKED_SCENE) as PackedScene).instantiate()
	var region := map.get_node_or_null("Navigation") as NavigationRegion3D
	if region == null or region.navigation_mesh == null:
		map.free()
		_fail("В карте нет узла Navigation с навмешем")
		return
	var path := region.navigation_mesh.resource_path
	if not path.begins_with("res://") or "::" in path:
		map.free()
		_fail("Навмеш встроен в сцену, а должен лежать отдельным файлом (%s)" % path)
		return

	var trees := tree_positions(map)
	map.free()

	Terrain.build()
	var navmesh := MapBuilder.new_navmesh()
	NavigationServer3D.bake_from_source_geometry_data(navmesh, MapBuilder.navigation_source(trees))
	Terrain.clear()
	if navmesh.get_polygon_count() == 0:
		_fail("Навмеш получился пустым — файл не тронут")
		return

	var error := ResourceSaver.save(navmesh, path)
	if error != OK:
		_fail("Не удалось сохранить %s: %s" % [path, error_string(error)])
		return
	print("Навмеш перезапечён в %s за %.1f с: деревьев %d, полигонов %d" % [path,
		(Time.get_ticks_msec() - started) / 1000.0, trees.size(), navmesh.get_polygon_count()])
	quit()


## Позиции деревьев карты на плоскости (y = 0) — так же их видит MapBuilder._load_baked.
static func tree_positions(map: Node3D) -> Array[Vector3]:
	var result: Array[Vector3] = []
	var trees := map.get_node("Trees")
	for side: Node3D in trees.get_children():
		for tree: Node3D in side.get_children():
			var p := side.transform * tree.position
			result.append(Vector3(p.x, 0.0, p.z))
	return result


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
