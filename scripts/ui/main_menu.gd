class_name MainMenu
extends MenuKit
## Главное меню и выбор героя.
##
##   Слева всегда — колонка профиля: аватарка, ник и друзья (MenuSidebar).
##   Главная      — герой на подиуме в 3D, карточка матча и большая кнопка «ИГРАТЬ»:
##                  режим, поиск и подтверждение матча (MatchFinder). Матч принят — грузится
##                  игра, и уже в ней идут выбор героя и стратегия (Pregame, MatchSetup).
##   Герои        — сетка героев: строка на каждый атрибут (сила / ловкость / интеллект),
##                  с 3D-портретами. Клик по герою — сетка пропадает, герой во весь экран:
##                  слева характеристики, справа способности (подсказка при наведении).
##                  Esc / «‹ ВСЕ ГЕРОИ» — к сетке.
##   Предметы     — все предметы магазина с описаниями (MenuItems).
##
## Режим передаётся в игру через Game.chosen_mode и Game.pregame.
## Отладочные параметры --hero / --screenshot сразу запускают матч, минуя меню.

const GAME_TITLE := "ЗАРЯ И МГЛА"
const GAME_SCENE := "res://scenes/main.tscn"
## Музыка меню: играет по кругу, плавно нарастает при входе и стихает при старте матча.
const MENU_MUSIC: AudioStream = preload("res://assets/sounds/music/main_menu.ogg")
const MENU_MUSIC_VOLUME_DB := -6.0
const MENU_MUSIC_FADE_IN := 2.0
const MENU_MUSIC_FADE_OUT := 0.6

## В каждой строке сетки не меньше стольких мест (пустые — «скоро»): сетка ровная.
const GRID_MIN_SLOTS := 4
const TOP_BAR_HEIGHT := 62.0
## Колонки экрана героя: слева характеристики, справа способности и «Играть».
const DETAIL_LEFT_WIDTH := 340.0
const DETAIL_RIGHT_WIDTH := 434.0
const DETAIL_MARGIN := 36.0
## Камера подиума: куда смотрит и откуда (главная); на экране героя — ближе.
const STAGE_TARGET := Vector3(0.0, 1.0, 0.0)
const CAMERA_HOME := Vector3(0.0, 1.45, -6.2)
const CAMERA_HOME_FOV := 34.0
const CAMERA_DETAIL_DISTANCE := 5.4
const CAMERA_DETAIL_FOV := 30.0

enum Screen { HOME, HEROES, ITEMS }

var selected_hero := ""
var screen: Screen = Screen.HOME

var _tiles := {}  # ключ -> Button

var _stage_camera: Camera3D = null
var _stage_pivot: Node3D = null
var _stage_hero: Node3D = null
var _home: Control = null
var _hero_screen: Control = null
## Экран «Герои»: сетка или выбранный герой во весь экран.
var _hero_grid: Control = null
var _hero_detail: Control = null
var _detail_open := false
var _items_screen: MenuItems = null
var _sidebar: MenuSidebar = null
var _info_left: VBoxContainer = null
var _nav_buttons := {}  # Screen -> Button
var _info: VBoxContainer = null
var _tooltip: PanelContainer = null
## Подпись под кнопкой «Играть» на главной (режим матча).
## Режим матча и союзник (в 2 на 2). Пустой союзник — случайный.
var selected_mode := Game.MODE_1V1
## Кнопка «ИГРАТЬ», панель режима, поиск и «МАТЧ НАЙДЕН».
var _finder: MatchFinder = null
var _home_description: Label = null
var _top_bar: Control = null
## Список «Управление» на главной (клавиши — из настроек, обновляется после их закрытия).
var _controls_grid: GridContainer = null
var _music: AudioStreamPlayer = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if _has_debug_args():
		_start_game.call_deferred()
		return
	# Сохранённые настройки (окно, разрешение) — один раз при запуске игры.
	Settings.ensure_loaded(get_window())

	selected_hero = Game.chosen_hero if Game.HEROES.has(Game.chosen_hero) else Game.DEFAULT_HERO
	selected_mode = Game.MODE_2V2 if Game.chosen_mode == Game.MODE_2V2 else Game.MODE_1V1
	# Противники выпадают заново при каждом заходе в меню.
	Game.chosen_enemies = []
	_build_stage()
	_build_vignette()
	# Шрифт и портреты (маленькие 3D-сцены): нужны и сетке, и аватаркам.
	build_kit()
	_build_home()
	_build_hero_screen()
	_items_screen = MenuItems.new(self)
	add_child(_items_screen)
	_sidebar = MenuSidebar.new(self)
	add_child(_sidebar)
	_build_top_bar()
	_build_tooltip()
	# Последним: окно «МАТЧ НАЙДЕН» должно быть поверх всего меню.
	_finder = MatchFinder.new(self)
	_finder.accepted.connect(func(_mode: String) -> void: _on_match_accepted())
	add_child(_finder)
	_select_hero(selected_hero)
	_set_mode(selected_mode)
	show_screen(Screen.HOME)
	_start_music()


