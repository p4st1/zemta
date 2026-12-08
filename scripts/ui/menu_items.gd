class_name MenuItems
extends Control
## Вкладка «Предметы» главного меню: все предметы магазина (Item.catalog()).
##
## Слева — сетка карточек по разделам (расходники / снаряжение), справа — выбранный
## предмет: большая картинка, цена, тип и описание. Выбор — наведением или кликом.

const CARD_SIZE := Vector2(250.0, 74.0)
const COLUMNS := 3
const DETAIL_WIDTH := 400.0

var menu: MainMenu

var _catalog: Array[Item] = []
var _cards := {}  # id -> Button
var _selected: StringName = &""
var _detail: VBoxContainer = null


func _init(p_menu: MainMenu) -> void:
	menu = p_menu


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_catalog = Item.catalog()

	# Затемнение поверх 3D-сцены, чтобы сетка читалась.
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.45)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(shade)

	var area := CenterContainer.new()
	area.set_anchors_preset(Control.PRESET_FULL_RECT)
	area.offset_left = MenuSidebar.WIDTH
	area.offset_top = MainMenu.TOP_BAR_HEIGHT
	area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(area)

	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	area.add_child(column)
	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 14)
	head.add_child(menu._label("ПРЕДМЕТЫ", 30, MainMenu.COLOR_GOLD, menu._title_font))
	var count := menu._label("%d в магазине" % _catalog.size(), 15, MainMenu.COLOR_DIM)
	count.size_flags_vertical = Control.SIZE_SHRINK_END
	head.add_child(count)
	column.add_child(head)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 18)
	column.add_child(row)

	var grid_panel := PanelContainer.new()
	grid_panel.add_theme_stylebox_override("panel", menu._box(MainMenu.COLOR_PANEL, MainMenu.COLOR_PANEL_EDGE, 18))
	row.add_child(grid_panel)
	var sections := VBoxContainer.new()
	sections.add_theme_constant_override("separation", 12)
	grid_panel.add_child(sections)
	var consumables := _catalog.filter(func(item: Item) -> bool: return item.is_consumable)
	var gear := _catalog.filter(func(item: Item) -> bool: return not item.is_consumable)
	_add_section(sections, "РАСХОДНИКИ", consumables)
	_add_section(sections, "СНАРЯЖЕНИЕ", gear)

	var detail_panel := PanelContainer.new()
	detail_panel.add_theme_stylebox_override("panel", menu._box(MainMenu.COLOR_PANEL, MainMenu.COLOR_PANEL_EDGE, 22))
	detail_panel.custom_minimum_size = Vector2(DETAIL_WIDTH, 0.0)
	row.add_child(detail_panel)
	_detail = VBoxContainer.new()
	_detail.add_theme_constant_override("separation", 12)
	detail_panel.add_child(_detail)

	if not _catalog.is_empty():
		_select(_catalog[0].id)


func _add_section(parent: Control, title: String, items: Array) -> void:
	if items.is_empty():
		return
	if parent.get_child_count() > 0:
		parent.add_child(menu._separator())
	parent.add_child(menu._label(title, 15, MainMenu.COLOR_GOLD_DIM, menu._title_font))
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
	card.mouse_entered.connect(_select.bind(item.id))
	card.pressed.connect(_select.bind(item.id))

	var line := HBoxContainer.new()
	line.set_anchors_preset(Control.PRESET_FULL_RECT)
	line.offset_left = 8.0
	line.offset_right = -10.0
	line.add_theme_constant_override("separation", 12)
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(line)
	var icon := ItemIcon.new()
	icon.item = item
	icon.custom_minimum_size = Vector2(58.0, 58.0)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	line.add_child(icon)
	var text := VBoxContainer.new()
	text.alignment = BoxContainer.ALIGNMENT_CENTER
	text.add_theme_constant_override("separation", 2)
	text.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var name_label := menu._label(item.display_name, 15, MainMenu.COLOR_TEXT)
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	text.add_child(name_label)
	text.add_child(_price(item.price, 14))
	line.add_child(text)

	_cards[item.id] = card
	_style_card(card, false)
	return card


