class_name StrategyShop
extends PanelContainer
## Стартовый закуп на стадии стратегии (MatchSetup): все предметы магазина,
## стартовое золото героя и сумка на 6 слотов.
##
## Клик по карточке — купить (расходник ложится зарядом к такому же), клик по слоту
## сумки — продать купленное в нём обратно по полной цене. В последнем слоте, как и в
## матче, с начала лежит свиток телепортации (его не продать, докупленные заряды — можно).
##
## В матч уходит список покупок (purchases()): Game покупает их герою игрока по порядку.

const CARD_SIZE := Vector2(232.0, 56.0)
const COLUMNS := 3
const BAG_SLOT := Vector2(64.0, 64.0)
const COLOR_COIN := Color(1.0, 0.82, 0.3)

var menu: MenuKit
var hero_key := ""
var gold := Hero.STARTING_GOLD

var _catalog: Array[Item] = []
var _cards := {}  # id -> Button
## Сумка: в каждом слоте null или {"item": Item, "charges": int, "bought": int}.
## bought — сколько зарядов куплено здесь (их и возвращает продажа).
var _bag: Array = []
var _bag_views: Array[BagSlot] = []
var _gold_label: Label = null
var _detail_label: Label = null


func _init(p_menu: MenuKit, p_hero_key: String) -> void:
	menu = p_menu
	hero_key = p_hero_key


func _ready() -> void:
	add_theme_stylebox_override("panel", menu._box(MenuKit.COLOR_PANEL, MenuKit.COLOR_PANEL_EDGE, 20))
	_catalog = Item.catalog()
	_bag.resize(Hero.INVENTORY_SIZE)
	var scroll := TeleportScroll.new()
	_bag[Hero.INVENTORY_SIZE - 1] = {"item": scroll, "charges": 1, "bought": 0}

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 10)
	add_child(column)

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 10)
	head.add_child(menu._label("СТАРТОВЫЙ ЗАКУП", 22, MenuKit.COLOR_GOLD, menu._title_font))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	head.add_child(spacer)
	var coin := MenuKit.AttributeDot.new()
	coin.color = COLOR_COIN
	coin.custom_minimum_size = Vector2(16.0, 16.0)
	coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	head.add_child(coin)
	_gold_label = menu._label("", 24, COLOR_COIN, UiFonts.numbers(700))
	head.add_child(_gold_label)
	column.add_child(head)
	column.add_child(menu._separator())

	var consumables := _catalog.filter(func(item: Item) -> bool: return item.is_consumable)
	var gear := _catalog.filter(func(item: Item) -> bool: return not item.is_consumable)
	_add_section(column, "РАСХОДНИКИ", consumables)
	_add_section(column, "СНАРЯЖЕНИЕ", gear)

	column.add_child(menu._separator())
	var bag_head := HBoxContainer.new()
	bag_head.add_child(menu._label("СУМКА", 15, MenuKit.COLOR_GOLD_DIM, menu._title_font))
	var bag_hint := menu._label("клик по слоту — продать", 12, MenuKit.COLOR_DIM)
	bag_hint.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bag_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	bag_head.add_child(bag_hint)
	column.add_child(bag_head)
	var bag_row := HBoxContainer.new()
	bag_row.add_theme_constant_override("separation", 8)
	column.add_child(bag_row)
	for i in Hero.INVENTORY_SIZE:
		var view := BagSlot.new()
		view.custom_minimum_size = BAG_SLOT
		view.clicked.connect(_sell.bind(i))
		view.mouse_entered.connect(func() -> void: _describe_slot(i))
		bag_row.add_child(view)
		_bag_views.append(view)

	_detail_label = menu._label("", 13, MenuKit.COLOR_DIM)
	_detail_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_label.custom_minimum_size = Vector2(0.0, 40.0)
	column.add_child(_detail_label)
	_refresh()


## Покупки по слотам сумки (ид предметов, по одному на каждый купленный заряд).
func purchases() -> Array:
	var result: Array = []
	for slot in _bag:
		if slot != null:
			for i in slot["bought"]:
				result.append(slot["item"].id)
	return result


func _add_section(parent: Control, title: String, items: Array) -> void:
	if items.is_empty():
		return
	parent.add_child(menu._label(title, 15, MenuKit.COLOR_GOLD_DIM, menu._title_font))
	var grid := GridContainer.new()
	grid.columns = COLUMNS
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	parent.add_child(grid)
	for item in items:
		grid.add_child(_make_card(item))


