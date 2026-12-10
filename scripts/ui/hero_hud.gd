class_name HeroHud
extends Control
## Интерфейс игрока.
##
##   внизу по центру — панель героя: портрет с уровнем (кольцо — опыт до следующего),
##                     характеристики и атрибуты, способности одним рядом (с доп. способностью —
##                     пять), полоски здоровья и маны с числами и регенерацией, сумка 3 x 2;
##   над портретом   — значки баффов и дебаффов с таймером;
##   над сумкой      — тайник (когда в нём что-то есть);
##   вверху по центру — время матча, счёт убийств команд и карточки героев;
##   слева вверху    — личный счёт: убийства / смерти, добито / денаи;
##   справа внизу    — золото, над ним кнопки магазина и курьера (ShopPanel, CourierButton);
##   над панелью      — сообщения («Недостаточно маны»), подсказка к способности и предмету.
##
## Оформление — как в главном меню: тёмные плашки со скошенными углами и золотистой каймой.
## Клик по способности = нажатие её клавиши, Ctrl+клик — изучить.
##
## Сумка: клик по предмету — применить; перетащить на другой слот — переложить (занятый —
## поменять местами); ПКМ — меню «Продать» (ItemMenu). Продать можно и перетащив предмет
## в открытый магазин (ShopPanel). Продажа — только у лавки (Hero.get_sell_error).

const PANEL_SIZE := Vector2(852.0, 146.0)
## Скос верхних углов панели.
const PANEL_BEVEL := 18.0
const PORTRAIT_RECT := Rect2(14.0, 14.0, 118.0, 118.0)
const STATS_X := 148.0
const STATS_WIDTH := 128.0
## Способности — ряд по центру своей области; под ними полоски здоровья и маны.
const ABILITY_AREA_X := 292.0
const ABILITY_AREA_WIDTH := 350.0
const SLOT_SIZE := 62.0
const SLOT_GAP := 10.0
const SLOTS_Y := 14.0
const HEALTH_BAR_Y := 98.0
const HEALTH_BAR_HEIGHT := 18.0
const MANA_BAR_Y := 120.0
const MANA_BAR_HEIGHT := 13.0
## Инвентарь — 6 слотов (3 x 2) справа от способностей.
const ITEM_SLOT_SIZE := 52.0
const ITEM_SLOT_GAP := 6.0
const ITEMS_X := 662.0
const ITEMS_Y := 14.0
const ITEM_COLUMNS := 3
## Тайник: полоска маленьких слотов над сумкой (видна, когда в тайнике что-то есть).
const STASH_SLOT_SIZE := 28.0
const STASH_SLOT_GAP := 4.0
## Золото — отдельной плашкой в правом нижнем углу (над ней — магазин и курьер).
const GOLD_BOX_SIZE := Vector2(170.0, 46.0)
## Счёт игрока (убийства/смерти, добито/денаи) — плашкой в левом верхнем углу.
const SCORE_BOX_SIZE := Vector2(196.0, 56.0)
const CORNER_MARGIN := 8.0

const BUFF_SIZE := 28.0
const MESSAGE_TIME := 2.2
const MESSAGE_FADE := 0.5
const TOOLTIP_WIDTH := 340.0
## Метка данных перетаскивания предмета из сумки (см. item_drag_slot).
const ITEM_DRAG_KIND := &"hero_item"

const COLOR_PANEL := Color(0.045, 0.05, 0.06, 0.94)
const COLOR_PANEL_TOP := Color(0.09, 0.09, 0.10, 0.94)
const COLOR_PANEL_EDGE := Color(0.32, 0.30, 0.26)
const COLOR_TRIM := Color(0.62, 0.51, 0.31)
const COLOR_TEXT := Color(0.92, 0.90, 0.85)
const COLOR_DIM := Color(0.60, 0.60, 0.58)
const COLOR_HEALTH := Color(0.22, 0.72, 0.22)
const COLOR_MANA := Color(0.22, 0.45, 0.95)
const COLOR_XP := Color(0.86, 0.74, 0.48)
const COLOR_GOLD := Color(1.0, 0.82, 0.30)
const COLOR_LEARN := Color(1.0, 0.85, 0.35)
const COLOR_MESSAGE := Color(1.0, 0.35, 0.30)
const COLOR_DAWN := Color(0.40, 0.85, 0.40)
const COLOR_DUSK := Color(0.90, 0.35, 0.30)
const ATTRIBUTE_COLORS := [Color(0.95, 0.40, 0.35), Color(0.40, 0.90, 0.40), Color(0.40, 0.70, 1.0)]
## Верхняя панель: в центре — время и счёт, по бокам — карточки героев команд.
const TOP_CENTER_WIDTH := 220.0
const TOP_CENTER_HEIGHT := 52.0
const CARD_SIZE := Vector2(68.0, 42.0)
const CARD_GAP := 6.0
const CARD_TOP := 5.0
const CARD_HEALTH_HEIGHT := 5.0
const CARD_MANA_HEIGHT := 3.0
const MINI_PORTRAIT_PIXELS := Vector2i(128, 128)
const COLOR_ENEMY_HEALTH := Color(0.80, 0.25, 0.22)

var hero: Hero = null
var controller: PlayerController = null
## Кого показывает нижняя панель: выбранный юнит (PlayerController.selected_unit).
## Обычно — свой герой; чужой — только смотреть: способности и предметы не нажимаются.
var shown: Unit = null

var _font: Font = null
## Заголовочный шрифт (как в меню): имена, подписи разделов.
var _title_font: Font = null
## Цифры: таймер, золото, полоски, перезарядки, заряды.
var _numbers_font: Font = null
## Живая 3D-модель героя в окошке портрета.
var _portrait: HeroPortrait = null
## Магазин: кнопка над золотом и окно со списком предметов.
var shop: ShopPanel = null
## Кнопка курьера «Доставить (F)» над кнопкой магазина.
var courier_button: CourierButton = null
## Маленькие живые портреты остальных героев для верхней панели: Hero -> HeroPortrait.
var _mini_portraits := {}
var _panel: Control = null
var _slots: Array[AbilitySlot] = []
var _hovered_slot := -1
var _item_slots: Array[ItemSlot] = []
var _hovered_item := -1
## Меню предмета по ПКМ («Продать»).
var _item_menu: ItemMenu = null
var _message := ""
var _message_time := 0.0


func setup(p_hero: Hero, p_controller: PlayerController) -> void:
	hero = p_hero
	controller = p_controller
	shown = hero
	controller.selection_changed.connect(_on_selection_changed)
	if _portrait == null:
		_portrait = HeroPortrait.new()
		_portrait.name = "Portrait"
		add_child(_portrait)
	_portrait.setup(hero)
	if shop == null:
		shop = ShopPanel.new()
		shop.name = "Shop"
		add_child(shop)
	shop.setup(hero, self)
	if courier_button == null:
		courier_button = CourierButton.new()
		courier_button.name = "CourierButton"
		add_child(courier_button)
	courier_button.setup(hero, self)
	controller.message.connect(show_message)
	for i in _slots.size():
		_slots[i].ability_index = i


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = UiFonts.body()
	_title_font = UiFonts.title()
	_numbers_font = UiFonts.numbers()

	# Сама панель «ловит» мышь, чтобы клик по ней не отправлял героя идти.
	_panel = Control.new()
	_panel.name = "Panel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.size = PANEL_SIZE
	_panel.draw.connect(_draw_panel)
	_panel.gui_input.connect(_on_panel_input)
	add_child(_panel)

	for i in 5:
		var slot := AbilitySlot.new()
		slot.hud = self
		slot.ability_index = i
		slot.size = Vector2(SLOT_SIZE, SLOT_SIZE)
		slot.mouse_entered.connect(func() -> void: _hovered_slot = i)
		slot.mouse_exited.connect(func() -> void:
			if _hovered_slot == i:
				_hovered_slot = -1)
		_panel.add_child(slot)
		_slots.append(slot)

	for i in Hero.INVENTORY_SIZE:
		var item_slot := ItemSlot.new()
		item_slot.hud = self
		item_slot.slot = i
		item_slot.position = Vector2(ITEMS_X + (i % ITEM_COLUMNS) * (ITEM_SLOT_SIZE + ITEM_SLOT_GAP),
				ITEMS_Y + (i / ITEM_COLUMNS) * (ITEM_SLOT_SIZE + ITEM_SLOT_GAP))
		item_slot.size = Vector2(ITEM_SLOT_SIZE, ITEM_SLOT_SIZE)
		item_slot.mouse_entered.connect(func() -> void: _hovered_item = i)
		item_slot.mouse_exited.connect(func() -> void:
			if _hovered_item == i:
				_hovered_item = -1)
		_panel.add_child(item_slot)
		_item_slots.append(item_slot)

	_item_menu = ItemMenu.new()
	_item_menu.name = "ItemMenu"
	_item_menu.hud = self
	_item_menu.visible = false
	add_child(_item_menu)