func _has_debug_args() -> bool:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--hero") or arg.begins_with("--screenshot"):
			return true
	return false


## Переключает вкладку. «Герои» всегда открываются сеткой.
func show_screen(target: Screen) -> void:
	screen = target
	_detail_open = false
	_home.visible = target == Screen.HOME
	_hero_screen.visible = target == Screen.HEROES
	_items_screen.visible = target == Screen.ITEMS
	for key in _nav_buttons:
		var button: Button = _nav_buttons[key]
		button.add_theme_color_override("font_color", COLOR_GOLD if key == target else COLOR_DIM)
	_finder.set_home(target == Screen.HOME)
	_refresh_hero_screen()


## Герой во весь экран (из сетки).
func open_hero(key: String) -> void:
	_select_hero(key)
	_detail_open = true
	_refresh_hero_screen()


func _refresh_hero_screen() -> void:
	_hero_grid.visible = not _detail_open
	_hero_detail.visible = _detail_open
	_tooltip.visible = false
	_frame_stage()


func _unhandled_input(event: InputEvent) -> void:
	if screen == Screen.HEROES and _detail_open and event.is_action_pressed(&"ui_cancel"):
		_detail_open = false
		_refresh_hero_screen()
		get_viewport().set_input_as_handled()


## Камера подиума под текущий экран. На главной герой стоит справа от карточки матча;
## на экране героя камера подъезжает, и герой стоит во весь рост между колонками.
## В сетке и в предметах героя на подиуме нет.
func _frame_stage() -> void:
	var detail := screen == Screen.HEROES and _detail_open
	_stage_pivot.visible = screen == Screen.HOME or detail
	var camera_position := CAMERA_HOME
	var fov := CAMERA_HOME_FOV
	var offset := -1.25
	if detail:
		camera_position = STAGE_TARGET + (CAMERA_HOME - STAGE_TARGET).normalized() * CAMERA_DETAIL_DISTANCE
		fov = CAMERA_DETAIL_FOV
		# Сдвиг кадра, чтобы герой встал по центру свободного места между колонками.
		var view := get_viewport_rect().size
		var free_left := MenuSidebar.WIDTH + DETAIL_MARGIN + DETAIL_LEFT_WIDTH
		var free_right := view.x - DETAIL_MARGIN - DETAIL_RIGHT_WIDTH
		var units_per_pixel := 2.0 * CAMERA_DETAIL_DISTANCE * tan(deg_to_rad(fov) * 0.5) / maxf(view.y, 1.0)
		offset = (view.x * 0.5 - (free_left + free_right) * 0.5) * units_per_pixel
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_stage_camera, "position", camera_position, 0.45)
	tween.tween_property(_stage_camera, "fov", fov, 0.45)
	tween.tween_property(_stage_camera, "h_offset", offset, 0.45)


func _select_hero(key: String) -> void:
	selected_hero = key
	for tile_key in _tiles:
		_style_tile(_tiles[tile_key], tile_key == key)
	_show_on_stage(key)
	_fill_info(key)


## Отладочный запуск (--hero / --screenshot): сразу в матч, без стадий.
func _start_game() -> void:
	get_tree().change_scene_to_file(GAME_SCENE)


# =====================================================================================
# Стадии матча (MatchSetup)
# =====================================================================================

## Матч найден и принят (MatchFinder): дальше — уже игра. Выбор героя, стратегия
## и представление сторон идут в ней, поверх карты матча (Pregame).
func _on_match_accepted() -> void:
	Game.chosen_mode = selected_mode
	Game.pregame = true
	_finder.visible = false
	_show_loading()
	await _fade_out_music()
	for i in 2:
		await get_tree().process_frame
	get_tree().change_scene_to_file(GAME_SCENE)


# =====================================================================================
# Музыка
# =====================================================================================

