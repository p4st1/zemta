class_name MenuKit
extends Control
## Общие детали интерфейса меню и подготовки к матчу: цвета, шрифт заголовков, рамки,
## кнопки, подписи и 3D-портреты героев. Наследники: MainMenu (главное меню) и Pregame
## (выбор героя и стратегия в игре). MatchSetup, StrategyShop и TeamIntro строят себя
## через этот набор, поэтому работают поверх любого из них.
##
## Наследник в _ready зовёт build_kit() (или сам заполняет _title_font и портреты).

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
## Насколько высоким делаем любого героя на подиуме (они разного роста).
const SHOWCASE_HEIGHT := 2.0

var _title_font: Font = null
var _heroes := {}  # ключ -> Hero (экземпляр для портрета: из него берём данные)
var _portraits := {}  # ключ -> ViewportTexture


## Шрифт заголовков и портреты всех героев (живые 3D-текстуры, по SubViewport на героя).
func build_kit() -> void:
	_title_font = UiFonts.title()
	for key in Game.HEROES:
		_make_portrait(key)


## Портрет героя (живая текстура 3D-сцены) или null.
func portrait(key: String) -> Texture2D:
	return _portraits.get(key)


func hero_name(key: String) -> String:
	return _heroes[key].unit_name if _heroes.has(key) else key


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


## Кружок цвета атрибута.
class AttributeDot extends Control:
	var color := Color.WHITE

	func _draw() -> void:
		var radius := minf(size.x, size.y) * 0.5
		draw_circle(size * 0.5, radius, color.darkened(0.4))
		draw_circle(size * 0.5, radius * 0.7, color)
