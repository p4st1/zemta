class_name HeroHud
extends Control
## Интерфейс игрока.
##
##   внизу по центру — панель героя: портрет с уровнем и опытом, характеристики,
##                     способности Q/W/E/R (перезарядка, мана, уровни, «можно изучить»),
##                     полоски здоровья и маны с числами, золото и счёт K/D/LH/DN;
##   над портретом   — значки баффов и дебаффов с таймером;
##   вверху по центру — время матча и счёт убийств команд;
##   над панелью      — сообщения («Недостаточно маны»), подсказка к способности.
##
## Клик по способности = нажатие её клавиши, Ctrl+клик — изучить.

const PANEL_SIZE := Vector2(704.0, 134.0)
const PORTRAIT_RECT := Rect2(10.0, 10.0, 112.0, 112.0)
const STATS_X := 132.0
const SLOT_SIZE := 64.0
const SLOT_GAP := 10.0
const SLOTS_X := 262.0
const SLOTS_Y := 12.0
## Доп. способность (пятая) — маленький слот над панелью, у правого края ульты.
const EXTRA_SLOT_SIZE := 40.0
const BARS_X := 262.0
const BARS_RIGHT := 694.0
## Инвентарь — 6 слотов (3 x 2) справа от способностей.
const ITEM_SLOT_SIZE := 38.0
const ITEM_SLOT_GAP := 6.0
const ITEMS_X := 566.0
const ITEMS_Y := 10.0
## Тайник: полоска маленьких слотов над сумкой (видна, когда в тайнике что-то есть).
const STASH_SLOT_SIZE := 26.0
const STASH_SLOT_GAP := 3.0
const ITEM_COLUMNS := 3
const HEALTH_BAR_Y := 98.0
const MANA_BAR_Y := 116.0
## Золото — отдельной плашкой в правом нижнем углу.
const GOLD_BOX_SIZE := Vector2(150.0, 44.0)
## Счёт игрока (убийства/смерти, добито/денаи) — плашкой в левом верхнем углу.
const SCORE_BOX_SIZE := Vector2(176.0, 52.0)
const CORNER_MARGIN := 8.0

const BUFF_SIZE := 24.0
const MESSAGE_TIME := 2.2
const MESSAGE_FADE := 0.5
const TOOLTIP_WIDTH := 320.0

const COLOR_PANEL := Color(0.07, 0.08, 0.10, 0.92)
const COLOR_PANEL_EDGE := Color(0.32, 0.30, 0.26)
const COLOR_TEXT := Color(0.92, 0.90, 0.85)
const COLOR_DIM := Color(0.60, 0.60, 0.58)
const COLOR_HEALTH := Color(0.22, 0.72, 0.22)
const COLOR_MANA := Color(0.22, 0.45, 0.95)
const COLOR_XP := Color(0.85, 0.70, 0.25)
const COLOR_GOLD := Color(1.0, 0.82, 0.30)
const COLOR_LEARN := Color(1.0, 0.85, 0.35)
const COLOR_MESSAGE := Color(1.0, 0.35, 0.30)
const COLOR_DAWN := Color(0.40, 0.85, 0.40)
const COLOR_DUSK := Color(0.90, 0.35, 0.30)
## Верхняя панель: в центре — время и счёт, по бокам — карточки героев команд.
const TOP_CENTER_WIDTH := 200.0
const TOP_CENTER_HEIGHT := 40.0
const CARD_SIZE := Vector2(64.0, 40.0)
const CARD_GAP := 6.0
const CARD_TOP := 4.0
const CARD_HEALTH_HEIGHT := 5.0
const CARD_MANA_HEIGHT := 3.0
const MINI_PORTRAIT_PIXELS := Vector2i(128, 128)
const COLOR_ENEMY_HEALTH := Color(0.80, 0.25, 0.22)

var hero: Hero = null
var controller: PlayerController = null

var _font: Font = null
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
var _message := ""
var _message_time := 0.0


