class_name MatchOverlay
extends Control
## Экраны поверх матча: пауза (Esc) и конец матча.
##
##   Пауза — игра замирает: «Продолжить», «Сдаться», «В главное меню», «Выйти из игры».
##   Конец матча — когда падает трон: камера показывает разрушенный трон, затем
##   «ПОБЕДА» / «ПОРАЖЕНИЕ», таблица героев (уровень, убийства/смерти, добито/денаи,
##   золото), разрушенные башни и кнопки «Сыграть ещё» и «В главное меню».
##
## Работает и на паузе (process_mode = ALWAYS), сама ставит игру на паузу.

const MENU_SCENE := "res://scenes/menu.tscn"
const GAME_SCENE := "res://scenes/main.tscn"
## Сколько секунд смотрим на рушащийся трон перед итогами.
const END_DELAY := 2.5
const SURRENDER_DELAY := 0.6

const COLOR_GOLD := Color(0.86, 0.74, 0.48)
const COLOR_TEXT := Color(0.90, 0.88, 0.84)
const COLOR_DIM := Color(0.58, 0.58, 0.56)
const COLOR_PANEL := Color(0.04, 0.05, 0.06, 0.94)
const COLOR_EDGE := Color(0.30, 0.27, 0.22)
const COLOR_VICTORY := Color(0.95, 0.80, 0.40)
const COLOR_DEFEAT := Color(0.90, 0.28, 0.22)
const COLOR_GREEN := Color(0.17, 0.44, 0.19)
const COLOR_GREEN_EDGE := Color(0.50, 0.80, 0.42)
const TEAM_COLORS := {
	Unit.Team.DAWN: Color(0.40, 0.85, 0.40),
	Unit.Team.DUSK: Color(0.90, 0.35, 0.30),
}
const TEAM_NAMES := {
	Unit.Team.DAWN: "ЗАРЯ",
	Unit.Team.DUSK: "МГЛА",
}

var game: Game = null
var is_paused := false
var is_finished := false

var _font: SystemFont = null
var _dim: ColorRect = null
var _pause_panel: Control = null
var _end_panel: Control = null


func setup(p_game: Game) -> void:
	game = p_game
	game.game_over.connect(_on_game_over)


func _ready() -> void:
	# Узел висит прямо в CanvasLayer: растягиваем на весь экран вместе с отступами.
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	process_mode = Node.PROCESS_MODE_ALWAYS
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Copperplate", "Optima", "Georgia", "serif"])
	_font.font_weight = 600

	_dim = ColorRect.new()
	_dim.color = Color(0, 0, 0, 0.55)
	_dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_dim.mouse_filter = Control.MOUSE_FILTER_STOP  # клики не проходят в игру
	_dim.visible = false
	add_child(_dim)
	_pause_panel = _build_pause_panel()
	_pause_panel.visible = false
	add_child(_pause_panel)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo \
			and event.physical_keycode == KEY_ESCAPE and not is_finished:
		set_paused(not is_paused)
		get_viewport().set_input_as_handled()


func set_paused(paused: bool) -> void:
	if is_finished:
		return
	is_paused = paused
	get_tree().paused = paused
	_dim.visible = paused
	_pause_panel.visible = paused


# --- Конец матча ----------------------------------------------------------------------

func _on_game_over(winner: Unit.Team) -> void:
	_finish(winner, END_DELAY, true)


## Сдаться: поражение команды игрока.
func surrender() -> void:
	if game == null or game.is_game_over:
		return
	set_paused(false)
	var loser := _player_team()
	game.is_game_over = true
	game.winner = MapLayout.get_enemy_team(loser)
	_finish(game.winner, SURRENDER_DELAY, false)
	game.game_over.emit(game.winner)


