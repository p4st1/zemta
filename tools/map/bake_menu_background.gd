extends SceneTree
## Собирает фон главного меню: кусок карты у трона Зари — земля, деревья, трон,
## стражи трона, башни и фонтан — в сцену, которую потом правят руками в редакторе.
##
##   Godot --path . --script res://tools/map/bake_menu_background.gd            — собрать
##   Godot --path . --script res://tools/map/bake_menu_background.gd -- --force — перезаписать
##
## Без --headless (на секунду откроется окно): данные мешей хранит рендерер,
## в --headless они пустые — здания сохранились бы без геометрии.
##
## Что получается в scenes/menu_background.tscn:
##   MenuBackground        — начало координат = точка, где стоит герой на подиуме;
##                           камера меню смотрит вдоль +Z (за героем — база).
##     Camera              — кадр главной (камеру меню ставят по ней); в редакторе —
##                           «Preview», чтобы увидеть, как фон ляжет за героем.
##     HeroSpot            — где стоит герой (подиум). Двигать не нужно: двигай World.
##     WorldEnvironment, Sun, Fill — небо и свет Зари (как в матче днём).
##     Motes               — пыльца в воздухе.
##     World               — кусок карты, повёрнутый и сдвинутый под кадр:
##       Ground, River     — земля и вода всей карты (меши общие с картой)
##       Decor/…           — трава, кусты, цветы, камни (MultiMesh карты)
##       Trees/…           — деревья вокруг базы, каждое — экземпляр сцены из trees/
##       Buildings/…       — трон, башни, фонтан: только внешний вид, без логики
##
## Файл без --force не перезаписывается: в нём могут быть ручные правки.

const OUT_SCENE := "res://scenes/menu_background.tscn"
## Где стоит герой: перед троном, на HERO_DISTANCE_FROM_CORE от него. Направление —
## от мида на HERO_ANGLE градусов к нижней линии: на самом миду кадр загораживает башня T3.
const HERO_DISTANCE_FROM_CORE := 20.5
const HERO_ANGLE := 15.0
## Поворот взгляда камеры от трона (градусы): трон не за спиной героя, а правее его.
const VIEW_YAW := 11.0
## Деревья и здания — в этом радиусе от героя (что дальше, в кадр не попадает).
const KEEP_RADIUS := 60.0
## Деревья ближе этого к герою убираются: не заслоняли бы подиум.
const CLEAR_RADIUS := 5.0
## Деревья дальше этого позади героя (за камерой) не нужны.
const KEEP_BEHIND := 9.0
## Кадр главной: как в меню (MainMenu.CAMERA_HOME / CAMERA_HOME_FOV / STAGE_TARGET).
const CAMERA_POSITION := Vector3(0.0, 1.45, -6.2)
const CAMERA_TARGET := Vector3(0.0, 1.0, 0.0)
const CAMERA_FOV := 34.0


func _initialize() -> void:
	var force := OS.get_cmdline_user_args().has("--force")
	if ResourceLoader.exists(OUT_SCENE) and not force:
		_fail("%s уже есть — перезаписать: -- --force" % OUT_SCENE)
		return
	Terrain.build()
	_bake.call_deferred()


func _bake() -> void:
	var team := Unit.Team.DAWN
	var core_position := MapLayout.get_core_position(team)
	# Мид идёт от трона к центру карты.
	var to_center := (Vector3.ZERO - core_position)
	to_center.y = 0.0
	to_center = to_center.normalized().rotated(Vector3.UP, deg_to_rad(-HERO_ANGLE))
	var hero := core_position + to_center * HERO_DISTANCE_FROM_CORE
	hero.y = Terrain.height_at(hero)

	var root := Node3D.new()
	root.name = "MenuBackground"
	get_root().add_child(root)

	# Мир поворачиваем так, чтобы направление «от героя к трону» стало +Z.
	var facing := (-to_center).rotated(Vector3.UP, deg_to_rad(VIEW_YAW))
	var angle := atan2(facing.x, facing.z)
	var inverse := Basis(Vector3.UP, angle).inverse()
	var world := Node3D.new()
	world.name = "World"
	world.transform = Transform3D(inverse, inverse * -hero)
	root.add_child(world)

	_add_camera(root)
	var spot := Marker3D.new()
	spot.name = "HeroSpot"
	root.add_child(spot)
	_add_lighting(root, world)
	_add_map(world, hero, inverse)
	_add_buildings(world, team, hero)

	for node in root.find_children("*", "", true, false):
		if node.owner == null:
			node.owner = root
	var packed := PackedScene.new()
	var error := packed.pack(root)
	if error == OK:
		error = ResourceSaver.save(packed, OUT_SCENE)
	if error != OK:
		_fail("Не удалось сохранить %s: %s" % [OUT_SCENE, error_string(error)])
		return
	print("Фон меню: %s (герой в %s, узлов %d)" % [OUT_SCENE, hero, root.find_children("*", "", true, false).size()])
	quit()