## Шина «Интерфейс»: громкость регулируется в настройках вместе со звуками меню.
func _start_music() -> void:
	_music = AudioStreamPlayer.new()
	_music.name = &"MenuMusic"
	_music.bus = Settings.BUS_INTERFACE
	_music.stream = MENU_MUSIC
	_music.volume_db = -60.0
	add_child(_music)
	# Петля трека не задана в импорте — перезапускаем сами.
	_music.finished.connect(_music.play)
	_music.play()
	create_tween().tween_property(_music, ^"volume_db", MENU_MUSIC_VOLUME_DB, MENU_MUSIC_FADE_IN) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func _fade_out_music() -> void:
	if _music == null:
		return
	var tween := create_tween()
	tween.tween_property(_music, ^"volume_db", -60.0, MENU_MUSIC_FADE_OUT).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
	await tween.finished
	_music.stop()


# =====================================================================================
# 3D-сцена: подиум с героем
# =====================================================================================

func _build_stage() -> void:
	var container := SubViewportContainer.new()
	container.set_anchors_preset(Control.PRESET_FULL_RECT)
	container.stretch = true
	container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(container)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	container.add_child(viewport)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.03, 0.035, 0.045)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.45, 0.42, 0.40)
	environment.ambient_light_energy = 0.35
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.glow_enabled = true
	environment.glow_intensity = 0.8
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.10, 0.08, 0.07)
	environment.fog_density = 0.04
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	viewport.add_child(world_environment)

	_stage_camera = Camera3D.new()
	_stage_camera.fov = 34.0
	_stage_camera.position = CAMERA_HOME
	viewport.add_child(_stage_camera)
	_stage_camera.look_at(STAGE_TARGET)

	# Тёплый верхний свет, холодная контровая подсветка, отблеск снизу.
	var key_light := SpotLight3D.new()
	key_light.position = Vector3(-1.5, 5.0, -2.5)
	key_light.light_color = Color(1.0, 0.85, 0.65)
	key_light.light_energy = 6.0
	key_light.spot_range = 12.0
	key_light.spot_angle = 30.0
	key_light.shadow_enabled = true
	viewport.add_child(key_light)
	key_light.look_at(Vector3(0.0, 0.8, 0.0))
	var rim := OmniLight3D.new()
	rim.position = Vector3(1.8, 2.4, 1.8)
	rim.light_color = Color(0.45, 0.6, 1.0)
	rim.light_energy = 2.5
	rim.omni_range = 6.0
	viewport.add_child(rim)
	var glow := OmniLight3D.new()
	glow.position = Vector3(0.0, 0.25, -1.2)
	glow.light_color = Color(1.0, 0.55, 0.2)
	glow.light_energy = 0.8
	glow.omni_range = 3.0
	viewport.add_child(glow)

	# Подиум: тёмный камень с золотым кантом.
	var pedestal := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 1.35
	cylinder.bottom_radius = 1.5
	cylinder.height = 0.3
	cylinder.radial_segments = 48
	pedestal.mesh = cylinder
	pedestal.material_override = _material(Color(0.16, 0.15, 0.15), 0.9)
	pedestal.position.y = -0.15
	viewport.add_child(pedestal)
	var rim_ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 1.33
	torus.outer_radius = 1.39
	torus.rings = 64
	rim_ring.mesh = torus
	rim_ring.material_override = _material(COLOR_GOLD, 0.4, COLOR_GOLD * 0.9)
	viewport.add_child(rim_ring)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	floor_mesh.mesh = plane
	floor_mesh.material_override = _material(Color(0.06, 0.06, 0.065), 1.0)
	floor_mesh.position.y = -0.3
	viewport.add_child(floor_mesh)

	viewport.add_child(_make_embers())

	_stage_pivot = Node3D.new()
	viewport.add_child(_stage_pivot)
	var spin := _stage_pivot.create_tween().set_loops()
	spin.tween_property(_stage_pivot, "rotation:y", 0.35, 4.0).set_trans(Tween.TRANS_SINE)
	spin.tween_property(_stage_pivot, "rotation:y", -0.35, 4.0).set_trans(Tween.TRANS_SINE)


func _show_on_stage(key: String) -> void:
	if _stage_hero != null:
		_stage_hero.queue_free()
	_stage_hero = _spawn_display_hero(key, _stage_pivot)
	# Появление: снизу с лёгким «пружинящим» масштабом.
	var target_scale := _stage_hero.scale
	_stage_hero.scale = target_scale * 0.85
	create_tween().tween_property(_stage_hero, "scale", target_scale, 0.35) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func _build_vignette() -> void:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(0, 0, 0, 0.0))
	gradient.set_color(1, Color(0, 0, 0, 0.85))
	gradient.add_point(0.55, Color(0, 0, 0, 0.15))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.45)
	texture.fill_to = Vector2(1.15, 0.45)
	texture.width = 256
	texture.height = 256
	var rect := TextureRect.new()
	rect.texture = texture
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.set_anchors_preset(Control.PRESET_FULL_RECT)
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(rect)