## Подпись клавиши способности (из настроек): «Q», «W»…
static func ability_key(index: int) -> String:
	if index < 0 or index >= PlayerController.ABILITY_ACTIONS.size():
		return ""
	return Settings.key_name(PlayerController.ABILITY_ACTIONS[index])


## Показанный герой (или null, если выбрана башня, крип и т.п.).
func shown_hero() -> Hero:
	return shown as Hero


## Показан ли свой герой (а не чужой выбранный юнит).
func is_own_shown() -> bool:
	return shown == hero


func _on_selection_changed(unit: Unit) -> void:
	shown = unit
	_hovered_slot = -1
	_hovered_item = -1
	close_item_menu()


## Меню предмета закрывается кликом мимо него и по Esc.
func _input(event: InputEvent) -> void:
	if _item_menu == null or not _item_menu.visible:
		return
	var click := event as InputEventMouseButton
	if click != null and click.pressed and not _item_menu.get_global_rect().has_point(click.position):
		close_item_menu()
	var key := event as InputEventKey
	if key != null and key.pressed and key.physical_keycode == KEY_ESCAPE:
		close_item_menu()
		get_viewport().set_input_as_handled()


## Клик по портрету, пока выбран чужой юнит, — снова свой герой.
func _on_panel_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT \
			and not is_own_shown() and PORTRAIT_RECT.has_point(event.position) and controller != null:
		controller.select_unit(hero)
		_panel.accept_event()


func show_message(text: String) -> void:
	if text.is_empty():
		return
	_message = text
	_message_time = MESSAGE_TIME


func _process(delta: float) -> void:
	_message_time = maxf(0.0, _message_time - delta)
	if not is_instance_valid(shown):
		shown = hero
	_sync_mini_portraits()
	var screen := get_viewport_rect().size
	_panel.position = Vector2(roundf((screen.x - PANEL_SIZE.x) * 0.5), screen.y - PANEL_SIZE.y)
	_panel.queue_redraw()
	_layout_slots()
	for slot in _slots:
		slot.queue_redraw()
	for item_slot in _item_slots:
		item_slot.visible = shown_hero() != null
		item_slot.queue_redraw()
	if _item_menu.visible:
		if not is_own_shown() or hero.get_item(_item_menu.slot) != _item_menu.item:
			close_item_menu()
		else:
			_item_menu.queue_redraw()
	queue_redraw()


## Способности — одним рядом по центру своей области (пятый слот есть только у героев
## с доп. способностью).
func _layout_slots() -> void:
	var count := 0
	for slot in _slots:
		slot.visible = shown_hero() != null and shown_hero().get_ability(slot.ability_index) != null
		if slot.visible:
			count += 1
	var width := count * SLOT_SIZE + maxi(count - 1, 0) * SLOT_GAP
	var x := ABILITY_AREA_X + roundf((ABILITY_AREA_WIDTH - width) * 0.5)
	for slot in _slots:
		if slot.visible:
			slot.position = Vector2(x, SLOTS_Y)
			x += SLOT_SIZE + SLOT_GAP


## Клик по слоту предмета (из ItemSlot).
func on_item_clicked(slot: int) -> void:
	if controller != null and is_own_shown():
		controller.use_item(slot)


## Номер слота сумки, если data — перетаскиваемый предмет героя owner (иначе -1).
static func item_drag_slot(data: Variant, owner: Hero) -> int:
	if data is Dictionary and data.get("kind") == ITEM_DRAG_KIND and data.get("hero") == owner:
		return data["slot"]
	return -1


## Можно ли тащить предмет из слота: только свой герой и только непустой слот.
func can_drag_item(slot: int) -> bool:
	return hero != null and is_own_shown() and hero.get_item(slot) != null


## Предмет из слота from бросили на слот to (из ItemSlot).
func on_item_dropped(from: int, to: int) -> void:
	if hero != null and is_own_shown():
		hero.swap_items(from, to)


## ПКМ по слоту предмета: меню «Продать» над слотом.
func open_item_menu(slot: int) -> void:
	if hero == null or not is_own_shown() or hero.get_item(slot) == null:
		close_item_menu()
		return
	_item_menu.open(slot, hero.get_item(slot), _item_slots[slot].get_global_rect())


func close_item_menu() -> void:
	if _item_menu != null:
		_item_menu.visible = false


## Кнопка «Продать» в меню предмета. Вдали от лавки — только сообщение, меню остаётся.
func sell_from_menu(slot: int) -> void:
	if controller != null and controller.sell_item(slot) > 0:
		close_item_menu()


## Как продать предмет из сумки и за сколько — строка подсказки [текст, размер, цвет].
func sell_hint(item: Item) -> Array:
	if hero.is_in_shop_range():
		return ["ПКМ или перетащить в магазин — продать за %d золота" % item.get_sell_price(), 11, COLOR_GOLD]
	return ["Продать за %d золота можно только у лавки (ПКМ)" % item.get_sell_price(), 11, COLOR_DIM]


## Нажатие на значок способности (из AbilitySlot).
func on_slot_clicked(index: int, learn: bool) -> void:
	if hero == null or not is_own_shown():
		return
	if learn:
		if hero.learn_ability(index):
			show_message("Изучено: %s (ур. %d)" % [hero.get_ability(index).display_name, hero.get_ability(index).level])
		return
	if controller != null:
		controller.use_ability(index)


# --- Плашки -------------------------------------------------------------------------------

## Плашка в стиле меню: многоугольник со скошенными углами, градиент сверху вниз и кайма.
## bevel_top — скос верхних углов, bevel_bottom — нижних. edges — какие стороны обвести
## золотистой каймой (верх / низ), остальные — тёмной.
static func draw_plate(canvas: CanvasItem, rect: Rect2, bevel_top: float, bevel_bottom: float,
		trim_top := true, trim_bottom := false) -> void:
	var a := rect.position
	var b := rect.end
	var corners := [
		Vector2(a.x + bevel_top, a.y), Vector2(b.x - bevel_top, a.y), Vector2(b.x, a.y + bevel_top),
		Vector2(b.x, b.y - bevel_bottom), Vector2(b.x - bevel_bottom, b.y), Vector2(a.x + bevel_bottom, b.y),
		Vector2(a.x, b.y - bevel_bottom), Vector2(a.x, a.y + bevel_top),
	]
	var top_line := PackedVector2Array([corners[7], corners[0], corners[1], corners[2]])
	var bottom_line := PackedVector2Array([corners[3], corners[4], corners[5], corners[6]])
	# Без скоса соседние углы совпадают — повторы убираем, иначе многоугольник не разбить.
	var points := PackedVector2Array()
	for corner: Vector2 in corners:
		if points.is_empty() or not points[points.size() - 1].is_equal_approx(corner):
			points.append(corner)
	if points.size() > 1 and points[0].is_equal_approx(points[points.size() - 1]):
		points.remove_at(points.size() - 1)
	var colors := PackedColorArray()
	for p in points:
		var t := clampf((p.y - a.y) / maxf(rect.size.y, 1.0), 0.0, 1.0)
		colors.append(COLOR_PANEL_TOP.lerp(COLOR_PANEL, t))
	canvas.draw_polygon(points, colors)
	canvas.draw_polyline(points + PackedVector2Array([points[0]]), COLOR_PANEL_EDGE, 1.0, true)
	if trim_top:
		canvas.draw_polyline(top_line, COLOR_TRIM, 2.0, true)
	if trim_bottom:
		canvas.draw_polyline(bottom_line, COLOR_TRIM, 2.0, true)


## Ячейка-«гнездо» для значка: тёмная впадина с тонкой рамкой.
static func draw_socket(canvas: CanvasItem, rect: Rect2) -> void:
	canvas.draw_rect(rect.grow(2.0), Color(0, 0, 0, 0.55))
	canvas.draw_rect(rect, Color(0.025, 0.028, 0.035))
	canvas.draw_rect(rect.grow(2.0), COLOR_PANEL_EDGE.darkened(0.25), false, 1.0)


# --- Верх экрана, сообщения, подсказка, баффы (рисуются на весь экран) -------------------

