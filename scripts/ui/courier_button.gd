class_name CourierButton
extends Control
## Кнопка курьера над кнопкой магазина: «Доставить (F)» и что курьер делает сейчас
## (клавиша — из настроек, Settings.key(&"courier")).
##
## Клик или F — курьер забирает тайник у фонтана и везёт герою (Courier.order_deliver).
## Если нельзя (тайник пуст, курьер погиб, уже в пути) — сообщение внизу экрана.
## Положение — над ShopPanel.get_button_rect().

const HEIGHT := 40.0
const GAP := 6.0

const COLOR_BACK := Color(0.07, 0.08, 0.10, 0.94)
const COLOR_EDGE := Color(0.32, 0.30, 0.26)
const COLOR_TEXT := Color(0.92, 0.90, 0.85)
const COLOR_DIM := Color(0.60, 0.60, 0.58)
const COLOR_READY := Color(1.0, 0.82, 0.30)

var hero: Hero = null
var hud: HeroHud = null

var _font: Font = null
var _button: Control = null
var _hovered := false


func setup(p_hero: Hero, p_hud: HeroHud) -> void:
	hero = p_hero
	hud = p_hud


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	_button = Control.new()
	_button.name = "CourierButton"
	_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_button.draw.connect(_draw_button)
	_button.gui_input.connect(_on_button_input)
	_button.mouse_entered.connect(func() -> void: _hovered = true)
	_button.mouse_exited.connect(func() -> void: _hovered = false)
	add_child(_button)


## Отправить курьера; ошибка — сообщением. true — курьер полетел.
func deliver() -> bool:
	if hero == null or hero.courier == null:
		return false
	var error := hero.courier.get_deliver_error()
	if not error.is_empty():
		if hud != null:
			hud.show_message(error)
		return false
	return hero.courier.order_deliver()


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if hero == null or key == null or not key.pressed or key.echo or GameChat.typing:
		return
	if key.physical_keycode == Settings.key(&"courier"):
		deliver()
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	_button.visible = hero != null and hero.courier != null
	if not _button.visible or hud == null or hud.shop == null:
		return
	var shop_rect := hud.shop.get_button_rect()
	_button.size = Vector2(shop_rect.size.x, HEIGHT)
	_button.position = shop_rect.position - Vector2(0.0, GAP + HEIGHT)
	_button.queue_redraw()


func _on_button_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		deliver()
		_button.accept_event()


func _draw_button() -> void:
	var courier := hero.courier
	var rect := Rect2(Vector2.ZERO, _button.size)
	# Подсвечена, когда есть что везти и курьер свободен.
	var ready := courier.get_deliver_error().is_empty()
	_button.draw_rect(rect, COLOR_BACK.lerp(COLOR_READY, 0.12 if _hovered else 0.0))
	_button.draw_rect(rect, COLOR_READY if ready else COLOR_EDGE, false, 1.0)
	_draw_balloon(Vector2(16.0, rect.size.y * 0.5), ready)
	_text("Доставить  (%s)" % Settings.key_name(&"courier"), Vector2(32.0, 17.0), 14, COLOR_TEXT if ready else COLOR_DIM)
	_text("Курьер: " + courier.get_status_text(), Vector2(32.0, 32.0), 11, COLOR_DIM)


## Маленький значок воздушного шара.
func _draw_balloon(center: Vector2, ready: bool) -> void:
	var color := COLOR_READY if ready else COLOR_DIM
	_button.draw_circle(center + Vector2(0.0, -4.0), 6.5, color)
	_button.draw_line(center + Vector2(-3.0, 2.0), center + Vector2(-2.0, 7.0), color, 1.0)
	_button.draw_line(center + Vector2(3.0, 2.0), center + Vector2(2.0, 7.0), color, 1.0)
	_button.draw_rect(Rect2(center + Vector2(-3.0, 7.0), Vector2(6.0, 4.0)), color)


func _text(text: String, at: Vector2, font_size: int, color: Color) -> void:
	_button.draw_string(_font, at, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