func _finish(winner: Unit.Team, delay: float, show_core: bool) -> void:
	if is_finished:
		return
	is_finished = true
	is_paused = false
	_pause_panel.visible = false
	_dim.visible = false
	# Камера — на разрушенный трон проигравших.
	if show_core and game != null and game.camera_rig != null:
		var loser := MapLayout.get_enemy_team(winner)
		game.camera_rig.follow_target = null
		game.camera_rig.focus_on(MapLayout.get_core_position(loser))
	await get_tree().create_timer(delay).timeout
	get_tree().paused = true
	_show_end_screen(winner)


func _show_end_screen(winner: Unit.Team) -> void:
	_dim.visible = true
	_dim.color = Color(0, 0, 0, 0.0)
	var victory := winner == _player_team()
	_end_panel = _build_end_panel(winner, victory)
	add_child(_end_panel)

	var tween := create_tween().set_parallel()
	tween.tween_property(_dim, "color:a", 0.7, 0.6)
	_end_panel.modulate.a = 0.0
	tween.tween_property(_end_panel, "modulate:a", 1.0, 0.6)
	var banner := _end_panel.get_node("Column/Banner") as Control
	banner.pivot_offset = banner.size * 0.5
	banner.scale = Vector2.ONE * 1.6
	tween.tween_property(banner, "scale", Vector2.ONE, 0.7).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _build_end_panel(winner: Unit.Team, victory: bool) -> Control:
	var root := Control.new()
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var column := VBoxContainer.new()
	column.name = "Column"
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 14)
	_place(column, Control.PRESET_CENTER, Rect2(-420.0, -330.0, 840.0, 660.0))
	root.add_child(column)

	var banner := _label("ПОБЕДА" if victory else "ПОРАЖЕНИЕ", 72, COLOR_VICTORY if victory else COLOR_DEFEAT, _font)
	banner.name = "Banner"
	banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	banner.add_theme_constant_override("shadow_offset_y", 3)
	banner.add_theme_constant_override("shadow_outline_size", 8)
	column.add_child(banner)
	var subtitle := _label("%s побеждает  ·  %s" % [TEAM_NAMES[winner].capitalize(), Game.format_time(maxf(0.0, game.match_time))],
		18, COLOR_TEXT)
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(subtitle)
	column.add_child(_spacer(10.0))

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(COLOR_PANEL, COLOR_EDGE, 20))
	column.add_child(panel)
	var table := VBoxContainer.new()
	table.add_theme_constant_override("separation", 6)
	panel.add_child(table)
	for team in [winner, MapLayout.get_enemy_team(winner)]:
		_add_team_rows(table, team, team == winner)

	column.add_child(_spacer(10.0))
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 24)
	buttons.add_child(_button("СЫГРАТЬ ЕЩЁ", true, func() -> void: _change_scene(GAME_SCENE)))
	buttons.add_child(_button("В ГЛАВНОЕ МЕНЮ", false, func() -> void: _change_scene(MENU_SCENE)))
	column.add_child(buttons)
	return root


func _add_team_rows(table: VBoxContainer, team: Unit.Team, won: bool) -> void:
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 12)
	header.add_child(_label(TEAM_NAMES[team], 20, TEAM_COLORS[team], _font))
	if won:
		header.add_child(_label("победа", 13, COLOR_GOLD))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(spacer)
	header.add_child(_label("Разрушено башен: %d" % _towers_destroyed_by(team), 13, COLOR_DIM))
	table.add_child(header)

	var grid := GridContainer.new()
	grid.columns = 6
	grid.add_theme_constant_override("h_separation", 26)
	grid.add_theme_constant_override("v_separation", 4)
	for title in ["Герой", "Уровень", "Убийства", "Смерти", "Добито / денаи", "Золото"]:
		grid.add_child(_label(title, 12, COLOR_DIM))
	for node in get_tree().get_nodes_in_group("heroes"):
		var hero := node as Hero
		if hero == null or hero.team != team:
			continue
		var color := COLOR_GOLD if hero.is_player else COLOR_TEXT
		var name_label := _label(hero.unit_name + ("  (вы)" if hero.is_player else ""), 16, color)
		name_label.custom_minimum_size.x = 220.0
		grid.add_child(name_label)
		grid.add_child(_label(str(hero.level), 16, COLOR_TEXT))
		grid.add_child(_label(str(hero.kills), 16, COLOR_TEXT))
		grid.add_child(_label(str(hero.deaths), 16, COLOR_TEXT))
		grid.add_child(_label("%d / %d" % [hero.last_hits, hero.denies], 16, COLOR_TEXT))
		grid.add_child(_label(str(hero.gold), 16, Color(1.0, 0.82, 0.3)))
	table.add_child(grid)
	var line := ColorRect.new()
	line.color = COLOR_EDGE
	line.custom_minimum_size.y = 1.0
	table.add_child(line)


