extends "res://tools/vfx/match_preview.gd"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	await _start_match("rock_star", "tyler", RIVER if river else PLATEAU)
	var start := _source.global_position
	var finish := Terrain.on_ground(_target.global_position + Vector3.LEFT)
	if "--check" in args:
		await _check(finish, river)
		return
	await _wait_for_screen()
	var capture := _arg_value("--capture=")
	var rocker := _source as RockStar
	while true:
		rocker.set_rolling(true)
		rocker.rotation.y = -PI * 0.5
		var trail := RockStarFx.roll_trail(rocker)
		await rocker.create_tween().tween_property(rocker, "global_position", finish, 0.55).finished
		RockStarFx.roll_hit(_target, rocker)
		RockStarFx.roll_bounce(finish + Vector3.RIGHT, Vector3.LEFT, rocker)
		rocker.rotation.y = PI * 0.5
		await rocker.create_tween().tween_property(rocker, "global_position", finish + Vector3.LEFT * 0.65, 0.15).finished
		if not capture.is_empty():
			await _capture(capture)
			return
		trail.stop()
		rocker.set_rolling(false)
		await create_timer(0.9).timeout
		rocker.global_position = start


func _check(finish: Vector3, river: bool) -> void:
	var trail := RockStarFx.roll_trail(_source)
	_source.global_position = finish
	await process_frame
	await process_frame
	if not _expect(trail != null and trail.visible and trail.global_position.is_equal_approx(finish),
			"VFX-07: шлейф следует за камнем"):
		return
	RockStarFx.roll_hit(_target, _source)
	RockStarFx.roll_bounce(finish, Vector3.LEFT, _source)
	var hit := _game.units_root.get_node_or_null("RollHit") as Fx
	var bounce := _game.units_root.get_node_or_null("RollBounce") as Fx
	if not _expect(hit != null and bounce != null and bounce.global_position.is_equal_approx(Terrain.on_ground(finish)),
			"VFX-07: всплеск отскока стоит на земле"):
		return
	trail.stop()
	await create_timer(0.86).timeout
	if not _expect(not is_instance_valid(trail) and not is_instance_valid(hit) and not is_instance_valid(bounce),
			"VFX-07: остановленный шлейф и краткие эффекты удаляются"):
		return
	if _game.fog != null:
		_target.global_position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
		await create_timer(0.35).timeout
		var hidden := RockStarFx.roll_trail(_target)
		RockStarFx.roll_bounce(_target.global_position, Vector3.RIGHT, _target)
		bounce = _game.units_root.get_node_or_null("RollBounce") as Fx
		if not _expect(hidden != null and not hidden.visible and bounce != null and not bounce.visible,
				"VFX-07: туман скрывает вражеский прокат и отскок"):
			return
	print("VFX-07: OK (%s)" % ["river" if river else "high ground"])
	quit()
