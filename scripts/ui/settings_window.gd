class_name SettingsWindow
extends Control
## Окно настроек поверх экрана: из главного меню и из меню паузы.
##
## Изменения применяются сразу и сохраняются в файл (Settings). Закрыть — кнопкой
## или Esc. Работает и на паузе (process_mode = ALWAYS).
##
## Вкладки:
##   «Графика»    — режим окна и разрешение;
##   «Управление» — размер курсора и клавиши (клик по клавише → нажать новую; Esc — отмена;
##                  занятая клавиша меняется местами с другим действием);
##   «Звук»       — общая громкость, звуки боя, интерфейс и оповещения;
##   «Игра»       — автоатака, прокрутка камеры краем экрана и её скорость.

signal closed

const PANEL_SIZE := Vector2(760.0, 640.0)
const ROW_LABEL_WIDTH := 110.0
const KEY_LABEL_WIDTH := 170.0
const KEY_BUTTON_SIZE := Vector2(110.0, 30.0)
## Сколько действий в левом столбце списка клавиш (способности и предметы).
const KEYS_LEFT_COLUMN := 10

const COLOR_GOLD := Color(0.86, 0.74, 0.48)
const COLOR_TEXT := Color(0.90, 0.88, 0.84)
const COLOR_DIM := Color(0.58, 0.58, 0.56)
const COLOR_PANEL := Color(0.05, 0.06, 0.07, 1.0)
const COLOR_EDGE := Color(0.30, 0.27, 0.22)
const COLOR_WAIT := Color(0.45, 0.85, 1.0)

const MODE_WINDOWED := 0
const MODE_FULLSCREEN := 1

enum Tab { GRAPHICS, CONTROLS, AUDIO, GAME }
## Ползунки громкости: [шина, название, пояснение].
const VOLUME_ROWS := [
	[&"Master", "Общая громкость", "Все звуки игры сразу."],
	[Settings.BUS_EFFECTS, "Звуки боя", "Герои, способности, удары, предметы."],
	[Settings.BUS_INTERFACE, "Интерфейс", "Магазин, добивания, начало матча, гибель героя."],
]

var tab: Tab = Tab.GRAPHICS
## Действие, для которого ждём новую клавишу (&"" — не ждём).
var capturing: StringName = &""

var _title_font: SystemFont = null
var _tab_buttons := {}  # Tab -> Button
var _pages := {}  # Tab -> Control
var _mode_option: OptionButton = null
var _resolution_option: OptionButton = null
var _resolution_hint: Label = null
var _resolutions: Array[Vector2i] = []
var _cursor_option: OptionButton = null
var _cursor_preview: TextureRect = null
var _key_buttons := {}  # действие -> Button
var _status: Label = null
var _auto_attack_check: CheckButton = null
var _edge_pan_check: CheckButton = null
var _camera_slider: HSlider = null
var _camera_value: Label = null
var _volume_sliders := {}  # шина -> HSlider
var _volume_values := {}  # шина -> Label


## Открывает окно поверх parent (одно за раз).
static func open_in(parent: Node) -> SettingsWindow:
	for child in parent.get_children():
		if child is SettingsWindow:
			return child
	var window := SettingsWindow.new()
	window.name = "SettingsWindow"
	parent.add_child(window)
	return window


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_title_font = SystemFont.new()
	_title_font.font_names = PackedStringArray(["Copperplate", "Optima", "Georgia", "serif"])
	_title_font.font_weight = 600

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dim)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(COLOR_PANEL, COLOR_EDGE, 26))
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.offset_left = -PANEL_SIZE.x * 0.5
	panel.offset_right = PANEL_SIZE.x * 0.5
	panel.offset_top = -PANEL_SIZE.y * 0.5
	panel.offset_bottom = PANEL_SIZE.y * 0.5
	add_child(panel)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	panel.add_child(column)
	column.add_child(_label("НАСТРОЙКИ", 30, COLOR_GOLD, _title_font))

	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", 28)
	column.add_child(tabs)
	for entry in [[Tab.GRAPHICS, "ГРАФИКА"], [Tab.CONTROLS, "УПРАВЛЕНИЕ"], [Tab.AUDIO, "ЗВУК"], [Tab.GAME, "ИГРА"]]:
		var target: Tab = entry[0]
		var button := _tab_button(entry[1])
		button.pressed.connect(func() -> void: show_tab(target))
		tabs.add_child(button)
		_tab_buttons[target] = button
	column.add_child(_separator())

	_pages[Tab.GRAPHICS] = _build_graphics_page()
	_pages[Tab.CONTROLS] = _build_controls_page()
	_pages[Tab.AUDIO] = _build_audio_page()
	_pages[Tab.GAME] = _build_game_page()
	for key in _pages:
		var page: Control = _pages[key]
		page.size_flags_vertical = Control.SIZE_EXPAND_FILL
		column.add_child(page)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 16)
	column.add_child(bottom)
	_status = _label("Esc — закрыть", 13, COLOR_DIM)
	_status.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bottom.add_child(_status)
	bottom.add_child(_button("ЗАКРЫТЬ", close))

	show_tab(Tab.GRAPHICS)
	_refresh()


