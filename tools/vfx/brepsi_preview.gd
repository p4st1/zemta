extends "res://tools/vfx/match_preview.gd"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	await _start_match("tyler", "arya", RIVER if river else PLATEAU)
	_target.team = _source.team
	_source.learn_ability(0)
	_game.camera_rig.focus_on(_target.global_position)
	await create_timer(0.35).timeout
	var brepsi := _source.get_ability(0) as Tyler.Brepsi
	if "--check" in args:
		await _check(brepsi, river)
		return
	await _wait_for_screen()
	var capture := _arg_value("--capture=")
	while true:
		_target.health = _target.get_max_health() * 0.63
		brepsi._on_cast(_target, _target.global_position)
		await create_timer(0.23).timeout
		if not capture.is_empty():
			await _capture(capture)
			return
		await create_timer(1.0).timeout


func _check(brepsi: Tyler.Brepsi, river: bool) -> void:
	var health := _target.get_max_health() * 0.63
	_target.health = health
	brepsi._on_cast(_target, _target.global_position)
	var splash := _game.units_root.get_node_or_null("BrepsiHeal") as Fx
	var bottle := _target.get_node_or_null("BrepsiBottle") as Node3D
	if not _expect(_target.health > health and splash != null and splash.visible and bottle != null
			and splash.global_position.is_equal_approx(_target.global_position),
			"VFX-16: реальное Q лечит и показывает бутылку со всплеском на цели"):
		return
	_target.set_physics_process(false)
	_target.global_position = Terrain.on_ground(_target.global_position + Vector3.BACK * 0.35)
	await process_frame
	await process_frame
	if not _expect(splash.global_position.is_equal_approx(_target.global_position),
			"VFX-16: всплеск следует за целью"):
		return
	await create_timer(1.05).timeout
	if not _expect(not is_instance_valid(splash) and not is_instance_valid(bottle), "VFX-16: обе картинки удаляются"):
		return
	if _game.fog != null:
		_target.team = Unit.Team.DUSK
		_target.global_position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
		await create_timer(0.35).timeout
		TylerFx.show_bottle(_target)
		splash = _game.units_root.get_node_or_null("BrepsiHeal") as Fx
		bottle = _target.get_node_or_null("BrepsiBottle") as Node3D
		if not _expect(splash != null and not splash.visible and bottle != null and not bottle.is_visible_in_tree(),
				"VFX-16: туман скрывает вражеский всплеск и бутылку"):
			return
	print("VFX-16: OK (%s)" % ["river" if river else "high ground"])
	quit()
