class_name ShopPanel
extends Control
## Магазин: кнопка над плашкой золота (правый нижний угол) и окно со списком предметов.
##
## Открыть/закрыть — кнопкой или клавишей B, закрыть ещё и Esc. Клик по предмету — купить.
## У своего фонтана (или пока герой мёртв) покупка ложится в сумку, вдали — в тайник
## у фонтана (Hero.buy_item).
## Положение плашки золота — HeroHud.GOLD_BOX_SIZE и HeroHud.CORNER_MARGIN.
## Каждая покупка героя игрока (и кликом, и чем угодно ещё) — звук кассы.
## Продажа: предмет из сумки перетаскивают в окно магазина (или ПКМ по слоту — «Продать»,
## см. HeroHud). Только у лавки; вдали — сообщение «Продать можно только у лавки».

const BUTTON_HEIGHT := 30.0
const BUTTON_GAP := 6.0
## Предметы — сеткой: COLUMNS столбцов по CELL_WIDTH.
const COLUMNS := 2
const CELL_WIDTH := 300.0
const WINDOW_WIDTH := COLUMNS * CELL_WIDTH + 12.0
const HEADER_HEIGHT := 58.0
const ROW_HEIGHT := 56.0
const ICON_SIZE := 44.0
const INFO_HEIGHT := 70.0

const COLOR_BACK := Color(0.07, 0.08, 0.10, 0.94)
const COLOR_EDGE := Color(0.32, 0.30, 0.26)
const COLOR_TEXT := Color(0.92, 0.90, 0.85)
const COLOR_DIM := Color(0.60, 0.60, 0.58)
const COLOR_GOLD := Color(1.0, 0.82, 0.30)
const COLOR_BAD := Color(0.95, 0.35, 0.30)
const COLOR_OK := Color(0.45, 0.85, 0.45)
const COLOR_STASH := Color(0.95, 0.75, 0.35)

const BUY_SOUND := preload("res://assets/sounds/shop/item-purchase-cash-register-long.wav")
const BUY_VOLUME_DB := -4.0

var hero: Hero = null
var hud: HeroHud = null
var is_open := false

var _font: Font = null
var _catalog: Array[Item] = []
var _button: Control = null
var _window: Control = null
var _hovered_row := -1
var _button_hovered := false
var _audio: AudioStreamPlayer = null


func setup(p_hero: Hero, p_hud: HeroHud) -> void:
	if hero != null and hero.item_bought.is_connected(_on_item_bought):
		hero.item_bought.disconnect(_on_item_bought)
		hero.item_sold.disconnect(_on_item_sold)
	hero = p_hero
	hud = p_hud
	hero.item_bought.connect(_on_item_bought)
	hero.item_sold.connect(_on_item_sold)


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = UiFonts.body()
	_catalog = Item.catalog()

	_button = Control.new()
	_button.name = "ShopButton"
	_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_button.draw.connect(_draw_button)
	_button.gui_input.connect(_on_button_input)
	_button.mouse_entered.connect(func() -> void: _button_hovered = true)
	_button.mouse_exited.connect(func() -> void: _button_hovered = false)
	add_child(_button)

	_window = Control.new()
	_window.name = "ShopWindow"
	_window.mouse_filter = Control.MOUSE_FILTER_STOP
	_window.draw.connect(_draw_window)
	_window.gui_input.connect(_on_window_input)
	_window.mouse_exited.connect(func() -> void: _hovered_row = -1)
	_window.set_drag_forwarding(Callable(), _can_drop_on_window, _drop_on_window)
	_window.visible = false
	add_child(_window)

	_audio = AudioStreamPlayer.new()
	_audio.bus = Settings.BUS_INTERFACE
	_audio.stream = BUY_SOUND
	_audio.volume_db = BUY_VOLUME_DB
	_audio.max_polyphony = 3
	add_child(_audio)


## Где кнопка магазина на экране (над ней — кнопка курьера).
func get_button_rect() -> Rect2:
	return Rect2(_button.position, _button.size)


func _on_item_bought(_item_id: StringName) -> void:
	if _audio != null:
		_audio.play()


func _on_item_sold(_item_id: StringName, _gold: int) -> void:
	if _audio != null:
		_audio.play()


# --- Продажа перетаскиванием --------------------------------------------------------------

## Окно магазина принимает предмет из сумки своего героя (вдали от лавки — тоже: бросок
## покажет сообщение, а не молча ничего не сделает).
func _can_drop_on_window(_at: Vector2, data: Variant) -> bool:
	return HeroHud.item_drag_slot(data, hero) >= 0


