class_name MatchFinder
extends Control
## Кнопка «ИГРАТЬ» в главном меню и всё, что до выбора героя:
##
##   «ИГРАТЬ»     — справа выдвигается панель: режим (1 на 1 / 2 на 2) и галочка
##                  «Против ботов», а сама кнопка становится «НАЙТИ МАТЧ».
##                  «✕» на кнопке или Esc — спрятать панель.
##   ПОИСК        — на кнопке время поиска, «✕» — отменить. Виден на любой вкладке меню.
##                  С ботами матч находится за пару секунд; без ботов (онлайн) пока никого нет.
##   МАТЧ НАЙДЕН  — окно с таймером: «ПРИНЯТЬ» / «ОТКЛОНИТЬ». Боты принимают сами.
##                  Все приняли — сигнал accepted, меню начинает выбор героя (MatchSetup).
##                  Отклонил или не успел — обратно в меню.
##
## Режим хранит меню (MainMenu.selected_mode / _set_mode), галочку — vs_bots.

signal accepted(mode: String)

enum State { IDLE, PANEL, SEARCHING, FOUND }

## С ботами матч «находится» за столько секунд.
const BOT_SEARCH_TIME := Vector2(2.0, 4.0)
## Сколько секунд даётся на «ПРИНЯТЬ».
const ACCEPT_TIME := 15.0
## Боты жмут «ПРИНЯТЬ» через столько секунд после появления окна.
const BOT_ACCEPT_DELAY := Vector2(0.3, 1.4)
## Пауза между «все приняли» и выбором героя: увидеть, что все на месте.
const ACCEPTED_PAUSE := 0.8
const PANEL_WIDTH := 380.0
const SLIDE_TIME := 0.28
## Панель режима — над кнопкой «ИГРАТЬ», у правого края.
const PANEL_RECT := Rect2(-420.0, -146.0, PANEL_WIDTH, 0.0)
const COLOR_ACCEPTED := Color(0.40, 0.85, 0.40)

## Галочка «Против ботов»: запоминается, пока игра запущена.
static var vs_bots := true

var menu: MainMenu
var state: State = State.IDLE

var _play: Button = null
var _play_title: Label = null
var _play_sub: Label = null
var _cancel: Button = null

var _panel: PanelContainer = null
## 0 — панель на месте, PANEL_WIDTH + запас — уехала за правый край.
var _slide := 0.0
var _slide_tween: Tween = null
var _mode_buttons := {}  # режим -> Button
var _bots_check: CheckBox = null
var _online_hint: Label = null

var _search_time := 0.0
var _found_after := 0.0

var _dialog: ColorRect = null
var _accept_bar: ProgressBar = null
var _accept_button: Button = null
var _decline_button: Button = null
## Квадратики «принял» по местам матча: [0] — игрок, остальные — боты.
var _slots: Array[Panel] = []
var _bot_accept_at: Array[float] = []
var _dialog_time := 0.0
var _player_accepted := false
var _all_accepted_at := -1.0


func _init(p_menu: MainMenu) -> void:
	menu = p_menu


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_panel()
	_play = menu._play_button(_on_play_pressed, "ИГРАТЬ", "")
	_play_title = _play.get_child(0) as Label
	_play_sub = _play.get_node("Sub") as Label
	add_child(_play)
	_cancel = menu._flat_button("✕", 22)
	menu._place(_cancel, Control.PRESET_TOP_RIGHT, Rect2(-44.0, 4.0, 40.0, 36.0))
	_cancel.pressed.connect(_on_cross_pressed)
	_play.add_child(_cancel)
	_set_slide(_hidden_slide())
	refresh()


func _process(delta: float) -> void:
	match state:
		State.SEARCHING:
			_search_time += delta
			_play_sub.text = "%s · %s" % [MatchFinder.format_time(_search_time), describe(menu.selected_mode, vs_bots)]
			if vs_bots and _search_time >= _found_after:
				_show_found()
		State.FOUND:
			_tick_dialog(delta)


func _unhandled_input(event: InputEvent) -> void:
	if state == State.PANEL and event.is_action_pressed(&"ui_cancel"):
		_close_panel()
		get_viewport().set_input_as_handled()


## «1 на 1 · против ботов» / «2 на 2 · онлайн».
static func describe(mode: String, bots: bool) -> String:
	return ("2 на 2" if mode == Game.MODE_2V2 else "1 на 1") + (" · против ботов" if bots else " · онлайн")


static func format_time(seconds: float) -> String:
	var total := int(seconds)
	return "%d:%02d" % [total / 60, total % 60]


