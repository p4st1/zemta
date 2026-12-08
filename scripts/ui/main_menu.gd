class_name MainMenu
extends Control
## Главное меню и выбор героя.
##
##   Слева всегда — колонка профиля: аватарка, ник и друзья (MenuSidebar).
##   Главная      — герой на подиуме в 3D, карточка матча, большая кнопка «ИГРАТЬ».
##   Герои        — сетка героев: строка на каждый атрибут (сила / ловкость / интеллект),
##                  с 3D-портретами. Клик по герою — сетка пропадает, герой во весь экран:
##                  слева характеристики, справа способности (подсказка при наведении),
##                  режим матча и «ИГРАТЬ» — загрузка матча. Esc / «‹ ВСЕ ГЕРОИ» — к сетке.
##   Предметы     — все предметы магазина с описаниями (MenuItems).
##
## Выбранный герой передаётся в игру через Game.chosen_hero.
## Отладочные параметры --hero / --screenshot сразу запускают матч, минуя меню.

const GAME_TITLE := "ЗАРЯ И МГЛА"
const GAME_SCENE := "res://scenes/main.tscn"

const COLOR_GOLD := Color(0.86, 0.74, 0.48)
const COLOR_GOLD_DIM := Color(0.55, 0.45, 0.27)
const COLOR_TEXT := Color(0.90, 0.88, 0.84)
const COLOR_DIM := Color(0.58, 0.58, 0.56)
const COLOR_PANEL := Color(0.04, 0.05, 0.06, 0.86)
const COLOR_PANEL_EDGE := Color(0.30, 0.27, 0.22)
const COLOR_PLAY := Color(0.17, 0.44, 0.19)
const COLOR_PLAY_HOVER := Color(0.22, 0.55, 0.24)
const COLOR_PLAY_EDGE := Color(0.50, 0.80, 0.42)
const ATTRIBUTE_COLORS := {
	Hero.Attribute.STRENGTH: Color(0.92, 0.32, 0.25),
	Hero.Attribute.AGILITY: Color(0.35, 0.85, 0.35),
	Hero.Attribute.INTELLIGENCE: Color(0.35, 0.65, 1.0),
}
const ATTRIBUTE_NAMES := {
	Hero.Attribute.STRENGTH: "СИЛА",
	Hero.Attribute.AGILITY: "ЛОВКОСТЬ",
	Hero.Attribute.INTELLIGENCE: "ИНТЕЛЛЕКТ",
}
const PORTRAIT_SIZE := Vector2i(320, 180)
const TILE_SIZE := Vector2(208, 117)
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
## Насколько высоким делаем любого героя на подиуме (они разного роста).
const SHOWCASE_HEIGHT := 2.0

enum Screen { HOME, HEROES, ITEMS }

var selected_hero := ""
var screen: Screen = Screen.HOME

var _title_font: Font = null
var _heroes := {}  # ключ -> Hero (экземпляр для портрета: из него берём данные)
var _portraits := {}  # ключ -> ViewportTexture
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
var _play_label: Label = null
## Подпись под кнопкой «Играть» на главной (режим матча).
var _home_play_sub: Label = null
## Режим матча и союзник (в 2 на 2). Пустой союзник — случайный.
var selected_mode := Game.MODE_1V1
var selected_ally := ""
var _mode_buttons := {}  # режим -> Button
var _ally_row: Control = null
var _ally_button: Button = null
var _lineup_label: Label = null
## Список «Управление» на главной (клавиши — из настроек, обновляется после их закрытия).
var _controls_grid: GridContainer = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	if _has_debug_args():
		_start_game.call_deferred()
		return
	# Сохранённые настройки (окно, разрешение) — один раз при запуске игры.
	Settings.ensure_loaded(get_window())
	_title_font = UiFonts.title()

	selected_hero = Game.chosen_hero if Game.HEROES.has(Game.chosen_hero) else Game.DEFAULT_HERO
	selected_mode = Game.MODE_2V2 if Game.chosen_mode == Game.MODE_2V2 else Game.MODE_1V1
	selected_ally = Game.chosen_ally if Game.HEROES.has(Game.chosen_ally) else ""
	# Противники выпадают заново при каждом заходе в меню.
	Game.chosen_enemies = []
	_build_stage()
	_build_vignette()
	# Портреты рендерятся в отдельных маленьких 3D-сценах: нужны и сетке, и аватаркам.
	for key in Game.HEROES:
		_make_portrait(key)
	_build_home()
	_build_hero_screen()
	_items_screen = MenuItems.new(self)
	add_child(_items_screen)
	_sidebar = MenuSidebar.new(self)
	add_child(_sidebar)
	_build_top_bar()
	_build_tooltip()
	_select_hero(selected_hero)
	_set_mode(selected_mode)
	show_screen(Screen.HOME)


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


