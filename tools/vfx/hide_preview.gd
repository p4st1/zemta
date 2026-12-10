extends "res://tools/vfx/match_preview.gd"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	await _start_match("rock_star", "arya", RIVER if river else PLATEAU)
	var rocker := _source as RockStar
	if "--check" in args:
		await _check(rocker, river)
		return
	await _wait_for_screen()
	var capture := _arg_value("--capture=")
	while true:
		rocker.set_hidden(true)
		RockStarFx.hide_enter(rocker)
		var mark := _heal(rocker)
		await create_timer(0.44).timeout
		if not capture.is_empty():
			await _capture(capture)
			return
		await create_timer(1.0).timeout
		rocker.remove_modifier(mark)
		rocker.set_hidden(false)
		RockStarFx.hide_exit(rocker)
		await create_timer(1.0).timeout


func _heal(hero: Hero) -> Modifier:
	var mark := Modifier.new(&"vfx_preview_hide", hero, 4.0).with_fx(RockStarFx.hide_heal)
	return mark.apply_to(hero)


func _check(rocker: RockStar, river: bool) -> void:
	rocker.set_hidden(true)
	RockStarFx.hide_enter(rocker)
	var enter := _game.units_root.get_node_or_null("HideEnter") as Fx
	var mark := _heal(rocker)
	var heal := mark.fx
	if not _expect(enter != null and enter.visible and enter.global_position.is_equal_approx(Terrain.on_ground(rocker.global_position))
			and heal != null and heal.visible, "VFX-08: пыль и лечение видны под камнем"):
		return
	rocker.remove_modifier(mark)
	rocker.set_hidden(false)
	RockStarFx.hide_exit(rocker)
	var exit_fx := _game.units_root.get_node_or_null("HideExit") as Fx
	if not _expect(exit_fx != null and heal.is_stopping(), "VFX-08: досрочный выход гасит лечение"):
		return
	await create_timer(0.90).timeout
	if not _expect(not is_instance_valid(enter) and not is_instance_valid(heal) and not is_instance_valid(exit_fx),
			"VFX-08: эффекты очищаются"):
		return
	if _game.fog != null:
		_target.global_position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
		await create_timer(0.35).timeout
		var hidden := _heal(_target).fx
		RockStarFx.hide_enter(_target)
		enter = _game.units_root.get_node_or_null("HideEnter") as Fx
		if not _expect(hidden != null and not hidden.visible and enter != null and not enter.visible,
				"VFX-08: эффект работает у Арьи и скрывается туманом"):
			return
	print("VFX-08: OK (%s)" % ["river" if river else "high ground"])
	quit()
