extends SceneTree
## Бенчмарк: матч 2×2, все четверо — боты. Печатает время кадра (среднее, p50/p95/p99,
## кадры дольше 33 мс) по окнам в 30 с игрового времени и итог.
##
## Только логика (рендера нет, один тик физики на кадр):
##   Godot --headless --fixed-fps 60 --path . --script tools/bench/frametime.gd -- --simtime=300
## С отрисовкой (предматчевое ожидание проматывается):
##   Godot --disable-vsync --path . --script tools/bench/frametime.gd -- --simtime=150
## Камера по умолчанию висит над центром мида (там дерутся волны) — так замеры отрисовки
## можно сравнивать между запусками. --camera=free оставляет её как в игре.
func _initialize() -> void:
	var t := 120.0
	var fixed_camera := true
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--simtime="): t = arg.split("=")[1].to_float()
		if arg == "--camera=free": fixed_camera = false
	Game.chosen_hero = "inkwell"; Game.chosen_mode = Game.MODE_2V2; Game.chosen_ally = "authority"
	change_scene_to_file("res://scenes/main.tscn")
	var game: Game = null
	for i in 3000:
		await process_frame
		if Game.instance != null and Game.instance.enemy_hero != null: game = Game.instance; break
	var me := game.player_hero
	var bot_me := HeroBot.new(); bot_me.name = "Bot"; me.add_child(bot_me); bot_me.setup(me)
	for h in ([me, game.ally_hero] + game.enemy_heroes).filter(func(h): return h != null): h.add_experience(3000)
	var windowed := DisplayServer.get_name() != "headless"
	if fixed_camera:
		game.camera_rig.edge_pan_enabled = false
		game.camera_rig.follow_target = null
		game.camera_rig.focus_on(Vector3.ZERO)
	if windowed:
		Engine.time_scale = 6.0
		while game.match_time < -1.0: await process_frame
		Engine.time_scale = 1.0
	var window := 30.0
	var next := game.match_time + window
	var times: Array[float] = []
	var all: Array[float] = []
	var last := Time.get_ticks_usec()
	while game.match_time < t:
		await process_frame
		var now := Time.get_ticks_usec()
		var ms := (now - last) / 1000.0
		last = now
		times.append(ms); all.append(ms)
		if game.match_time >= next:
			next += window
			_report(Game.format_time(game.match_time), times, get_nodes_in_group("units").size())
			times.clear()
	_report("ALL", all, 0)
	quit()

func _report(label: String, times: Array[float], units: int) -> void:
	var s := times.duplicate(); s.sort()
	var avg := 0.0
	for x in s: avg += x
	avg /= maxf(s.size(), 1)
	var p := func(q: float) -> float: return s[mini(int(q * s.size()), s.size() - 1)]
	var long := s.filter(func(x): return x > 33.3).size()
	printerr("[%s] avg %.1f ms (%.0f fps)  p50 %.1f  p95 %.1f  p99 %.1f  max %.1f  frames>33ms %d  units %d" % [
		label, avg, 1000.0 / avg, p.call(0.5), p.call(0.95), p.call(0.99), s[-1], long, units])
