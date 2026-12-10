class_name Pregame
extends MenuKit
## Подготовка к матчу уже в игре, поверх карты (как в Dota): матч принят в меню →
## загружается карта → здесь выбор героя, стратегия и представление сторон (MatchSetup).
## Вернуться в меню нельзя — матч уже идёт.
##
## Карта видна за затемнением; на стратегии справа стоит выбранный герой (3D).
## finished — составы и покупки уже в Game.chosen_*: Game ставит героев и запускает
## часы, а этот экран уходит в прозрачность (fade_out).

signal finished

const BACKDROP := Color(0.0, 0.0, 0.0, 0.55)
const SHOWCASE_RECT := Rect2(-0.08, 0.16, 0.5, 0.62)  # доли экрана: x от центра, y, ширина, высота
const FADE_TIME := 0.6

var mode := Game.MODE_1V1

var _setup: MatchSetup = null
var _showcase: SubViewportContainer = null
var _showcase_pivot: Node3D = null


func _init(p_mode: String) -> void:
	mode = p_mode


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	build_kit()
	var backdrop := ColorRect.new()
	backdrop.color = BACKDROP
	backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(backdrop)
	_build_showcase()
	_setup = MatchSetup.new(self, mode)
	_setup.strategy_started.connect(_show_hero)
	_setup.launched.connect(func() -> void: finished.emit())
	add_child(_setup)


## Плавно исчезнуть (вместе со слоем-хозяином) — под ним уже матч с героями.
func fade_out(host: Node) -> void:
	_showcase.visible = false
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, FADE_TIME)
	tween.tween_callback(host.queue_free)


# --- Герой на стратегии -----------------------------------------------------------------

func _build_showcase() -> void:
	_showcase = SubViewportContainer.new()
	_showcase.stretch = true
	_showcase.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_showcase.anchor_left = 0.5 + SHOWCASE_RECT.position.x
	_showcase.anchor_top = SHOWCASE_RECT.position.y
	_showcase.anchor_right = _showcase.anchor_left + SHOWCASE_RECT.size.x
	_showcase.anchor_bottom = SHOWCASE_RECT.position.y + SHOWCASE_RECT.size.y
	_showcase.visible = false
	add_child(_showcase)

	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	_showcase.add_child(viewport)

	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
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

	var camera := Camera3D.new()
	camera.fov = 30.0
	viewport.add_child(camera)
	camera.look_at_from_position(Vector3(0.0, 1.3, -6.0), Vector3(0.0, 1.0, 0.0))

	_showcase_pivot = Node3D.new()
	viewport.add_child(_showcase_pivot)
	var sway := _showcase_pivot.create_tween().set_loops()
	sway.tween_property(_showcase_pivot, "rotation:y", 0.35, 4.0).set_trans(Tween.TRANS_SINE)
	sway.tween_property(_showcase_pivot, "rotation:y", -0.35, 4.0).set_trans(Tween.TRANS_SINE)


func _show_hero(key: String) -> void:
	for child in _showcase_pivot.get_children():
		child.queue_free()
	var hero := _spawn_display_hero(key, _showcase_pivot)
	var target_scale := hero.scale
	hero.scale = target_scale * 0.85
	create_tween().tween_property(hero, "scale", target_scale, 0.35) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_showcase.visible = true