func setup(p_hero: Hero, p_controller: PlayerController) -> void:
	hero = p_hero
	controller = p_controller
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
	_font = ThemeDB.fallback_font

	# Сама панель «ловит» мышь, чтобы клик по ней не отправлял героя идти.
	_panel = Control.new()
	_panel.name = "Panel"
	_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	_panel.size = PANEL_SIZE
	_panel.draw.connect(_draw_panel)
	add_child(_panel)

	for i in 5:
		var slot := AbilitySlot.new()
		slot.hud = self
		slot.ability_index = i
		if i < 4:
			slot.position = Vector2(SLOTS_X + i * (SLOT_SIZE + SLOT_GAP), SLOTS_Y)
			slot.size = Vector2(SLOT_SIZE, SLOT_SIZE)
		else:
			slot.position = Vector2(SLOTS_X + 4 * SLOT_SIZE + 3 * SLOT_GAP - EXTRA_SLOT_SIZE,
					-EXTRA_SLOT_SIZE - 8.0)
			slot.size = Vector2(EXTRA_SLOT_SIZE, EXTRA_SLOT_SIZE)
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


## Подпись клавиши способности (из настроек): «Q», «W»…
static func ability_key(index: int) -> String:
	if index < 0 or index >= PlayerController.ABILITY_ACTIONS.size():
		return ""
	return Settings.key_name(PlayerController.ABILITY_ACTIONS[index])


func show_message(text: String) -> void:
	if text.is_empty():
		return
	_message = text
	_message_time = MESSAGE_TIME


func _process(delta: float) -> void:
	_message_time = maxf(0.0, _message_time - delta)
	_sync_mini_portraits()
	var screen := get_viewport_rect().size
	_panel.position = Vector2(roundf((screen.x - PANEL_SIZE.x) * 0.5), screen.y - PANEL_SIZE.y)
	_panel.queue_redraw()
	for slot in _slots:
		# Пятый слот есть только у героев с доп. способностью.
		slot.visible = hero != null and hero.get_ability(slot.ability_index) != null
		slot.queue_redraw()
	for item_slot in _item_slots:
		item_slot.queue_redraw()
	queue_redraw()


## Клик по слоту предмета (из ItemSlot).
func on_item_clicked(slot: int) -> void:
	if controller != null:
		controller.use_item(slot)


## Нажатие на значок способности (из AbilitySlot).
func on_slot_clicked(index: int, learn: bool) -> void:
	if hero == null:
		return
	if learn:
		if hero.learn_ability(index):
			show_message("Изучено: %s (ур. %d)" % [hero.get_ability(index).display_name, hero.get_ability(index).level])
		return
	if controller != null:
		controller.use_ability(index)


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
	if _hovered_slot >= 0:
		_draw_tooltip(hero.get_ability(_hovered_slot), _slots[_hovered_slot])
	elif _hovered_item >= 0 and hero.get_item(_hovered_item) != null:
		_draw_item_tooltip(hero.get_item(_hovered_item), _item_slots[_hovered_item])