func show_tab(target: Tab) -> void:
	_cancel_capture()
	tab = target
	for key in _pages:
		(_pages[key] as Control).visible = key == target
		(_tab_buttons[key] as Button).add_theme_color_override("font_color", COLOR_GOLD if key == target else COLOR_DIM)


func close() -> void:
	closed.emit()
	queue_free()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	get_viewport().set_input_as_handled()
	if capturing != &"":
		_finish_capture(key.physical_keycode)
	elif key.physical_keycode == KEY_ESCAPE:
		close()


func _build_graphics_page() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 12)
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 24)
	grid.add_theme_constant_override("v_separation", 12)
	page.add_child(grid)
	grid.add_child(_row_label("Режим"))
	_mode_option = _option(["Окно", "Полный экран"])
	_mode_option.item_selected.connect(_on_mode_selected)
	grid.add_child(_mode_option)
	grid.add_child(_row_label("Разрешение"))
	_resolution_option = _option([])
	_resolution_option.item_selected.connect(_on_resolution_selected)
	grid.add_child(_resolution_option)
	_resolution_hint = _label("Разрешение меняется только в оконном режиме.", 13, COLOR_DIM)
	page.add_child(_resolution_hint)
	return page


func _build_controls_page() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 10)
	var cursor_row := HBoxContainer.new()
	cursor_row.add_theme_constant_override("separation", 24)
	page.add_child(cursor_row)
	cursor_row.add_child(_row_label("Курсор"))
	_cursor_option = _option(GameCursor.SIZE_NAMES)
	_cursor_option.item_selected.connect(_on_cursor_selected)
	_cursor_option.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	cursor_row.add_child(_cursor_option)
	# Как выглядит выбранный курсор (системный не показываем).
	_cursor_preview = TextureRect.new()
	_cursor_preview.custom_minimum_size = Vector2(56.0, 56.0)
	_cursor_preview.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED
	cursor_row.add_child(_cursor_preview)

	var header := HBoxContainer.new()
	page.add_child(header)
	var title := _label("КЛАВИШИ", 15, COLOR_GOLD, _title_font)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var reset := _button("СБРОСИТЬ КЛАВИШИ", _reset_keys)
	reset.custom_minimum_size = Vector2(200.0, 32.0)
	reset.add_theme_font_size_override("font_size", 13)
	header.add_child(reset)

	# Два столбца: способности и предметы слева, остальное справа.
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 40)
	page.add_child(columns)
	var left := VBoxContainer.new()
	var right := VBoxContainer.new()
	for list in [left, right]:
		list.add_theme_constant_override("separation", 5)
		columns.add_child(list)
	for i in Settings.KEY_ACTIONS.size():
		var action: StringName = Settings.KEY_ACTIONS[i][0]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 12)
		var name_label := _label(Settings.KEY_ACTIONS[i][1], 14, COLOR_TEXT)
		name_label.custom_minimum_size.x = KEY_LABEL_WIDTH
		name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(name_label)
		var key_button := _key_button()
		key_button.pressed.connect(func() -> void: _start_capture(action))
		row.add_child(key_button)
		_key_buttons[action] = key_button
		(left if i < KEYS_LEFT_COLUMN else right).add_child(row)
	right.add_child(_wrapped("Ctrl + клавиша способности — изучить её. Esc — пауза и отмена, " \
		+ "его не назначить.", 12, COLOR_DIM, KEY_LABEL_WIDTH + KEY_BUTTON_SIZE.x + 12.0))
	return page


func _build_audio_page() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	for entry in VOLUME_ROWS:
		var property: StringName = entry[0]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 24)
		page.add_child(row)
		var title := _row_label(entry[1])
		title.custom_minimum_size.x = 170.0
		row.add_child(title)
		var slider := HSlider.new()
		slider.min_value = 0.0
		slider.max_value = 1.0
		slider.step = 0.05
		slider.focus_mode = Control.FOCUS_NONE
		slider.custom_minimum_size = Vector2(280.0, 24.0)
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.value_changed.connect(func(value: float) -> void: _on_volume_changed(property, value))
		row.add_child(slider)
		var value_label := _label("", 15, COLOR_TEXT)
		value_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(value_label)
		_volume_sliders[property] = slider
		_volume_values[property] = value_label
		page.add_child(_wrapped(entry[2], 13, COLOR_DIM, 620.0))
		page.add_child(_spacer(10.0))
	return page


