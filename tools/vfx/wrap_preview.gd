extends "res://tools/vfx/match_preview.gd"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	await _start_match("inkwell", "tyler", RIVER if river else PLATEAU)
	_target.team = _source.team
	_source.global_position = _target.global_position + Vector3(0.0, 0.0, 0.4)
	(_source as Inkwell).set_wrapped(true)
	_game.camera_rig.focus_on(_target.global_position)
	if "--check" in args:
		await _check(river)
		return
	await _wait_for_screen()
	var capture := _arg_value("--capture=")
	var mark := _wrap()
	while true:
		InkwellFx.wrap_absorb(_target)
		await create_timer(0.14).timeout
		if not capture.is_empty():
			await _capture(capture)
			return
		if mark.is_expired():
			mark = _wrap()
		await create_timer(0.90).timeout


func _wrap() -> Modifier:
	return Modifier.new(&"vfx_preview_wrap", _source, 4.0).with_fx(InkwellFx.wrap).apply_to(_target)


func _check(river: bool) -> void:
	var mark := _wrap()
	var aura := mark.fx
	_target.global_position.z += 0.32
	await process_frame
	await process_frame
	if not _expect(aura != null and aura.visible and aura.global_position.is_equal_approx(_target.global_position),
			"VFX-09: обвитие следует за защищённым союзником"):
		return
	InkwellFx.wrap_absorb(_target)
	var splash := _game.units_root.get_node_or_null("WrapAbsorb") as Fx
	if not _expect(splash != null and splash.visible and splash.global_position.is_equal_approx(_target.global_position),
			"VFX-09: поглощение возникает у обвитого союзника"):
		return
	_target.remove_modifier(mark)
	await create_timer(0.90).timeout
	if not _expect(not is_instance_valid(aura) and not is_instance_valid(splash), "VFX-09: эффекты очищаются"):
		return
	if _game.fog != null:
		_target.team = Unit.Team.DUSK
		_target.global_position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
		await create_timer(0.35).timeout
		var hidden := _wrap().fx
		InkwellFx.wrap_absorb(_target)
		splash = _game.units_root.get_node_or_null("WrapAbsorb") as Fx
		if not _expect(hidden != null and not hidden.visible and (splash == null or not splash.visible),
				"VFX-09: туман скрывает вражеское обвитие и поглощение"):
			return
	print("VFX-09: OK (%s)" % ["river" if river else "high ground"])
	quit()