func _draw_top_bar() -> void:
	var game := Game.instance
	if game == null:
		return
	var dawn := _top_bar_heroes(Unit.Team.DAWN)
	var dusk := _top_bar_heroes(Unit.Team.DUSK)
	var per_side := maxi(dawn.size(), dusk.size())
	var cards_width := per_side * (CARD_SIZE.x + CARD_GAP) + CARD_GAP
	var rect := Rect2(roundf((get_viewport_rect().size.x - TOP_CENTER_WIDTH) * 0.5), 0.0,
			TOP_CENTER_WIDTH, TOP_CENTER_HEIGHT)
	# Общая плашка: под карточками чуть ниже (там полоски здоровья и маны).
	var cards_height := CARD_TOP + CARD_SIZE.y + 2.0 + CARD_HEALTH_HEIGHT + 1.0 + CARD_MANA_HEIGHT + 4.0
	var back := Rect2(rect.position.x - cards_width, 0.0, rect.size.x + cards_width * 2.0, cards_height)
	draw_rect(back, COLOR_PANEL)
	draw_line(Vector2(back.position.x, back.end.y), back.end, COLOR_PANEL_EDGE, 1.0)
	# Заря — слева от центра, Мгла — справа; первый герой команды — ближе к центру.
	for i in dawn.size():
		var x := rect.position.x - (i + 1) * (CARD_SIZE.x + CARD_GAP)
		_draw_hero_card(dawn[i], Rect2(Vector2(x, CARD_TOP), CARD_SIZE))
	for i in dusk.size():
		var x := rect.end.x + CARD_GAP + i * (CARD_SIZE.x + CARD_GAP)
		_draw_hero_card(dusk[i], Rect2(Vector2(x, CARD_TOP), CARD_SIZE))
	var center := rect.get_center()
	_text_centered(Game.format_time(game.match_time), Vector2(center.x, rect.position.y + 26.0), 18, COLOR_TEXT)
	var score := _team_kills()
	_text_centered("Заря", Vector2(rect.position.x + 36.0, rect.position.y + 17.0), 11, COLOR_DAWN)
	_text_centered(str(score[Unit.Team.DAWN]), Vector2(rect.position.x + 36.0, rect.position.y + 34.0), 15, COLOR_TEXT)
	_text_centered("Мгла", Vector2(rect.end.x - 36.0, rect.position.y + 17.0), 11, COLOR_DUSK)
	_text_centered(str(score[Unit.Team.DUSK]), Vector2(rect.end.x - 36.0, rect.position.y + 34.0), 15, COLOR_TEXT)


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
		draw_texture_rect_region(texture, rect, source)
	var edge := COLOR_DAWN if other.team == Unit.Team.DAWN else COLOR_DUSK
	if other == hero:
		edge = COLOR_XP
	if other.is_dead:
		edge = _grey(edge)
	draw_rect(rect, edge, false, 2.0 if other == hero else 1.0)

	# Уровень — в левом нижнем углу.
	var level_rect := Rect2(rect.position.x + 1.0, rect.end.y - 14.0, 16.0, 13.0)
	draw_rect(level_rect, Color(0, 0, 0, 0.7))
	_text_centered(str(other.level), level_rect.get_center() + Vector2(0, 4.5), 11, COLOR_TEXT)

	if other.is_dead:
		draw_rect(rect, Color(0, 0, 0, 0.2))
		_text_centered(str(ceili(other.respawn_time_left)), rect.get_center() + Vector2(0, 7.0), 20, COLOR_MESSAGE)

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


func _draw_buffs() -> void:
	var x := _panel.position.x + PORTRAIT_RECT.position.x
	var y := _panel.position.y - BUFF_SIZE - 6.0
	for modifier: Modifier in hero.modifiers:
		if modifier.display_name.is_empty():
			continue
		var rect := Rect2(x, y, BUFF_SIZE, BUFF_SIZE)
		draw_rect(rect.grow(1.0), Color(0.85, 0.2, 0.15) if modifier.is_debuff else Color(0.3, 0.8, 0.3))
		if modifier.icon != null:
			draw_texture_rect(modifier.icon, rect, false)
		else:
			draw_rect(rect, modifier.icon_color.darkened(0.15))
			draw_circle(rect.get_center(), BUFF_SIZE * 0.22, Color(1, 1, 1, 0.75))
		if not modifier.is_permanent():
			# Оставшееся время — светлая дуга по кругу, убывает по часовой.
			var left := modifier.get_time_fraction()
			draw_arc(rect.get_center(), BUFF_SIZE * 0.38, -PI * 0.5, -PI * 0.5 + TAU * left, 24,
					Color.WHITE, 2.0)
		x += BUFF_SIZE + 5.0


