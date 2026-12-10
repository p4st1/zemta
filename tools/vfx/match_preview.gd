extends SceneTree
## Загружает игровую карту для стендов с управляемыми юнитами и камерой.

const MATCH := preload("res://scenes/main.tscn")
const PLATEAU := Vector3(-48.0, 0.0, 48.0)
const RIVER := Vector3.ZERO

var _game: Game
var _source: Hero
var _target: Hero


func _start_match(hero: String, enemy: String, center: Vector3) -> void:
	_game = MATCH.instantiate() as Game
	Game.chosen_hero = hero
	Game.chosen_enemies = [enemy]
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


func _wait_for_screen() -> void:
	while _game.screen_fx.get_black_alpha() > 0.0:
		await process_frame


func _capture(path: String) -> void:
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.resize(768, 432, Image.INTERPOLATE_LANCZOS)
	var result := image.save_png(path)
	print("Screenshot %s (%s)" % [path, error_string(result)])
	quit(0 if result == OK else 1)


func _arg_value(prefix: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return arg.trim_prefix(prefix)
	return ""


func _expect(condition: bool, message: String) -> bool:
	if not condition:
		push_error(message)
		quit(1)
	return condition