# =====================================================================================
# Верхняя панель
# =====================================================================================

func _build_top_bar() -> void:
	var bar := Panel.new()
	_top_bar = bar
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_left = MenuSidebar.WIDTH
	bar.offset_bottom = TOP_BAR_HEIGHT
	var style := _box(Color(0.03, 0.035, 0.04, 0.94), COLOR_PANEL_EDGE)
	style.border_width_left = 0
	style.border_width_right = 0
	style.border_width_top = 0
	style.border_width_bottom = 1
	style.shadow_color = Color(0, 0, 0, 0.6)
	style.shadow_size = 12
	bar.add_theme_stylebox_override("panel", style)
	add_child(bar)

	var title := _label(GAME_TITLE, 28, COLOR_GOLD, _title_font)
	title.position = Vector2(28.0, 12.0)
	bar.add_child(title)

	var nav := HBoxContainer.new()
	nav.add_theme_constant_override("separation", 36)
	_place(nav, Control.PRESET_CENTER_TOP, Rect2(-230.0, 13.0, 460.0, 36.0))
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_child(nav)
	for entry in [[Screen.HOME, "ГЛАВНАЯ"], [Screen.HEROES, "ГЕРОИ"], [Screen.ITEMS, "ПРЕДМЕТЫ"]]:
		var button := _flat_button(entry[1], 18)
		var target: Screen = entry[0]
		button.pressed.connect(func() -> void: show_screen(target))
		nav.add_child(button)
		_nav_buttons[target] = button

	var settings := _flat_button("НАСТРОЙКИ", 15)
	_place(settings, Control.PRESET_TOP_RIGHT, Rect2(-260.0, 15.0, 128.0, 32.0))
	settings.pressed.connect(_open_settings)
	bar.add_child(settings)

	var quit := _flat_button("ВЫХОД", 15)
	_place(quit, Control.PRESET_TOP_RIGHT, Rect2(-120.0, 15.0, 96.0, 32.0))
	quit.pressed.connect(func() -> void: get_tree().quit())
	bar.add_child(quit)


# =====================================================================================
# Главная
# =====================================================================================

func _build_home() -> void:
	_home = Control.new()
	_home.set_anchors_preset(Control.PRESET_FULL_RECT)
	_home.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_home)

	# Карточка матча слева.
	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _box(COLOR_PANEL, COLOR_PANEL_EDGE, 22))
	card.position = Vector2(MenuSidebar.WIDTH + 40.0, 110.0)
	card.custom_minimum_size = Vector2(430.0, 0.0)
	_home.add_child(card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	card.add_child(column)
	column.add_child(_label("МАТЧ", 22, COLOR_GOLD, _title_font))
	column.add_child(_separator())
	_home_description = _wrapped("", 15, COLOR_TEXT)
	column.add_child(_home_description)
	column.add_child(_label("УПРАВЛЕНИЕ", 15, COLOR_GOLD_DIM, _title_font))
	_controls_grid = GridContainer.new()
	_controls_grid.columns = 2
	_controls_grid.add_theme_constant_override("h_separation", 18)
	_controls_grid.add_theme_constant_override("v_separation", 4)
	column.add_child(_controls_grid)
	_fill_controls()


## Список управления с клавишами из настроек.
func _fill_controls() -> void:
	for child in _controls_grid.get_children():
		child.queue_free()
	var abilities := " ".join(PackedStringArray([Settings.key_name(&"ability_1"), Settings.key_name(&"ability_2"),
		Settings.key_name(&"ability_3"), Settings.key_name(&"ability_4")]))
	var controls := [
		["ПКМ", "идти / атаковать"],
		["%s + ЛКМ" % Settings.key_name(&"attack"), "атака с ходу"],
		[abilities, "способности"],
		["Ctrl + " + abilities, "изучить способность"],
		["%s / %s" % [Settings.key_name(&"stop"), Settings.key_name(&"hold")], "стоп / стоять на месте"],
		["%s / %s" % [Settings.key_name(&"shop"), Settings.key_name(&"courier")], "магазин / курьер"],
		[Settings.key_name(&"camera"), "камера к герою"],
		["Enter", "чат"],
		["=  /  −", "читы: уровень / обновить"],
		["Enter -help", "команды для тестов"],
	]
	for row in controls:
		_controls_grid.add_child(_label(row[0], 14, COLOR_TEXT))
		_controls_grid.add_child(_label(row[1], 14, COLOR_DIM))


func _open_settings() -> void:
	var window := SettingsWindow.open_in(self)
	if not window.closed.is_connected(_on_settings_closed):
		window.closed.connect(_on_settings_closed)


## Клавиши могли поменяться — обновляем подписи.
func _on_settings_closed() -> void:
	_fill_controls()
	_fill_info(selected_hero)


# =====================================================================================
# Выбор героя
# =====================================================================================

func _build_hero_screen() -> void:
	_hero_screen = Control.new()
	_hero_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hero_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_hero_screen)
	_build_hero_grid()
	_build_hero_detail()