func _draw() -> void:
	_draw_top_bar()
	if hero == null:
		return
	_draw_buffs()
	_draw_stash()
	_draw_gold_box()
	_draw_score_box()
	_draw_message()
	var viewed := shown_hero()
	if viewed == null:
		return
	if _hovered_slot >= 0:
		_draw_tooltip(viewed.get_ability(_hovered_slot), _slots[_hovered_slot])
	elif _hovered_item >= 0 and viewed.get_item(_hovered_item) != null and not get_viewport().gui_is_dragging() \
			and not (_item_menu.visible and _item_menu.slot == _hovered_item):
		_draw_item_tooltip(viewed.get_item(_hovered_item), _item_slots[_hovered_item])


func _draw_top_bar() -> void:
	var game := Game.instance
	if game == null:
		return
	var dawn := _top_bar_heroes(Unit.Team.DAWN)
	var dusk := _top_bar_heroes(Unit.Team.DUSK)
	var per_side := maxi(dawn.size(), dusk.size())
	var cards_width := per_side * (CARD_SIZE.x + CARD_GAP) + CARD_GAP + 10.0
	var rect := Rect2(roundf((get_viewport_rect().size.x - TOP_CENTER_WIDTH) * 0.5), 0.0,
			TOP_CENTER_WIDTH, TOP_CENTER_HEIGHT)
	# Общая плашка: карточки с полосками здоровья и маны, по центру — ниже, с часами.
	var cards_height := CARD_TOP + CARD_SIZE.y + 2.0 + CARD_HEALTH_HEIGHT + 1.0 + CARD_MANA_HEIGHT + 6.0
	var back := Rect2(rect.position.x - cards_width, 0.0, rect.size.x + cards_width * 2.0, cards_height)
	draw_plate(self, back, 0.0, 12.0, false, true)
	draw_plate(self, Rect2(rect.position.x, 0.0, rect.size.x, cards_height + 12.0), 0.0, 16.0, false, true)
	# Заря — слева от центра, Мгла — справа; первый герой команды — ближе к центру.
	for i in dawn.size():
		var x := rect.position.x - (i + 1) * (CARD_SIZE.x + CARD_GAP)
		_draw_hero_card(dawn[i], Rect2(Vector2(x, CARD_TOP), CARD_SIZE))
	for i in dusk.size():
		var x := rect.end.x + CARD_GAP + i * (CARD_SIZE.x + CARD_GAP)
		_draw_hero_card(dusk[i], Rect2(Vector2(x, CARD_TOP), CARD_SIZE))
	var center := rect.get_center()
	_text_centered_on(self, Game.format_time(game.match_time), Vector2(center.x, 36.0), 22, COLOR_TEXT, _numbers_font)
	_draw_day_night(Vector2(center.x, 56.0), DayNight.night_amount(game.match_time))
	var score := _team_kills()
	_text_centered_on(self, "ЗАРЯ", Vector2(rect.position.x + 38.0, 19.0), 11, COLOR_DAWN, _title_font)
	_text_centered_on(self, str(score[Unit.Team.DAWN]), Vector2(rect.position.x + 38.0, 44.0), 22, COLOR_TEXT, _numbers_font)
	_text_centered_on(self, "МГЛА", Vector2(rect.end.x - 38.0, 19.0), 11, COLOR_DUSK, _title_font)
	_text_centered_on(self, str(score[Unit.Team.DUSK]), Vector2(rect.end.x - 38.0, 44.0), 22, COLOR_TEXT, _numbers_font)


## Значок под часами: солнце днём, месяц ночью (на смене одно перетекает в другое).
func _draw_day_night(at: Vector2, night: float) -> void:
	var sun := Color(1.0, 0.80, 0.32, 1.0 - night)
	var moon := Color(0.78, 0.84, 1.0, night)
	if night < 1.0:
		draw_circle(at, 4.2, sun)
		for i in 8:
			var direction := Vector2.from_angle(TAU * i / 8.0)
			draw_line(at + direction * 6.0, at + direction * 8.2, sun, 1.6, true)
	if night > 0.0:
		# Месяц: круг, из которого вырезан сдвинутый круг цвета плашки.
		draw_circle(at, 6.0, moon)
		draw_circle(at + Vector2(2.8, -2.0), 5.0, Color(COLOR_PANEL_TOP, night))


## Карточка героя в верхней панели: живой портрет, уровень, здоровье и мана;
## мёртвый — серый, с отсчётом до возрождения. Свой герой — в золотой рамке.
func _draw_hero_card(other: Hero, rect: Rect2) -> void:
	var tint := _portrait_color_of(other)
	if other.is_dead:
		tint = _grey(tint)
	draw_polygon(PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end,
			Vector2(rect.position.x, rect.end.y)]),
			PackedColorArray([tint.darkened(0.45), tint.darkened(0.45), Color(0.05, 0.05, 0.07), Color(0.05, 0.05, 0.07)]))
	var portrait: HeroPortrait = _portrait if other == hero else _mini_portraits.get(other)
	if portrait != null:
		# Портрет квадратный (лицо в центре), карточка — шире: берём среднюю полосу.
		var texture := portrait.get_display_texture()
		var source_size := Vector2(texture.get_size())
		var band := source_size.x * rect.size.y / rect.size.x
		var source := Rect2(0.0, (source_size.y - band) * 0.5, source_size.x, band)
		draw_texture_rect_region(texture, rect, source, Color(0.6, 0.6, 0.6) if other.is_dead else Color.WHITE)
	var edge := COLOR_DAWN if other.team == Unit.Team.DAWN else COLOR_DUSK
	if other == hero:
		edge = COLOR_XP
	if other.is_dead:
		edge = _grey(edge)
	draw_rect(rect, edge, false, 2.0 if other == hero else 1.0)

	# Уровень — в левом нижнем углу.
	var level_rect := Rect2(rect.position.x + 1.0, rect.end.y - 15.0, 18.0, 14.0)
	draw_rect(level_rect, Color(0, 0, 0, 0.75))
	_text_centered(str(other.level), level_rect.get_center() + Vector2(0, 4.5), 11, COLOR_TEXT)

	if other.is_dead:
		draw_rect(rect, Color(0, 0, 0, 0.35))
		_draw_text_centered(self, _numbers_font, str(ceili(other.respawn_time_left)), rect.get_center() + Vector2(0, 7.0), 20,
				COLOR_MESSAGE)

	# Здоровье и мана под карточкой.
	var friendly := hero != null and other.team == hero.team
	var health_rect := Rect2(rect.position.x, rect.end.y + 2.0, rect.size.x, CARD_HEALTH_HEIGHT)
	var mana_rect := Rect2(rect.position.x, health_rect.end.y + 1.0, rect.size.x, CARD_MANA_HEIGHT)
	var health := 0.0 if other.is_dead else other.get_health_fraction()
	var mana := 0.0 if other.is_dead or other.get_max_mana() <= 0.0 else other.mana / other.get_max_mana()
	draw_rect(health_rect, Color(0, 0, 0, 0.7))
	draw_rect(Rect2(health_rect.position, Vector2(health_rect.size.x * health, health_rect.size.y)),
			COLOR_HEALTH if friendly else COLOR_ENEMY_HEALTH)
	draw_rect(mana_rect, Color(0, 0, 0, 0.7))
	draw_rect(Rect2(mana_rect.position, Vector2(mana_rect.size.x * mana, mana_rect.size.y)), COLOR_MANA)


## Тот же цвет без насыщенности (мёртвые в верхней панели).
static func _grey(color: Color) -> Color:
	var value := color.get_luminance()
	return Color(value, value, value, color.a)


## Герои команды для верхней панели: свой — первым, остальные — по порядку появления.
func _top_bar_heroes(team: Unit.Team) -> Array[Hero]:
	var result: Array[Hero] = []
	for node in get_tree().get_nodes_in_group("heroes"):
		var other := node as Hero
		if other != null and other.team == team:
			result.append(other)
	result.sort_custom(func(a: Hero, b: Hero) -> bool:
		if (a == hero) != (b == hero):
			return a == hero
		return a.get_instance_id() < b.get_instance_id())
	return result


## Каждому герою (кроме своего — у него большой портрет) — маленький живой портрет.
func _sync_mini_portraits() -> void:
	for node in get_tree().get_nodes_in_group("heroes"):
		var other := node as Hero
		if other == null or other == hero or _mini_portraits.has(other):
			continue
		var portrait := HeroPortrait.new()
		portrait.name = "MiniPortrait"
		portrait.pixels = MINI_PORTRAIT_PIXELS
		add_child(portrait)
		portrait.setup(other)
		_mini_portraits[other] = portrait
	# Ушедших из игры героев (в обычном матче не бывает) — убираем.
	for other: Variant in _mini_portraits.keys():
		if not is_instance_valid(other) or not (other as Hero).is_inside_tree():
			(_mini_portraits[other] as HeroPortrait).queue_free()
			_mini_portraits.erase(other)


