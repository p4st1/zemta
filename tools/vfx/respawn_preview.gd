extends "res://tools/vfx/match_preview.gd"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	await _start_match("tyler", "arya", RIVER if river else PLATEAU)
	if "--check" in args:
		await _check(river)
		return
	await _wait_for_screen()
	var capture := _arg_value("--capture=")
	while true:
		CombatFx.hero_death(_target)
		CombatFx.hero_respawn(_source)
		await create_timer(0.20).timeout
		if not capture.is_empty():
			await _capture(capture)
			return
		await create_timer(1.35).timeout


func _check(river: bool) -> void:
	CombatFx.hero_death(_target)
	CombatFx.hero_respawn(_source)
	var death := _game.units_root.get_node_or_null("HeroDeath") as Fx
	var return_fx := _game.units_root.get_node_or_null("HeroRespawn") as Fx
	if not _expect(death != null and return_fx != null and death.visible and return_fx.visible
			and death.global_position.is_equal_approx(Terrain.on_ground(_target.global_position))
			and return_fx.global_position.is_equal_approx(Terrain.on_ground(_source.global_position)),
			"VFX-12: оба эффекта стоят на рельефе"):
		return
	await create_timer(1.2).timeout
	if not _expect(not is_instance_valid(death) and not is_instance_valid(return_fx), "VFX-12: эффекты очищаются"):
		return
	if _game.fog != null:
		_target.global_position = _target.get_respawn_point()
		await create_timer(0.35).timeout
		CombatFx.hero_death(_target)
		CombatFx.hero_respawn(_target)
		death = _game.units_root.get_node_or_null("HeroDeath") as Fx
		return_fx = _game.units_root.get_node_or_null("HeroRespawn") as Fx
		if not _expect(death != null and return_fx != null and not death.visible and not return_fx.visible,
				"VFX-12: оба эффекта врага скрыты у вражеского фонтана"):
			return
	print("VFX-12: OK (%s)" % ["river" if river else "high ground"])
	quit()