## Вкладка меню сменилась: панель режима — только на главной, поиск и окно — везде.
func set_home(is_home: bool) -> void:
	if not is_home and state == State.PANEL:
		_close_panel(true)
	visible = is_home or state == State.SEARCHING or state == State.FOUND


## Подписи и подсветка под текущий режим и галочку.
func refresh() -> void:
	for mode in _mode_buttons:
		_style_mode(_mode_buttons[mode], mode == menu.selected_mode)
	if _bots_check != null:
		_bots_check.set_pressed_no_signal(vs_bots)
	if _online_hint != null:
		_online_hint.visible = not vs_bots
	if state == State.IDLE or state == State.PANEL:
		_play_title.text = "НАЙТИ МАТЧ" if state == State.PANEL else "ИГРАТЬ"
		_play_sub.text = describe(menu.selected_mode, vs_bots)
	_cancel.visible = state == State.PANEL or state == State.SEARCHING
	_cancel.tooltip_text = "Отменить поиск" if state == State.SEARCHING else "Свернуть"


# --- Панель режима ---------------------------------------------------------------------

func _on_play_pressed() -> void:
	match state:
		State.IDLE:
			_open_panel()
		State.PANEL:
			_start_search()


## «✕» на кнопке: свернуть панель или отменить поиск.
func _on_cross_pressed() -> void:
	match state:
		State.PANEL:
			_close_panel()
		State.SEARCHING:
			cancel_search()


func _open_panel() -> void:
	state = State.PANEL
	_panel.visible = true
	_slide_to(0.0)
	refresh()


func _close_panel(instant := false) -> void:
	if state == State.PANEL:
		state = State.IDLE
		refresh()
	if instant:
		if _slide_tween != null:
			_slide_tween.kill()
		_set_slide(_hidden_slide())
	else:
		_slide_to(_hidden_slide())


func _hidden_slide() -> float:
	return PANEL_WIDTH + 80.0


func _slide_to(target: float) -> void:
	if _slide_tween != null:
		_slide_tween.kill()
	_slide_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_slide_tween.tween_method(_set_slide, _slide, target, SLIDE_TIME)


func _set_slide(value: float) -> void:
	_slide = value
	_panel.offset_left = PANEL_RECT.position.x + value
	_panel.offset_right = PANEL_RECT.end.x + value
	_panel.visible = value < _hidden_slide() - 1.0


func _build_panel() -> void:
	_panel = PanelContainer.new()
	_panel.add_theme_stylebox_override("panel", menu._box(MenuKit.COLOR_PANEL, MenuKit.COLOR_PANEL_EDGE, 18))
	menu._place(_panel, Control.PRESET_BOTTOM_RIGHT, PANEL_RECT)
	_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_panel.add_child(column)
	column.add_child(menu._label("РЕЖИМ ИГРЫ", 18, MenuKit.COLOR_GOLD, menu._title_font))

	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 10)
	column.add_child(modes)
	for entry in [[Game.MODE_1V1, "1 НА 1", "Центральная линия"], [Game.MODE_2V2, "2 НА 2", "С союзником"]]:
		var mode: String = entry[0]
		var button := _mode_button(entry[1], entry[2])
		button.pressed.connect(func() -> void:
			menu._set_mode(mode)
			refresh())
		modes.add_child(button)
		_mode_buttons[mode] = button

	_bots_check = CheckBox.new()
	_bots_check.text = "Против ботов"
	_bots_check.focus_mode = Control.FOCUS_NONE
	_bots_check.add_theme_font_size_override("font_size", 18)
	_bots_check.add_theme_color_override("font_color", MenuKit.COLOR_TEXT)
	_bots_check.add_theme_color_override("font_hover_color", Color.WHITE)
	_bots_check.add_theme_color_override("font_pressed_color", MenuKit.COLOR_TEXT)
	_bots_check.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	# Свои значки: стандартная пустая галочка на тёмной панели почти не видна.
	_bots_check.add_theme_icon_override("unchecked", _check_icon(false))
	_bots_check.add_theme_icon_override("checked", _check_icon(true))
	_bots_check.toggled.connect(func(on: bool) -> void:
		vs_bots = on
		menu._set_mode(menu.selected_mode))
	column.add_child(_bots_check)
	_online_hint = menu._wrapped("Сетевой игры пока нет: без ботов поиск никого не найдёт.", 13, MenuKit.COLOR_DIM)
	_online_hint.custom_minimum_size.x = PANEL_WIDTH - 36.0
	column.add_child(_online_hint)