func _draw_stash() -> void:
	if not hero.has_stash_items():
		return
	var count := Hero.STASH_SIZE
	var width := count * STASH_SLOT_SIZE + (count - 1) * STASH_SLOT_GAP
	var right := _panel.position.x + PANEL_SIZE.x - 6.0
	var top := _panel.position.y - STASH_SLOT_SIZE - 8.0
	var back := Rect2(right - width - 6.0, top - 20.0, width + 12.0, STASH_SLOT_SIZE + 26.0)
	draw_rect(back, Color(COLOR_PANEL, 0.92))
	draw_rect(back, COLOR_PANEL_EDGE, false, 1.0)
	draw_string(_font, Vector2(back.position.x + 6.0, top - 6.0), "Тайник — %s: привезёт курьер" % Settings.key_name(&"courier"),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COLOR_DIM)
	for i in count:
		var rect := Rect2(right - width + i * (STASH_SLOT_SIZE + STASH_SLOT_GAP), top, STASH_SLOT_SIZE, STASH_SLOT_SIZE)
		var item := hero.get_stash_item(i)
		if item == null:
			draw_rect(rect, Color(0.03, 0.03, 0.04, 0.9))
			draw_rect(rect, COLOR_PANEL_EDGE.darkened(0.3), false, 1.0)
			continue
		item.draw_icon(self, rect)
		draw_rect(rect, COLOR_PANEL_EDGE.lightened(0.2), false, 1.0)
		if item.is_consumable:
			var text := str(item.charges)
			var text_width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x
			draw_rect(Rect2(rect.end.x - text_width - 4.0, rect.end.y - 12.0, text_width + 3.0, 11.0), Color(0, 0, 0, 0.7))
			draw_string(_font, Vector2(rect.end.x - text_width - 2.5, rect.end.y - 3.0), text,
					HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)


func _draw_message() -> void:
	if _message_time <= 0.0:
		return
	var alpha := clampf(_message_time / MESSAGE_FADE, 0.0, 1.0)
	var position := Vector2(get_viewport_rect().size.x * 0.5, _panel.position.y - 70.0)
	_text_centered(_message, position + Vector2(1, 1), 18, Color(0, 0, 0, alpha * 0.8))
	_text_centered(_message, position, 18, Color(COLOR_MESSAGE, alpha))


func _draw_tooltip(ability: Ability, slot: Control) -> void:
	if ability == null:
		return
	var lines: Array[Array] = []  # [текст, размер, цвет]
	var title := ability.display_name
	if ability.is_learned():
		title += "  (ур. %d)" % ability.level
	lines.append([title, 15, COLOR_TEXT])
	lines.append([_target_type_text(ability), 11, COLOR_DIM])
	lines.append([ability.get_description(), 12, COLOR_TEXT])
	if not ability.is_passive():
		lines.append(["Мана: %s    Перезарядка: %s с" % [_levels_text(ability.mana_costs, ability.max_level),
				_levels_text(ability.cooldowns, ability.max_level)], 11, Color(0.6, 0.75, 1.0)])
	if hero.can_learn(_slots.find(slot)):
		lines.append(["Ctrl + %s — изучить" % ability_key(_slots.find(slot)), 11, COLOR_LEARN])
	_draw_tooltip_box(lines, slot)


func _draw_item_tooltip(item: Item, slot: Control) -> void:
	var lines: Array[Array] = []
	var title := item.display_name
	if item.is_consumable:
		title += "  (x%d)" % item.charges
	lines.append([title, 15, COLOR_TEXT])
	lines.append([item.get_description(), 12, COLOR_TEXT])
	if item.get_cooldown() > 0.0:
		lines.append(["Перезарядка: %s с" % Ability._format_number(item.get_cooldown()), 11, Color(0.6, 0.75, 1.0)])
	if item.is_passive():
		lines.append(["Работает сам, пока лежит в сумке", 11, COLOR_DIM])
	elif item.target_type == Ability.TargetType.POINT:
		lines.append(["Клавиша %s или клик, затем точка на земле или мини-карте" % (slot as ItemSlot).item_key(), 11, COLOR_DIM])
	else:
		lines.append(["Клавиша %s или клик — применить" % (slot as ItemSlot).item_key(), 11, COLOR_DIM])
	_draw_tooltip_box(lines, slot)