## Баффы и дебаффы — ряд над портретом: рамка цвета (зелёная / красная), убывающая дуга
## — оставшееся время.
func _draw_buffs() -> void:
	var x := _panel.position.x + PORTRAIT_RECT.position.x
	var y := _panel.position.y - BUFF_SIZE - 8.0
	for modifier: Modifier in shown.modifiers:
		if modifier.display_name.is_empty():
			continue
		var rect := Rect2(x, y, BUFF_SIZE, BUFF_SIZE)
		var edge := Color(0.85, 0.2, 0.15) if modifier.is_debuff else Color(0.3, 0.8, 0.3)
		draw_rect(rect.grow(2.0), Color(0, 0, 0, 0.6))
		if modifier.icon != null:
			draw_texture_rect(modifier.icon, rect, false)
		elif modifier.ability != null:
			# Значок способности, которая наложила эффект (как в её слоте).
			draw_ability_art(self, modifier.ability, rect)
		else:
			draw_rect(rect, modifier.icon_color.darkened(0.15))
			draw_circle(rect.get_center(), BUFF_SIZE * 0.2, Color(1, 1, 1, 0.75))
		if not modifier.is_permanent():
			# Оставшееся время — тёмный сектор растёт по часовой, по краю — светлая дуга.
			var left := modifier.get_time_fraction()
			draw_arc(rect.get_center(), BUFF_SIZE * 0.42, -PI * 0.5, -PI * 0.5 + TAU * left, 24, Color(1, 1, 1, 0.9), 2.0)
		draw_rect(rect.grow(1.0), edge, false, 1.5)
		x += BUFF_SIZE + 6.0


func _draw_stash() -> void:
	if not hero.has_stash_items():
		return
	var count := Hero.STASH_SIZE
	var width := count * STASH_SLOT_SIZE + (count - 1) * STASH_SLOT_GAP
	var right := _panel.position.x + ITEMS_X + ITEM_COLUMNS * (ITEM_SLOT_SIZE + ITEM_SLOT_GAP) - ITEM_SLOT_GAP
	var top := _panel.position.y - STASH_SLOT_SIZE - 12.0
	var back := Rect2(right - width - 10.0, top - 24.0, width + 20.0, STASH_SLOT_SIZE + 32.0)
	draw_plate(self, back, 8.0, 0.0)
	draw_string(_title_font, Vector2(back.position.x + 10.0, top - 8.0), "ТАЙНИК", HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
			COLOR_XP)
	draw_string(_font, Vector2(back.position.x + 10.0, top - 8.0), "%s — привезёт курьер" % Settings.key_name(&"courier"),
			HORIZONTAL_ALIGNMENT_RIGHT, back.size.x - 20.0, 11, COLOR_DIM)
	for i in count:
		var rect := Rect2(right - width + i * (STASH_SLOT_SIZE + STASH_SLOT_GAP), top, STASH_SLOT_SIZE, STASH_SLOT_SIZE)
		var item := hero.get_stash_item(i)
		if item == null:
			draw_socket(self, rect)
			continue
		item.draw_icon(self, rect)
		draw_rect(rect, COLOR_PANEL_EDGE.lightened(0.2), false, 1.0)
		if item.is_consumable:
			_draw_count(self, _numbers_font, rect, item.charges, 10)


func _draw_message() -> void:
	if _message_time <= 0.0:
		return
	var alpha := clampf(_message_time / MESSAGE_FADE, 0.0, 1.0)
	var position := Vector2(get_viewport_rect().size.x * 0.5, _panel.position.y - 78.0)
	_text_centered_on(self, _message, position + Vector2(1, 1), 19, Color(0, 0, 0, alpha * 0.8))
	_text_centered_on(self, _message, position, 19, Color(COLOR_MESSAGE, alpha))


func _draw_tooltip(ability: Ability, slot: Control) -> void:
	if ability == null:
		return
	var lines: Array[Array] = []  # [текст, размер, цвет]
	var subtitle := _target_type_text(ability)
	if ability.is_learned():
		subtitle = "Уровень %d из %d  ·  %s" % [ability.level, ability.max_level, subtitle]
	elif ability.is_ultimate:
		subtitle = "Ульта  ·  " + subtitle
	lines.append([subtitle, 11, COLOR_DIM])
	lines.append([ability.get_description(), 13, COLOR_TEXT])
	if not ability.is_passive():
		lines.append(["Мана: %s    Перезарядка: %s с" % [_levels_text(ability.mana_costs, ability.max_level),
				_levels_text(ability.cooldowns, ability.max_level)], 11, Color(0.6, 0.75, 1.0)])
	if is_own_shown() and hero.can_learn(_slots.find(slot)):
		lines.append(["Ctrl + %s — изучить" % ability_key(_slots.find(slot)), 11, COLOR_LEARN])
	_draw_tooltip_box(ability.display_name, lines, slot)


func _draw_item_tooltip(item: Item, slot: Control) -> void:
	var lines: Array[Array] = []
	var title := item.display_name
	if item.is_consumable:
		title += "  ×%d" % item.charges
	lines.append([item.get_description(), 13, COLOR_TEXT])
	if item.get_cooldown() > 0.0:
		lines.append(["Перезарядка: %s с" % Ability._format_number(item.get_cooldown()), 11, Color(0.6, 0.75, 1.0)])
	if item.is_passive():
		lines.append(["Работает сам, пока лежит в сумке", 11, COLOR_DIM])
	elif not is_own_shown():
		pass
	elif item.target_type == Ability.TargetType.POINT:
		lines.append(["Клавиша %s или клик, затем точка на земле или мини-карте" % (slot as ItemSlot).item_key(), 11, COLOR_DIM])
	else:
		lines.append(["Клавиша %s или клик — применить" % (slot as ItemSlot).item_key(), 11, COLOR_DIM])
	if is_own_shown():
		lines.append(["Перетащить на другой слот — переложить", 11, COLOR_DIM])
		lines.append(sell_hint(item))
	_draw_tooltip_box(title, lines, slot)


## Подсказка над слотом: заголовок (шрифтом заголовков), черта и строки [текст, размер, цвет].
func _draw_tooltip_box(title: String, lines: Array[Array], slot: Control) -> void:
	var padding := 12.0
	var text_width := TOOLTIP_WIDTH - padding * 2.0
	var title_size := 16
	var height := padding + _title_font.get_height(title_size) + 9.0
	for line in lines:
		height += _font.get_multiline_string_size(line[0], HORIZONTAL_ALIGNMENT_LEFT, text_width, line[1]).y + 5.0
	height += padding - 5.0
	var slot_rect := slot.get_global_rect()
	var rect := Rect2(slot_rect.get_center().x - TOOLTIP_WIDTH * 0.5, _panel.position.y - height - 12.0,
			TOOLTIP_WIDTH, height)
	rect.position.x = clampf(rect.position.x, 4.0, get_viewport_rect().size.x - TOOLTIP_WIDTH - 4.0)
	draw_plate(self, rect, 8.0, 0.0)
	var y := rect.position.y + padding
	draw_string(_title_font, Vector2(rect.position.x + padding, y + _title_font.get_ascent(title_size)), title.to_upper(),
			HORIZONTAL_ALIGNMENT_LEFT, text_width, title_size, COLOR_XP)
	y += _title_font.get_height(title_size) + 4.0
	draw_line(Vector2(rect.position.x + padding, y), Vector2(rect.end.x - padding, y), COLOR_PANEL_EDGE, 1.0)
	y += 5.0
	for line in lines:
		var size: int = line[1]
		draw_multiline_string(_font, Vector2(rect.position.x + padding, y + _font.get_ascent(size)), line[0],
				HORIZONTAL_ALIGNMENT_LEFT, text_width, size, -1, line[2])
		y += _font.get_multiline_string_size(line[0], HORIZONTAL_ALIGNMENT_LEFT, text_width, size).y + 5.0


# --- Нижняя панель ------------------------------------------------------------------------

