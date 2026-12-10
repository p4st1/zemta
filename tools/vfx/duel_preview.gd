extends "res://tools/vfx/match_preview.gd"
## Стенд выхода с карты, метки и возвращения для «Бойцовского клуба».


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var in_river := "--river" in args
	await _start_match("tyler", "arya", RIVER if in_river else PLATEAU)
	if "--check" in args:
		await _check(in_river)
		return
	var capture := _arg_value("--capture=")
	await _wait_for_screen()
	while true:
		var left := _enter(_source)
		var right := _enter(_target)
		if not capture.is_empty() and not in_river:
			await create_timer(0.21).timeout
			await _capture(capture)
			return
		await create_timer(1.7).timeout
		_leave(_source, left, true)
		_leave(_target, right, false)
		if not capture.is_empty():
			await create_timer(0.18).timeout
			await _capture(capture)
			return
		await create_timer(1.0).timeout
		_target.set_hidden_by(&"vfx_preview_duel", false)
		await create_timer(0.6).timeout


func _enter(hero: Hero) -> Modifier:
	TylerFx.duel_vanish(hero)
	var modifier := Modifier.new(&"vfx_preview_duel", _source, -1.0).with_fx(TylerFx.duel_marker)
	modifier.apply_to(hero)
	hero.set_hidden_by(&"vfx_preview_duel", true)
	return modifier


func _leave(hero: Hero, modifier: Modifier, winner: bool) -> void:
	hero.remove_modifier(modifier)
	if winner:
		hero.set_hidden_by(&"vfx_preview_duel", false)
		TylerFx.duel_return(hero)


func _check(in_river: bool) -> void:
	var expected_height := MapLayout.RIVER_BED if in_river else MapLayout.HIGH_GROUND
	if _game.fog != null:
		_source.global_position = Terrain.on_ground(Vector3(-8.0, 0.0, 30.0))
		if not in_river:
			_target.global_position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
		await create_timer(0.35).timeout
		if not _expect(not _game.fog.is_point_visible(_target.global_position), "VFX-02: цель в тумане"):
			return
	var mark := _enter(_target)
	var fx := mark.fx
	var other_fx := TylerFx.duel_marker(_source)
	if not _expect(other_fx != null and fx.name.begins_with("DuelMarker")
			and other_fx.name.begins_with("DuelMarker") and fx.name != other_fx.name,
			"VFX-02: у двух меток читаемые уникальные имена"):
		return
	other_fx.stop()
	var vanish := _game.units_root.get_node_or_null("DuelVanish") as Fx
	if not _expect(fx != null and fx.visible and not _target.visible and vanish != null
			and absf(fx.global_position.y - expected_height) < 0.25, "VFX-02: метка видна на нужном ярусе"):
		return
	if not _expect(_game.fog == null or not vanish.visible, "VFX-02: туман скрывает уход врага"):
		return
	var site := fx.global_position
	_target.global_position.z += 0.8
	await create_timer(1.1).timeout
	if not _expect(is_instance_valid(fx) and fx.visible and fx.global_position.is_equal_approx(site)
			and not is_instance_valid(vanish), "VFX-02: метка стоит на месте и переживает дым"):
		return
	_target.global_position = site
	_leave(_target, mark, true)
	var arrival := _game.units_root.get_node_or_null("DuelReturn") as Fx
	if not _expect(arrival != null and fx.is_stopping() and arrival.global_position.is_equal_approx(site),
			"VFX-02: возвращение гасит метку"):
		return
	await create_timer(1.2).timeout
	if not _expect(not is_instance_valid(fx) and not is_instance_valid(arrival), "VFX-02: эффекты удаляются"):
		return
	print("VFX-02: OK (%s, fog=%s)" % ["river" if in_river else "high ground", _game.fog != null])
	quit()