## Подсказка над слотом: строки [текст, размер, цвет].
func _draw_tooltip_box(lines: Array[Array], slot: Control) -> void:
	var padding := 10.0
	var text_width := TOOLTIP_WIDTH - padding * 2.0
	var height := padding
	for line in lines:
		height += _font.get_multiline_string_size(line[0], HORIZONTAL_ALIGNMENT_LEFT, text_width, line[1]).y + 4.0
	height += padding - 4.0
	var slot_rect := slot.get_global_rect()
	var rect := Rect2(slot_rect.get_center().x - TOOLTIP_WIDTH * 0.5, slot_rect.position.y - height - 10.0,
			TOOLTIP_WIDTH, height)
	rect.position.x = clampf(rect.position.x, 4.0, get_viewport_rect().size.x - TOOLTIP_WIDTH - 4.0)
	draw_rect(rect, Color(0.05, 0.05, 0.07, 0.96))
	draw_rect(rect, COLOR_PANEL_EDGE, false, 1.0)
	var y := rect.position.y + padding
	for line in lines:
		var size: int = line[1]
		draw_multiline_string(_font, Vector2(rect.position.x + padding, y + _font.get_ascent(size)), line[0],
				HORIZONTAL_ALIGNMENT_LEFT, text_width, size, -1, line[2])
		y += _font.get_multiline_string_size(line[0], HORIZONTAL_ALIGNMENT_LEFT, text_width, size).y + 4.0


# --- Нижняя панель ------------------------------------------------------------------------

func _draw_panel() -> void:
	var canvas := _panel
	canvas.draw_rect(Rect2(Vector2.ZERO, PANEL_SIZE), COLOR_PANEL)
	canvas.draw_rect(Rect2(Vector2.ZERO, PANEL_SIZE), COLOR_PANEL_EDGE, false, 1.0)
	if hero == null:
		return
	_draw_portrait(canvas)
	_draw_stats(canvas)
	_draw_resource_bar(canvas, Rect2(BARS_X, HEALTH_BAR_Y, BARS_RIGHT - BARS_X, 15.0), COLOR_HEALTH,
			hero.health, hero.get_max_health(), hero.get_health_regen())
	_draw_resource_bar(canvas, Rect2(BARS_X, MANA_BAR_Y, BARS_RIGHT - BARS_X, 13.0), COLOR_MANA,
			hero.mana, hero.get_max_mana(), hero.get_mana_regen())


func _draw_portrait(canvas: Control) -> void:
	var rect := PORTRAIT_RECT
	# Фон — градиент цвета героя сверху вниз в темноту, поверх — живая модель.
	var tint := _get_portrait_color()
	var top := tint.darkened(0.45)
	var bottom := Color(0.05, 0.05, 0.07)
	canvas.draw_polygon(PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y), rect.end,
			Vector2(rect.position.x, rect.end.y)]), PackedColorArray([top, top, bottom, bottom]))
	if _portrait != null:
		# Мёртвый — серый.
		canvas.draw_texture_rect(_portrait.get_display_texture(), rect, false,
				Color(0.85, 0.85, 0.85) if hero.is_dead else Color.WHITE)
	else:
		_draw_star_portrait(canvas, rect)

	# Имя сверху — на тёмной плашке, чтобы читалось поверх картинки.
	canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x, 20.0)), Color(0, 0, 0, 0.55))
	_text_centered_on(canvas, hero.unit_name, Vector2(rect.get_center().x, rect.position.y + 13.0), 11, COLOR_TEXT)

	# Опыт — полоса по низу портрета, уровень — кружок в углу.
	var xp_rect := Rect2(rect.position.x, rect.end.y - 6.0, rect.size.x, 6.0)
	canvas.draw_rect(xp_rect, Color(0, 0, 0, 0.7))
	canvas.draw_rect(Rect2(xp_rect.position, Vector2(xp_rect.size.x * hero.get_level_progress(), xp_rect.size.y)), COLOR_XP)
	var level_center := Vector2(rect.end.x - 14.0, rect.end.y - 18.0)
	canvas.draw_circle(level_center, 13.0, Color(0.08, 0.08, 0.1))
	canvas.draw_arc(level_center, 13.0, 0.0, TAU, 24, COLOR_XP, 2.0)
	_text_centered_on(canvas, str(hero.level), level_center + Vector2(0, 5), 14, COLOR_TEXT)
	if hero.skill_points > 0:
		var points_center := Vector2(rect.position.x + 14.0, rect.end.y - 18.0)
		canvas.draw_circle(points_center, 11.0, COLOR_LEARN)
		_text_centered_on(canvas, "+%d" % hero.skill_points, points_center + Vector2(0, 4), 11, Color.BLACK)

	# Смерть — затемнение и отсчёт до возрождения.
	if hero.is_dead:
		canvas.draw_rect(rect, Color(0, 0, 0, 0.55))
		_text_centered_on(canvas, str(ceili(hero.respawn_time_left)), rect.get_center() + Vector2(0, 12), 34, COLOR_MESSAGE)


