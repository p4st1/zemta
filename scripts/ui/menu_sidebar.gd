class_name MenuSidebar
extends PanelContainer
## Левая колонка главного меню: аватарка и ник игрока вверху, ниже — список друзей.
##
## Ник меняется кликом по нему (Enter — сохранить, Esc — отмена), аватарка — кликом
## по ней: по кругу буквы ника и портреты героев. Друзей можно добавить и убрать (×).
## Всё хранится в настройках (Settings.nickname / avatar / friends).
##
## Пока игра без сети, статус друга — заглушка: выводится из ника и не меняется.

const WIDTH := 260.0
const AVATAR_SIZE := 68.0
const FRIEND_AVATAR_SIZE := 36.0

enum Status { ONLINE, IN_MATCH, OFFLINE }
const STATUS_COLORS := {
	Status.ONLINE: Color(0.40, 0.85, 0.40),
	Status.IN_MATCH: Color(0.86, 0.74, 0.48),
	Status.OFFLINE: Color(0.40, 0.40, 0.40),
}

var menu: MainMenu

var _avatar: Avatar = null
var _name_button: Button = null
var _name_edit: LineEdit = null
var _friends_header: Label = null
var _friends_box: VBoxContainer = null
var _add_button: Button = null
var _add_edit: LineEdit = null


func _init(p_menu: MainMenu) -> void:
	menu = p_menu


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_LEFT_WIDE)
	offset_right = WIDTH
	var style := menu._box(Color(0.025, 0.03, 0.035, 0.96), MainMenu.COLOR_PANEL_EDGE, 0)
	style.border_width_left = 0
	style.border_width_top = 0
	style.border_width_bottom = 0
	style.content_margin_left = 18.0
	style.content_margin_right = 14.0
	style.content_margin_top = 20.0
	style.content_margin_bottom = 16.0
	style.shadow_color = Color(0, 0, 0, 0.5)
	style.shadow_size = 14
	add_theme_stylebox_override("panel", style)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	add_child(column)
	column.add_child(_build_profile())
	column.add_child(menu._separator())
	column.add_child(_build_friends())
	_refresh_profile()
	_refresh_friends()


# =====================================================================================
# Профиль
# =====================================================================================

func _build_profile() -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 14)

	_avatar = Avatar.new()
	_avatar.custom_minimum_size = Vector2(AVATAR_SIZE, AVATAR_SIZE)
	_avatar.ring = MainMenu.COLOR_GOLD
	_avatar.mouse_filter = Control.MOUSE_FILTER_STOP
	_avatar.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	_avatar.tooltip_text = "Сменить аватарку"
	_avatar.gui_input.connect(_on_avatar_input)
	row.add_child(_avatar)

	var names := VBoxContainer.new()
	names.alignment = BoxContainer.ALIGNMENT_CENTER
	names.add_theme_constant_override("separation", 2)
	names.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(names)

	_name_button = menu._flat_button("", 19)
	# Ник — обычным шрифтом: заголовочный рисует строчные как капитель.
	_name_button.remove_theme_font_override("font")
	_name_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_name_button.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	_name_button.clip_text = true
	_name_button.add_theme_color_override("font_color", MainMenu.COLOR_TEXT)
	_name_button.tooltip_text = "Сменить ник"
	_name_button.pressed.connect(_start_rename)
	names.add_child(_name_button)

	_name_edit = _line_edit("Ваш ник")
	_name_edit.max_length = Settings.NICKNAME_MAX_LENGTH
	_name_edit.text_submitted.connect(func(_text: String) -> void: _finish_rename(true))
	_name_edit.focus_exited.connect(func() -> void: _finish_rename(true))
	_name_edit.gui_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed(&"ui_cancel"):
			_finish_rename(false))
	_name_edit.visible = false
	names.add_child(_name_edit)

	names.add_child(_status_line(Status.ONLINE, "В сети", 13))
	return row


func _on_avatar_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	# По кругу: буквы ника, потом портреты героев.
	var options: Array = [""] + Game.HEROES.keys()
	var index := options.find(Settings.avatar)
	Settings.avatar = options[posmod(index + 1, options.size())]
	Settings.save()
	_refresh_profile()


func _start_rename() -> void:
	_name_button.visible = false
	_name_edit.visible = true
	_name_edit.text = Settings.get_nickname()
	_name_edit.grab_focus()
	_name_edit.select_all()


func _finish_rename(accept: bool) -> void:
	if not _name_edit.visible:
		return
	_name_edit.visible = false
	_name_button.visible = true
	var text := _name_edit.text.strip_edges()
	if accept and not text.is_empty() and text != Settings.get_nickname():
		Settings.nickname = text
		Settings.save()
	_refresh_profile()


