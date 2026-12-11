extends "res://tools/vfx/match_preview.gd"
## Туман войны: край обзора героя с камеры заданной высоты, на месте или в движении.
##
##   Godot --path . --script tools/vfx/fog_preview.gd -- --capture=/tmp/fog.png --height=18
##   ... --moving --capture=/tmp/fog_frames — герой бежит к краю и обратно, кадры в папку
##                    (30 в секунду): видно, как край открывается и затягивается.

## Герой на миде своей стороны: круглый край обзора лежит на ровной линии, его режут деревья.
const SPOT := Vector3(-30.0, 0.0, 30.0)
## В какую сторону от героя искать край тумана: камера смотрит на первую точку в тумане.
const LOOK := Vector3(1.0, 0.0, 0.7)
const RUN_SPEED := 3.2
const RUN_TIME := 4.0


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await _start_match("rock_star", "arya", SPOT)
	var height := _arg_value("--height=")
	var moving := "--moving" in OS.get_cmdline_user_args()
	_target.global_position = Terrain.on_ground(MapLayout.mirror(PLATEAU))
	_source.global_position = Terrain.on_ground(SPOT)
	_game.camera_rig.follow_target = null
	_game.camera_rig.set_height(float(height) if not height.is_empty() else 18.0)
	await _wait_for_screen()
	await create_timer(0.3).timeout
	var edge := SPOT
	while _game.fog.is_point_visible(edge) and edge.distance_to(SPOT) < 30.0:
		edge += LOOK.normalized() * 0.5
	_game.camera_rig.focus_on(edge)
	await create_timer(0.5).timeout
	var capture := _arg_value("--capture=")
	if not moving:
		# Полный размер: край тумана — мелкая деталь, уменьшение его съедает.
		await RenderingServer.frame_post_draw
		var result := root.get_texture().get_image().save_png(capture)
		print("Screenshot %s (%s)" % [capture, error_string(result)])
		quit(0 if result == OK else 1)
		return
	# Герой бежит к краю и обратно: перед ним туман открывается, позади — затягивается.
	# Кадры (30 в секунду игрового времени) — PNG в папку --capture=, из них собирается GIF.
	var direction := LOOK.normalized()
	var frame := 0
	var time := 0.0
	var shot := 0.0
	while time < RUN_TIME:
		await process_frame
		var delta := get_root().get_process_delta_time()
		time += delta
		var way := 1.0 if time < RUN_TIME * 0.5 else -1.0
		_source.global_position = Terrain.on_ground(_source.global_position + direction * way * RUN_SPEED * delta)
		if time >= shot:
			shot += 1.0 / 30.0
			await RenderingServer.frame_post_draw
			var image := root.get_texture().get_image()
			image.resize(800, 450, Image.INTERPOLATE_BILINEAR)
			image.save_png(capture.path_join("%03d.png" % frame))
			frame += 1
	print("Screenshot %s (%d frames)" % [capture, frame])
	quit()