func _style_card(card: Button, selected: bool) -> void:
	var normal := menu._box(Color(1, 1, 1, 0.07) if selected else Color(1, 1, 1, 0.025),
		MainMenu.COLOR_GOLD if selected else Color(0.2, 0.2, 0.2))
	normal.set_border_width_all(2 if selected else 1)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(1, 1, 1, 0.09)
	if not selected:
		hover.border_color = MainMenu.COLOR_GOLD_DIM
	card.add_theme_stylebox_override("normal", normal)
	card.add_theme_stylebox_override("hover", hover)
	card.add_theme_stylebox_override("pressed", hover)


func _select(item_id: StringName) -> void:
	if item_id == _selected:
		return
	_selected = item_id
	for id in _cards:
		_style_card(_cards[id], id == item_id)
	for item in _catalog:
		if item.id == item_id:
			_fill_detail(item)


func _fill_detail(item: Item) -> void:
	for child in _detail.get_children():
		child.queue_free()

	var head := HBoxContainer.new()
	head.add_theme_constant_override("separation", 18)
	var icon := ItemIcon.new()
	icon.item = item
	icon.custom_minimum_size = Vector2(112.0, 112.0)
	head.add_child(icon)
	var title := VBoxContainer.new()
	title.alignment = BoxContainer.ALIGNMENT_CENTER
	title.add_theme_constant_override("separation", 6)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var name_label := menu._label(item.display_name.to_upper(), 24, MainMenu.COLOR_TEXT, menu._title_font)
	name_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	title.add_child(name_label)
	title.add_child(_price(item.price, 20))
	title.add_child(menu._label(_kind_text(item), 13, MainMenu.COLOR_DIM))
	head.add_child(title)
	_detail.add_child(head)
	_detail.add_child(menu._separator())

	var description := menu._wrapped(item.get_description(), 16, MainMenu.COLOR_TEXT)
	description.custom_minimum_size.x = DETAIL_WIDTH - 44.0
	_detail.add_child(description)

	var notes: PackedStringArray = []
	if not item.is_passive():
		var cooldown := float(item.cooldowns[0]) if not item.cooldowns.is_empty() else 0.0
		if cooldown > 0.0:
			notes.append("Перезарядка: %s сек" % Ability._format_number(cooldown))
		var mana := float(item.mana_costs[0]) if not item.mana_costs.is_empty() else 0.0
		if mana > 0.0:
			notes.append("Мана: %s" % Ability._format_number(mana))
	if item.is_unique:
		notes.append("Не складывается с таким же")
	if not notes.is_empty():
		_detail.add_child(menu._label("     ".join(notes), 13, Color(0.55, 0.72, 1.0)))


func _kind_text(item: Item) -> String:
	if item.is_consumable:
		return "Расходник · до %d зарядов в слоте" % item.max_charges
	if item.is_passive():
		return "Работает сам, пока лежит в сумке"
	return "Применяется из сумки"


## Цена: золотая монетка и число.
func _price(amount: int, font_size: int) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 6)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var coin := MainMenu.AttributeDot.new()
	coin.color = Color(1.0, 0.82, 0.3)
	coin.custom_minimum_size = Vector2(font_size * 0.7, font_size * 0.7)
	coin.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	coin.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(coin)
	row.add_child(menu._label(str(amount), font_size, MainMenu.COLOR_GOLD))
	return row


## Значок предмета с рамкой.
class ItemIcon extends Control:
	var item: Item = null

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		if item == null:
			return
		var rect := Rect2(Vector2.ZERO, size)
		item.draw_icon(self, rect)
		draw_rect(rect, Color(0.35, 0.33, 0.3), false, 1.0)
