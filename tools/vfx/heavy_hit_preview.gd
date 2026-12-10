extends "res://tools/vfx/match_preview.gd"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	await _start_match("rock_star", "tyler", RIVER if river else PLATEAU)
	_source.global_position = Terrain.on_ground(_target.global_position + Vector3.LEFT * 1.5)
	_game.camera_rig.focus_on(_target.global_position)
	if "--check" in args:
		await _check(river)
		return
	await _wait_for_screen()
	var capture := _arg_value("--capture=")
	while true:
		RockStarFx.heavy_hit(_source, _target)
		await create_timer(0.20).timeout
		if not capture.is_empty():
			await _capture(capture)
			return
		await create_timer(1.0).timeout


func _check(river: bool) -> void:
	RockStarFx.heavy_hit(_source, _target)
	var fx := _game.units_root.get_node_or_null("HeavyHit") as Fx
	if not _expect(fx != null and fx.visible and fx.global_position.is_equal_approx(Terrain.on_ground(_target.global_position)),
			"VFX-06: каменный удар привязан к рельефу под целью"):
		return
	await create_timer(1.0).timeout
	if not _expect(not is_instance_valid(fx), "VFX-06: одноразовый эффект удаляется"):
		return
	var tower := _game.towers[0]
	RockStarFx.heavy_hit(_source, tower)
	if not _expect(not _game.units_root.has_node("HeavyHit"), "VFX-06: на зданиях эффекта нет"):
		return
	if _game.fog != null:
		_target.global_position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
		await create_timer(0.35).timeout
		RockStarFx.heavy_hit(_target, _target)
		fx = _game.units_root.get_node_or_null("HeavyHit") as Fx
		if not _expect(fx != null and not fx.visible, "VFX-06: туман скрывает вражеский удар"):
			return
	print("VFX-06: OK (%s)" % ["river" if river else "high ground"])
	quit()