## Портрет героя (живая текстура 3D-сцены) или null.
func portrait(key: String) -> Texture2D:
	return _portraits.get(key)


func hero_name(key: String) -> String:
	return _heroes[key].unit_name if _heroes.has(key) else key


func _select_hero(key: String) -> void:
	selected_hero = key
	for tile_key in _tiles:
		_style_tile(_tiles[tile_key], tile_key == key)
	_show_on_stage(key)
	_fill_info(key)
	# Союзник не может быть тем же героем.
	if selected_ally == key:
		selected_ally = ""
	_refresh_match_options()


func _start_game() -> void:
	Game.chosen_hero = selected_hero
	if _home != null:
		Game.chosen_mode = selected_mode
		Game.chosen_ally = selected_ally
	if _home != null:
		_show_loading()
		for i in 2:
			await get_tree().process_frame
	get_tree().change_scene_to_file(GAME_SCENE)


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


## Искры, медленно поднимающиеся вокруг подиума.
func _make_embers() -> GPUParticles3D:
	var particles := GPUParticles3D.new()
	particles.amount = 70
	particles.lifetime = 7.0
	particles.preprocess = 7.0
	particles.position = Vector3(0.0, -0.2, 0.5)
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = Vector3(4.0, 0.2, 2.5)
	process.direction = Vector3(0.0, 1.0, 0.0)
	process.spread = 25.0
	process.initial_velocity_min = 0.15
	process.initial_velocity_max = 0.45
	process.gravity = Vector3(0.05, 0.05, 0.0)
	process.scale_min = 0.5
	process.scale_max = 1.2
	var fade := Gradient.new()
	fade.set_color(0, Color(1.0, 0.6, 0.25, 0.0))
	fade.set_color(1, Color(1.0, 0.4, 0.1, 0.0))
	fade.add_point(0.2, Color(1.0, 0.7, 0.3, 1.0))
	var fade_texture := GradientTexture1D.new()
	fade_texture.gradient = fade
	process.color_ramp = fade_texture
	particles.process_material = process
	var quad := QuadMesh.new()
	quad.size = Vector2(0.04, 0.04)
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.albedo_color = Color(1.0, 0.8, 0.5) * 2.0
	quad.material = material
	particles.draw_pass_1 = quad
	return particles


func _show_on_stage(key: String) -> void:
	if _stage_hero != null:
		_stage_hero.queue_free()
	_stage_hero = _spawn_display_hero(key, _stage_pivot)
	# Появление: снизу с лёгким «пружинящим» масштабом.
	var target_scale := _stage_hero.scale
	_stage_hero.scale = target_scale * 0.85
	create_tween().tween_property(_stage_hero, "scale", target_scale, 0.35) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


## Герой-«манекен»: только внешний вид, логика выключена. Подгоняется по росту.
func _spawn_display_hero(key: String, parent: Node) -> Hero:
	var hero: Hero = Game.HEROES[key].new()
	hero.process_mode = Node.PROCESS_MODE_DISABLED
	parent.add_child(hero)
	hero.remove_from_group("units")
	hero.remove_from_group("heroes")
	var bounds := _visual_bounds(hero)
	# Подгоняем и по росту, и по ширине — чтобы широкая звезда не вылезала за кадр.
	var extent := maxf(bounds.end.y, bounds.size.x * 1.15)
	if extent > 0.01:
		hero.scale = Vector3.ONE * (SHOWCASE_HEIGHT / extent)
	hero.set_meta("display_height", bounds.end.y * hero.scale.y)
	return hero