## Запасной портрет, пока у героя нет картинки: пятиконечная звезда цвета героя.
func _draw_star_portrait(canvas: Control, rect: Rect2) -> void:
	var color := _get_portrait_color()
	if hero.is_dead:
		color = Color(0.35, 0.35, 0.35)
	var star := PackedVector2Array()
	var center := rect.get_center() + Vector2(0, 4)
	for i in 10:
		var angle := -PI * 0.5 + i * PI / 5.0
		var radius := 42.0 if i % 2 == 0 else 18.0
		star.append(center + Vector2(cos(angle), sin(angle)) * radius)
	canvas.draw_colored_polygon(star, color)
	canvas.draw_polyline(star + PackedVector2Array([star[0]]), color.darkened(0.35), 1.5)
	if not hero.is_dead:
		canvas.draw_circle(center + Vector2(-6, -6), 3.0, Color.WHITE)
		canvas.draw_circle(center + Vector2(6, -6), 3.0, Color.WHITE)
		canvas.draw_circle(center + Vector2(-6, -6), 1.5, Color.BLACK)
		canvas.draw_circle(center + Vector2(6, -6), 1.5, Color.BLACK)


func _draw_stats(canvas: Control) -> void:
	var x := STATS_X
	var y := 24.0
	var damage := "%d–%d" % [roundi(hero.get_damage_min()), roundi(hero.get_damage_max())]
	var rows := [
		["Урон", damage],
		["Броня", "%.1f" % hero.get_armor()],
		["Скорость", "%d" % roundi(hero.get_move_speed() * 100.0)],
	]
	for row in rows:
		canvas.draw_string(_font, Vector2(x, y), row[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COLOR_DIM)
		canvas.draw_string(_font, Vector2(x + 58.0, y), row[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 12, COLOR_TEXT)
		y += 17.0
	y += 4.0
	var attributes := [
		["СИЛ", hero.get_strength(), Color(0.95, 0.40, 0.35), Hero.Attribute.STRENGTH],
		["ЛОВ", hero.get_agility(), Color(0.40, 0.90, 0.40), Hero.Attribute.AGILITY],
		["ИНТ", hero.get_intelligence(), Color(0.40, 0.70, 1.0), Hero.Attribute.INTELLIGENCE],
	]
	var ax := x
	for attribute in attributes:
		var is_primary: bool = attribute[3] == hero.primary_attribute
		if is_primary:
			canvas.draw_rect(Rect2(ax - 2.0, y - 11.0, 38.0, 30.0), Color(1, 1, 1, 0.08))
		canvas.draw_string(_font, Vector2(ax, y), attribute[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, attribute[2])
		canvas.draw_string(_font, Vector2(ax, y + 15.0), str(floori(attribute[1])), HORIZONTAL_ALIGNMENT_LEFT, -1, 13,
				COLOR_TEXT)
		ax += 40.0


## Золото в правом нижнем углу (потом рядом встанет магазин).
func _draw_gold_box() -> void:
	var screen := get_viewport_rect().size
	var rect := Rect2(screen - GOLD_BOX_SIZE - Vector2(CORNER_MARGIN, CORNER_MARGIN), GOLD_BOX_SIZE)
	draw_rect(rect, COLOR_PANEL)
	draw_rect(rect, COLOR_PANEL_EDGE, false, 1.0)
	var coin := Vector2(rect.position.x + 22.0, rect.get_center().y)
	draw_circle(coin, 10.0, COLOR_GOLD)
	draw_circle(coin, 6.0, COLOR_GOLD.darkened(0.25))
	draw_string(_font, Vector2(rect.position.x + 42.0, rect.get_center().y + 8.0), str(hero.gold),
			HORIZONTAL_ALIGNMENT_LEFT, -1, 22, COLOR_GOLD)


## Счёт игрока в левом верхнем углу: убийства/смерти и добитые/денаи.
func _draw_score_box() -> void:
	var rect := Rect2(Vector2(CORNER_MARGIN, CORNER_MARGIN), SCORE_BOX_SIZE)
	draw_rect(rect, COLOR_PANEL)
	draw_rect(rect, COLOR_PANEL_EDGE, false, 1.0)
	var rows := [
		["Убийства / смерти", "%d / %d" % [hero.kills, hero.deaths]],
		["Добито / денаи", "%d / %d" % [hero.last_hits, hero.denies]],
	]
	var y := rect.position.y + 20.0
	for row in rows:
		draw_string(_font, Vector2(rect.position.x + 10.0, y), row[0], HORIZONTAL_ALIGNMENT_LEFT, -1, 11, COLOR_DIM)
		draw_string(_font, Vector2(rect.position.x + 10.0, y), row[1], HORIZONTAL_ALIGNMENT_RIGHT,
				rect.size.x - 20.0, 14, COLOR_TEXT)
		y += 21.0


func _draw_resource_bar(canvas: Control, rect: Rect2, color: Color, value: float, max_value: float,
		regen: float) -> void:
	canvas.draw_rect(rect, Color(0, 0, 0, 0.75))
	if max_value > 0.0:
		var fraction := clampf(value / max_value, 0.0, 1.0)
		canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x * fraction, rect.size.y)), color)
		canvas.draw_rect(Rect2(rect.position, Vector2(rect.size.x * fraction, rect.size.y * 0.35)), Color(1, 1, 1, 0.15))
	var size := 11 if rect.size.y >= 14.0 else 10
	var baseline := rect.position.y + rect.size.y * 0.5 + (_font.get_ascent(size) - _font.get_descent(size)) * 0.5
	_text_centered_on(canvas, "%d / %d" % [floori(value), roundi(max_value)], Vector2(rect.get_center().x, baseline),
			size, Color.WHITE)
	if regen > 0.0:
		canvas.draw_string(_font, Vector2(rect.end.x - 46.0, baseline), "+%.1f" % regen, HORIZONTAL_ALIGNMENT_RIGHT,
				42.0, size, Color(1, 1, 1, 0.8))


