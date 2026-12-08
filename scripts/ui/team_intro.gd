class_name TeamIntro
extends Control
## Представление сторон перед матчем (после стратегии, MatchSetup). По очереди:
##
##   1. экран стратегии уходит в черноту;
##   2. «СИЛЫ ЗАРИ» — герои Зари стоят в полный рост на постаментах (3D);
##   3. снова темнота, затем «СИЛЫ МГЛЫ» — так же стоят герои Мглы;
##   4. темнота — finished (дальше загрузка матча).
##
## Постаментов всегда 5 (под будущие 5 на 5): герои встают от центра к краям, пустые
## постаменты тусклые. Клик, Esc, пробел или Enter — пропустить представление.

signal finished

const TEAM_SLOTS := 5
## Порядок заполнения постаментов: от центра к краям.
const SLOT_ORDER := [2, 1, 3, 0, 4]
const SLOT_SPACING := 1.8
## Крайние постаменты чуть дальше от камеры — ряд стоит дугой.
const SLOT_ARC := [0.9, 0.25, 0.0, 0.25, 0.9]
const PEDESTAL_HEIGHT := 0.14
const CAMERA_POSITION := Vector3(0.0, 1.9, -8.2)
const CAMERA_TARGET := Vector3(0.0, 1.15, 0.0)
const CAMERA_FOV := 34.0

const BLACKOUT_TIME := 0.8
const REVEAL_TIME := 0.5
const TITLE_TIME := 0.5
const HERO_TIME := 0.5
const HERO_STAGGER := 0.2
const TEAM_HOLD := 2.0

var menu: MainMenu
var dawn: Array = []
var dusk: Array = []

var _black: ColorRect = null
var _view: SubViewportContainer = null
var _camera: Camera3D = null
var _slots_root: Node3D = null
var _title: Label = null
var _names_layer: Control = null
## Подписи героев: [Label, точка в 3D, над которой подпись].
var _names: Array = []
var _sequence: Tween = null
var _done := false


func _init(p_menu: MainMenu, p_dawn: Array, p_dusk: Array) -> void:
	menu = p_menu
	dawn = p_dawn
	dusk = p_dusk


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	_build_scene()
	_names_layer = Control.new()
	_names_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	_names_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_names_layer)
	_title = menu._label("", 46, Color.WHITE, menu._title_font)
	_title.set_anchors_preset(Control.PRESET_TOP_WIDE)
	_title.offset_top = 48.0
	_title.offset_bottom = 110.0
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_title)
	_black = ColorRect.new()
	_black.color = Color(0.01, 0.01, 0.015)
	_black.set_anchors_preset(Control.PRESET_FULL_RECT)
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_black.modulate.a = 0.0
	add_child(_black)
	_view.visible = false
	_title.visible = false

	_sequence = create_tween()
	_sequence.tween_property(_black, "modulate:a", 1.0, BLACKOUT_TIME)
	_append_team(dawn, "СИЛЫ ЗАРИ", HeroHud.COLOR_DAWN, true)
	_sequence.tween_property(_black, "modulate:a", 1.0, REVEAL_TIME)
	_append_team(dusk, "СИЛЫ МГЛЫ", HeroHud.COLOR_DUSK, false)
	_sequence.tween_property(_black, "modulate:a", 1.0, REVEAL_TIME)
	_sequence.tween_callback(_finish)


func _process(_delta: float) -> void:
	# Подписи держатся под своими героями (камера неподвижна, но размер окна может меняться).
	for entry in _names:
		var label: Label = entry[0]
		var point: Vector3 = entry[1]
		var screen := _camera.unproject_position(point)
		label.position = Vector2(screen.x - label.size.x * 0.5, screen.y)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed:
		_finish()
		accept_event()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel") or event.is_action_pressed(&"ui_accept"):
		_finish()
		get_viewport().set_input_as_handled()


func _finish() -> void:
	if _done:
		return
	_done = true
	if _sequence != null and _sequence.is_valid():
		_sequence.kill()
	finished.emit()


## Выход одной команды: в темноте ставим её героев, открываем, держим.
func _append_team(heroes: Array, heading: String, color: Color, is_player_team: bool) -> void:
	var mounts: Array = []
	var labels: Array = []
	_sequence.tween_callback(func() -> void:
		_show_team(heroes, heading, color, is_player_team, mounts, labels))
	_sequence.tween_property(_black, "modulate:a", 0.0, REVEAL_TIME)
	_sequence.parallel().tween_property(_title, "modulate:a", 1.0, TITLE_TIME).from(0.0)
	# Герои появляются по одному (от центра): вырастают на постаменте.
	for i in TEAM_SLOTS:
		var delay := REVEAL_TIME * 0.6 + HERO_STAGGER * i
		_sequence.parallel().tween_method(func(t: float) -> void: _grow(mounts, labels, i, t),
			0.0, 1.0, HERO_TIME).set_delay(delay).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_sequence.tween_interval(TEAM_HOLD)


## Шаг появления i-го героя команды (t от 0 до 1, с «пружиной» чуть больше 1).
func _grow(mounts: Array, labels: Array, index: int, t: float) -> void:
	if index >= mounts.size():
		return
	var mount: Node3D = mounts[index]
	mount.scale = Vector3.ONE * maxf(t, 0.001)
	var label: Label = labels[index]
	label.modulate.a = clampf(t, 0.0, 1.0)