func _drop_on_window(_at: Vector2, data: Variant) -> void:
	var slot := HeroHud.item_drag_slot(data, hero)
	if slot >= 0 and hud != null and hud.controller != null:
		hud.controller.sell_item(slot)


## Предмет из сумки, который сейчас тащат (или null).
func _dragged_item() -> Item:
	var viewport := get_viewport()
	if viewport == null or not viewport.gui_is_dragging():
		return null
	return hero.get_item(HeroHud.item_drag_slot(viewport.gui_get_drag_data(), hero))


func toggle() -> void:
	set_open(not is_open)


func set_open(open: bool) -> void:
	is_open = open
	_window.visible = open
	_hovered_row = -1


## Купить предмет по номеру строки (клик); ошибка — сообщением внизу экрана.
func buy(row: int) -> bool:
	if hero == null or row < 0 or row >= _catalog.size():
		return false
	var item_id := _catalog[row].id
	var error := hero.get_buy_error(item_id)
	if not error.is_empty():
		if hud != null:
			hud.show_message(error)
		return false
	return hero.buy_item(item_id)


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if hero == null or key == null or not key.pressed or key.echo or GameChat.typing:
		return
	if key.physical_keycode == Settings.key(&"shop"):
		toggle()
		get_viewport().set_input_as_handled()
	elif key.physical_keycode == KEY_ESCAPE and is_open:
		set_open(false)
		get_viewport().set_input_as_handled()


func _process(_delta: float) -> void:
	var screen := get_viewport_rect().size
	var margin := HeroHud.CORNER_MARGIN
	var gold_size := HeroHud.GOLD_BOX_SIZE
	_button.size = Vector2(gold_size.x, BUTTON_HEIGHT)
	_button.position = Vector2(screen.x - margin - gold_size.x,
			screen.y - margin - gold_size.y - BUTTON_GAP - BUTTON_HEIGHT)
	var height := HEADER_HEIGHT + _grid_rows() * ROW_HEIGHT + INFO_HEIGHT
	_window.size = Vector2(WINDOW_WIDTH, height)
	# Окно — над кнопкой курьера (она стоит над кнопкой магазина).
	var bottom := _button.position.y - BUTTON_GAP
	if hud != null and hud.courier_button != null:
		bottom -= CourierButton.HEIGHT + CourierButton.GAP
	_window.position = Vector2(screen.x - margin - WINDOW_WIDTH, bottom - height)
	_button.queue_redraw()
	if is_open:
		_window.queue_redraw()


# --- Кнопка ---------------------------------------------------------------------------