func _add_camera(root: Node3D) -> void:
	var camera := Camera3D.new()
	camera.name = "Camera"
	camera.fov = CAMERA_FOV
	root.add_child(camera)
	camera.look_at_from_position(CAMERA_POSITION, CAMERA_TARGET)


## Свет Зари из матча: WorldLighting строит всё сам, забираем готовые узлы.
func _add_lighting(root: Node3D, world: Node3D) -> void:
	var lighting := WorldLighting.new()
	root.add_child(lighting)
	for node_name in ["WorldEnvironment", "Sun", "Fill"]:
		var node := lighting.get_node(node_name)
		var saved := (node as Node3D).global_transform if node is Node3D else Transform3D()
		node.reparent(root)
		if node is Node3D:
			# Солнце — как над картой: поворачиваем вместе с миром.
			(node as Node3D).global_transform = world.transform * saved
	if lighting._motes != null:
		lighting._motes.name = "Motes"
		lighting._motes.reparent(root)
		lighting._motes.position = Vector3(0.0, WorldLighting.MOTE_HEIGHT, 8.0)
	lighting.free()


func _add_map(world: Node3D, hero: Vector3, inverse: Basis) -> void:
	var map: Node3D = (load(MapBuilder.BAKED_SCENE) as PackedScene).instantiate()
	for node_name in ["Ground", "River", "Decor"]:
		var node := map.get_node(node_name)
		map.remove_child(node)
		_clear_owner(node)
		world.add_child(node)

	var trees := Node3D.new()
	trees.name = "Trees"
	world.add_child(trees)
	var kept := 0
	for side: Node3D in map.get_node("Trees").get_children():
		for tree: Node3D in side.get_children():
			var p := side.transform * tree.position
			var distance := Vector2(p.x - hero.x, p.z - hero.z).length()
			if distance > KEEP_RADIUS or distance < CLEAR_RADIUS or (inverse * (p - hero)).z < -KEEP_BEHIND:
				continue
			var copy: Node3D = (load(tree.scene_file_path) as PackedScene).instantiate()
			copy.name = tree.name
			copy.transform = side.transform * tree.transform
			copy.position.y = Terrain.height_at(p)
			trees.add_child(copy, true)
			kept += 1
	map.free()
	print("Деревьев: %d" % kept)


func _add_buildings(world: Node3D, team: Unit.Team, hero: Vector3) -> void:
	var buildings := Node3D.new()
	buildings.name = "Buildings"
	world.add_child(buildings)

	var units: Array[Unit] = [Core.create(team, []), Fountain.create(team)]
	for data in MapLayout.get_towers(team):
		var p: Vector3 = data.position
		if Vector2(p.x - hero.x, p.z - hero.z).length() <= KEEP_RADIUS:
			units.append(Tower.create(team, data.lane, data.tier, p))

	for unit in units:
		unit.position.y = Terrain.height_at(unit.position)
		var node_name := unit.name
		# _ready строит внешний вид («Visual»); логика юнита в фон не идёт.
		world.add_child(unit)
		var visual := unit.get_node("Visual") as Node3D
		var holder := Node3D.new()
		holder.name = node_name
		buildings.add_child(holder)
		holder.position = unit.position
		visual.reparent(holder, false)
		visual.transform = Transform3D()
		_clear_owner(visual)
		# Свет юнита (кристалл трона и т. п.) лежит рядом с Visual — его тоже берём.
		for child in unit.get_children():
			if child is Light3D or child is GPUParticles3D:
				child.reparent(holder, false)
		world.remove_child(unit)
		unit.free()


## Узлы, принадлежавшие старой сцене (карте), отвязываем — их владельцем станет фон.
## Узлы внутри экземпляров сцен остаются за своими экземплярами.
static func _clear_owner(node: Node) -> void:
	var old_owner := node.owner
	node.owner = null
	for child in node.find_children("*", "", true, false):
		if child.owner == old_owner:
			child.owner = null


func _fail(message: String) -> void:
	push_error(message)
	quit(1)