# --- Помощники ----------------------------------------------------------------------------

func _get_portrait_color() -> Color:
	return _portrait_color_of(hero)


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


func _text_centered_on(canvas: CanvasItem, text: String, baseline_center: Vector2, size: int, color: Color) -> void:
	var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	canvas.draw_string(_font, Vector2(baseline_center.x - width * 0.5, baseline_center.y), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)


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
		var hero := hud.hero
		if hero == null:
			return
		var ability := hero.get_ability(ability_index)
		if ability == null:
			return
		var font := hud._font
		var rect := Rect2(Vector2.ZERO, size)
		var learned := ability.is_learned()

		# Значок: цвет способности, у неизученной — тёмный.
		if ability.icon != null:
			# Картинка; у неизученной — затемнённая.
			draw_texture_rect(ability.icon, rect, false,
					Color.WHITE if learned else Color(0.3, 0.3, 0.3))
		else:
			var color := ability.icon_color if learned else ability.icon_color.darkened(0.7)
			draw_rect(rect, color.darkened(0.45))
			draw_rect(rect.grow(-6.0), color)
			_draw_glyph(ability, rect.get_center(), learned)

		# Не хватает маны — синеватая вуаль.
		if learned and not ability.is_passive() and hero.mana < ability.get_mana_cost():
			draw_rect(rect, Color(0.1, 0.2, 0.7, 0.45))

		# Перезарядка — тёмный «циферблат» и секунды.
		if ability.is_on_cooldown():
			_draw_cooldown(rect, ability.get_cooldown_fraction())
			HeroHud._draw_text_centered(self, font, str(ceili(ability.cooldown_left)), rect.get_center() + Vector2(0, 8),
					22, Color.WHITE)

		# Заряды — число в правом верхнем углу и полоска до следующего заряда.
		var charges := ability.get_charges()
		if learned and charges >= 0:
			var badge := Rect2(size.x - 17, 1, 16, 15)
			draw_rect(badge, Color(0, 0, 0, 0.75))
			HeroHud._draw_text_centered(self, font, str(charges), badge.get_center() + Vector2(0, 4), 12,
					HeroHud.COLOR_LEARN if charges > 0 else Color(0.9, 0.4, 0.35))
			var progress := ability.get_charge_progress()
			if progress < 1.0:
				draw_rect(Rect2(badge.position.x, badge.end.y, badge.size.x * progress, 2), HeroHud.COLOR_LEARN)

		# Рамка: выбирается цель — яркая, пассивная — тонкая, обычная — средняя.
		var border := HeroHud.COLOR_PANEL_EDGE.lightened(0.2)
		var width := 2.0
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

		# Можно изучить — золотая стрелка над значком.
		if hero.can_learn(ability_index):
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

	## Простой символ способности поверх цвета (по типу цели).
	func _draw_glyph(ability: Ability, center: Vector2, learned: bool) -> void:
		var color := Color(1, 1, 1, 0.85 if learned else 0.3)
		match ability.target_type:
			Ability.TargetType.NO_TARGET:
				draw_arc(center, 14.0, 0.0, TAU, 32, color, 3.0)
				draw_circle(center, 5.0, color)
			Ability.TargetType.UNIT:
				draw_arc(center, 15.0, 0.0, TAU, 32, color, 2.0)
				draw_line(center + Vector2(-20, 0), center + Vector2(20, 0), color, 2.0)
				draw_line(center + Vector2(0, -20), center + Vector2(0, 20), color, 2.0)
			Ability.TargetType.POINT:
				draw_circle(center, 14.0, Color(color, color.a * 0.5))
				draw_arc(center, 14.0, 0.0, TAU, 32, color, 2.0)
			Ability.TargetType.PASSIVE:
				draw_colored_polygon(PackedVector2Array([center + Vector2(0, -16), center + Vector2(14, 0),
						center + Vector2(0, 16), center + Vector2(-14, 0)]), Color(color, color.a * 0.7))