## Сетка: строка на каждый атрибут, плитки одного размера, строки выровнены по длине.
func _build_hero_grid() -> void:
	_hero_grid = Control.new()
	_hero_grid.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hero_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hero_screen.add_child(_hero_grid)
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hero_grid.add_child(shade)

	var area := CenterContainer.new()
	area.set_anchors_preset(Control.PRESET_FULL_RECT)
	area.offset_left = MenuSidebar.WIDTH
	area.offset_top = TOP_BAR_HEIGHT
	area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hero_grid.add_child(area)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	area.add_child(column)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	head.add_child(_label("ГЕРОИ", 30, COLOR_GOLD, _title_font))
	var hint := _label("выберите героя", 15, COLOR_DIM)
	hint.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(hint)
	column.add_child(head)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(COLOR_PANEL, COLOR_PANEL_EDGE, 20))
	column.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	panel.add_child(rows)

	var attributes := [Hero.Attribute.STRENGTH, Hero.Attribute.AGILITY, Hero.Attribute.INTELLIGENCE]
	var by_attribute := {}
	var slots := GRID_MIN_SLOTS
	for attribute in attributes:
		by_attribute[attribute] = Game.HEROES.keys().filter(
			func(key: String) -> bool: return _heroes[key].primary_attribute == attribute)
		slots = maxi(slots, by_attribute[attribute].size())
	for attribute in attributes:
		if rows.get_child_count() > 0:
			rows.add_child(_separator())
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		rows.add_child(row)
		var title := VBoxContainer.new()
		title.custom_minimum_size.x = 150.0
		title.alignment = BoxContainer.ALIGNMENT_CENTER
		title.add_theme_constant_override("separation", 4)
		var name_row := HBoxContainer.new()
		name_row.add_theme_constant_override("separation", 8)
		name_row.add_child(_attribute_dot(attribute, 14.0))
		name_row.add_child(_label(ATTRIBUTE_NAMES[attribute], 17, ATTRIBUTE_COLORS[attribute], _title_font))
		title.add_child(name_row)
		title.add_child(_label(_heroes_count(by_attribute[attribute].size()), 13, COLOR_DIM))
		row.add_child(title)
		for key in by_attribute[attribute]:
			row.add_child(_make_tile(key))
		# Пустые места — «скоро».
		for i in slots - by_attribute[attribute].size():
			row.add_child(_make_locked_tile())


## «1 герой», «3 героя», «5 героев».
static func _heroes_count(count: int) -> String:
	var tail := count % 100
	var word := "героев"
	if tail < 11 or tail > 14:
		match count % 10:
			1:
				word = "герой"
			2, 3, 4:
				word = "героя"
	return "%d %s" % [count, word]


## Выбранный герой во весь экран: слева характеристики, справа способности и «Играть».
func _build_hero_detail() -> void:
	_hero_detail = Control.new()
	_hero_detail.set_anchors_preset(Control.PRESET_FULL_RECT)
	_hero_detail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hero_screen.add_child(_hero_detail)
	var left_x := MenuSidebar.WIDTH + DETAIL_MARGIN

	var back := _flat_button("‹  ВСЕ ГЕРОИ", 17)
	back.position = Vector2(left_x - 8.0, TOP_BAR_HEIGHT + 16.0)
	back.pressed.connect(func() -> void:
		_detail_open = false
		_refresh_hero_screen())
	_hero_detail.add_child(back)

	var left_panel := PanelContainer.new()
	left_panel.add_theme_stylebox_override("panel", _box(COLOR_PANEL, COLOR_PANEL_EDGE, 22))
	left_panel.position = Vector2(left_x, TOP_BAR_HEIGHT + 64.0)
	left_panel.custom_minimum_size = Vector2(DETAIL_LEFT_WIDTH, 0.0)
	_hero_detail.add_child(left_panel)
	_info_left = VBoxContainer.new()
	_info_left.add_theme_constant_override("separation", 10)
	left_panel.add_child(_info_left)

	var info_panel := PanelContainer.new()
	info_panel.add_theme_stylebox_override("panel", _box(COLOR_PANEL, COLOR_PANEL_EDGE, 22))
	info_panel.custom_minimum_size = Vector2(DETAIL_RIGHT_WIDTH, 0.0)
	_place(info_panel, Control.PRESET_TOP_RIGHT,
		Rect2(-DETAIL_MARGIN - DETAIL_RIGHT_WIDTH, TOP_BAR_HEIGHT + 64.0, DETAIL_RIGHT_WIDTH, 0.0))
	_hero_detail.add_child(info_panel)
	_info = VBoxContainer.new()
	_info.add_theme_constant_override("separation", 10)
	info_panel.add_child(_info)


