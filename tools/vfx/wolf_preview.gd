extends "res://tools/vfx/match_preview.gd"
## Стенд появления, ухода и гибели волкодава.


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	await _start_match("arya", "tyler", RIVER if river else PLATEAU)
	var capture := _arg_value("--capture=")
	var phase := _arg_value("--phase=")
	if "--check" in args:
		await _check(river)
		return
	await _wait_for_screen()
	while true:
		var wolf := _spawn(_source, _target.global_position + Vector3(0.0, 0.0, 2.4))
		AryaFx.wolf_summon(wolf)
		if not capture.is_empty() and phase == "summon":
			await create_timer(0.23).timeout
			await _capture(capture)
			return
		await create_timer(1.0).timeout
		var killed := phase == "death"
		_leave(wolf, killed)
		if not capture.is_empty():
			await create_timer(0.13 if killed else 0.38).timeout
			await _capture(capture)
			return
		await create_timer(2.2).timeout
		phase = "leave" if killed else "death"


func _spawn(master: Hero, point: Vector3) -> Arya.Wolfhound:
	var wolf := Arya.Wolfhound.new()
	wolf.setup(master, 30.0, 350.0, 2.0, 8.0, 7.0)
	wolf.position = Terrain.on_ground(point)
	_game.units_root.add_child(wolf)
	wolf.set_physics_process(false)
	return wolf


func _leave(wolf: Arya.Wolfhound, killed: bool) -> void:
	AryaFx.wolf_leave(wolf, killed)
	if killed:
		wolf.die(_target)
	else:
		wolf.expire()


func _check(river: bool) -> void:
	var wolf := _spawn(_source, _target.global_position)
	AryaFx.wolf_summon(wolf)
	var summon := _game.units_root.get_node_or_null("WolfSummon") as Fx
	var expected := MapLayout.RIVER_BED if river else MapLayout.HIGH_GROUND
	if not _expect(summon != null and summon.visible and absf(summon.global_position.y - expected) < 0.25,
			"VFX-03: появление начинается на нужном ярусе"):
		return
	var visual := wolf.get_node("Visual")
	var torso := visual.get_child(0) as MeshInstance3D
	_leave(wolf, false)
	await create_timer(0.4).timeout
	if not _expect(torso.transparency > 0.1 and torso.transparency < 0.95,
			"VFX-03: уход плавно делает модель прозрачной"):
		return
	var killed := _spawn(_source, _source.global_position)
	var killed_visual := killed.get_node("Visual")
	var killed_torso := killed_visual.get_child(0) as MeshInstance3D
	_leave(killed, true)
	var death := _game.units_root.get_node_or_null("WolfDeath") as Fx
	await create_timer(0.3).timeout
	if not _expect(death != null and killed_torso.transparency == 0.0,
			"VFX-03: гибель даёт резкий эффект поверх анимации падения"):
		return
	await create_timer(1.0).timeout
	if not _expect(not is_instance_valid(summon) and not is_instance_valid(death)
			and not _game.units_root.has_node("WolfLeave"), "VFX-03: одноразовые эффекты удаляются"):
		return
	if _game.fog != null:
		_source.global_position = Terrain.on_ground(Vector3(-8.0, 0.0, 30.0))
		var hidden := _spawn(_target, MapLayout.mirror(PLATEAU))
		await create_timer(0.35).timeout
		AryaFx.wolf_summon(hidden)
		var hidden_summon := _game.units_root.get_node_or_null("WolfSummon") as Fx
		_leave(hidden, false)
		var hidden_leave := _game.units_root.get_node_or_null("WolfLeave") as Fx
		if not _expect(hidden_summon != null and not hidden_summon.visible
				and hidden_leave != null and not hidden_leave.visible, "VFX-03: туман скрывает вражеский эффект"):
			return
	print("VFX-03: OK (%s, fog=%s)" % ["river" if river else "high ground", _game.fog != null])
	quit()