## Габариты всех мешей узла (в его собственных координатах).
func _visual_bounds(root: Node3D) -> AABB:
	var result := AABB()
	var first := true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		var mesh_instance := node as MeshInstance3D
		if mesh_instance == null or not mesh_instance.is_visible_in_tree() or mesh_instance.mesh == null:
			continue
		var relative := root.global_transform.affine_inverse() * mesh_instance.global_transform
		var box := relative * mesh_instance.mesh.get_aabb()
		result = box if first else result.merge(box)
		first = false
	return result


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
	column.add_child(_label("МАТЧ ПРОТИВ БОТА", 22, COLOR_GOLD, _title_font))
	column.add_child(_separator())
	column.add_child(_wrapped("Один на один на центральной линии. Добивайте крипов ради золота и опыта, " \
		+ "ломайте башни и разрушьте вражеский трон.", 15, COLOR_TEXT))
	column.add_child(_label("УПРАВЛЕНИЕ", 15, COLOR_GOLD_DIM, _title_font))
	_controls_grid = GridContainer.new()
	_controls_grid.columns = 2
	_controls_grid.add_theme_constant_override("h_separation", 18)
	_controls_grid.add_theme_constant_override("v_separation", 4)
	column.add_child(_controls_grid)
	_fill_controls()

	var home_play := _play_button(func() -> void: show_screen(Screen.HEROES), "ИГРАТЬ", "")
	_home_play_sub = home_play.get_node("Sub") as Label
	_home.add_child(home_play)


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

	var play := _play_button(_start_game, "ИГРАТЬ", "")
	_play_label = play.get_node("Sub") as Label
	_hero_detail.add_child(play)
	_build_match_options()


# =====================================================================================
# Режим матча: 1 на 1 / 2 на 2 и союзник
# =====================================================================================

## Панель над кнопкой «Играть»: переключатель режима, выбор союзника, составы.
func _build_match_options() -> void:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _box(COLOR_PANEL, COLOR_PANEL_EDGE, 12))
	# Нижний край — над кнопкой «Играть», растёт вверх по содержимому.
	_place(panel, Control.PRESET_BOTTOM_RIGHT, Rect2(-420.0, -146.0, 380.0, 0.0))
	panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_hero_detail.add_child(panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 6)
	panel.add_child(column)

	var modes := HBoxContainer.new()
	modes.add_theme_constant_override("separation", 6)
	modes.add_child(_label("РЕЖИМ", 13, COLOR_DIM, _title_font))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	modes.add_child(spacer)
	for entry in [[Game.MODE_1V1, "1 НА 1"], [Game.MODE_2V2, "2 НА 2"]]:
		var button := _flat_button(entry[1], 18)
		button.custom_minimum_size = Vector2(96.0, 32.0)
		var mode: String = entry[0]
		button.pressed.connect(func() -> void: _set_mode(mode))
		modes.add_child(button)
		_mode_buttons[mode] = button
	column.add_child(modes)

	_ally_row = HBoxContainer.new()
	_ally_row.add_theme_constant_override("separation", 6)
	_ally_row.add_child(_label("СОЮЗНИК", 13, COLOR_DIM, _title_font))
	var ally_spacer := Control.new()
	ally_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_ally_row.add_child(ally_spacer)
	var prev := _flat_button("‹", 22)
	prev.pressed.connect(func() -> void: _cycle_ally(-1))
	_ally_row.add_child(prev)
	_ally_button = _flat_button("", 17)
	_ally_button.custom_minimum_size = Vector2(170.0, 30.0)
	_ally_button.add_theme_color_override("font_color", COLOR_TEXT)
	_ally_button.pressed.connect(func() -> void: _cycle_ally(1))
	_ally_row.add_child(_ally_button)
	var next := _flat_button("›", 22)
	next.pressed.connect(func() -> void: _cycle_ally(1))
	_ally_row.add_child(next)
	column.add_child(_ally_row)

	_lineup_label = _label("", 12, COLOR_DIM)
	_lineup_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_lineup_label)


func _set_mode(mode: String) -> void:
	selected_mode = Game.MODE_2V2 if mode == Game.MODE_2V2 else Game.MODE_1V1
	_refresh_match_options()


## Союзник по кругу: «Случайный», потом все герои, кроме выбранного.
func _cycle_ally(step: int) -> void:
	var options: Array = [""]
	for key in Game.HEROES:
		if key != selected_hero:
			options.append(key)
	var index := options.find(selected_ally)
	selected_ally = options[posmod(index + step, options.size())]
	_refresh_match_options()