func _draw_panel() -> void:
	var canvas := _panel
	draw_plate(canvas, Rect2(Vector2.ZERO, PANEL_SIZE + Vector2(0.0, 4.0)), PANEL_BEVEL, 0.0)
	# Тонкие разделители между частями панели.
	for x in [STATS_X - 8.0, ABILITY_AREA_X - 8.0, ITEMS_X - 10.0]:
		canvas.draw_line(Vector2(x, 16.0), Vector2(x, PANEL_SIZE.y - 12.0), Color(COLOR_PANEL_EDGE, 0.6), 1.0)
	if hero == null or shown == null:
		return
	_draw_portrait(canvas)
	_draw_stats(canvas)
	var bar_x := ABILITY_AREA_X
	var bar_width := ABILITY_AREA_WIDTH
	var health_color := COLOR_HEALTH if shown.team == hero.team else COLOR_ENEMY_HEALTH
	_draw_resource_bar(canvas, Rect2(bar_x, HEALTH_BAR_Y, bar_width, HEALTH_BAR_HEIGHT), health_color,
			shown.health, shown.get_max_health(), shown.get_health_regen())
	if shown.get_max_mana() > 0.0:
		_draw_resource_bar(canvas, Rect2(bar_x, MANA_BAR_Y, bar_width, MANA_BAR_HEIGHT), COLOR_MANA,
				shown.mana, shown.get_max_mana(), shown.get_mana_regen())
	if shown_hero() == null:
		_draw_unit_notes(canvas)
		return
	for i in Hero.INVENTORY_SIZE:
		var slot := _item_slots[i]
		draw_socket(canvas, Rect2(slot.position, slot.size))


func _draw_portrait(canvas: Control) -> void:
	var rect := PORTRAIT_RECT
	var viewed := shown_hero()
	draw_socket(canvas, rect)
	# Фон — градиент цвета героя сверху вниз в темноту, поверх — живая модель.
	var tint := _portrait_color_of(viewed) if viewed != null else _team_color(shown.team)
	var top := tint.darkened(0.45)
	var bottom := Color(0.05, 0.05, 0.07)
	canvas.draw_polygon(PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end,
			Vector2(rect.position.x, rect.end.y)]), PackedColorArray([top, top, bottom, bottom]))
	var portrait: HeroPortrait = null
	if viewed != null:
		portrait = _portrait if viewed == hero else _mini_portraits.get(viewed)
	if portrait != null:
		# Мёртвый — серый.
		canvas.draw_texture_rect(portrait.get_display_texture(), rect, false,
				Color(0.6, 0.6, 0.6) if shown.is_dead else Color.WHITE)
	elif viewed != null:
		_draw_star_portrait(canvas, rect)
	else:
		_draw_unit_emblem(canvas, rect)
	# Чужой юнит — рамка цвета отношения (союзник / враг), свой герой — золотая.
	var edge := COLOR_TRIM.darkened(0.2)
	if not is_own_shown() and controller != null:
		edge = controller.relation_color(shown)
	canvas.draw_rect(rect, edge, false, 1.5 if is_own_shown() else 2.5)

	# Имя сверху — на тёмной плашке, чтобы читалось поверх картинки.
	canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 20.0)), Color(0, 0, 0, 0.6))
	var title := shown.unit_name.to_upper()
	var title_size := 11
	while title_size > 8 and _title_font.get_string_size(title, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x > rect.size.x - 8.0:
		title_size -= 1
	_text_centered_on(canvas, title, Vector2(rect.get_center().x, rect.position.y + 14.0), title_size,
			COLOR_TEXT, _title_font)
	if not is_own_shown():
		# Подсказка, как вернуться к своему герою.
		# У героев справа внизу кружок уровня — подсказка левее него.
		var hint_width := rect.size.x - (26.0 if viewed != null else 0.0)
		canvas.draw_rect(Rect2(rect.position.x, rect.end.y - 18.0, hint_width, 18.0), Color(0, 0, 0, 0.6))
		_text_centered_on(canvas, "клик — свой герой", Vector2(rect.position.x + hint_width * 0.5, rect.end.y - 5.0), 10,
				COLOR_DIM)
	if viewed == null:
		return

	# Уровень — кружок в правом нижнем углу, кольцо вокруг — опыт до следующего уровня.
	var level_center := Vector2(rect.end.x - 6.0, rect.end.y - 6.0)
	canvas.draw_circle(level_center, 17.0, Color(0.06, 0.06, 0.08))
	canvas.draw_arc(level_center, 15.5, 0.0, TAU, 32, Color(0.2, 0.2, 0.2), 3.0, true)
	var progress := viewed.get_level_progress()
	if progress > 0.0:
		canvas.draw_arc(level_center, 15.5, -PI * 0.5, -PI * 0.5 + TAU * progress, 32, COLOR_XP, 3.0, true)
	_text_centered_on(canvas, str(viewed.level), level_center + Vector2(0, 5.5), 16, COLOR_TEXT, _numbers_font)
	if is_own_shown() and hero.skill_points > 0:
		var points_center := Vector2(rect.position.x + 6.0, rect.end.y - 6.0)
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
		canvas.draw_circle(points_center, 13.0 + pulse, COLOR_LEARN)
		_text_centered_on(canvas, "+%d" % hero.skill_points, points_center + Vector2(0, 4.5), 12, Color.BLACK, _numbers_font)

	# Смерть — затемнение и отсчёт до возрождения.
	if viewed.is_dead:
		canvas.draw_rect(rect, Color(0, 0, 0, 0.5))
		_draw_text_centered(canvas, _numbers_font, str(ceili(viewed.respawn_time_left)), rect.get_center() + Vector2(0, 12), 36,
				COLOR_MESSAGE)


## Не герой (башня, трон, фонтан, крип, курьер): вместо модели — простой силуэт.
func _draw_unit_emblem(canvas: Control, rect: Rect2) -> void:
	var color := _team_color(shown.team).lightened(0.1)
	var shade := color.darkened(0.5)
	var c := rect.get_center() + Vector2(0.0, 6.0)
	if shown is Tower or shown is Core or shown is Fountain:
		# Башня: ствол, зубцы и кристалл на вершине.
		var body := PackedVector2Array([c + Vector2(-20, 36), c + Vector2(20, 36), c + Vector2(15, -14), c + Vector2(-15, -14)])
		canvas.draw_colored_polygon(body, shade)
		canvas.draw_polyline(body + PackedVector2Array([body[0]]), color, 2.0)
		for i in 3:
			canvas.draw_rect(Rect2(c.x - 18.0 + i * 13.0, c.y - 24.0, 10.0, 10.0), color)
		canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(0, -46), c + Vector2(8, -32),
				c + Vector2(0, -24), c + Vector2(-8, -32)]), color.lightened(0.4))
	else:
		# Существо: голова и плечи.
		canvas.draw_circle(c + Vector2(0, -18), 15.0, color)
		canvas.draw_colored_polygon(PackedVector2Array([c + Vector2(-30, 36), c + Vector2(-24, 6), c + Vector2(0, -2),
				c + Vector2(24, 6), c + Vector2(30, 36)]), shade)


## Для башен, крипов и т.п. — в области способностей пара строк о юните.
func _draw_unit_notes(canvas: Control) -> void:
	var lines: Array[String] = []
	var relation := "Союзник" if shown.team == hero.team else "Враг"
	lines.append("%s · %s" % [relation, "Заря" if shown.team == Unit.Team.DAWN else "Мгла" if shown.team == Unit.Team.DUSK else "нейтрал"])
	if (shown is Tower or shown is Core) and shown.call("is_protected"):
		lines.append("Неуязвима, пока стоят башни перед ней")
	elif shown.is_invulnerable():
		lines.append("Неуязвим")
	var y := SLOTS_Y + 26.0
	for line in lines:
		canvas.draw_string(_font, Vector2(ABILITY_AREA_X + 4.0, y), line, HORIZONTAL_ALIGNMENT_LEFT, ABILITY_AREA_WIDTH, 14,
				COLOR_TEXT if line == lines[0] else COLOR_DIM)
		y += 22.0


func _team_color(team: Unit.Team) -> Color:
	match team:
		Unit.Team.DAWN:
			return COLOR_DAWN
		Unit.Team.DUSK:
			return COLOR_DUSK
	return Color(0.85, 0.75, 0.4)


## Запасной портрет, пока у героя нет картинки: пятиконечная звезда цвета героя.
func _draw_star_portrait(canvas: Control, rect: Rect2) -> void:
	var color := _portrait_color_of(shown_hero())
	if shown.is_dead:
		color = Color(0.35, 0.35, 0.35)
	var star := PackedVector2Array()
	var center := rect.get_center() + Vector2(0, 4)
	for i in 10:
		var angle := -PI * 0.5 + i * PI / 5.0
		var radius := 42.0 if i % 2 == 0 else 18.0
		star.append(center + Vector2(cos(angle), sin(angle)) * radius)
	canvas.draw_colored_polygon(star, color)
	canvas.draw_polyline(star + PackedVector2Array([star[0]]), color.darkened(0.35), 1.5)