# --- 3D-сцена ------------------------------------------------------------------------------

func _build_scene() -> void:
	_view = SubViewportContainer.new()
	_view.set_anchors_preset(Control.PRESET_FULL_RECT)
	_view.stretch = true
	_view.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_view)
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_4X
	_view.add_child(viewport)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color(0.02, 0.022, 0.03)
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.45, 0.42, 0.40)
	environment.ambient_light_energy = 0.3
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.glow_enabled = true
	environment.glow_intensity = 0.8
	environment.fog_enabled = true
	environment.fog_light_color = Color(0.06, 0.06, 0.07)
	environment.fog_density = 0.035
	var world_environment := WorldEnvironment.new()
	world_environment.environment = environment
	viewport.add_child(world_environment)

	_camera = Camera3D.new()
	_camera.fov = CAMERA_FOV
	_camera.position = CAMERA_POSITION
	viewport.add_child(_camera)
	_camera.look_at(CAMERA_TARGET)

	var key_light := DirectionalLight3D.new()
	key_light.light_color = Color(1.0, 0.9, 0.78)
	key_light.light_energy = 0.9
	key_light.rotation_degrees = Vector3(-40.0, 160.0, 0.0)
	viewport.add_child(key_light)

	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(40, 40)
	floor_mesh.mesh = plane
	floor_mesh.material_override = MainMenu._material(Color(0.05, 0.05, 0.055), 1.0)
	viewport.add_child(floor_mesh)
	viewport.add_child(menu._make_embers())

	_slots_root = Node3D.new()
	viewport.add_child(_slots_root)


func _slot_position(slot: int) -> Vector3:
	return Vector3((slot - (TEAM_SLOTS - 1) * 0.5) * -SLOT_SPACING, 0.0, SLOT_ARC[slot])


## Ставит постаменты и героев команды (герои пока «сжаты» — вырастают в _grow).
## mounts / labels заполняются в порядке появления (от центра к краям).
func _show_team(heroes: Array, heading: String, color: Color, is_player_team: bool,
		mounts: Array, labels: Array) -> void:
	for child in _slots_root.get_children():
		child.queue_free()
	for entry in _names:
		entry[0].queue_free()
	_names.clear()
	_view.visible = true
	_title.visible = true
	_title.text = heading
	_title.add_theme_color_override("font_color", color)

	for order in TEAM_SLOTS:
		var slot: int = SLOT_ORDER[order]
		var key: String = heroes[order] if order < heroes.size() else ""
		var base := _slot_position(slot)
		var filled := not key.is_empty()
		_add_pedestal(base, color, filled)
		if not filled:
			continue
		var mount := Node3D.new()
		mount.position = base + Vector3(0.0, PEDESTAL_HEIGHT, 0.0)
		# Лицом к камере, чуть развёрнуты к центру ряда.
		mount.rotation.y = -base.x * 0.06
		mount.scale = Vector3.ONE * 0.001
		_slots_root.add_child(mount)
		menu._spawn_display_hero(key, mount)
		mounts.append(mount)

		# Свет сверху в цвет команды на каждого героя.
		var spot := SpotLight3D.new()
		spot.position = base + Vector3(0.0, 4.2, -1.6)
		spot.light_color = Color.WHITE.lerp(color, 0.35)
		spot.light_energy = 5.0
		spot.spot_range = 7.0
		spot.spot_angle = 22.0
		_slots_root.add_child(spot)
		spot.look_at(base + Vector3(0.0, 1.0, 0.0))

		var is_player := is_player_team and order == 0
		var label := _name_label(menu.hero_name(key), "ВЫ" if is_player else "БОТ", is_player, color)
		label.modulate.a = 0.0
		_names_layer.add_child(label)
		_names.append([label, base + Vector3(0.0, -0.05, -0.75)])
		labels.append(label)


func _add_pedestal(base: Vector3, color: Color, filled: bool) -> void:
	var pedestal := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.62
	cylinder.bottom_radius = 0.7
	cylinder.height = PEDESTAL_HEIGHT
	cylinder.radial_segments = 40
	pedestal.mesh = cylinder
	pedestal.material_override = MainMenu._material(
		Color(0.14, 0.13, 0.13) if filled else Color(0.08, 0.08, 0.085), 0.9)
	pedestal.position = base + Vector3(0.0, PEDESTAL_HEIGHT * 0.5, 0.0)
	_slots_root.add_child(pedestal)
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.61
	torus.outer_radius = 0.65
	torus.rings = 48
	ring.mesh = torus
	var ring_color := color if filled else Color(0.22, 0.22, 0.23)
	ring.material_override = MainMenu._material(ring_color, 0.4, ring_color * (0.9 if filled else 0.15))
	ring.position = base + Vector3(0.0, PEDESTAL_HEIGHT, 0.0)
	_slots_root.add_child(ring)


func _name_label(hero_name: String, tag: String, is_player: bool, color: Color) -> Label:
	var label := menu._label("%s\n%s" % [hero_name, tag], 20, MainMenu.COLOR_TEXT, menu._title_font)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.custom_minimum_size = Vector2(240.0, 0.0)
	label.size = Vector2(240.0, 56.0)
	label.add_theme_constant_override("line_spacing", -2)
	if is_player:
		label.add_theme_color_override("font_color", MainMenu.COLOR_GOLD)
	label.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	label.add_theme_constant_override("outline_size", 4)
	return label