func _refresh_match_options() -> void:
	var two := selected_mode == Game.MODE_2V2
	for mode in _mode_buttons:
		var button: Button = _mode_buttons[mode]
		var active: bool = mode == selected_mode
		button.add_theme_color_override("font_color", COLOR_GOLD if active else COLOR_DIM)
		button.add_theme_stylebox_override("normal", _box(Color(0.86, 0.74, 0.48, 0.16) if active else Color(0, 0, 0, 0),
			COLOR_GOLD_DIM if active else Color(0, 0, 0, 0)))
	if _ally_row != null:
		_ally_row.visible = two
	if _ally_button != null:
		_ally_button.text = "Случайный" if selected_ally.is_empty() else _heroes[selected_ally].unit_name
	if _lineup_label != null:
		_lineup_label.text = _lineup_text()
	var mode_text := "2 на 2 · с ботом-союзником" if two else "1 на 1 · против бота"
	if _home_play_sub != null:
		_home_play_sub.text = mode_text
	if _play_label != null and _heroes.has(selected_hero):
		_play_label.text = "ИГРАТЬ ЗА: %s · %s" % [_heroes[selected_hero].unit_name.to_upper(),
			"2 НА 2" if two else "1 НА 1"]


## «Против: …» — кто будет в матче при текущем выборе.
func _lineup_text() -> String:
	if not _heroes.has(selected_hero):
		return ""
	if selected_mode == Game.MODE_2V2 and selected_ally.is_empty():
		Game.chosen_enemies = []
		return "Союзник выберется случайно, против — двое случайных из остальных."
	# Противники выпадают случайно и сохраняются, пока подходят к выбору (не игрок и не союзник).
	var dawn: Array = [selected_hero] if selected_mode != Game.MODE_2V2 else [selected_hero, selected_ally]
	Game.chosen_enemies = Game.pick_enemies(dawn, 2 if selected_mode == Game.MODE_2V2 else 1, Game.chosen_enemies)
	var names: Array = Game.chosen_enemies.map(func(key: String) -> String: return _heroes[key].unit_name)
	return "Против: " + " и ".join(PackedStringArray(names))


func _make_portrait(key: String) -> void:
	var viewport := SubViewport.new()
	viewport.size = PORTRAIT_SIZE
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(viewport)

	var hero := _spawn_display_hero(key, viewport)
	_heroes[key] = hero
	var height: float = hero.get_meta("display_height", SHOWCASE_HEIGHT)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = (ATTRIBUTE_COLORS[hero.primary_attribute] as Color).darkened(0.82)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.6, 0.58, 0.55)
	environment.ambient_light_energy = 0.5
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	viewport.add_child(world_environment)

	var light := DirectionalLight3D.new()
	light.light_energy = 1.3
	light.rotation_degrees = Vector3(-35.0, 160.0, 0.0)
	viewport.add_child(light)
	var rim := OmniLight3D.new()
	rim.position = Vector3(0.8, height * 0.9, 1.0)
	rim.light_color = ATTRIBUTE_COLORS[hero.primary_attribute]
	rim.light_energy = 1.5
	viewport.add_child(rim)

	# Кадр — верхняя часть фигуры, чуть сбоку.
	var camera := Camera3D.new()
	camera.fov = 30.0
	var focus := Vector3(0.0, height * 0.74, 0.0)
	camera.position = focus + Vector3(0.45, 0.1, -height * 1.2)
	viewport.add_child(camera)
	camera.look_at(focus)
	_portraits[key] = viewport.get_texture()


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


func _style_tile(tile: Button, selected: bool) -> void:
	var edge := COLOR_GOLD if selected else Color(0.2, 0.2, 0.2)
	var normal := _box(Color(0, 0, 0, 0), edge, 0)
	normal.set_border_width_all(3 if selected else 1)
	var hover := _box(Color(1, 1, 1, 0.06), COLOR_GOLD if selected else COLOR_GOLD_DIM, 0)
	hover.set_border_width_all(3 if selected else 2)
	# Рамка рисуется поверх портрета: используем её как «стиль фокуса».
	tile.add_theme_stylebox_override("normal", StyleBoxEmpty.new())
	tile.add_theme_stylebox_override("hover", StyleBoxEmpty.new())
	tile.add_theme_stylebox_override("pressed", StyleBoxEmpty.new())
	var frame := tile.get_node_or_null("Frame") as Panel
	if frame == null:
		frame = Panel.new()
		frame.name = "Frame"
		frame.set_anchors_preset(Control.PRESET_FULL_RECT)
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		tile.add_child(frame)
		tile.mouse_entered.connect(_set_tile_hover.bind(tile, true))
		tile.mouse_exited.connect(_set_tile_hover.bind(tile, false))
	frame.set_meta("normal", normal)
	frame.set_meta("hover_style", hover)
	_refresh_frame(tile)


func _set_tile_hover(tile: Button, hovered: bool) -> void:
	tile.get_node("Frame").set_meta("hover", hovered)
	_refresh_frame(tile)