func _make_card(item: Item) -> Button:
	var card := Button.new()
	card.custom_minimum_size = CARD_SIZE
	card.focus_mode = Control.FOCUS_NONE
	card.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
	card.pressed.connect(_buy.bind(item.id))
	card.mouse_entered.connect(func() -> void: _describe(item))
	var normal := menu._box(Color(1, 1, 1, 0.025), Color(0.2, 0.2, 0.2))
	var hover := menu._box(Color(1, 1, 1, 0.09), MenuKit.COLOR_GOLD_DIM)
	card.add_theme_stylebox_override("normal", normal)
	card.add_theme_stylebox_override("hover", hover)
	card.add_theme_stylebox_override("pressed", hover)
	card.add_theme_stylebox_override("disabled", normal)

	var line := HBoxContainer.new()
	line.set_anchors_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 6.0
	line.offset_right = -8.0
	line.add_theme_constant_override("separation", 10)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(line)
	var icon := MenuItems.ItemIcon.new()
	icon.item = item
	icon.custom_minimum_size = Vector2(44.0, 44.0)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(icon)
	var text := VBoxContainer.new()
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.add_theme_constant_override("separation", 0)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_label := menu._label(item.display_name, 14, MenuKit.COLOR_TEXT)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(name_label)
	text.add_child(menu._label(str(item.price), 14, COLOR_COIN, UiFonts.numbers()))
	line.add_child(text)
	_cards[item.id] = card
	return card


func _buy(item_id: StringName) -> void:
	var item := Item.create(item_id)
	if item == null:
		return
	if gold < item.price:
		_flash("Не хватает золота: %s стоит %d" % [item.display_name, item.price])
		return
	var target := -1
	if item.is_consumable:
		for i in _bag.size():
			var slot = _bag[i]
			if slot != null and slot["item"].id == item_id and slot["charges"] < item.max_charges:
				target = i
				break
	if target < 0:
		target = _bag.find(null)
	if target < 0:
		_flash("Сумка полна — продайте что-нибудь")
		return
	if _bag[target] == null:
		_bag[target] = {"item": item, "charges": 0, "bought": 0}
	_bag[target]["charges"] += 1
	_bag[target]["bought"] += 1
	gold -= item.price
	_refresh()


func _sell(index: int) -> void:
	var slot = _bag[index]
	if slot == null or slot["bought"] <= 0:
		return
	var item: Item = slot["item"]
	gold += item.get_sell_price(slot["bought"], true)
	slot["charges"] -= slot["bought"]
	slot["bought"] = 0
	if slot["charges"] <= 0:
		_bag[index] = null
	_refresh()
	_describe_slot(index)


func _refresh() -> void:
	_gold_label.text = str(gold)
	for id in _cards:
		var card: Button = _cards[id]
		var item := Item.create(id)
		card.modulate.a = 1.0 if item.price <= gold else 0.4
	for i in _bag_views.size():
		var slot = _bag[i]
		_bag_views[i].item = slot["item"] if slot != null else null
		_bag_views[i].charges = slot["charges"] if slot != null else 0
		_bag_views[i].sellable = slot != null and slot["bought"] > 0
		_bag_views[i].queue_redraw()


func _describe(item: Item) -> void:
	var text := item.display_name
	if not item.description.is_empty():
		text += " — " + item.description
	_detail_label.text = text
	_detail_label.add_theme_color_override("font_color", MenuKit.COLOR_DIM)


func _describe_slot(index: int) -> void:
	var slot = _bag[index]
	if slot == null:
		_detail_label.text = "Пустой слот"
	elif slot["bought"] > 0:
		_detail_label.text = "%s — продать за %d" % [slot["item"].display_name, slot["item"].get_sell_price(slot["bought"], true)]
	else:
		_detail_label.text = "%s — есть у героя с начала матча" % slot["item"].display_name
	_detail_label.add_theme_color_override("font_color", MenuKit.COLOR_DIM)


func _flash(text: String) -> void:
	_detail_label.text = text
	_detail_label.add_theme_color_override("font_color", Color(1.0, 0.5, 0.4))


## Слот сумки: значок предмета и число зарядов; клик — продать.
class BagSlot extends Control:
	signal clicked

	var item: Item = null
	var charges := 0
	var sellable := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		mouse_entered.connect(queue_redraw)
		mouse_exited.connect(queue_redraw)

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			clicked.emit()
			accept_event()

	func _draw() -> void:
		var rect := Rect2(Vector2.ZERO, size)
		var hovered := get_global_rect().has_point(get_global_mouse_position())
		HeroHud.draw_socket(self, rect)
		if item != null:
			item.draw_icon(self, rect.grow(-3.0))
			if item.is_consumable:
				HeroHud._draw_count(self, UiFonts.numbers(), rect.grow(-3.0), charges, 12)
		var edge := MenuKit.COLOR_GOLD_DIM if hovered and sellable else Color(0.3, 0.28, 0.25)
		draw_rect(rect, edge, false, 1.0)
		mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND if sellable else Control.CURSOR_ARROW