func _refresh_profile() -> void:
	var nickname := Settings.get_nickname()
	_name_button.text = nickname
	_avatar.set_person(nickname, menu.portrait(Settings.avatar))


# =====================================================================================
# Друзья
# =====================================================================================

func _build_friends() -> Control:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	column.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var head := HBoxContainer.new()
	head.add_child(menu._label("ДРУЗЬЯ", 16, MainMenu.COLOR_GOLD, menu._title_font))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	_friends_header = menu._label("", 13, MainMenu.COLOR_DIM)
	head.add_child(_friends_header)
	column.add_child(head)

	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	_friends_box = VBoxContainer.new()
	_friends_box.add_theme_constant_override("separation", 2)
	_friends_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_friends_box)

	_add_button = menu._flat_button("+  ДОБАВИТЬ ДРУГА", 14)
	_add_button.alignment = HORIZONTAL_ALIGNMENT_LEFT
	_add_button.pressed.connect(_start_add)
	column.add_child(_add_button)
	_add_edit = _line_edit("Ник друга, Enter — добавить")
	_add_edit.max_length = Settings.NICKNAME_MAX_LENGTH
	_add_edit.text_submitted.connect(func(_text: String) -> void: _finish_add(true))
	_add_edit.focus_exited.connect(func() -> void: _finish_add(false))
	_add_edit.gui_input.connect(func(event: InputEvent) -> void:
		if event.is_action_pressed(&"ui_cancel"):
			_finish_add(false))
	_add_edit.visible = false
	column.add_child(_add_edit)
	return column


func _start_add() -> void:
	_add_button.visible = false
	_add_edit.visible = true
	_add_edit.text = ""
	_add_edit.grab_focus()


func _finish_add(accept: bool) -> void:
	if not _add_edit.visible:
		return
	var text := _add_edit.text.strip_edges()
	_add_edit.visible = false
	_add_button.visible = true
	if accept and not text.is_empty() and not Settings.friends.has(text) \
			and Settings.friends.size() < Settings.FRIENDS_MAX:
		Settings.friends.append(text)
		Settings.save()
		_refresh_friends()


func _remove_friend(nickname: String) -> void:
	Settings.friends.erase(nickname)
	Settings.save()
	_refresh_friends()


func _refresh_friends() -> void:
	for child in _friends_box.get_children():
		child.queue_free()
	# Сначала те, кто в сети, потом в матче, потом остальные.
	var sorted: Array = Settings.friends.duplicate()
	sorted.sort_custom(func(a: String, b: String) -> bool:
		var status_a := friend_status(a)
		var status_b := friend_status(b)
		return status_a < status_b if status_a != status_b else a.naturalnocasecmp_to(b) < 0)
	var online := 0
	for nickname in sorted:
		if friend_status(nickname) != Status.OFFLINE:
			online += 1
		_friends_box.add_child(_make_friend_row(nickname))
	_friends_header.text = "%d / %d в сети" % [online, sorted.size()]
	if sorted.is_empty():
		var empty := menu._wrapped("Пока никого. Добавьте друга по нику.", 13, MainMenu.COLOR_DIM)
		empty.custom_minimum_size.x = WIDTH - 40.0
		_friends_box.add_child(empty)