func _refresh_frame(tile: Button) -> void:
	var frame := tile.get_node("Frame") as Panel
	var hovered: bool = frame.get_meta("hover", false)
	frame.add_theme_stylebox_override("panel", frame.get_meta("hover_style" if hovered else "normal"))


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
	var hero_line := _label("Ваш герой: " + _heroes[selected_hero].unit_name, 18, COLOR_TEXT)
	hero_line.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(hero_line)
	var tip := _label("Совет: добивайте своих крипов (ПКМ), чтобы враг не получил опыт.", 14, COLOR_DIM)
	tip.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	column.add_child(tip)


# =====================================================================================
# Элементы оформления
# =====================================================================================

func _play_button(on_press: Callable, text: String, subtitle: String) -> Button:
	var button := Button.new()
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(380.0, 96.0)
	_place(button, Control.PRESET_BOTTOM_RIGHT, Rect2(-420.0, -132.0, 380.0, 96.0))
	var normal := _box(COLOR_PLAY, COLOR_PLAY_EDGE, 0)
	normal.set_border_width_all(2)
	normal.shadow_color = Color(0.2, 0.6, 0.2, 0.35)
	normal.shadow_size = 14
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = COLOR_PLAY_HOVER
	hover.shadow_size = 22
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = COLOR_PLAY.darkened(0.2)
	button.add_theme_stylebox_override("normal", normal)
	button.add_theme_stylebox_override("hover", hover)
	button.add_theme_stylebox_override("pressed", pressed)
	button.pressed.connect(on_press)

	var title := _label(text, 36, Color(0.95, 1.0, 0.92), _title_font)
	title.set_anchors_preset(Control.PRESET_FULL_RECT)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	title.offset_bottom = -14.0
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(title)
	var sub := _label(subtitle, 13, Color(0.75, 0.92, 0.72))
	sub.name = "Sub"
	sub.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	sub.offset_top = -30.0
	sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	sub.mouse_filter = Control.MOUSE_FILTER_IGNORE
	button.add_child(sub)
	return button


## Привязать к углу/краю экрана и задать прямоугольник относительно точки привязки.
func _place(control: Control, preset: Control.LayoutPreset, rect: Rect2) -> void:
	control.set_anchors_preset(preset)
	control.offset_left = rect.position.x
	control.offset_top = rect.position.y
	control.offset_right = rect.end.x
	control.offset_bottom = rect.end.y


func _flat_button(text: String, font_size: int) -> Button:
	var button := Button.new()
	button.text = text
	button.flat = true
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font", _title_font)
	button.add_theme_font_size_override("font_size", font_size)
	button.add_theme_color_override("font_color", COLOR_DIM)
	button.add_theme_color_override("font_hover_color", Color.WHITE)
	button.add_theme_color_override("font_pressed_color", COLOR_GOLD)
	return button


func _label(text: String, font_size: int, color: Color, font: Font = null) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.7))
	label.add_theme_constant_override("shadow_offset_y", 1)
	if font != null:
		label.add_theme_font_override("font", font)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label


func _wrapped(text: String, font_size: int, color: Color) -> Label:
	var label := _label(text, font_size, color)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 340.0
	return label


func _separator() -> Control:
	var line := ColorRect.new()
	line.color = COLOR_PANEL_EDGE
	line.custom_minimum_size = Vector2(0.0, 1.0)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return line


func _attribute_dot(attribute: int, diameter: float) -> Control:
	var dot := AttributeDot.new()
	dot.color = ATTRIBUTE_COLORS[attribute]
	dot.custom_minimum_size = Vector2(diameter, diameter)
	dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return dot


func _box(color: Color, edge: Color, padding := 0) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = edge
	style.set_border_width_all(1)
	style.set_content_margin_all(padding)
	return style


static func _material(color: Color, roughness: float, emission := Color.BLACK) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = roughness
	if emission != Color.BLACK:
		material.emission_enabled = true
		material.emission = emission
	return material


func _exit_tree() -> void:
	# Экземпляры для портретов — это узлы; они уйдут вместе со сценой.
	_heroes.clear()


# --- Маленькие рисованные элементы ---------------------------------------------------

## Кружок цвета атрибута.
class AttributeDot extends Control:
	var color := Color.WHITE

	func _draw() -> void:
		var radius := minf(size.x, size.y) * 0.5
		draw_circle(size * 0.5, radius, color.darkened(0.4))
		draw_circle(size * 0.5, radius * 0.7, color)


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
		var edge := MainMenu.COLOR_GOLD if ability.is_ultimate else Color(0.35, 0.33, 0.3)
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