func _on_button_input(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		toggle()
		_button.accept_event()


func _draw_button() -> void:
	var rect := Rect2(Vector2.ZERO, _button.size)
	HeroHud.draw_plate(_button, rect, 6.0, 0.0, is_open)
	if is_open or _button_hovered:
		_button.draw_rect(rect.grow(-1.0), Color(COLOR_GOLD, 0.16 if is_open else 0.08))
	var in_range := hero != null and hero.can_shop_here()
	# Точка-индикатор: зелёная — у фонтана (покупки в сумку), серая — в тайник.
	_button.draw_circle(Vector2(14.0, rect.size.y * 0.5), 4.0, COLOR_OK if in_range else COLOR_DIM)
	_text(_button, "Магазин  (%s)" % Settings.key_name(&"shop"), Vector2(rect.size.x * 0.5 + 6.0, rect.size.y * 0.5 + 5.0), 14,
			COLOR_TEXT, true)


# --- Окно -------------------------------------------------------------------------------

func _on_window_input(event: InputEvent) -> void:
	var motion := event as InputEventMouseMotion
	if motion != null:
		_hovered_row = _row_at(motion.position)
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
		buy(_row_at(click.position))
	# Окно «съедает» мышь: клик по нему не отправляет героя идти.
	_window.accept_event()


func _grid_rows() -> int:
	return ceili(_catalog.size() / float(COLUMNS))


## Номер предмета под точкой окна (-1 — мимо).
func _row_at(point: Vector2) -> int:
	var y := point.y - HEADER_HEIGHT
	var x := point.x - 6.0
	if y < 0.0 or x < 0.0 or x >= COLUMNS * CELL_WIDTH:
		return -1
	var index := int(y / ROW_HEIGHT) * COLUMNS + int(x / CELL_WIDTH)
	return index if index < _catalog.size() else -1


func _cell_origin(index: int) -> Vector2:
	return Vector2(6.0 + (index % COLUMNS) * CELL_WIDTH, HEADER_HEIGHT + floori(float(index) / COLUMNS) * ROW_HEIGHT)


func _draw_window() -> void:
	if hero == null:
		return
	var size := _window.size
	HeroHud.draw_plate(_window, Rect2(Vector2.ZERO, size), 10.0, 0.0)
	var dragged := _dragged_item()
	if dragged != null:
		_window.draw_rect(Rect2(Vector2.ZERO, size).grow(-2.0),
				COLOR_GOLD if hero.is_in_shop_range() else COLOR_BAD, false, 2.0)
	_window.draw_string(hud._title_font if hud != null else _font, Vector2(14.0, 27.0), "МАГАЗИН",
			HORIZONTAL_ALIGNMENT_LEFT, -1, 18, HeroHud.COLOR_XP)
	_text(_window, "%s / Esc — закрыть" % Settings.key_name(&"shop"), Vector2(size.x - 14.0, 24.0), 11, COLOR_DIM, false, true)
	var in_range := hero.can_shop_here()
	_text(_window, "У фонтана — покупки сразу в сумку" if in_range else "Далеко от фонтана — покупки в тайник",
			Vector2(14.0, 46.0), 12, COLOR_OK if in_range else COLOR_STASH)

	for row in _catalog.size():
		var item := _catalog[row]
		var origin := _cell_origin(row)
		var top := origin.y
		var row_rect := Rect2(origin.x, top, CELL_WIDTH - 4.0, ROW_HEIGHT - 4.0)
		if row == _hovered_row:
			_window.draw_rect(row_rect, Color(1, 1, 1, 0.06))
		var icon_rect := Rect2(origin.x + 6.0, top + 4.0, ICON_SIZE, ICON_SIZE)
		item.draw_icon(_window, icon_rect)
		_window.draw_rect(icon_rect, COLOR_EDGE, false, 1.0)
		var x := icon_rect.end.x + 12.0
		_text(_window, item.display_name, Vector2(x, top + 21.0), 15, COLOR_TEXT)
		var owned: PackedStringArray = []
		if hero.count_item(item.id) > 0:
			owned.append("в сумке: %d" % hero.count_item(item.id))
		if hero.count_in_stash(item.id) > 0:
			owned.append("в тайнике: %d" % hero.count_in_stash(item.id))
		if not owned.is_empty():
			_text(_window, ",  ".join(owned), Vector2(x, top + 40.0), 11, COLOR_DIM)
		# Цена справа: красная, если не хватает золота.
		var price_color := COLOR_GOLD if hero.gold >= item.price else COLOR_BAD
		var price_x := row_rect.end.x - 10.0
		_text(_window, str(item.price), Vector2(price_x, top + 31.0), 16, price_color, false, true)
		var price_width := _font.get_string_size(str(item.price), HORIZONTAL_ALIGNMENT_LEFT, -1, 16).x
		_window.draw_circle(Vector2(price_x - price_width - 10.0, top + 25.0), 6.0, COLOR_GOLD)

	# Описание предмета под курсором.
	var info_top := HEADER_HEIGHT + _grid_rows() * ROW_HEIGHT
	_window.draw_line(Vector2(10.0, info_top), Vector2(size.x - 10.0, info_top), COLOR_EDGE, 1.0)
	var info := "Наведите на предмет, чтобы прочитать о нём. Клик — купить. " \
			+ "Перетащите предмет из сумки сюда — продать (только у лавки)."
	var info_color := COLOR_DIM if _hovered_row < 0 else COLOR_TEXT
	if dragged != null:
		if hero.is_in_shop_range():
			var over := Rect2(Vector2.ZERO, size).has_point(_window.get_local_mouse_position())
			info = ("Отпустите — продать «%s» за %d золота" if over else "Перетащите сюда — продать «%s» за %d золота") \
					% [dragged.display_name, dragged.get_sell_price()]
			info_color = COLOR_GOLD
		else:
			info = Hero.SELL_AWAY_ERROR
			info_color = COLOR_BAD
	elif _hovered_row >= 0:
		info = _catalog[_hovered_row].get_description()
	_window.draw_multiline_string(_font, Vector2(14.0, info_top + 20.0), info, HORIZONTAL_ALIGNMENT_LEFT,
			size.x - 28.0, 12, 4, info_color)


func _text(canvas: CanvasItem, text: String, at: Vector2, font_size: int, color: Color,
		centered := false, right := false) -> void:
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var x := at.x
	if centered:
		x -= width * 0.5
	elif right:
		x -= width
	canvas.draw_string(_font, Vector2(roundf(x), at.y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
