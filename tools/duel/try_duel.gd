extends Node
## Проба окна дуэли без MOBA:
##   Godot --path . res://tools/duel/try_duel.tscn            — игрок A против ИИ
##   Godot --path . res://tools/duel/try_duel.tscn -- ai      — ИИ против ИИ
##   ... -- level=1.0                                          — сложность ИИ (0..1)
## Игрок — A (WASD + U/J/I/K/L), бомба у A (B,F+U). После боя через секунду — новый.
## Esc — выход.

var _watch := false
var _level := 0.5


func _ready() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg == "ai":
			_watch = true
		elif arg.begins_with("level="):
			_level = clampf(float(arg.get_slice("=", 1)), 0.0, 1.0)
	_start()


func _start() -> void:
	var duel := DuelMatch.new()
	duel.match_seed = randi()
	duel.fighters[0].has_bomb = true
	var window := DuelWindow.new()
	window.setup(duel, -1 if _watch else 0)
	window.set_fighters(["Тайно Дернул", "Соперник"] as Array[String],
		[load("res://assets/heroes/tyler/portrait.png"), DuelWindow.variant_portrait("opponent")] as Array[Texture2D])
	for side in 2:
		if _watch or side == 1:
			window.input_sources[side] = DuelAI.new(duel, side, _level).next_input
	window.finished.connect(func(result: Dictionary) -> void:
		print("Итог: ", result)
		get_tree().create_timer(1.0).timeout.connect(_start))
	add_child(window)


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_tree().quit()
