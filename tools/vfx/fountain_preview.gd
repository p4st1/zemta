extends "res://tools/vfx/match_preview.gd"

const FOUNTAIN_FX := preload("res://scripts/fx/fountain_fx.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	var center := RIVER if river else PLATEAU
	await _start_match("tyler", "arya", center)
	# _ready() строит кромку по рельефу. Ставим стендовый фонтан до добавления в сцену.
	var fountain := Fountain.create(Unit.Team.DAWN)
	fountain.position = _game.units_root.to_local(Terrain.on_ground(center))
	_game.units_root.add_child(fountain)
	fountain.set_physics_process(false)
	_source.global_position = Terrain.on_ground(center + Vector3(-5.0, 0.0, 3.0))
	_target.global_position = Terrain.on_ground(center + Vector3(8.0, 0.0, 1.0))
	_game.camera_rig.set_height(27.0)
	var zone := fountain.get_node_or_null("FountainZone") as Fx
	if "--check" in args:
		await _check(fountain, zone, river)
		return
	await _wait_for_screen()
	var capture := _arg_value("--capture=")
	var mark := _regenerate()
	while true:
		var shot := _shoot(fountain)
		await physics_frame
		if not capture.is_empty():
			shot.set_physics_process(false)
			shot.global_position = fountain.global_position.lerp(_target.global_position, 0.68) + Vector3.UP
			shot.look_at(_target.global_position + Vector3.UP)
			await _capture(capture)
			return
		if mark.is_expired():
			mark = _regenerate()
		await create_timer(0.85).timeout


func _regenerate() -> Modifier:
	return Modifier.new(&"vfx_preview_fountain", _source, 4.0).with_fx(FOUNTAIN_FX.regen).apply_to(_source)


func _shoot(fountain: Fountain) -> Projectile:
	var target := _target if fountain.team != _target.team else _source
	var shot := Projectile.launch(fountain, target, fountain.projectile_speed, 0.0,
		Unit.DamageType.PHYSICAL, Callable(), fountain.projectile_color, 0.18)
	FOUNTAIN_FX.dress_shot(shot)
	return shot


func _check(fountain: Fountain, zone: Fx, river: bool) -> void:
	if not _expect(zone != null and zone.visible and zone == FOUNTAIN_FX.zone(fountain),
			"VFX-14: постоянная зона имеет один визуальный корень"):
		return
	var perimeter := zone.get_node("Perimeter") as MeshInstance3D
	var vertices: PackedVector3Array = perimeter.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for i in range(1, vertices.size(), 2):
		var vertex := perimeter.to_global(vertices[i])
		if not _expect(is_equal_approx(fountain.flat_distance_to(vertex), Fountain.HEAL_RADIUS)
				and absf(vertex.y - Terrain.height_at(vertex) - 0.08) < 0.002, "VFX-14: граница повторяет радиус и рельеф"):
			return
	var mark := _regenerate()
	var regen_fx := mark.fx
	var shot := _shoot(fountain)
	var water := shot.get_node_or_null("FountainShot") as Fx
	if not _expect(regen_fx != null and regen_fx.visible and water != null and water.visible
			and not shot.get_node("Visual").visible, "VFX-14: восстановление и собственный снаряд видны"):
		return
	_source.remove_modifier(mark)
	await create_timer(1.0).timeout
	if not _expect(not is_instance_valid(regen_fx) and not is_instance_valid(water) and is_instance_valid(zone),
			"VFX-14: зона постоянна, временные эффекты очищаются"):
		return
	if _game.fog != null:
		var enemy := _game.fountains[Unit.Team.DUSK] as Fountain
		var hidden := FOUNTAIN_FX.zone(enemy)
		var hidden_shot := _shoot(enemy)
		if not _expect(hidden != null and not hidden.visible and not hidden_shot.get_node("FountainShot").visible,
				"VFX-14: туман скрывает вражеские зону и выстрел"):
			return
	print("VFX-14: OK (%s)" % ["river" if river else "high ground"])
	quit()