## Квадрат галочки 22×22: золотая рамка; включена — золотая заливка и тёмная «птичка».
static func _check_icon(on: bool) -> Texture2D:
	const SIZE := 22
	var image := Image.create(SIZE, SIZE, false, Image.FORMAT_RGBA8)
	image.fill(Color(0, 0, 0, 0))
	var edge := MenuKit.COLOR_GOLD if on else MenuKit.COLOR_GOLD_DIM
	for i in SIZE:
		for t in 2:
			image.set_pixel(i, t, edge)
			image.set_pixel(i, SIZE - 1 - t, edge)
			image.set_pixel(t, i, edge)
			image.set_pixel(SIZE - 1 - t, i, edge)
	if on:
		image.fill_rect(Rect2i(4, 4, SIZE - 8, SIZE - 8), MenuKit.COLOR_GOLD)
		# «Птичка»: короткий штрих вниз-вправо, длинный вверх-вправо, толщиной 3 пикселя.
		var ink := Color(0.08, 0.07, 0.05)
		for x in range(6, 10):
			for w in 3:
				image.set_pixel(x, 10 + (x - 6) + w, ink)
		for x in range(9, 17):
			for w in 3:
				image.set_pixel(x, 13 - (x - 9) + w, ink)
	return ImageTexture.create_from_image(image)


func _mode_button(title: String, subtitle: String) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(166.0, 68.0)
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var title_label := menu._label(title, 22, MenuKit.COLOR_TEXT, menu._title_font)
	title_label.name = "Title"
	title_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title_label.offset_bottom = -16.0
	button.add_child(title_label)
	var sub := menu._label(subtitle, 12, MenuKit.COLOR_DIM)
	sub.name = "Sub"
	sub.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	sub.offset_top = -24.0
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	button.add_child(sub)
	return button


func _style_mode(button: Button, active: bool) -> void:
	var fill := Color(0.86, 0.74, 0.48, 0.16) if active else Color(1, 1, 1, 0.03)
	var edge := MenuKit.COLOR_GOLD if active else MenuKit.COLOR_PANEL_EDGE
	var normal := menu._box(fill, edge)
	var hover := menu._box(fill.lightened(0.1) if active else Color(1, 1, 1, 0.07), MenuKit.COLOR_GOLD_DIM if not active else edge)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", normal)
	(button.get_node("Title") as Label).add_theme_color_override("font_color",
		MenuKit.COLOR_GOLD if active else MenuKit.COLOR_TEXT)


func _green_button(text: String, font_size: int, min_size: Vector2) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = min_size
	button.text = text
	button.add_theme_font_override("font", menu._title_font)
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", Color(0.95, 1.0, 0.92))
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_disabled_color", Color(0.75, 0.92, 0.72))
	var normal := menu._box(MenuKit.COLOR_PLAY, MenuKit.COLOR_PLAY_EDGE)
	normal.set_border_width_all(2)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = MenuKit.COLOR_PLAY_HOVER
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = MenuKit.COLOR_PLAY.darkened(0.2)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.add_theme_stylebox_override("disabled", pressed)
	return button


# --- Поиск -----------------------------------------------------------------------------

func _start_search() -> void:
	_close_panel()
	state = State.SEARCHING
	_search_time = 0.0
	_found_after = randf_range(BOT_SEARCH_TIME.x, BOT_SEARCH_TIME.y)
	_play_title.text = "ПОИСК МАТЧА"
	refresh()


func cancel_search() -> void:
	if state != State.SEARCHING:
		return
	state = State.IDLE
	refresh()
	set_home(menu.screen == MainMenu.Screen.HOME)


# --- Матч найден -----------------------------------------------------------------------