## Слот инвентаря: значок предмета, число штук, клавиша, перезарядка.
class ItemSlot extends Control:
	var hud: HeroHud = null
	var slot := 0

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_STOP

	func item_key() -> String:
		return Settings.key_name(PlayerController.ITEM_ACTIONS[slot])

	func _gui_input(event: InputEvent) -> void:
		if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
			hud.on_item_clicked(slot)
			accept_event()

	func _draw() -> void:
		var hero := hud.hero
		if hero == null:
			return
		var rect := Rect2(Vector2.ZERO, size)
		var item := hero.get_item(slot)
		if item == null:
			draw_rect(rect, Color(0.03, 0.03, 0.04, 0.9))
			draw_rect(rect, HeroHud.COLOR_PANEL_EDGE.darkened(0.3), false, 1.0)
		else:
			item.draw_icon(self, rect)
			if item.is_on_cooldown():
				draw_rect(Rect2(0, 0, size.x, size.y * item.get_cooldown_fraction()), Color(0, 0, 0, 0.6))
			draw_rect(rect, HeroHud.COLOR_PANEL_EDGE.lightened(0.2), false, 1.5)
			if item.is_consumable:
				var text := str(item.charges)
				var font := hud._font
				var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11).x
				draw_rect(Rect2(size.x - width - 5, size.y - 14, width + 4, 13), Color(0, 0, 0, 0.7))
				draw_string(font, Vector2(size.x - width - 3, size.y - 4), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11,
						Color.WHITE)
		# Клавиша — в левом верхнем углу.
		var key_text := item_key()
		var key_width := maxf(12.0, hud._font.get_string_size(key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10).x + 5.0)
		draw_rect(Rect2(1, 1, key_width, 13), Color(0, 0, 0, 0.6))
		draw_string(hud._font, Vector2(3, 12), key_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 10,
				Color(1, 1, 1, 0.85 if item != null else 0.4))


static func _draw_text_centered(canvas: CanvasItem, font: Font, text: String, baseline_center: Vector2, size: int,
		color: Color) -> void:
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	canvas.draw_string(font, Vector2(baseline_center.x - width * 0.5 + 1, baseline_center.y + 1), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, Color(0, 0, 0, 0.8))
	canvas.draw_string(font, Vector2(baseline_center.x - width * 0.5, baseline_center.y), text,
			HORIZONTAL_ALIGNMENT_LEFT, -1, size, color)
