extends "res://tools/vfx/match_preview.gd"
## Стенд VFX-17 «Смерть крипа».
##
##   --capture=<путь.png>  раскадровка: 8 кадров смерти пачки крипов, склеенных в одну картинку;
##   --river               в реке вместо плато;
##   --height=<18–46>      высота камеры (по умолчанию 30, как в игре);
##   --check               проверки без экрана (запускать с --headless);
##   без флагов            крипы умирают по кругу, можно смотреть.

## Когда снимать кадры раскадровки (с момента смерти первого крипа).
const FRAME_TIMES := [-0.05, 0.18, 0.32, 0.7, 1.0, 1.2, 1.5, 1.95]
const SHEET_COLUMNS := 4
## Кусок экрана вокруг пачки, в пикселях экрана 1:1 (без уменьшения — честный размер).
const FRAME_SIZE := Vector2i(560, 315)
## Точка на средней линии, без башен рядом.
const LANE := Vector3(-22.0, 0.0, 22.0)

var _center := Vector3.ZERO

var _creeps: Array[Creep] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	var at := _arg_value("--at=")
	var center := RIVER if river else LANE
	if not at.is_empty():
		var xz := at.split_floats(",")
		center = Vector3(xz[0], 0.0, xz[1])
	_center = Terrain.on_ground(center)
	await _start_match("hummingbird", "arya", center)
	# Герои в стороне, чтобы не закрывать крипов.
	_source.global_position = Terrain.on_ground(center + Vector3(-5.5, 0.0, 3.5))
	_target.global_position = Terrain.on_ground(center + Vector3(5.5, 0.0, 3.5))
	var height := _arg_value("--height=")
	_game.camera_rig.set_height(float(height) if not height.is_empty() else 30.0)
	_game.camera_rig.focus_on(center)
	if "--check" in args:
		await _check(center)
		return
	await _wait_for_screen()
	var capture := _arg_value("--capture=")
	while true:
		_spawn_pack(center)
		await create_timer(0.6).timeout
		if not capture.is_empty():
			await _storyboard(capture)
			return
		await _kill_pack()
		await create_timer(2.5).timeout


## Пачка как на линии: мечники и лучник обеих команд друг напротив друга.
func _spawn_pack(center: Vector3) -> void:
	_creeps.clear()
	var layout := [
		[Unit.Team.DAWN, Creep.CreepType.MELEE, Vector3(-1.4, 0.0, -0.9)],
		[Unit.Team.DAWN, Creep.CreepType.MELEE, Vector3(-1.4, 0.0, 0.5)],
		[Unit.Team.DAWN, Creep.CreepType.RANGED, Vector3(-2.8, 0.0, -0.2)],
		[Unit.Team.DUSK, Creep.CreepType.MELEE, Vector3(1.4, 0.0, -0.9)],
		[Unit.Team.DUSK, Creep.CreepType.MELEE, Vector3(1.4, 0.0, 0.5)],
		[Unit.Team.DUSK, Creep.CreepType.RANGED, Vector3(2.8, 0.0, -0.2)],
	]
	for entry: Array in layout:
		var point := Terrain.on_ground(center + (entry[2] as Vector3))
		var route: Array[Vector3] = [point]
		var creep := Creep.create(entry[0], entry[1], route)
		creep.position = point
		_game.units_root.add_child(creep)
		creep.set_physics_process(false)
		creep.look_at(Terrain.on_ground(center), Vector3.UP)
		creep.rotation.x = 0.0
		creep.rotation.z = 0.0
		_creeps.append(creep)


## Смерть по очереди с небольшим разбросом, как под ударами на линии.
func _kill_pack() -> void:
	for creep in _creeps:
		if is_instance_valid(creep) and not creep.is_dead:
			creep.die(_target if creep.team == Unit.Team.DAWN else _source)
		await create_timer(0.07).timeout


func _storyboard(path: String) -> void:
	var sheet := Image.create(FRAME_SIZE.x * SHEET_COLUMNS,
		FRAME_SIZE.y * ceili(float(FRAME_TIMES.size()) / SHEET_COLUMNS), false, Image.FORMAT_RGB8)
	var started := false
	var elapsed := -0.05
	for i in FRAME_TIMES.size():
		var at: float = FRAME_TIMES[i]
		if not started and at >= 0.0:
			_kill_pack.call()
			started = true
			elapsed = 0.0
		if at > elapsed:
			await create_timer(at - elapsed).timeout
			elapsed = at
		await RenderingServer.frame_post_draw
		var frame := root.get_texture().get_image()
		frame.convert(Image.FORMAT_RGB8)
		# На Retina картинка экрана крупнее координат вьюпорта: переводим точку в пиксели картинки.
		var scale := Vector2(frame.get_size()) / root.get_visible_rect().size
		var screen := Vector2i(_game.camera_rig.camera.unproject_position(_center + Vector3.UP * 0.6) * scale)
		var corner := (screen - FRAME_SIZE / 2).clamp(Vector2i.ZERO, frame.get_size() - FRAME_SIZE)
		var cell := Vector2i(i % SHEET_COLUMNS, i / SHEET_COLUMNS) * FRAME_SIZE
		sheet.blit_rect(frame, Rect2i(corner, FRAME_SIZE), cell)
	var result := sheet.save_png(path)
	print("Storyboard %s (%s)" % [path, error_string(result)])
	quit(0 if result == OK else 1)