func _show_found() -> void:
	state = State.FOUND
	visible = true
	_play_title.text = "МАТЧ НАЙДЕН"
	_play_sub.text = describe(menu.selected_mode, vs_bots)
	_cancel.visible = false
	_dialog_time = 0.0
	_player_accepted = false
	_all_accepted_at = -1.0

	_dialog = ColorRect.new()
	_dialog.color = Color(0.0, 0.0, 0.0, 0.62)
	_dialog.set_anchors_preset(Control.PRESET_FULL_RECT)
	_dialog.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_dialog)

	var box := PanelContainer.new()
	var style := menu._box(Color(0.05, 0.06, 0.07, 0.97), MenuKit.COLOR_GOLD_DIM, 28)
	style.set_border_width_all(2)
	style.shadow_color = Color(0, 0, 0, 0.7)
	style.shadow_size = 24
	box.add_theme_stylebox_override("panel", style)
	menu._place(box, Control.PRESET_CENTER, Rect2(-280.0, -150.0, 560.0, 0.0))
	box.grow_horizontal = Control.GROW_DIRECTION_BOTH
	box.grow_vertical = Control.GROW_DIRECTION_BOTH
	_dialog.add_child(box)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_child(column)

	var heading := menu._label("МАТЧ НАЙДЕН", 40, MenuKit.COLOR_GOLD, menu._title_font)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(heading)
	var mode_line := menu._label(describe(menu.selected_mode, vs_bots), 16, MenuKit.COLOR_TEXT)
	mode_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(mode_line)

	var slot_row := HBoxContainer.new()
	slot_row.alignment = BoxContainer.ALIGNMENT_CENTER
	slot_row.add_theme_constant_override("separation", 10)
	column.add_child(slot_row)
	_slots.clear()
	_bot_accept_at.clear()
	var players := 4 if menu.selected_mode == Game.MODE_2V2 else 2
	for i in players:
		var slot := Panel.new()
		slot.custom_minimum_size = Vector2(34.0, 34.0)
		slot_row.add_child(slot)
		_slots.append(slot)
		_style_slot(slot, false, i == 0)
		_bot_accept_at.append(-1.0 if i == 0 else randf_range(BOT_ACCEPT_DELAY.x, BOT_ACCEPT_DELAY.y))

	_accept_bar = ProgressBar.new()
	_accept_bar.show_percentage = false
	_accept_bar.custom_minimum_size = Vector2(0.0, 8.0)
	_accept_bar.max_value = ACCEPT_TIME
	_accept_bar.value = ACCEPT_TIME
	_accept_bar.add_theme_stylebox_override("background", menu._box(Color(1, 1, 1, 0.08), Color(0, 0, 0, 0)))
	_accept_bar.add_theme_stylebox_override("fill", menu._box(MenuKit.COLOR_GOLD, Color(0, 0, 0, 0)))
	column.add_child(_accept_bar)

	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 18)
	column.add_child(buttons)
	_accept_button = _green_button("ПРИНЯТЬ", 28, Vector2(260.0, 64.0))
	_accept_button.pressed.connect(_accept)
	buttons.add_child(_accept_button)
	_decline_button = menu._flat_button("ОТКЛОНИТЬ", 18)
	_decline_button.pressed.connect(_decline)
	buttons.add_child(_decline_button)

	_dialog.modulate.a = 0.0
	create_tween().tween_property(_dialog, "modulate:a", 1.0, 0.18)
	# Окно игры могло быть свёрнуто или в фоне — просим внимания, как настоящий матчмейкинг.
	DisplayServer.window_request_attention()


func _style_slot(slot: Panel, done: bool, is_player: bool) -> void:
	var edge := MenuKit.COLOR_GOLD if is_player else MenuKit.COLOR_PANEL_EDGE
	slot.add_theme_stylebox_override("panel",
		menu._box(COLOR_ACCEPTED if done else Color(1, 1, 1, 0.06), edge.lerp(COLOR_ACCEPTED, 0.5) if done else edge))


func _tick_dialog(delta: float) -> void:
	_dialog_time += delta
	_accept_bar.value = maxf(ACCEPT_TIME - _dialog_time, 0.0)
	for i in range(1, _slots.size()):
		if _bot_accept_at[i] >= 0.0 and _dialog_time >= _bot_accept_at[i]:
			_bot_accept_at[i] = -1.0
			_style_slot(_slots[i], true, false)
	var bots_ready := _bot_accept_at.all(func(at: float) -> bool: return at < 0.0)
	if _player_accepted and bots_ready and _all_accepted_at < 0.0:
		_all_accepted_at = _dialog_time
	if _all_accepted_at >= 0.0 and _dialog_time >= _all_accepted_at + ACCEPTED_PAUSE:
		_finish()
	elif not _player_accepted and _dialog_time >= ACCEPT_TIME:
		_decline()


func _accept() -> void:
	if state != State.FOUND or _player_accepted:
		return
	_player_accepted = true
	_style_slot(_slots[0], true, true)
	_accept_button.text = "ПРИНЯТО"
	_accept_button.disabled = true
	_decline_button.visible = false


## Отклонил или не успел — матч распался, обратно в меню.
func _decline() -> void:
	_close_dialog()
	state = State.IDLE
	refresh()
	set_home(menu.screen == MainMenu.Screen.HOME)


func _finish() -> void:
	_close_dialog()
	state = State.IDLE
	refresh()
	accepted.emit(menu.selected_mode)


func _close_dialog() -> void:
	if _dialog != null:
		_dialog.queue_free()
		_dialog = null
