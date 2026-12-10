extends SceneTree
## Стенд «Мыла» на игровой карте. Запуск и параметры описаны в отчёте VFX-01.

const MATCH := preload("res://scenes/main.tscn")
const TERRAIN_POINTS := {
	"high": Vector3(-48.0, 0.0, 48.0),
	"river": Vector3.ZERO,
}

var _game: Game
var _source: Hero
var _target: Hero


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var in_river := "--river" in args
	var center: Vector3 = TERRAIN_POINTS["river" if in_river else "high"]
	_game = MATCH.instantiate() as Game
	_game.chosen_hero = "tyler"
	_game.chosen_enemies = ["arya"]
	root.add_child(_game)
	current_scene = _game
	if not _game.is_map_ready:
		await _game.map_ready
	_source = _game.player_hero
	_target = _game.enemy_hero
	_game.set_physics_process(false)
	_game.match_time = 30.0
	_game.creep_spawner.enabled = false
	for tower in _game.towers:
		tower.set_physics_process(false)
	for fountain: Fountain in _game.fountains.values():
		fountain.set_physics_process(false)
	_game.camera_rig.edge_pan_enabled = false
	_game.camera_rig.focus_on(center)
	_game.camera_rig.set_height(18.0)
	_source.global_position = Terrain.on_ground(center + Vector3(-3.2, 0.0, 0.0))
	_target.global_position = Terrain.on_ground(center + Vector3(3.2, 0.0, 0.0))
	await create_timer(0.35).timeout
	if "--check" in args:
		await _check(in_river)
		return
	var capture := ""
	for arg in args:
		if arg.begins_with("--capture="):
			capture = arg.trim_prefix("--capture=")
	while _game.screen_fx.get_black_alpha() > 0.0:
		await process_frame
	while true:
		_apply_mark(_target, _source, 2.8)
		await create_timer(0.5).timeout
		var shot := _launch(_source, _target)
		if not capture.is_empty():
			if in_river:
				await shot.tree_exited
			await create_timer(0.12 if in_river else 0.18).timeout
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			image.resize(768, 432, Image.INTERPOLATE_LANCZOS)
			var result := image.save_png(capture)
			print("VFX-01: screenshot %s (%s)" % [capture, error_string(result)])
			quit(0 if result == OK else 1)
			return
		await create_timer(2.6).timeout


func _apply_mark(target: Unit, source: Unit, duration: float) -> Modifier:
	var mark := Modifier.new(&"preview_soap", source, duration) \
		.as_debuff(Tyler.SOAP_COLOR).with_fx(TylerFx.soap_mark.bind(source))
	mark.apply_to(target)
	return mark


func _launch(source: Unit, target: Unit) -> Projectile:
	var shot := Projectile.launch(source, target, Tyler.Soap.THROW_SPEED, 0.0, Unit.DamageType.PURE,
		func(_hit: Unit, projectile: Projectile) -> void: TylerFx.soap_impact(projectile),
		Tyler.SOAP_COLOR, 0.14)
	TylerFx.dress_soap(shot)
	return shot


func _check(in_river: bool) -> void:
	var mark := _apply_mark(_target, _source, 2.0)
	var fx := mark.fx
	var expected_height := MapLayout.RIVER_BED if in_river else MapLayout.HIGH_GROUND
	if not _expect(fx != null and fx.visible and absf(fx.global_position.y - expected_height) < 0.25,
			"видимая метка стоит на своём ярусе"):
		return
	_target.global_position.z += 0.4
	await process_frame
	await process_frame
	if not _expect(fx.global_position.is_equal_approx(_target.global_position), "метка следует за целью"):
		return
	var shot := _launch(_source, _target)
	var soap := shot.get_node_or_null("SoapFlight") as Fx
	if not _expect(soap != null and soap.visible and not shot.get_node("Visual").visible,
			"брусок заменяет стандартный шар"):
		return
	var bar := soap.get_node("Bar") as Node3D
	var rotation_before := bar.rotation
	await create_timer(0.1).timeout
	if not _expect(not bar.rotation.is_equal_approx(rotation_before), "брусок кувыркается"):
		return
	await shot.tree_exited
	var foam := _game.units_root.get_node_or_null("SoapImpact") as Fx
	if not _expect(foam != null and foam.visible and foam.global_position.distance_to(
			_target.global_position + Vector3.UP) < 0.1, "пена появляется в точке попадания"):
		return
	mark.expire()
	await create_timer(1.0).timeout
	if not _expect(not is_instance_valid(fx) and not is_instance_valid(foam) and not is_instance_valid(soap),
			"метка, брусок и пена удаляются"):
		return
	if _game.fog != null:
		_source.global_position = Terrain.on_ground(Vector3(-8.0, 0.0, 30.0))
		_target.global_position = Terrain.on_ground(Vector3(38.0, 0.0, -38.0))
		var hidden_target := Unit.new()
		hidden_target.team = Unit.Team.DAWN
		# Нейтральная к обзору копия цели: без регистрации в группе юнитов.
		_game.units_root.add_child(hidden_target)
		hidden_target.remove_from_group("units")
		hidden_target.global_position = _target.global_position + Vector3(2.0, 0.0, 0.0)
		await create_timer(0.35).timeout
		var hidden_mark := _apply_mark(_target, _source, 2.0)
		var hidden_shot := _launch(_target, hidden_target)
		if not _expect(not hidden_mark.fx.visible and not hidden_shot.get_node("SoapFlight").visible,
				"туман скрывает метку и вражеский брусок"):
			return
		await hidden_shot.tree_exited
		var hidden_foam := _game.units_root.get_node_or_null("SoapImpact") as Fx
		if not _expect(hidden_foam != null and not hidden_foam.visible, "туман скрывает вражескую пену"):
			return
	print("VFX-01: OK (%s, fog=%s)" % ["river" if in_river else "high ground", _game.fog != null])
	quit()


func _expect(condition: bool, message: String) -> bool:
	if not condition:
		push_error("VFX-01: " + message)
		quit(1)
	return condition