func _on_volume_changed(property: StringName, value: float) -> void:
	Settings.set_volume(property, value)
	_show_volume(property, value)
	Settings.save()


func _show_volume(property: StringName, value: float) -> void:
	(_volume_values[property] as Label).text = "выкл." if value <= 0.0 else "%d%%" % roundi(value * 100.0)


func _build_game_page() -> Control:
	var page := VBoxContainer.new()
	page.add_theme_constant_override("separation", 8)
	_auto_attack_check = _check("Автоатака", func(on: bool) -> void:
		Settings.auto_attack = on
		Settings.apply_game()
		Settings.save())
	page.add_child(_auto_attack_check)
	page.add_child(_wrapped("Герой сам бьёт врагов рядом, когда стоит без приказа. Выключите, " \
		+ "чтобы он атаковал только по вашей команде (ПКМ по врагу или атака с ходу).", 13, COLOR_DIM, 620.0))
	page.add_child(_spacer(10.0))
	_edge_pan_check = _check("Прокрутка камеры краем экрана", func(on: bool) -> void:
		Settings.edge_pan = on
		Settings.save())
	page.add_child(_edge_pan_check)
	page.add_child(_wrapped("Камера едет, когда мышь у края экрана. Стрелки и зажатое колёсико " \
		+ "работают всегда.", 13, COLOR_DIM, 620.0))
	page.add_child(_spacer(10.0))
	var speed_row := HBoxContainer.new()
	speed_row.add_theme_constant_override("separation", 24)
	page.add_child(speed_row)
	speed_row.add_child(_row_label("Скорость камеры"))
	_camera_slider = HSlider.new()
	_camera_slider.min_value = Settings.CAMERA_SPEED_MIN
	_camera_slider.max_value = Settings.CAMERA_SPEED_MAX
	_camera_slider.step = 0.1
	_camera_slider.focus_mode = Control.FOCUS_NONE
	_camera_slider.custom_minimum_size = Vector2(280.0, 24.0)
	_camera_slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_camera_slider.value_changed.connect(_on_camera_speed_changed)
	speed_row.add_child(_camera_slider)
	_camera_value = _label("", 15, COLOR_TEXT)
	_camera_value.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	speed_row.add_child(_camera_value)
	return page


func _on_camera_speed_changed(value: float) -> void:
	Settings.camera_speed = value
	_camera_value.text = "%d%%" % roundi(value * 100.0)
	Settings.save()


# --- Клавиши ------------------------------------------------------------------------------

func _start_capture(action: StringName) -> void:
	_cancel_capture()
	capturing = action
	var button: Button = _key_buttons[action]
	button.text = "нажмите…"
	button.add_theme_color_override("font_color", COLOR_WAIT)
	_set_status("«%s»: нажмите новую клавишу (Esc — отмена)" % Settings.action_title(action), COLOR_WAIT)


func _finish_capture(physical_key: Key) -> void:
	var action := capturing
	capturing = &""
	if physical_key == KEY_ESCAPE:
		_set_status("Отменено", COLOR_DIM)
	elif not Settings.can_bind(physical_key):
		_set_status("Эту клавишу назначить нельзя", COLOR_DIM)
	else:
		var swapped := Settings.bind(action, physical_key)
		Settings.save()
		if swapped != &"":
			_set_status("«%s» теперь на %s" % [Settings.action_title(swapped), Settings.key_name(swapped)], COLOR_GOLD)
		else:
			_set_status("«%s» — %s" % [Settings.action_title(action), Settings.key_name(action)], COLOR_GOLD)
	_refresh_keys()


func _cancel_capture() -> void:
	if capturing == &"":
		return
	capturing = &""
	_refresh_keys()


func _reset_keys() -> void:
	_cancel_capture()
	Settings.reset_keys()
	Settings.save()
	_refresh_keys()
	_set_status("Клавиши — как по умолчанию", COLOR_GOLD)


func _refresh_keys() -> void:
	for action in _key_buttons:
		var button: Button = _key_buttons[action]
		button.text = Settings.key_name(action)
		button.add_theme_color_override("font_color", COLOR_TEXT)


func _set_status(text: String, color: Color) -> void:
	_status.text = text
	_status.add_theme_color_override("font_color", color)


# --- Графика ------------------------------------------------------------------------------