## Характеристики (урон, броня, скорость) и три атрибута с отметкой основного.
func _draw_stats(canvas: Control) -> void:
	var x := STATS_X
	var y := 30.0
	var damage := "%d–%d" % [roundi(shown.get_damage_min()), roundi(shown.get_damage_max())]
	var rows := [
		["Урон", damage if shown.get_damage_max() > 0.0 else "—"],
		["Броня", "%.1f" % shown.get_armor()],
	]
	var building := shown is Tower or shown is Core or shown is Fountain
	if shown.get_move_speed() > 0.0 and not building:
		rows.append(["Скорость", "%d" % roundi(shown.get_move_speed() * 100.0)])
	var viewed := shown_hero()
	if viewed == null:
		# Не герой: вместо атрибутов — дальность атаки и сопротивление магии.
		if shown.get_damage_max() > 0.0:
			rows.append(["Дальность", "%d" % roundi(shown.get_attack_range() * 100.0)])
		rows.append(["Сопр. магии", "%d%%" % roundi(shown.get_magic_resist() * 100.0)])
	for row in rows:
		canvas.draw_string(_font, Vector2(x, y), row[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COLOR_DIM)
		canvas.draw_string(_numbers_font, Vector2(x, y), row[1], HORIZONTAL_ALIGNMENT_RIGHT, STATS_WIDTH, 13, COLOR_TEXT)
		y += 20.0
	if viewed == null:
		return
	y += 4.0
	canvas.draw_line(Vector2(x, y - 12.0), Vector2(x + STATS_WIDTH, y - 12.0), Color(COLOR_PANEL_EDGE, 0.6), 1.0)
	var values := [viewed.get_strength(), viewed.get_agility(), viewed.get_intelligence()]
	var attributes := [Hero.Attribute.STRENGTH, Hero.Attribute.AGILITY, Hero.Attribute.INTELLIGENCE]
	var cell := STATS_WIDTH / 3.0
	for i in 3:
		var cell_rect := Rect2(x + i * cell, y - 2.0, cell - 4.0, 44.0)
		var is_primary: bool = attributes[i] == viewed.primary_attribute
		if is_primary:
			canvas.draw_rect(cell_rect, Color(1, 1, 1, 0.07))
			canvas.draw_rect(cell_rect, Color(ATTRIBUTE_COLORS[i], 0.5), false, 1.0)
		var dot := Vector2(cell_rect.get_center().x, y + 10.0)
		canvas.draw_circle(dot, 6.0, (ATTRIBUTE_COLORS[i] as Color).darkened(0.4))
		canvas.draw_circle(dot, 4.0, ATTRIBUTE_COLORS[i])
		_text_centered_on(canvas, str(floori(values[i])), Vector2(dot.x, y + 34.0), 15,
				COLOR_TEXT if is_primary else Color(0.8, 0.8, 0.78), _numbers_font)


## Золото в правом нижнем углу; над ним — кнопки магазина и курьера.
func _draw_gold_box() -> void:
	var screen := get_viewport_rect().size
	var rect := Rect2(screen - GOLD_BOX_SIZE - Vector2(CORNER_MARGIN, CORNER_MARGIN), GOLD_BOX_SIZE)
	draw_plate(self, rect, 8.0, 0.0)
	var coin := Vector2(rect.position.x + 24.0, rect.get_center().y + 1.0)
	draw_circle(coin, 11.0, COLOR_GOLD.darkened(0.35))
	draw_circle(coin, 9.0, COLOR_GOLD)
	draw_circle(coin, 5.5, COLOR_GOLD.darkened(0.2))
	draw_string(_numbers_font, Vector2(rect.position.x + 46.0, rect.get_center().y + 9.0), str(hero.gold),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 24, COLOR_GOLD)


## Счёт игрока в левом верхнем углу: убийства / смерти и добито / денаи.
func _draw_score_box() -> void:
	var rect := Rect2(Vector2(CORNER_MARGIN, CORNER_MARGIN), SCORE_BOX_SIZE)
	draw_plate(self, rect, 0.0, 8.0, false, true)
	var columns := [
		["УБИЙСТВА", "%d / %d" % [hero.kills, hero.deaths], "смерти"],
		["ДОБИТО", "%d / %d" % [hero.last_hits, hero.denies], "денаи"],
	]
	var cell := rect.size.x / columns.size()
	for i in columns.size():
		var center_x := rect.position.x + cell * (i + 0.5)
		_text_centered_on(self, columns[i][0], Vector2(center_x, rect.position.y + 17.0), 10, COLOR_XP, _title_font)
		_text_centered_on(self, columns[i][1], Vector2(center_x, rect.position.y + 39.0), 17, COLOR_TEXT, _numbers_font)
		_text_centered_on(self, columns[i][2], Vector2(center_x, rect.position.y + 51.0), 9, COLOR_DIM)
	draw_line(Vector2(rect.position.x + cell, rect.position.y + 10.0), Vector2(rect.position.x + cell, rect.end.y - 10.0),
			Color(COLOR_PANEL_EDGE, 0.7), 1.0)


func _draw_resource_bar(canvas: Control, rect: Rect2, color: Color, value: float, max_value: float,
		regen: float) -> void:
	canvas.draw_rect(rect.grow(1.0), Color(0, 0, 0, 0.8))
	canvas.draw_rect(rect, color.darkened(0.8))
	if max_value > 0.0:
		var fraction := clampf(value / max_value, 0.0, 1.0)
		var fill := Rect2(rect.position, Vector2(rect.size.x * fraction, rect.size.y))
		canvas.draw_polygon(PackedVector2Array([fill.position, Vector2(fill.end.x, fill.position.y), fill.end,
				Vector2(fill.position.x, fill.end.y)]),
				PackedColorArray([color.lightened(0.15), color.lightened(0.15), color.darkened(0.25), color.darkened(0.25)]))
		canvas.draw_rect(Rect2(fill.position, Vector2(fill.size.x, 1.0)), Color(1, 1, 1, 0.25))
	canvas.draw_rect(rect.grow(1.0), COLOR_PANEL_EDGE.darkened(0.2), false, 1.0)
	var size := 12 if rect.size.y >= 16.0 else 10
	var baseline := rect.position.y + rect.size.y * 0.5 + (_numbers_font.get_ascent(size) - _numbers_font.get_descent(size)) * 0.5
	_draw_text_centered(canvas, _numbers_font, "%d / %d" % [floori(value), roundi(max_value)], Vector2(rect.get_center().x, baseline),
			size, Color.WHITE)
	if regen > 0.0:
		canvas.draw_string(_numbers_font, Vector2(rect.end.x - 50.0, baseline), "+%.1f" % regen, HORIZONTAL_ALIGNMENT_RIGHT,
				46.0, size - 1, Color(1, 1, 1, 0.75))


# --- Помощники ----------------------------------------------------------------------------

func _portrait_color_of(other: Hero) -> Color:
	if other is RockStar:
		return RockStar.SKIN_COLOR
	if other is Inkwell:
		return Inkwell.SKIN_COLOR
	if other is Authority:
		return Authority.SKIN_COLOR
	return Color(1.0, 0.7, 0.2) if other.team == Unit.Team.DAWN else Color(0.65, 0.35, 1.0)


func _team_kills() -> Dictionary:
	var result := {Unit.Team.DAWN: 0, Unit.Team.DUSK: 0}
	for node in get_tree().get_nodes_in_group("units"):
		var other := node as Hero
		if other != null and result.has(other.team):
			result[other.team] += other.kills
	return result


func _target_type_text(ability: Ability) -> String:
	match ability.target_type:
		Ability.TargetType.NO_TARGET:
			return "Без цели"
		Ability.TargetType.UNIT:
			match ability.target_team:
				Ability.TargetTeam.ALLY:
					return "Цель: союзник (двойное нажатие — на себя)"
				Ability.TargetTeam.ENEMY:
					return "Цель: враг"
			return "Цель: юнит"
		Ability.TargetType.POINT:
			return "Цель: точка"
	return "Пассивная"


func _levels_text(values: Array, max_level: int) -> String:
	if values.size() <= 1:
		return Ability._format_number(float(values[0]) if values.size() == 1 else 0.0)
	var parts: PackedStringArray = []
	for i in mini(values.size(), max_level):
		parts.append(Ability._format_number(float(values[i])))
	return " / ".join(parts)


func _text_centered(text: String, baseline_center: Vector2, size: int, color: Color) -> void:
	_text_centered_on(self, text, baseline_center, size, color)


func _text_centered_on(canvas: CanvasItem, text: String, baseline_center: Vector2, size: int, color: Color,
		font: Font = null) -> void:
	var used := font if font != null else _font
	var width := used.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	canvas.draw_string(used, Vector2(baseline_center.x - width * 0.5, baseline_center.y), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


## Значок способности без картинки: плашка её цвета и символ по типу цели.
## Масштабируется под rect (слот способности 62 px, значок эффекта 28 px).
static func draw_ability_art(canvas: CanvasItem, ability: Ability, rect: Rect2, learned := true) -> void:
	var tint := ability.icon_color if learned else ability.icon_color.darkened(0.7)
	var k := rect.size.x / SLOT_SIZE
	canvas.draw_rect(rect, tint.darkened(0.45))
	canvas.draw_rect(rect.grow(-6.0 * k), tint)
	var center := rect.get_center()
	var color := Color(1, 1, 1, 0.85 if learned else 0.3)
	var width := maxf(2.0 * k, 1.0)
	match ability.target_type:
		Ability.TargetType.NO_TARGET:
			canvas.draw_arc(center, 14.0 * k, 0.0, TAU, 32, color, maxf(3.0 * k, 1.2))
			canvas.draw_circle(center, 5.0 * k, color)
		Ability.TargetType.UNIT:
			canvas.draw_arc(center, 15.0 * k, 0.0, TAU, 32, color, width)
			canvas.draw_line(center + Vector2(-20, 0) * k, center + Vector2(20, 0) * k, color, width)
			canvas.draw_line(center + Vector2(0, -20) * k, center + Vector2(0, 20) * k, color, width)
		Ability.TargetType.POINT:
			canvas.draw_circle(center, 14.0 * k, Color(color, color.a * 0.5))
			canvas.draw_arc(center, 14.0 * k, 0.0, TAU, 32, color, width)
		Ability.TargetType.PASSIVE:
			canvas.draw_colored_polygon(PackedVector2Array([center + Vector2(0, -16) * k, center + Vector2(14, 0) * k,
					center + Vector2(0, 16) * k, center + Vector2(-14, 0) * k]), Color(color, color.a * 0.7))


## Число штук в правом нижнем углу значка (заряды расходника).
static func _draw_count(canvas: CanvasItem, font: Font, rect: Rect2, count: int, font_size: int) -> void:
	var text := str(count)
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	canvas.draw_rect(Rect2(rect.end.x - width - 5.0, rect.end.y - font_size - 3.0, width + 4.0, font_size + 2.0),
			Color(0, 0, 0, 0.75))
	canvas.draw_string(font, Vector2(rect.end.x - width - 3.0, rect.end.y - 3.0), text, HORIZONTAL_ALIGNMENT_LEFT, -1,
			font_size, Color.WHITE)


# --- Значок способности -------------------------------------------------------------------

class AbilitySlot extends Control:
	var hud: HeroHud = null
	var ability_index := 0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		clip_contents = false

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			hud.on_slot_clicked(ability_index, event.ctrl_pressed or event.meta_pressed)
			accept_event()

	func _draw() -> void:
		var hero := hud.shown_hero()
		if hero == null:
			return
		var ability := hero.get_ability(ability_index)
		if ability == null:
			return
		var font := hud._font
		var rect := Rect2(Vector2.ZERO, size)
		var learned := ability.is_learned()
		HeroHud.draw_socket(self, rect)

		# Значок: цвет способности, у неизученной — тёмный.
		if ability.icon != null:
			# Картинка; у неизученной — затемнённая.
			draw_texture_rect(ability.icon, rect, false,
					Color.WHITE if learned else Color(0.3, 0.3, 0.3))
		else:
			HeroHud.draw_ability_art(self, ability, rect, learned)

		# Не хватает маны — синеватая вуаль.
		if learned and not ability.is_passive() and hero.mana < ability.get_mana_cost():
			draw_rect(rect, Color(0.1, 0.2, 0.7, 0.45))

		# Перезарядка — тёмный «циферблат» и секунды.
		if ability.is_on_cooldown():
			_draw_cooldown(rect, ability.get_cooldown_fraction())
			HeroHud._draw_text_centered(self, hud._numbers_font, str(ceili(ability.cooldown_left)), rect.get_center() + Vector2(0, 8),
					22, Color.WHITE)

		# Заряды — число в правом верхнем углу и полоска до следующего заряда.
		var charges := ability.get_charges()
		if learned and charges >= 0:
			var badge := Rect2(size.x - 17, 1, 16, 15)
			draw_rect(badge, Color(0, 0, 0, 0.75))
			HeroHud._draw_text_centered(self, hud._numbers_font, str(charges), badge.get_center() + Vector2(0, 4), 12,
					HeroHud.COLOR_LEARN if charges > 0 else Color(0.9, 0.4, 0.35))
			var progress := ability.get_charge_progress()
			if progress < 1.0:
				draw_rect(Rect2(badge.position.x, badge.end.y, badge.size.x * progress, 2), HeroHud.COLOR_LEARN)

		# Рамка: выбирается цель — яркая, пассивная — тонкая, обычная — средняя.
		var border := HeroHud.COLOR_PANEL_EDGE.lightened(0.2)
		var width := 2.0
		if ability.is_ultimate:
			border = HeroHud.COLOR_TRIM
		if hud.controller != null and hud.controller.targeting_ability == ability_index:
			border = Color(0.4, 0.85, 1.0)
			width = 3.0
		elif ability.is_passive():
			width = 1.0
		draw_rect(rect, border, false, width)

		# Клавиша — в левом верхнем углу, мана — в правом нижнем.
		var key_text := HeroHud.ability_key(ability_index)
		var key_width := maxf(15.0, font.get_string_size(key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x + 6.0)
		draw_rect(Rect2(1, 1, key_width, 15), Color(0, 0, 0, 0.7))
		draw_string(font, Vector2(4, 13), key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)
		var mana_cost := ability.get_mana_cost(maxi(ability.level, 1))
		if not ability.is_passive() and mana_cost > 0.0:
			var text := str(roundi(mana_cost))
			var text_width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			draw_rect(Rect2(size.x - text_width - 5, size.y - 14, text_width + 4, 13), Color(0, 0, 0, 0.7))
			draw_string(font, Vector2(size.x - text_width - 3, size.y - 4), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
					Color(0.55, 0.7, 1.0))

		# Уровни — квадратики под значком (у доп. способности их нет: уровень как у основной).
		if ability_index >= 4:
			return
		var pip := 6.0
		var gap := 3.0
		var total := ability.max_level * pip + (ability.max_level - 1) * gap
		var x := (size.x - total) * 0.5
		for i in ability.max_level:
			var pip_rect := Rect2(x + i * (pip + gap), size.y + 4.0, pip, pip)
			draw_rect(pip_rect, HeroHud.COLOR_LEARN if i < ability.level else Color(0.25, 0.25, 0.25))

		# Можно изучить — золотая стрелка над значком (только у своего героя).
		if hud.is_own_shown() and hero.can_learn(ability_index):
			var t := 0.5 + 0.5 * sin(Time.get_ticks_msec() * 0.006)
			var tip := Vector2(size.x * 0.5, -12.0 - 3.0 * t)
			draw_colored_polygon(PackedVector2Array([tip + Vector2(-8, 6), tip + Vector2(8, 6), tip + Vector2(0, -3)]),
					HeroHud.COLOR_LEARN)
			draw_rect(rect, Color(HeroHud.COLOR_LEARN, 0.5 + 0.4 * t), false, 2.0)

	## Тёмный сектор, убывающий по часовой стрелке от 12 часов.
	func _draw_cooldown(rect: Rect2, fraction: float) -> void:
		if fraction <= 0.0:
			return
		var center := rect.get_center()
		var radius := rect.size.length()  # с запасом — потом обрезаем по квадрату
		var points := PackedVector2Array([center])
		var steps := maxi(3, ceili(48 * fraction))
		var start := -PI * 0.5
		for i in steps + 1:
			var angle := start + TAU * (1.0 - fraction) + TAU * fraction * i / steps
			var p := center + Vector2(cos(angle), sin(angle)) * radius
			points.append(Vector2(clampf(p.x, rect.position.x, rect.end.x), clampf(p.y, rect.position.y, rect.end.y)))
		draw_colored_polygon(points, Color(0, 0, 0, 0.65))

## Слот инвентаря: значок предмета, число штук, клавиша, перезарядка.
## Клик (отпускание ЛКМ без перетаскивания) — применить, ЛКМ с протяжкой — перетащить
## на другой слот или в магазин, ПКМ — меню «Продать».
class ItemSlot extends Control:
	var hud: HeroHud = null
	var slot := 0
	## ЛКМ нажата на этом слоте и перетаскивание не началось — отпускание = клик.
	var _pressed := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func item_key() -> String:
		return Settings.key_name(PlayerController.ITEM_ACTIONS[slot])

	func _notification(what: int) -> void:
		if what == NOTIFICATION_DRAG_BEGIN:
			_pressed = false

	func _gui_input(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if click == null:
			return
		if click.button_index == MOUSE_BUTTON_LEFT:
			if click.pressed:
				_pressed = true
			elif _pressed:
				_pressed = false
				if Rect2(Vector2.ZERO, size).has_point(click.position):
					hud.on_item_clicked(slot)
			accept_event()
		elif click.button_index == MOUSE_BUTTON_RIGHT and click.pressed:
			hud.open_item_menu(slot)
			accept_event()

	func _get_drag_data(_at_position: Vector2) -> Variant:
		if not hud.can_drag_item(slot):
			return null
		hud.close_item_menu()
		var preview := ItemDragPreview.new()
		preview.item = hud.hero.get_item(slot)
		preview.box_size = size
		set_drag_preview(preview)
		return {"kind": HeroHud.ITEM_DRAG_KIND, "hero": hud.hero, "slot": slot}

	func _can_drop_data(_at_position: Vector2, data: Variant) -> bool:
		return hud.is_own_shown() and HeroHud.item_drag_slot(data, hud.hero) >= 0

	func _drop_data(_at_position: Vector2, data: Variant) -> void:
		hud.on_item_dropped(HeroHud.item_drag_slot(data, hud.hero), slot)

	## Над этим слотом сейчас держат перетаскиваемый предмет.
	func is_drop_target() -> bool:
		var viewport := get_viewport()
		return viewport.gui_is_dragging() and HeroHud.item_drag_slot(viewport.gui_get_drag_data(), hud.hero) >= 0 \
				and get_global_rect().has_point(get_global_mouse_position())

	## Из этого слота сейчас тащат предмет.
	func is_drag_source() -> bool:
		var viewport := get_viewport()
		return viewport.gui_is_dragging() and HeroHud.item_drag_slot(viewport.gui_get_drag_data(), hud.hero) == slot

	func _draw() -> void:
		var hero := hud.shown_hero()
		if hero == null:
			return
		var rect := Rect2(Vector2.ZERO, size)
		var item := hero.get_item(slot)
		# Пустой слот — только «гнездо», его рисует панель.
		if item != null:
			item.draw_icon(self, rect)
			if hud.is_own_shown() and is_drag_source():
				draw_rect(rect, Color(0.02, 0.02, 0.03, 0.75))
			if item.is_on_cooldown():
				draw_rect(Rect2(0, 0, size.x, size.y * item.get_cooldown_fraction()), Color(0, 0, 0, 0.6))
			draw_rect(rect, HeroHud.COLOR_PANEL_EDGE.lightened(0.2), false, 1.5)
			if item.is_on_cooldown():
				HeroHud._draw_text_centered(self, hud._numbers_font, str(ceili(item.cooldown_left)),
						rect.get_center() + Vector2(0, 7), 18, Color.WHITE)
			if item.is_consumable:
				HeroHud._draw_count(self, hud._numbers_font, rect, item.charges, 11)
		# Клавиша — в левом верхнем углу.
		var key_text := item_key()
		var key_width := maxf(12.0, hud._font.get_string_size(key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 5.0)
		draw_rect(Rect2(1, 1, key_width, 13), Color(0, 0, 0, 0.6))
		draw_string(hud._font, Vector2(3, 12), key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
				Color(1, 1, 1, 0.85 if item != null else 0.4))
		if hud.is_own_shown() and is_drop_target():
			draw_rect(rect.grow(-1.0), HeroHud.COLOR_GOLD, false, 2.0)


## Значок предмета под курсором, пока его перетаскивают (центр — на курсоре).
class ItemDragPreview extends Control:
	var item: Item = null
	var box_size := Vector2(52.0, 52.0)

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		modulate.a = 0.85

	func _draw() -> void:
		var rect := Rect2(-box_size * 0.5, box_size)
		item.draw_icon(self, rect)
		draw_rect(rect, HeroHud.COLOR_GOLD, false, 1.5)
		if item.is_consumable:
			HeroHud._draw_count(self, UiFonts.numbers(), rect, item.charges, 11)


## Меню предмета по ПКМ: название и кнопка «Продать за N». Вдали от лавки кнопка
## серая, а нажатие на неё — сообщение «Продать можно только у лавки».
class ItemMenu extends Control:
	const WIDTH := 210.0
	const PADDING := 8.0
	const HEADER := 22.0
	const ROW := 30.0
	const NOTE := 18.0

	var hud: HeroHud = null
	var slot := -1
	var item: Item = null
	var _row_hovered := false

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP
		size = Vector2(WIDTH, PADDING * 2.0 + HEADER + ROW + NOTE)

	## Открыть над слотом (slot_rect — его прямоугольник на экране).
	func open(p_slot: int, p_item: Item, slot_rect: Rect2) -> void:
		slot = p_slot
		item = p_item
		var screen := get_viewport_rect().size
		position = Vector2(clampf(slot_rect.get_center().x - WIDTH * 0.5, 4.0, screen.x - WIDTH - 4.0),
				slot_rect.position.y - size.y - 6.0)
		visible = true
		queue_redraw()

	func _row_rect() -> Rect2:
		return Rect2(PADDING, PADDING + HEADER, WIDTH - PADDING * 2.0, ROW)

	func _gui_input(event: InputEvent) -> void:
		var motion := event as InputEventMouseMotion
		if motion != null:
			_row_hovered = _row_rect().has_point(motion.position)
			queue_redraw()
		var click := event as InputEventMouseButton
		if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT \
				and _row_rect().has_point(click.position):
			hud.sell_from_menu(slot)
		# Меню «съедает» мышь: клик по нему не отправляет героя идти.
		accept_event()

	func _notification(what: int) -> void:
		if what == NOTIFICATION_MOUSE_EXIT:
			_row_hovered = false

	func _draw() -> void:
		if item == null or hud.hero == null:
			return
		var font := UiFonts.body()
		var can_sell := hud.hero.is_in_shop_range()
		HeroHud.draw_plate(self, Rect2(Vector2.ZERO, size), 6.0, 0.0)
		var title := item.display_name + ("  ×%d" % item.charges if item.is_consumable else "")
		draw_string(UiFonts.title(), Vector2(PADDING + 2.0, PADDING + 15.0), title.to_upper(), HORIZONTAL_ALIGNMENT_LEFT,
				WIDTH - PADDING * 2.0, 13, HeroHud.COLOR_XP)
		var row := _row_rect()
		var back := Color(1, 1, 1, 0.03)
		if can_sell:
			back = Color(HeroHud.COLOR_GOLD, 0.18 if _row_hovered else 0.08)
		draw_rect(row, back)
		draw_rect(row, HeroHud.COLOR_PANEL_EDGE if not (can_sell and _row_hovered) else HeroHud.COLOR_GOLD, false, 1.0)
		var text_color := HeroHud.COLOR_TEXT if can_sell else HeroHud.COLOR_DIM
		draw_string(font, Vector2(row.position.x + 10.0, row.get_center().y + 5.0), "Продать", HORIZONTAL_ALIGNMENT_LEFT,
				-1, 14, text_color)
		var price := str(item.get_sell_price())
		var numbers := UiFonts.numbers()
		var price_width := numbers.get_string_size(price, HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x
		var price_x := row.end.x - 10.0 - price_width
		draw_string(numbers, Vector2(price_x, row.get_center().y + 5.0), price, HORIZONTAL_ALIGNMENT_LEFT, -1, 15,
				HeroHud.COLOR_GOLD if can_sell else HeroHud.COLOR_DIM)
		draw_circle(Vector2(price_x - 10.0, row.get_center().y), 5.0,
				HeroHud.COLOR_GOLD if can_sell else HeroHud.COLOR_DIM)
		var note := "Половина цены покупки" if can_sell else Hero.SELL_AWAY_ERROR
		draw_string(font, Vector2(PADDING + 2.0, row.end.y + 14.0), note, HORIZONTAL_ALIGNMENT_LEFT, WIDTH - PADDING * 2.0,
				11, HeroHud.COLOR_DIM if can_sell else HeroHud.COLOR_MESSAGE)


static func _draw_text_centered(canvas: CanvasItem, font: Font, text: String, baseline_center: Vector2, size: int,
		color: Color) -> void:
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	canvas.draw_string(font, Vector2(baseline_center.x - width * 0.5 + 1, baseline_center.y + 1), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.8))
	canvas.draw_string(font, Vector2(baseline_center.x - width * 0.5, baseline_center.y), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
