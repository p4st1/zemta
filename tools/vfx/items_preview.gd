extends "res://tools/vfx/match_preview.gd"

const ITEM_FX := preload("res://scripts/fx/item_fx.gd")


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
		var salve := _apply(_source, &"healing_salve", ITEM_FX.salve)
		var tea := _apply(_target, &"mana_tea", ITEM_FX.tea)
		await create_timer(0.45).timeout
		if not capture.is_empty():
			await _capture(capture)
			return
		await create_timer(1.0).timeout
		_source.remove_modifier(salve)
		ITEM_FX.interrupt(tea.fx)
		_target.remove_modifier(tea)
		await create_timer(0.75).timeout


func _apply(unit: Unit, id: StringName, factory: Callable) -> Modifier:
	return Item.RegenModifier.new(id, unit, 4.0).with_fx(factory).apply_to(unit)


func _check(river: bool) -> void:
	var salve := _apply(_source, &"healing_salve", ITEM_FX.salve)
	var tea := _apply(_target, &"mana_tea", ITEM_FX.tea)
	var health_fx := salve.fx
	var mana_fx := tea.fx
	if not _expect(health_fx != null and mana_fx != null and health_fx.visible and mana_fx.visible
			and health_fx.global_position.is_equal_approx(_source.global_position)
			and mana_fx.global_position.is_equal_approx(_target.global_position), "VFX-13: эффекты видны на обоих героях"):
		return
	_source.remove_modifier(salve)
	_target.damaged.connect(func(_unit: Unit, _amount: float, _from: Unit, _type: int) -> void:
		if tea.is_expired():
			ITEM_FX.interrupt(mana_fx), CONNECT_ONE_SHOT)
	_target.take_damage(5.0, _source, Unit.DamageType.PURE)
	if not _expect(health_fx.is_stopping() and health_fx.visible and mana_fx.is_stopping() and not mana_fx.visible,
			"VFX-13: удар гасит мгновенно, обычное снятие затухает"):
		return
	await create_timer(0.45).timeout
	if not _expect(not is_instance_valid(health_fx) and not is_instance_valid(mana_fx), "VFX-13: эффекты удаляются"):
		return
	if _game.fog != null:
		_target.global_position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
		await create_timer(0.35).timeout
		var hidden := _apply(_target, &"mana_tea", ITEM_FX.tea).fx
		if not _expect(hidden != null and not hidden.visible, "VFX-13: туман скрывает вражеский эффект"):
			return
	print("VFX-13: OK (%s)" % ["river" if river else "high ground"])
	quit()