func _refresh() -> void:
	_mode_option.select(MODE_FULLSCREEN if Settings.fullscreen else MODE_WINDOWED)
	_resolutions = Settings.available_resolutions(get_window())
	if not _resolutions.has(Settings.resolution):
		_resolutions.append(Settings.resolution)
	_resolution_option.clear()
	for size in _resolutions:
		_resolution_option.add_item("%d × %d" % [size.x, size.y])
	_resolution_option.select(_resolutions.find(Settings.resolution))
	_resolution_option.disabled = Settings.fullscreen
	_resolution_hint.visible = Settings.fullscreen
	_refresh_keys()
	_auto_attack_check.set_pressed_no_signal(Settings.auto_attack)
	_edge_pan_check.set_pressed_no_signal(Settings.edge_pan)
	_camera_slider.set_value_no_signal(Settings.camera_speed)
	_camera_value.text = "%d%%" % roundi(Settings.camera_speed * 100.0)
	for property: StringName in _volume_sliders:
		var volume := Settings.get_volume(property)
		(_volume_sliders[property] as HSlider).set_value_no_signal(volume)
		_show_volume(property, volume)
	_cursor_option.select(Settings.cursor_size)
	var pixels: int = GameCursor.SIZES[Settings.cursor_size]
	_cursor_preview.texture = ImageTexture.create_from_image(GameCursor.make_arrow(pixels)) if pixels > 0 else null


func _on_mode_selected(index: int) -> void:
	Settings.fullscreen = index == MODE_FULLSCREEN
	_apply()


func _on_resolution_selected(index: int) -> void:
	if index < 0 or index >= _resolutions.size():
		return
	Settings.resolution = _resolutions[index]
	_apply()


func _on_cursor_selected(index: int) -> void:
	Settings.cursor_size = index
	GameCursor.apply(index)
	Settings.save()
	_refresh()


func _apply() -> void:
	Settings.apply(get_window())
	Settings.save()
	_refresh()


# --- Оформление ---------------------------------------------------------------------------

func _option(items: Array) -> OptionButton:
	var option := OptionButton.new()
	option.focus_mode = Control.FOCUS_NONE
	option.custom_minimum_size = Vector2(240.0, 36.0)
	option.add_theme_font_size_override("font_size", 15)
	var normal := _box(Color(0.10, 0.11, 0.12, 0.95), COLOR_EDGE, 0)
	normal.content_margin_left = 12.0
	var hover := normal.duplicate() as StyleBoxFlat
	hover.border_color = COLOR_GOLD
	option.add_theme_stylebox_override("normal", normal)
	option.add_theme_stylebox_override("hover", hover)
	option.add_theme_stylebox_override("pressed", hover)
	option.add_theme_stylebox_override("disabled", normal)
	for item in items:
		option.add_item(item)
	return option


func _button(text: String, on_press: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(150.0, 42.0)
	button.add_theme_font_override("font", _title_font)
	button.add_theme_font_size_override("font_size", 17)
	button.add_theme_color_override("font_color", COLOR_TEXT)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	var normal := _box(Color(0.10, 0.11, 0.12, 0.95), COLOR_EDGE, 0)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = normal.bg_color.lightened(0.15)
	hover.border_color = COLOR_GOLD
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	button.pressed.connect(on_press)
	return button


func _check(text: String, on_toggle: Callable) -> CheckButton:
	var check := CheckButton.new()
	check.text = text
	check.focus_mode = Control.FOCUS_NONE
	check.add_theme_font_size_override("font_size", 16)
	check.add_theme_color_override("font_color", COLOR_TEXT)
	check.add_theme_color_override("font_pressed_color", COLOR_TEXT)
	check.add_theme_color_override("font_hover_color", Color.WHITE)
	check.add_theme_color_override("font_hover_pressed_color", Color.WHITE)
	check.toggled.connect(on_toggle)
	check.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	return check


func _spacer(height: float) -> Control:
	var spacer := Control.new()
	spacer.custom_minimum_size.y = height
	return spacer


func _tab_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", _title_font)
	button.add_theme_font_size_override("font_size", 17)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	return button


func _key_button() -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = KEY_BUTTON_SIZE
	button.add_theme_font_size_override("font_size", 14)
	var normal := _box(Color(0.10, 0.11, 0.12, 0.95), COLOR_EDGE, 0)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.border_color = COLOR_GOLD
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", hover)
	return button


func _wrapped(text: String, font_size: int, color: Color, width: float) -> Label:
	var label := _label(text, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = width
	return label


## Подпись строки настройки: одна ширина у всех, чтобы поля стояли столбиком.
func _row_label(text: String) -> Label:
	var label := _label(text, 16, COLOR_TEXT)
	label.custom_minimum_size.x = ROW_LABEL_WIDTH
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return label


func _label(text: String, font_size: int, color: Color, font: Font = null) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	if font != null:
		label.add_theme_font_override("font", font)
	return label


func _separator() -> Control:
	var line := ColorRect.new()
	line.color = COLOR_EDGE
	line.custom_minimum_size = Vector2(0.0, 1.0)
	return line


static func _box(color: Color, edge: Color, padding := 0) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = color
	box.border_color = edge
	box.set_border_width_all(1)
	box.set_corner_radius_all(3)
	box.content_margin_left = padding
	box.content_margin_right = padding
	box.content_margin_top = padding
	box.content_margin_bottom = padding
	return box
