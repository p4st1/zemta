extends "res://tools/vfx/match_preview.gd"
## Стенд эффекта рывка на двух ярусах карты.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	await _start_match("hummingbird", "tyler", RIVER if river else PLATEAU)
	var start := _source.global_position
	var end := Terrain.on_ground(start + Vector3(5.0, 0.0, 0.0))
	if "--check" in args:
		await _check(start, end, river)
		return
	var capture := _arg_value("--capture=")
	await _wait_for_screen()
	while true:
		_source.global_position = end
		HummingbirdFx.dash(start, end, _source.team, _source)
		await create_timer(0.13).timeout
		if not capture.is_empty():
			await _capture(capture)
			return
		await create_timer(0.85).timeout
		_source.global_position = start
		await create_timer(0.8).timeout


func _check(start: Vector3, end: Vector3, river: bool) -> void:
	HummingbirdFx.dash(start, end, _source.team, _source)
	var trail := _game.units_root.get_node_or_null("DashFeathers0") as Fx
	var heal := _game.units_root.get_node_or_null("DashHeal") as Fx
	var height := MapLayout.RIVER_BED if river else MapLayout.HIGH_GROUND
	if not _expect(trail != null and trail.visible and absf(trail.global_position.y - height) < 0.25
			and heal != null and heal.global_position.is_equal_approx(end), "VFX-05: след и лечение стоят на рельефе"):
		return
	await create_timer(1.0).timeout
	if not _expect(not is_instance_valid(trail) and not is_instance_valid(heal), "VFX-05: эффекты удаляются"):
		return
	HummingbirdFx.dash(start, start, _source.team, _source)
	if not _expect(not _game.units_root.has_node("DashFeathers0") and _game.units_root.has_node("DashHeal"),
			"VFX-05: если места для рывка нет, остаётся вспышка лечения"):
		return
	if _game.fog != null:
		_target.global_position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
		await create_timer(1.0).timeout
		var hidden_end := _target.global_position
		HummingbirdFx.dash(hidden_end + Vector3(2.0, 0.0, 0.0), hidden_end, _target.team, _target)
		trail = _game.units_root.get_node_or_null("DashFeathers0") as Fx
		heal = _game.units_root.get_node_or_null("DashHeal") as Fx
		if not _expect(trail != null and heal != null and not trail.visible and not heal.visible,
				"VFX-05: туман скрывает вражеский рывок"):
			return
	_source.set_process(false)
	for child in _source.get_children():
		if child is AudioStreamPlayer3D:
			child.stop()
	await create_timer(0.20).timeout
	print("VFX-05: OK (%s, fog=%s)" % ["river" if river else "high ground", _game.fog != null])
	quit()
