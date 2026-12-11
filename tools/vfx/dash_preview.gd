extends "res://tools/vfx/match_preview.gd"
## Стенд эффекта рывка во время полёта на двух ярусах карты.

const DIRECTION := Vector3.RIGHT
const FADE_TIME := 0.5


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var river := "--river" in args
	var check := "--check" in args
	await _start_match("hummingbird", "hummingbird" if check else "tyler", RIVER if river else PLATEAU)
	_source.set_physics_process(false)
	_target.set_physics_process(false)
	var start := _source.global_position
	var finish := Terrain.on_ground(start + DIRECTION * 5.0)
	if check:
		await _check(start, finish, river)
		return

	var height := _arg_value("--height=")
	if height.is_valid_float():
		_game.camera_rig.set_height(clampf(height.to_float(), 18.0, 46.0))
	var capture := _arg_value("--capture=")
	var phase := _arg_value("--frame=")
	await _wait_for_screen()
	while true:
		_source.global_position = start
		_source.rotation.y = -PI * 0.5
		(_source as Hummingbird).model.play_dash()
		var fx := HummingbirdFx.dash_start(_source, DIRECTION)
		var flight := create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
		flight.tween_property(_source, "global_position", finish, Hummingbird.SwiftDash.DASH_TIME)
		if not capture.is_empty() and phase != "end" and phase != "fade":
			if phase != "start":
				await create_timer(0.12, true, true).timeout
			await _capture(capture)
			return
		await flight.finished
		fx.stop(FADE_TIME)
		HummingbirdFx.dash_heal(_source)
		if not capture.is_empty():
			if phase == "fade":
				await create_timer(0.20).timeout
			await _capture(capture)
			return
		await create_timer(1.0).timeout


func _check(start: Vector3, finish: Vector3, river: bool) -> void:
	var fx := HummingbirdFx.dash_start(_source, DIRECTION)
	if not _expect(fx != null and fx.has_node("DashAirRing0"), "VFX-19: кольцо есть на старте"):
		return
	var trail := fx.get_node("DashTrail") as MeshInstance3D
	var trail_material := trail.material_override
	var first_ring := fx.get_node("DashAirRing0") as Fx
	var wave := first_ring.get_child(0) as MeshInstance3D
	if not _expect(first_ring.visible and absf(first_ring.global_position.y - start.y - 1.48) < 0.02
			and absf(first_ring.global_basis.z.dot(DIRECTION)) > 0.99,
			"VFX-19: первое кольцо поперёк пути на высоте тела"):
		return
	if not _expect(wave.get_aabb().size.z > 0.08, "VFX-19: мягкий объём кольца виден сбоку"):
		return
	await create_timer(0.08).timeout
	_source.global_position = start.lerp(finish, 0.5)
	await create_timer(0.03).timeout
	if not _expect(trail.visible and trail.mesh.get_surface_count() == 1
			and absf(trail.get_aabb().end.x - 2.5) < 0.02 and _ring_count(fx) == 2,
			"VFX-19: в середине рывка след уже дошёл до героя и видно два кольца"):
		return

	await create_timer(0.09).timeout
	_source.global_position = finish
	fx.stop(FADE_TIME)
	HummingbirdFx.dash_heal(_source)
	var heal := _game.units_root.get_node_or_null("DashHeal") as Fx
	if not _expect(heal != null and heal.global_position.is_equal_approx(finish) and _ring_count(fx) == 3,
			"VFX-19: последнее кольцо на пути, лечение в точке остановки"):
		return
	await create_timer(0.10).timeout
	var second := HummingbirdFx.dash_start(_source, -DIRECTION)
	if not _expect(is_instance_valid(fx) and second != null and second.name != fx.name,
			"VFX-19: второй заряд запускается, пока первый след ещё гаснет"):
		return
	_source.global_position = finish.lerp(start, 0.2)
	second.stop(FADE_TIME)
	await create_timer(0.03).timeout
	var interrupted := second.get_node("DashTrail") as MeshInstance3D
	if not _expect(absf(trail.get_aabb().end.x - 5.0) < 0.02
			and absf(interrupted.get_aabb().position.x + 1.0) < 0.02 and _ring_count(second) == 1,
			"VFX-19: остановленные следы заканчиваются в фактических точках"):
		return
	var blocked := HummingbirdFx.dash_start(_source, DIRECTION)
	blocked.stop(FADE_TIME)
	HummingbirdFx.dash_heal(_source)
	await create_timer(0.03).timeout
	var block_heals := _game.units_root.find_children("DashHeal*", "Node3D", false, false)
	var block_heal := block_heals.back() as Fx if not block_heals.is_empty() else null
	if not _expect(not (blocked.get_node("DashTrail") as MeshInstance3D).visible
			and _ring_count(blocked) == 1 and block_heal != null
			and block_heal.global_position.is_equal_approx(_source.global_position),
			"VFX-19: рывок на месте оставляет кольцо и лечение"):
		return
	await create_timer(0.60).timeout
	if not _expect(not is_instance_valid(fx) and not is_instance_valid(second)
			and not is_instance_valid(blocked) and not _game.units_root.has_node("DashHeal"),
			"VFX-19: шлейфы, кольца и лечение удаляются"):
		return

	if not await _check_death() or not await _check_enemy(trail_material):
		return
	_source.set_process(false)
	_target.set_process(false)
	for hero: Hero in [_source, _target]:
		for child in hero.get_children():
			if child is AudioStreamPlayer3D:
				child.stop()
	await create_timer(0.20).timeout
	print("VFX-19: OK (%s, fog=%s)" % ["river" if river else "high ground", _game.fog != null])
	quit()


