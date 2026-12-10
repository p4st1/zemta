extends "res://tools/vfx/match_preview.gd"

const COLLAPSE := preload("res://scripts/fx/building_fx.gd")


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	await _start_match("tyler", "arya", RIVER if river else PLATEAU)
	var center := RIVER if river else PLATEAU
	var tower := Tower.create(Unit.Team.DAWN, MapLayout.Lane.MID, MapLayout.Tier.T1, center + Vector3.LEFT * 3.8)
	var core := Core.create(Unit.Team.DUSK, [] as Array[Tower])
	core.position = center + Vector3.RIGHT * 3.8
	_game.units_root.add_child(tower)
	_game.units_root.add_child(core)
	tower.set_physics_process(false)
	core.set_physics_process(false)
	_game.camera_rig.set_height(21.0)
	if "--check" in args:
		await _check(tower, core, river)
		return
	await _wait_for_screen()
	var capture := _arg_value("--capture=")
	COLLAPSE.collapse(tower)
	COLLAPSE.collapse(core)
	tower.die(null)
	core.die(null)
	if not capture.is_empty():
		await create_timer(0.27).timeout
		await _capture(capture)


func _check(tower: Tower, core: Core, river: bool) -> void:
	COLLAPSE.collapse(tower)
	COLLAPSE.collapse(core)
	var small := _game.units_root.get_node_or_null("TowerCollapse") as Fx
	var large := _game.units_root.get_node_or_null("CoreCollapse") as Fx
	if not _expect(small != null and large != null and small.visible and large.visible and large.lifetime > small.lifetime,
			"VFX-11: два масштаба разрушения"):
		return
	if not _expect(small.global_position.is_equal_approx(Terrain.on_ground(tower.global_position))
			and large.global_position.is_equal_approx(Terrain.on_ground(core.global_position)), "VFX-11: оба эффекта стоят на рельефе"):
		return
	await create_timer(1.65).timeout
	if not _expect(not is_instance_valid(small) and not is_instance_valid(large), "VFX-11: обломки удаляются"):
		return
	if _game.fog != null:
		core.global_position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
		await create_timer(0.35).timeout
		COLLAPSE.collapse(core)
		large = _game.units_root.get_node_or_null("CoreCollapse") as Fx
		if not _expect(large != null and not large.visible, "VFX-11: вражеское разрушение скрыто в тумане"):
			return
	print("VFX-11: OK (%s)" % ["river" if river else "high ground"])
	quit()