# =====================================================================================
# Режим матча: 1 на 1 / 2 на 2
# =====================================================================================

func _set_mode(mode: String) -> void:
	selected_mode = Game.MODE_2V2 if mode == Game.MODE_2V2 else Game.MODE_1V1
	var two := selected_mode == Game.MODE_2V2
	if _finder != null:
		_finder.refresh()
	if _home_description != null:
		var bots := MatchFinder.vs_bots
		var who := ("Двое на двое: вы и бот-союзник против двух ботов. " if bots else "Двое на двое с союзником. ") \
			if two else ("Один на один против бота на центральной линии. " if bots else "Один на один на центральной линии. ")
		_home_description.text = who \
			+ "Выберите героя, купите стартовые предметы, добивайте крипов ради золота и опыта " \
			+ "и разрушьте вражеский трон."


func _make_tile(key: String) -> Button:
	var tile := Button.new()
	tile.custom_minimum_size = TILE_SIZE
	tile.focus_mode = Control.FOCUS_NONE
	tile.clip_contents = true
	var picture := TextureRect.new()
	picture.texture = _portraits[key]
	picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(picture)
	var strip := ColorRect.new()
	strip.color = Color(0, 0, 0, 0.6)
	strip.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	strip.offset_top = -24.0
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(strip)
	var name_label := _label(_heroes[key].unit_name, 13, COLOR_TEXT)
	name_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_label.offset_top = -23.0
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tile.add_child(name_label)
	tile.pressed.connect(func() -> void: open_hero(key))
	_tiles[key] = tile
	return tile


func _make_locked_tile() -> Control:
	var tile := PanelContainer.new()
	tile.custom_minimum_size = TILE_SIZE
	tile.add_theme_stylebox_override("panel", _box(Color(0.06, 0.065, 0.07, 0.9), Color(0.16, 0.16, 0.16)))
	var label := _label("скоро", 13, Color(0.35, 0.35, 0.35))
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	tile.add_child(label)
	return tile