## Сколько вражеских башен разрушила команда.
func _towers_destroyed_by(team: Unit.Team) -> int:
	var count := 0
	if game == null:
		return 0
	for tower in game.towers:
		if is_instance_valid(tower) and tower.team != team and tower.is_dead:
			count += 1
	return count


func _player_team() -> Unit.Team:
	if game != null and game.player_hero != null:
		return game.player_hero.team
	return Unit.Team.DAWN


func _change_scene(path: String) -> void:
	get_tree().paused = false
	get_tree().change_scene_to_file(path)


# --- Пауза ----------------------------------------------------------------------------

func _build_pause_panel() -> Control:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(COLOR_PANEL, COLOR_EDGE, 28))
	_place(panel, Control.PRESET_CENTER, Rect2(-190.0, -235.0, 380.0, 470.0))
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 14)
	panel.add_child(column)
	var title := _label("ПАУЗА", 34, COLOR_GOLD, _font)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(title)
	column.add_child(_spacer(6.0))
	column.add_child(_button("ПРОДОЛЖИТЬ", true, func() -> void: set_paused(false)))
	column.add_child(_button("НАСТРОЙКИ", false, func() -> void: SettingsWindow.open_in(self)))
	column.add_child(_button("СДАТЬСЯ", false, surrender))
	column.add_child(_button("В ГЛАВНОЕ МЕНЮ", false, func() -> void: _change_scene(MENU_SCENE)))
	column.add_child(_button("ВЫЙТИ ИЗ ИГРЫ", false, func() -> void: get_tree().quit()))
	var hint := _label("Esc — вернуться в игру", 12, COLOR_DIM)
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(hint)
	return panel


# --- Оформление -----------------------------------------------------------------------

func _button(text: String, primary: bool, on_press: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(300.0, 54.0)
	button.add_theme_font_override("font", _font)
	button.add_theme_font_size_override("font_size", 20)
	button.add_theme_color_override("font_color", Color(0.95, 1.0, 0.92) if primary else COLOR_TEXT)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	var normal := _box(COLOR_GREEN if primary else Color(0.10, 0.11, 0.12, 0.95),
		COLOR_GREEN_EDGE if primary else COLOR_EDGE, 0)
	normal.set_border_width_all(2 if primary else 1)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = normal.bg_color.lightened(0.15)
	hover.border_color = COLOR_GREEN_EDGE if primary else COLOR_GOLD
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = normal.bg_color.darkened(0.2)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.pressed.connect(on_press)
	return button


func _label(text: String, font_size: int, color: Color, font: Font = null) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	label.add_theme_constant_override("shadow_offset_y", 1)
	if font != null:
		label.add_theme_font_override("font", font)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _spacer(height: float) -> Control:
	var spacer := Control.new()
	spacer.custom_minimum_size.y = height
	spacer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return spacer


func _box(color: Color, edge: Color, padding := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_content_margin_all(padding)
	return style


func _place(control: Control, preset: Control.LayoutPreset, rect: Rect2) -> void:
	control.set_anchors_preset(preset)
	control.offset_left = rect.position.x
	control.offset_top = rect.position.y
	control.offset_right = rect.end.x
	control.offset_bottom = rect.end.y