func _check_death() -> bool:
	var fx := HummingbirdFx.dash_start(_source, DIRECTION)
	_source.is_dead = true
	HummingbirdFx.dash_heal(_source)
	await create_timer(0.03).timeout
	_source.is_dead = false
	return _expect(fx.is_stopping() and not _game.units_root.has_node("DashHeal"),
		"VFX-19: смерть останавливает шлейф без вспышки лечения")


func _check_enemy(trail_material: Material) -> bool:
	var hidden := Terrain.on_ground(MapLayout.mirror(PLATEAU))
	_target.global_position = hidden
	await create_timer(0.55).timeout
	var enemy := HummingbirdFx.dash_start(_target, DIRECTION)
	_target.global_position = Terrain.on_ground(hidden + DIRECTION * 3.0)
	enemy.stop(FADE_TIME)
	HummingbirdFx.dash_heal(_target)
	await create_timer(0.03).timeout
	var shown := _game.fog == null
	var heal := _game.units_root.get_node_or_null("DashHeal") as Fx
	var trail := enemy.get_node("DashTrail") as MeshInstance3D
	if not _expect(trail.material_override == trail_material, "VFX-19: цвет шлейфа един для обеих команд"):
		return false
	if not _expect(_ring_count(enemy) == 3 and trail.visible == shown
			and heal != null and heal.visible == shown,
			"VFX-19: туман скрывает вражеский шлейф и лечение"):
		return false
	for ring in enemy.find_children("DashAirRing*", "Node3D", false, false):
		if not _expect((ring as Fx).visible == shown, "VFX-19: туман скрывает вражеские кольца"):
			return false
	if not shown:
		return await _check_fog_boundary(hidden)
	return true


func _check_fog_boundary(hidden: Vector3) -> bool:
	var origin := _source.global_position
	var direction := Vector3(hidden.x - origin.x, 0.0, hidden.z - origin.z).normalized()
	for i in ceili(origin.distance_to(hidden) * 2.0):
		var start := Terrain.on_ground(origin + direction * (0.5 * float(i)))
		var finish := Terrain.on_ground(start + direction * 3.5)
		if not _game.fog.is_point_visible(start + direction) or _game.fog.is_point_visible(finish):
			continue
		_target.global_position = start
		var fx := HummingbirdFx.dash_start(_target, direction)
		_target.global_position = finish
		fx.stop(FADE_TIME)
		await create_timer(0.03).timeout
		return _expect((fx.get_node("DashTrail") as MeshInstance3D).visible,
			"VFX-19: у границы тумана освещённая часть шлейфа остаётся видимой")
	return _expect(false, "VFX-19: стенд не нашёл границу тумана")


func _ring_count(fx: Fx) -> int:
	return fx.find_children("DashAirRing*", "Node3D", false, false).size()
