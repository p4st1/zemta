extends "res://tools/vfx/match_preview.gd"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	await _start_match("arya", "tyler", RIVER if river else PLATEAU)
	var arya := _source as Arya
	if "--check" in args:
		await _check(arya, river)
		return
	await _wait_for_screen()
	var capture := _arg_value("--capture=")
	arya.learn_ability(1)
	_sync(arya, null)
	var start := arya.global_position
	while true:
		arya.order_move(start + Vector3.RIGHT * 2.4)
		await create_timer(0.64).timeout
		if not capture.is_empty():
			await _capture(capture)
			return
		arya.order_move(start)
		await create_timer(0.85).timeout


func _sync(arya: Arya, effect: Fx) -> Fx:
	for ability in arya.get_bonus_sources():
		if ability is Arya.WaterDance:
			return AryaFx.water_dance(arya)
	if is_instance_valid(effect):
		effect.stop()
	return null


func _check(arya: Arya, river: bool) -> void:
	var donor := Arya.new()
	donor.team = Unit.Team.DUSK
	donor.position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
	_game.units_root.add_child(donor)
	donor.set_physics_process(false)
	arya.steal_abilities(donor, 30.0)
	var borrowed := _sync(arya, null)
	if not _expect(borrowed != null and borrowed == AryaFx.water_dance(arya),
			"VFX-15: украденная пассивка получает один эффект"):
		return
	arya.restore_abilities(false)
	if not _expect(_sync(arya, borrowed) == null and borrowed.is_stopping(),
			"VFX-15: утрата украденной пассивки останавливает эффект"):
		return
	arya.learn_ability(1)
	var learned := _sync(arya, null)
	if not _expect(learned != null and learned != borrowed, "VFX-15: изучение снова включает эффект"):
		return
	var drops := learned.get_node("FootSpray") as GPUParticles3D
	arya.steal_abilities(_target, 30.0)
	if not _expect(_sync(arya, learned) == learned and not drops.emitting,
			"VFX-15: собственная пассивка сохраняется, в покое брызг нет"):
		return
	arya.order_move(arya.global_position + Vector3.RIGHT * 1.8)
	await create_timer(0.40).timeout
	if not _expect(arya.is_walking() and drops.emitting and absf(drops.global_position.y
			- Terrain.height_at(arya.global_position) - 0.12) < 0.04, "VFX-15: брызги на рельефе только при движении"):
		return
	arya.order_stop()
	await create_timer(0.55).timeout
	if not _expect(not drops.emitting and not is_instance_valid(borrowed), "VFX-15: брызги и старый эффект очищаются"):
		return
	if _game.fog != null:
		var hidden := AryaFx.water_dance(donor)
		if not _expect(hidden != null and not hidden.visible, "VFX-15: туман скрывает вражеские брызги"):
			return
	# Даём аудиомикшеру отпустить звуки последних шагов перед выходом из стенда.
	for player: AudioStreamPlayer3D in _game.find_children("*", "AudioStreamPlayer3D", true, false):
		player.stop()
	await create_timer(0.20).timeout
	print("VFX-15: OK (%s)" % ["river" if river else "high ground"])
	quit()