func _fill_info(key: String) -> void:
	for child in _info_left.get_children() + _info.get_children():
		child.queue_free()
	var hero: Hero = _heroes[key]
	var attribute_color: Color = ATTRIBUTE_COLORS[hero.primary_attribute]

	var title := _label(hero.unit_name.to_upper(), 34, COLOR_TEXT, _title_font)
	title.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.custom_minimum_size.x = DETAIL_LEFT_WIDTH - 44.0
	_info_left.add_child(title)
	var subtitle := HBoxContainer.new()
	subtitle.add_theme_constant_override("separation", 8)
	subtitle.add_child(_attribute_dot(hero.primary_attribute, 12.0))
	subtitle.add_child(_label(ATTRIBUTE_NAMES[hero.primary_attribute].capitalize(), 15, attribute_color))
	subtitle.add_child(_label("·  " + ("Дальний бой" if hero.is_ranged else "Ближний бой"), 15, COLOR_DIM))
	_info_left.add_child(subtitle)
	_info_left.add_child(_separator())

	# Атрибуты с приростом — столбиком.
	_info_left.add_child(_label("АТРИБУТЫ", 15, COLOR_GOLD_DIM, _title_font))
	var attributes := GridContainer.new()
	attributes.columns = 3
	attributes.add_theme_constant_override("h_separation", 10)
	attributes.add_theme_constant_override("v_separation", 6)
	for entry in [
		[Hero.Attribute.STRENGTH, hero.get_strength(), hero.strength_gain],
		[Hero.Attribute.AGILITY, hero.get_agility(), hero.agility_gain],
		[Hero.Attribute.INTELLIGENCE, hero.get_intelligence(), hero.intelligence_gain],
	]:
		var main_color := COLOR_TEXT if entry[0] == hero.primary_attribute else COLOR_DIM
		var name_box := HBoxContainer.new()
		name_box.add_theme_constant_override("separation", 8)
		name_box.custom_minimum_size.x = 150.0
		name_box.add_child(_attribute_dot(entry[0], 10.0))
		name_box.add_child(_label(ATTRIBUTE_NAMES[entry[0]].capitalize(), 14, main_color))
		attributes.add_child(name_box)
		attributes.add_child(_label("%d" % roundi(entry[1]), 17, main_color))
		attributes.add_child(_label("+%.1f за уровень" % entry[2], 12, COLOR_DIM))
	_info_left.add_child(attributes)
	_info_left.add_child(_separator())
	_info_left.add_child(_label("ХАРАКТЕРИСТИКИ", 15, COLOR_GOLD_DIM, _title_font))

	var stats := GridContainer.new()
	stats.columns = 2
	stats.add_theme_constant_override("h_separation", 40)
	stats.add_theme_constant_override("v_separation", 4)
	var rows := [
		["Здоровье", "%d" % roundi(hero.get_max_health())],
		["Мана", "%d" % roundi(hero.get_max_mana())],
		["Урон", "%d–%d" % [roundi(hero.get_damage_min()), roundi(hero.get_damage_max())]],
		["Броня", "%.1f" % hero.get_armor()],
		["Скорость", "%d" % roundi(hero.get_move_speed() * 100.0)],
		["Дальность", "%d" % roundi(hero.get_attack_range() * 100.0)],
	]
	for row in rows:
		stats.add_child(_label(row[0], 13, COLOR_DIM))
		stats.add_child(_label(row[1], 14, COLOR_TEXT))
	_info_left.add_child(stats)

	_info.add_child(_label("СПОСОБНОСТИ", 15, COLOR_GOLD_DIM, _title_font))
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	# Значки ужимаются, чтобы пять способностей тоже влезли в панель.
	var count := maxi(hero.abilities.size(), 1)
	var icon_size := minf(80.0, (DETAIL_RIGHT_WIDTH - 44.0 - 12.0 * (count - 1)) / count)
	for i in hero.abilities.size():
		row.add_child(_make_ability_icon(hero.abilities[i], i, icon_size))
	_info.add_child(row)
	_info.add_child(_wrapped("Наведите на способность, чтобы прочитать описание.", 12, COLOR_DIM))


func _make_ability_icon(ability: Ability, index: int, icon_size := 80.0) -> Control:
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 4)
	var icon := AbilityIcon.new()
	icon.ability = ability
	icon.hotkey = HeroHud.ability_key(index)
	icon.custom_minimum_size = Vector2(icon_size, icon_size)
	icon.mouse_entered.connect(func() -> void: _show_tooltip(ability, icon))
	icon.mouse_exited.connect(func() -> void: _tooltip.visible = false)
	column.add_child(icon)
	# Длинное слово не рвём посередине: уменьшаем кегль, пока оно не влезет в ширину значка.
	var name_size := 11
	var longest := 0.0
	for word in ability.display_name.split(" ", false):
		longest = maxf(longest, UiFonts.body().get_string_size(word, HORIZONTAL_ALIGNMENT_LEFT, -1, name_size).x)
	while name_size > 8 and longest > icon_size - 2.0:
		longest *= float(name_size - 1) / name_size
		name_size -= 1
	var name_label := _wrapped(ability.display_name, name_size, COLOR_TEXT)
	name_label.custom_minimum_size.x = icon_size
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(name_label)
	return column


func _build_tooltip() -> void:
	_tooltip = PanelContainer.new()
	_tooltip.add_theme_stylebox_override("panel", _box(Color(0.03, 0.03, 0.04, 0.97), COLOR_GOLD_DIM, 14))
	_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_tooltip.visible = false
	_tooltip.z_index = 10
	add_child(_tooltip)


func _show_tooltip(ability: Ability, icon: Control) -> void:
	for child in _tooltip.get_children():
		child.queue_free()
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	column.custom_minimum_size.x = 340.0
	_tooltip.add_child(column)
	var title := ability.display_name + ("   (ульта)" if ability.is_ultimate else "")
	column.add_child(_label(title, 18, COLOR_GOLD, _title_font))
	column.add_child(_label(_target_text(ability), 12, COLOR_DIM))
	column.add_child(_wrapped(_describe_all_levels(ability), 14, COLOR_TEXT))
	if not ability.is_passive():
		column.add_child(_label("Мана: %s     Перезарядка: %s" % [_levels(ability.mana_costs, ability.max_level),
			_levels(ability.cooldowns, ability.max_level)], 12, Color(0.55, 0.72, 1.0)))
	_tooltip.visible = true
	_tooltip.reset_size()
	await get_tree().process_frame
	var rect := icon.get_global_rect()
	var size_now := _tooltip.size
	var x := clampf(rect.position.x + rect.size.x * 0.5 - size_now.x * 0.5, 8.0, get_viewport_rect().size.x - size_now.x - 8.0)
	_tooltip.position = Vector2(x, rect.end.y + 34.0)