func _make_friend_row(nickname: String) -> Control:
	var status := friend_status(nickname)
	var row := PanelContainer.new()
	var normal := StyleBoxFlat.new()
	normal.bg_color = Color(0, 0, 0, 0)
	normal.set_content_margin_all(5)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(1, 1, 1, 0.05)
	row.add_theme_stylebox_override("panel", normal)
	row.mouse_filter = Control.MOUSE_FILTER_PASS

	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 10)
	row.add_child(line)
	var avatar := Avatar.new()
	avatar.custom_minimum_size = Vector2(FRIEND_AVATAR_SIZE, FRIEND_AVATAR_SIZE)
	avatar.ring = STATUS_COLORS[status]
	avatar.dimmed = status == Status.OFFLINE
	avatar.set_person(nickname, null)
	line.add_child(avatar)

	var text := VBoxContainer.new()
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.add_theme_constant_override("separation", 0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_label := menu._label(nickname, 15,
		MainMenu.COLOR_TEXT if status != Status.OFFLINE else MainMenu.COLOR_DIM)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(name_label)
	text.add_child(menu._label(_status_text(nickname, status), 12, STATUS_COLORS[status]))
	line.add_child(text)

	var remove := menu._flat_button("×", 18)
	remove.add_theme_color_override("font_color", Color(0.4, 0.4, 0.4, 0.0))
	remove.add_theme_color_override("font_hover_color", Color(0.95, 0.45, 0.4))
	remove.tooltip_text = "Убрать из друзей"
	remove.pressed.connect(_remove_friend.bind(nickname))
	line.add_child(remove)

	# Подсветка строки и крестик — только под мышью.
	row.mouse_entered.connect(func() -> void:
		row.add_theme_stylebox_override("panel", hover)
		remove.add_theme_color_override("font_color", MainMenu.COLOR_DIM))
	row.mouse_exited.connect(func() -> void:
		if not row.get_global_rect().has_point(row.get_global_mouse_position()):
			row.add_theme_stylebox_override("panel", normal)
			remove.add_theme_color_override("font_color", Color(0.4, 0.4, 0.4, 0.0)))
	return row


## Заглушка до сетевой игры: статус постоянный, выводится из ника.
static func friend_status(nickname: String) -> Status:
	match absi(nickname.hash()) % 5:
		0, 1:
			return Status.ONLINE
		2:
			return Status.IN_MATCH
	return Status.OFFLINE


func _status_text(nickname: String, status: Status) -> String:
	match status:
		Status.ONLINE:
			return "В сети"
		Status.IN_MATCH:
			var keys: Array = Game.HEROES.keys()
			var key: String = keys[(absi(nickname.hash()) >> 3) % keys.size()]
			return "В матче · " + menu.hero_name(key)
	return "Не в сети"


func _status_line(status: Status, text: String, font_size: int) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	var dot := MainMenu.AttributeDot.new()
	dot.color = STATUS_COLORS[status]
	dot.custom_minimum_size = Vector2(9, 9)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	row.add_child(dot)
	row.add_child(menu._label(text, font_size, STATUS_COLORS[status]))
	return row


func _line_edit(placeholder: String) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.add_theme_font_size_override("font_size", 15)
	edit.add_theme_color_override("font_color", MainMenu.COLOR_TEXT)
	edit.add_theme_stylebox_override("normal", menu._box(Color(0, 0, 0, 0.5), MainMenu.COLOR_GOLD_DIM, 6))
	edit.add_theme_stylebox_override("focus", menu._box(Color(0, 0, 0, 0), MainMenu.COLOR_GOLD, 6))
	return edit


# --- Аватарка ----------------------------------------------------------------------------

## Круглая аватарка: портрет героя или первые буквы ника на цветном фоне, с кольцом.
class Avatar extends Control:
	var texture: Texture2D = null
	var initials := ""
	var background := Color.GRAY
	var ring := Color(0, 0, 0, 0)
	var dimmed := false

	func set_person(nickname: String, portrait: Texture2D) -> void:
		texture = portrait
		initials = _initials(nickname)
		# Цвет фона — из ника: у каждого свой, но всегда приглушённый.
		background = Color.from_hsv(float(absi(nickname.hash()) % 360) / 360.0, 0.45, 0.42)
		queue_redraw()

	func _draw() -> void:
		var center := size * 0.5
		var radius := minf(size.x, size.y) * 0.5 - 2.0
		if texture != null:
			# Квадрат из середины кадра портрета, обрезанный кругом.
			var texture_size := texture.get_size()
			var side := minf(texture_size.x, texture_size.y)
			var uv_size := Vector2(side / texture_size.x, side / texture_size.y)
			var uv_origin := (Vector2.ONE - uv_size) * 0.5
			var points := PackedVector2Array()
			var uvs := PackedVector2Array()
			for i in 48:
				var direction := Vector2.from_angle(TAU * i / 48.0)
				points.append(center + direction * radius)
				uvs.append(uv_origin + (direction * 0.5 + Vector2(0.5, 0.5)) * uv_size)
			draw_colored_polygon(points, Color.WHITE, uvs, texture)
		else:
			draw_circle(center, radius, background.darkened(0.3) if dimmed else background)
			var font := ThemeDB.fallback_font
			var font_size := int(radius * 0.85)
			var text_size := font.get_string_size(initials, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
			var color := Color(1, 1, 1, 0.55 if dimmed else 0.92)
			draw_string(font, Vector2(center.x - text_size.x * 0.5, center.y + font_size * 0.36),
				initials, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
		if ring.a > 0.0:
			draw_arc(center, radius + 0.5, 0.0, TAU, 48, ring, 2.0, true)

	## «Тень у башни» → «ТУ», «Мглистый» → «МГ».
	static func _initials(nickname: String) -> String:
		var words := nickname.replace("_", " ").replace("-", " ").split(" ", false)
		if words.is_empty():
			return "?"
		if words.size() == 1:
			return words[0].left(2).to_upper()
		return (words[0].left(1) + words[1].left(1)).to_upper()
