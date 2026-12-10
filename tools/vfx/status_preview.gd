extends "res://tools/vfx/match_preview.gd"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	await _start_match("tyler", "arya", RIVER if river else PLATEAU)
	var marks := _apply_statuses(_target)
	if "--check" in args:
		await _check(marks, river)
		return
	await _wait_for_screen()
	var capture := _arg_value("--capture=")
	if not capture.is_empty():
		await _capture(capture)


func _apply_statuses(target: Unit) -> Array[Modifier]:
	return [
		Modifier.silence(_source, -1.0).with_fx(StatusFx.silence).apply_to(target),
		Modifier.root(_source, -1.0).with_fx(StatusFx.root).apply_to(target),
		Modifier.slow(_source, -1.0, 0.3).with_fx(StatusFx.slow).apply_to(target),
		Modifier.disarm(_source, -1.0).with_fx(StatusFx.disarm).apply_to(target),
		Modifier.stun(_source, -1.0).apply_to(target),
	]


func _check(marks: Array[Modifier], river: bool) -> void:
	var roots := {}
	for mark in marks:
		var fx := mark.fx
		if not _expect(fx != null and fx.visible and fx.get_child_count() > 0 and not roots.has(fx.get_instance_id()),
				"VFX-10: все состояния видны одновременно на одном герое"):
			return
		roots[fx.get_instance_id()] = true
	var second := Modifier.silence(_target, -1.0).with_fx(StatusFx.silence).apply_to(_target)
	var shared := marks[0].fx
	_target.remove_modifier(marks[0])
	if not _expect(shared == second.fx and not shared.is_stopping(), "VFX-10: два источника используют один значок"):
		return
	_target.remove_modifier(second)
	if not _expect(shared.is_stopping() and not marks[1].fx.is_stopping(), "VFX-10: состояния снимаются независимо"):
		return
	if _game.fog != null:
		_target.global_position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
		await create_timer(0.45).timeout
		if not _expect(not marks[1].fx.visible and not is_instance_valid(shared), "VFX-10: туман и очистка значков"):
			return
	print("VFX-10: OK (%s)" % ["river" if river else "high ground"])
	quit()