## Описание, где числа даны по всем уровням: «на 30 / 40 / 50 / 60 сек».
func _describe_all_levels(ability: Ability) -> String:
	var text := ability.description
	for key in ability.values:
		var list: Array = ability.values[key]
		var value := ability.get_value_levels(key) if list.size() > 1 else Ability._format_number(float(list[0]))
		text = text.replace("{%s}" % key, value)
	return text


func _target_text(ability: Ability) -> String:
	match ability.target_type:
		Ability.TargetType.NO_TARGET:
			return "Без цели"
		Ability.TargetType.UNIT:
			return "Цель: союзник" if ability.target_team == Ability.TargetTeam.ALLY else "Цель: враг"
		Ability.TargetType.POINT:
			return "Цель: точка"
	return "Пассивная"


func _levels(values: Array, max_level: int) -> String:
	var parts: PackedStringArray = []
	for i in mini(values.size(), max_level):
		parts.append(Ability._format_number(float(values[i])))
	return " / ".join(parts)


# =====================================================================================
# Загрузка
# =====================================================================================

func _show_loading() -> void:
	var cover := ColorRect.new()
	cover.color = Color(0.02, 0.02, 0.025)
	cover.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(cover)
	var column := VBoxContainer.new()
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", 14)
	_place(column, Control.PRESET_CENTER, Rect2(-300.0, -60.0, 600.0, 120.0))
	cover.add_child(column)
	var heading := _label("ЗАГРУЗКА", 34, COLOR_GOLD, _title_font)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(heading)
	var hero_line := _label("Подключение к матчу · " + MatchFinder.describe(selected_mode, MatchFinder.vs_bots), 18, COLOR_TEXT)
	hero_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(hero_line)
	var tip := _label("Совет: добивайте своих крипов (ПКМ), чтобы враг не получил опыт.", 14, COLOR_DIM)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(tip)


# =====================================================================================
# Элементы оформления
# =====================================================================================


func _exit_tree() -> void:
	# Экземпляры для портретов — это узлы; они уйдут вместе со сценой.
	_heroes.clear()


# --- Маленькие рисованные элементы ---------------------------------------------------


## Значок способности: цвет способности, символ по типу цели, клавиша и рамка ульты.
class AbilityIcon extends Control:
	var ability: Ability = null
	var hotkey := ""

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func _draw() -> void:
		if ability == null:
			return
		var rect := Rect2(Vector2.ZERO, size)
		if ability.icon != null:
			draw_texture_rect(ability.icon, rect, false)
		else:
			_draw_placeholder(rect)
		var edge := MenuKit.COLOR_GOLD if ability.is_ultimate else Color(0.35, 0.33, 0.3)
		draw_rect(rect, edge, false, 2.0)
		if not hotkey.is_empty():
			var font := UiFonts.bold()
			draw_rect(Rect2(2, 2, 18, 18), Color(0, 0, 0, 0.7))
			draw_string(font, Vector2(6, 16), hotkey, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)

	## Пока у способности нет картинки: цвет способности и символ по типу цели.
	func _draw_placeholder(rect: Rect2) -> void:
		var color := ability.icon_color
		draw_rect(rect, color.darkened(0.55))
		draw_rect(rect.grow(-7.0), color.darkened(0.1))
		var center := rect.get_center()
		var glyph := Color(1, 1, 1, 0.85)
		match ability.target_type:
			Ability.TargetType.NO_TARGET:
				draw_arc(center, 17.0, 0.0, TAU, 32, glyph, 3.0)
				draw_circle(center, 6.0, glyph)
			Ability.TargetType.UNIT:
				draw_arc(center, 18.0, 0.0, TAU, 32, glyph, 2.0)
				draw_line(center + Vector2(-24, 0), center + Vector2(24, 0), glyph, 2.0)
				draw_line(center + Vector2(0, -24), center + Vector2(0, 24), glyph, 2.0)
			Ability.TargetType.POINT:
				draw_circle(center, 17.0, Color(glyph, 0.4))
				draw_arc(center, 17.0, 0.0, TAU, 32, glyph, 2.0)
			Ability.TargetType.PASSIVE:
				draw_colored_polygon(PackedVector2Array([center + Vector2(0, -19), center + Vector2(17, 0),
					center + Vector2(0, 19), center + Vector2(-17, 0)]), Color(glyph, 0.6))
