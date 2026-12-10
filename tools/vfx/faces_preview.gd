extends "res://tools/vfx/match_preview.gd"
## Стенд метки, переноса, ауры украденных способностей и возврата «Тысячи лиц».


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	await _start_match("arya", "tyler", RIVER if river else PLATEAU)
	if "--check" in args:
		await _check(river)
		return
	var capture := _arg_value("--capture=")
	var phase := _arg_value("--phase=")
	await _wait_for_screen()
	while true:
		var mark := _mark(_source)
		await create_timer(0.52).timeout
		if not capture.is_empty() and phase == "mark":
			await _capture(capture)
			return
		_source.remove_modifier(mark)
		AryaFx.faces_steal(_source, _target)
		var borrowed := _borrowed(_source)
		await create_timer(0.22).timeout
		if not capture.is_empty() and phase == "steal":
			await _capture(capture)
			return
		await create_timer(0.9).timeout
		_source.remove_modifier(borrowed)
		AryaFx.faces_restore(_source)
		await create_timer(0.12).timeout
		if not capture.is_empty():
			await _capture(capture)
			return
		await create_timer(1.0).timeout


func _mark(hero: Hero) -> Modifier:
	var modifier := Modifier.new(&"vfx_preview_faces_mark", hero, 4.0).with_fx(AryaFx.faces_mark)
	modifier.apply_to(hero)
	return modifier


func _borrowed(hero: Hero) -> Modifier:
	var modifier := Modifier.new(&"vfx_preview_faces_borrowed", hero, 4.0).with_fx(AryaFx.faces_borrowed)
	modifier.apply_to(hero)
	return modifier


func _check(river: bool) -> void:
	var mark := _mark(_source)
	var mark_fx := mark.fx
	var height := MapLayout.RIVER_BED if river else MapLayout.HIGH_GROUND
	if not _expect(mark_fx != null and mark_fx.visible and absf(mark_fx.global_position.y - height) < 0.25,
			"VFX-04: метка видна на нужном ярусе"):
		return
	_source.remove_modifier(mark)
	AryaFx.faces_steal(_source, _target)
	var flight := _game.units_root.get_node_or_null("FacesSteal") as Fx
	var origin := _target.global_position + Vector3.UP
	var borrowed := _borrowed(_source)
	var borrowed_fx := borrowed.fx
	if not _expect(flight != null and flight.global_position.distance_to(origin) < 0.3 and borrowed_fx != null,
			"VFX-04: перенос начинается у жертвы и включается аура"):
		return
	_source.global_position.z += 0.9
	await create_timer(0.32).timeout
	if not _expect(flight.global_position.distance_to(_source.global_position) < origin.distance_to(
			_source.global_position) and borrowed_fx.global_position.is_equal_approx(_source.global_position),
			"VFX-04: энергия идёт к Арье, аура следует за ней"):
		return
	_source.remove_modifier(borrowed)
	AryaFx.faces_restore(_source)
	var restore := _game.units_root.get_node_or_null("FacesRestore") as Fx
	if not _expect(restore != null and borrowed_fx.is_stopping(), "VFX-04: возврат гасит ауру"):
		return
	await create_timer(1.2).timeout
	if not _expect(not is_instance_valid(mark_fx) and not is_instance_valid(borrowed_fx)
			and not is_instance_valid(restore) and not is_instance_valid(flight), "VFX-04: эффекты удаляются"):
		return
	if _game.fog != null:
		_target.global_position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
		await create_timer(0.35).timeout
		var hidden := _mark(_target)
		AryaFx.faces_steal(_target, _target)
		flight = _game.units_root.get_node_or_null("FacesSteal") as Fx
		if not _expect(not hidden.fx.visible and flight != null and not flight.visible,
				"VFX-04: метка и перенос скрыты в тумане"):
			return
	print("VFX-04: OK (%s, fog=%s)" % ["river" if river else "high ground", _game.fog != null])
	quit()