func _check(center: Vector3) -> void:
	var depth := CreepFx.water_depth(_center)
	var river := depth > 0.0
	if not _expect(river == ("--river" in OS.get_cmdline_user_args()), "VFX-17: река определяется по точке"):
		return
	_spawn_pack(center)
	await create_timer(0.3).timeout

	# --- Один крип: тайминги частей, высота, удаление ---
	var creep := _creeps[0]
	var yaw := creep.global_rotation.y
	var ground_y := Terrain.height_at(creep.global_position)
	var known := _death_fxs()
	creep.die(_target)
	var fx := _new_death_fx(known)
	if not _expect(fx != null and absf(fx.global_position.y - ground_y) < 0.01
			and absf(angle_difference(fx.global_rotation.y, yaw)) < 0.01,
			"VFX-17: эффект на земле под крипом и повёрнут как он"):
		return
	await create_timer(Creep.DEATH_HIT_TIME * 0.5).timeout
	if not _expect(_part(fx, "Dust") == null and _part(fx, "Splash") == null,
			"VFX-17: до удара о землю пыли нет"):
		return
	await create_timer(Creep.DEATH_HIT_TIME * 0.5 + 0.1).timeout
	var hit_part := "Splash" if river else "Dust"
	if not _expect(_part(fx, hit_part) != null and _part(fx, "Dust" if river else "Splash") == null,
			"VFX-17: при ударе о землю — %s" % hit_part):
		return
	await create_timer(Creep.DISSOLVE_START - Creep.DEATH_HIT_TIME).timeout
	var ash := _part(fx, "Ash") as GPUParticles3D
	if not _expect(ash != null and _part(fx, "Embers") != null, "VFX-17: тело рассыпается прахом"):
		return
	if not _expect(not river or ash.position.y > depth, "VFX-17: в реке прах поднимается над водой"):
		return
	await create_timer(Creep.DISSOLVE_TIME * 0.5 + 0.05).timeout
	if not _expect((_part(fx, "AshPile") != null) != river, "VFX-17: пятно пепла только на суше"):
		return
	await create_timer(Creep.DISSOLVE_TIME * 0.5 + 0.1).timeout
	if not _expect(not is_instance_valid(creep), "VFX-17: тело удалено после растворения"):
		return
	await create_timer(1.1).timeout
	if not _expect(not is_instance_valid(fx), "VFX-17: эффект удалился сам"):
		return

	# --- Пачка разом: общие материалы и бюджет частиц ---
	known = _death_fxs()
	for other in _creeps:
		if is_instance_valid(other) and not other.is_dead:
			other.die(_target if other.team == Unit.Team.DAWN else _source)
	await create_timer(Creep.DISSOLVE_START + 0.1).timeout
	var pack := _death_fxs().filter(func(node: Fx) -> bool: return not known.has(node))
	if not _expect(pack.size() == _creeps.size() - 1, "VFX-17: у каждого крипа пачки свой эффект"):
		return
	var materials := {}
	var particles := 0
	for death: Fx in pack:
		var part := _part(death, "Ash") as GPUParticles3D
		materials[part.material_override] = true
		for node in death.find_children("*", "GPUParticles3D", true, false):
			particles += (node as GPUParticles3D).amount
	if not _expect(materials.size() <= 2, "VFX-17: материал праха общий на команду (%d)" % materials.size()):
		return
	var per_creep := float(particles) / pack.size()
	if not _expect(per_creep <= 60.0, "VFX-17: частиц на крипа %.0f (не больше 60)" % per_creep):
		return
	await create_timer(Creep.DISSOLVE_TIME + 1.2).timeout
	if not _expect(_death_fxs().is_empty()
			and not _game.units_root.get_children().any(func(node: Node) -> bool: return node is Creep),
			"VFX-17: после пачки в сцене ничего не осталось"):
		return

	# --- Туман: смерть вражеского крипа в чужой базе не видна ---
	if _game.fog != null:
		var far := Terrain.on_ground(MapLayout.mirror(PLATEAU))
		var route: Array[Vector3] = [far]
		var enemy := Creep.create(Unit.Team.DUSK, Creep.CreepType.MELEE, route)
		enemy.position = far
		_game.units_root.add_child(enemy)
		enemy.set_physics_process(false)
		await create_timer(0.35).timeout
		known = _death_fxs()
		enemy.die(_source)
		var hidden := _new_death_fx(known)
		await process_frame
		await process_frame
		if not _expect(hidden != null and not hidden.visible, "VFX-17: туман скрывает смерть вражеского крипа"):
			return
	print("VFX-17: OK (%s, fog=%s)" % ["river" if river else "lane", _game.fog != null])
	quit()


func _death_fxs() -> Array:
	return _game.units_root.get_children().filter(
		func(node: Node) -> bool: return node is Fx and String(node.name).begins_with("CreepDeath"))


func _new_death_fx(known: Array) -> Fx:
	for node: Fx in _death_fxs():
		if not known.has(node):
			return node
	return null


func _part(fx: Fx, prefix: String) -> Node:
	if not is_instance_valid(fx):
		return null
	for child in fx.get_children():
		if String(child.name).begins_with(prefix):
			return child
	return null
