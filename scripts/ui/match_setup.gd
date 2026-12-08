class_name MatchSetup
extends Control
## Стадии перед матчем, поверх главного меню:
##
##   (поиск игры — пока пропускаем: матч с ботами «находится» сразу)
##   ВЫБОР ГЕРОЯ — сетка героев и таймер. Боты выбирают сами в случайные моменты;
##                 игрок выбирает героя и жмёт «ВЫБРАТЬ». Кончилось время — берётся
##                 отмеченный герой (или случайный). Занятых героев взять нельзя.
##   СТРАТЕГИЯ   — свой герой на подиуме, стартовый закуп (StrategyShop) и таймер.
##                 «В БОЙ» или конец таймера — представление сторон.
##   ПРЕДСТАВЛЕНИЕ — экран темнеет, выходят силы Зари, затем силы Мглы (TeamIntro);
##                 потом загрузка матча.
##
## Сверху всё время — составы команд: Заря слева (игрок первый), Мгла справа.
## Меню слушает сигналы: cancelled — вернуться на главную, strategy_started — поставить
## героя на подиум, launched — грузить матч (Game.chosen_* уже заполнены).

signal cancelled
signal strategy_started(hero_key: String)
signal launched

enum Stage { SEARCH, PICK, STRATEGY, INTRO, DONE }

const PICK_TIME := 30.0
const STRATEGY_TIME := 30.0
## Боты выбирают в случайный момент из этого окна (сек от начала выбора).
const BOT_PICK_WINDOW := Vector2(2.5, 14.0)
## Пауза между «все выбрали» и стратегией: успеть увидеть составы.
const PICK_DONE_PAUSE := 1.5
const HEADER_HEIGHT := 136.0
const SLOT_SIZE := Vector2(160.0, 90.0)
const TIMER_WARNING := 5.0

var menu: MainMenu
var mode := Game.MODE_1V1
var stage: Stage = Stage.SEARCH

## Составы: ключи героев, "" — ещё не выбран. dawn[0] — игрок.
var dawn: Array = []
var dusk: Array = []
## Отмеченный игроком герой (до «ВЫБРАТЬ») и выбран ли он окончательно.
var selected := ""
var locked := false

var _time_left := 0.0
var _elapsed := 0.0
## Когда выбирает каждый бот: [команда, индекс, время].
var _bot_turns: Array = []
var _pick_done_at := -1.0

var _stage_label: Label = null
var _timer_label: Label = null
var _hint_label: Label = null
var _slot_views := {}  # "dawn0" / "dusk1" -> {picture, name, frame}
var _pick_screen: Control = null
var _tiles := {}  # ключ -> Button
var _lock_button: Button = null
var _random_button: Button = null
var _leave_button: Button = null
var _strategy_screen: Control = null
var _shop: StrategyShop = null


func _init(p_menu: MainMenu, p_mode: String) -> void:
	menu = p_menu
	mode = Game.MODE_2V2 if p_mode == Game.MODE_2V2 else Game.MODE_1V1


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var team_size := 2 if mode == Game.MODE_2V2 else 1
	dawn.resize(team_size)
	dawn.fill("")
	dusk.resize(team_size)
	dusk.fill("")
	_build_header()
	_build_pick_screen()
	# Последний сыгранный герой отмечен заранее — его можно взять одной кнопкой.
	if Game.HEROES.has(Game.chosen_hero):
		_select(Game.chosen_hero)
	_start_pick()


func _process(delta: float) -> void:
	if stage == Stage.INTRO or stage == Stage.DONE:
		return
	_elapsed += delta
	_time_left = maxf(_time_left - delta, 0.0)
	match stage:
		Stage.PICK:
			_tick_bots()
			if _time_left <= 0.0:
				_force_picks()
			if _pick_done_at < 0.0 and _all_picked():
				_pick_done_at = _elapsed + PICK_DONE_PAUSE
				_hint_label.text = "Все герои выбраны"
			if _pick_done_at >= 0.0 and _elapsed >= _pick_done_at:
				_start_strategy()
		Stage.STRATEGY:
			if _time_left <= 0.0:
				_launch()
	_refresh_timer()


# --- Стадии --------------------------------------------------------------------------------

func _start_pick() -> void:
	# Поиск игры пока пропускаем: бот-матч «находится» мгновенно.
	stage = Stage.PICK
	_time_left = PICK_TIME
	_elapsed = 0.0
	_stage_label.text = "ВЫБОР ГЕРОЯ"
	_hint_label.text = "Выберите героя и нажмите «ВЫБРАТЬ»"
	# Все места, кроме игрока (dawn[0]), — боты. (Массивы не сравниваем через ==:
	# в GDScript это сравнение по содержимому, а пустые составы одинаковы.)
	for i in range(1, dawn.size()):
		_bot_turns.append([dawn, i, randf_range(BOT_PICK_WINDOW.x, BOT_PICK_WINDOW.y)])
	for i in dusk.size():
		_bot_turns.append([dusk, i, randf_range(BOT_PICK_WINDOW.x, BOT_PICK_WINDOW.y)])
	_refresh_all()


func _start_strategy() -> void:
	stage = Stage.STRATEGY
	_time_left = STRATEGY_TIME
	_stage_label.text = "СТРАТЕГИЯ"
	_hint_label.text = "Купите стартовые предметы — они будут в сумке с начала матча"
	_pick_screen.visible = false
	_build_strategy_screen()
	strategy_started.emit(dawn[0])


## Конец стратегии: составы и покупки — в Game, дальше представление сторон.
func _launch() -> void:
	if stage != Stage.STRATEGY:
		return
	stage = Stage.INTRO
	Game.chosen_mode = mode
	Game.chosen_hero = dawn[0]
	Game.chosen_ally = dawn[1] if dawn.size() > 1 else ""
	Game.chosen_enemies = dusk.duplicate()
	Game.chosen_items = _shop.purchases() if _shop != null else []
	var intro := TeamIntro.new(menu, dawn, dusk)
	intro.name = "TeamIntro"
	intro.finished.connect(_on_intro_finished)
	add_child(intro)


## После представления — загрузка матча (её делает меню).
func _on_intro_finished() -> void:
	stage = Stage.DONE
	launched.emit()


# --- Выбор героя ---------------------------------------------------------------------------

func _tick_bots() -> void:
	for turn in _bot_turns:
		var team: Array = turn[0]
		var index: int = turn[1]
		if team[index].is_empty() and _elapsed >= turn[2]:
			_bot_pick(team, index)


## Бот берёт случайного свободного героя; отмеченного игроком — только если других нет.
func _bot_pick(team: Array, index: int) -> void:
	var free := _free_heroes()
	var polite: Array = free.filter(func(key: String) -> bool: return locked or key != selected)
	var pool: Array = polite if not polite.is_empty() else free
	if pool.is_empty():
		pool = Game.HEROES.keys()  # героев меньше, чем мест: повторы
	team[index] = pool.pick_random()
	_refresh_all()


func _force_picks() -> void:
	if not locked:
		if selected.is_empty() or not _is_free(selected):
			var free := _free_heroes()
			_select(free.pick_random() if not free.is_empty() else Game.HEROES.keys().pick_random())
		_lock()
	for turn in _bot_turns:
		if turn[0][turn[1]].is_empty():
			_bot_pick(turn[0], turn[1])


func _select(key: String) -> void:
	if locked or stage != Stage.PICK and stage != Stage.SEARCH:
		return
	if not _is_free(key):
		return
	selected = key
	_refresh_all()


func _lock() -> void:
	if locked or selected.is_empty() or not _is_free(selected):
		return
	locked = true
	dawn[0] = selected
	_hint_label.text = "Ждём остальных…"
	_refresh_all()


func _pick_random() -> void:
	var free := _free_heroes()
	if free.is_empty():
		return
	_select(free.pick_random())
	_lock()


func _free_heroes() -> Array:
	return Game.HEROES.keys().filter(_is_free)


func _is_free(key: String) -> bool:
	return not dawn.has(key) and not dusk.has(key)


func _all_picked() -> bool:
	return not dawn.has("") and not dusk.has("")


# --- Шапка: составы и таймер --------------------------------------------------------------

func _build_header() -> void:
	var bar := Panel.new()
	bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	bar.offset_bottom = HEADER_HEIGHT
	var style := menu._box(Color(0.03, 0.035, 0.04, 0.94), MainMenu.COLOR_PANEL_EDGE)
	style.border_width_left = 0
	style.border_width_right = 0
	style.border_width_top = 0
	style.border_width_bottom = 1
	style.shadow_color = Color(0, 0, 0, 0.6)
	style.shadow_size = 12
	bar.add_theme_stylebox_override("panel", style)
	add_child(bar)

	var center := VBoxContainer.new()
	center.alignment = BoxContainer.ALIGNMENT_CENTER
	center.add_theme_constant_override("separation", 0)
	menu._place(center, Control.PRESET_CENTER_TOP, Rect2(-260.0, 8.0, 520.0, HEADER_HEIGHT - 16.0))
	bar.add_child(center)
	_stage_label = menu._label("", 24, MainMenu.COLOR_GOLD, menu._title_font)
	_timer_label = menu._label("", 46, MainMenu.COLOR_TEXT, UiFonts.numbers(700))
	_hint_label = menu._label("", 14, MainMenu.COLOR_DIM)
	for label: Label in [_stage_label, _timer_label, _hint_label]:
		label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		center.add_child(label)

	bar.add_child(_team_block("ЗАРЯ", HeroHud.COLOR_DAWN, "dawn", dawn.size(), true))
	bar.add_child(_team_block("МГЛА", HeroHud.COLOR_DUSK, "dusk", dusk.size(), false))


func _team_block(title: String, color: Color, prefix: String, count: int, left: bool) -> Control:
	var block := VBoxContainer.new()
	block.add_theme_constant_override("separation", 6)
	var width := count * SLOT_SIZE.x + (count - 1) * 10.0
	if left:
		menu._place(block, Control.PRESET_TOP_LEFT, Rect2(28.0, 10.0, width, 0.0))
	else:
		menu._place(block, Control.PRESET_TOP_RIGHT, Rect2(-28.0 - width, 10.0, width, 0.0))
	var heading := menu._label(title, 15, color, menu._title_font)
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT if left else HORIZONTAL_ALIGNMENT_RIGHT
	block.add_child(heading)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	row.alignment = BoxContainer.ALIGNMENT_BEGIN if left else BoxContainer.ALIGNMENT_END
	block.add_child(row)
	for i in count:
		row.add_child(_make_slot(prefix + str(i)))
	return block


func _make_slot(slot_id: String) -> Control:
	var slot := Panel.new()
	slot.custom_minimum_size = SLOT_SIZE
	slot.clip_contents = true
	var picture := TextureRect.new()
	picture.set_anchors_preset(Control.PRESET_FULL_RECT)
	picture.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(picture)
	var strip := ColorRect.new()
	strip.color = Color(0, 0, 0, 0.6)
	strip.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	strip.offset_top = -22.0
	strip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(strip)
	var name_label := menu._label("", 13, MainMenu.COLOR_TEXT)
	name_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_label.offset_top = -21.0
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	slot.add_child(name_label)
	_slot_views[slot_id] = {"panel": slot, "picture": picture, "name": name_label}
	return slot


func _refresh_slot(slot_id: String, key: String, is_player: bool) -> void:
	var view: Dictionary = _slot_views[slot_id]
	var panel: Panel = view["panel"]
	var picture: TextureRect = view["picture"]
	var name_label: Label = view["name"]
	# Игрок до «ВЫБРАТЬ» видит своего отмеченного героя полупрозрачным.
	var shown := key
	if is_player and key.is_empty():
		shown = selected
	picture.texture = menu.portrait(shown) if not shown.is_empty() else null
	picture.modulate.a = 1.0 if not key.is_empty() else 0.4
	if not key.is_empty():
		name_label.text = menu.hero_name(key)
	elif is_player:
		name_label.text = "Вы выбираете…"
	else:
		name_label.text = "выбирает…"
	name_label.add_theme_color_override("font_color",
		MainMenu.COLOR_TEXT if not key.is_empty() else MainMenu.COLOR_DIM)
	var edge := MainMenu.COLOR_GOLD if is_player else Color(0.22, 0.22, 0.22)
	var style := menu._box(Color(0.06, 0.065, 0.07, 0.95), edge)
	style.set_border_width_all(2 if is_player else 1)
	panel.add_theme_stylebox_override("panel", style)


func _refresh_timer() -> void:
	if _timer_label == null:
		return
	_timer_label.text = str(ceili(_time_left)) if stage != Stage.DONE else ""
	var warn := _time_left <= TIMER_WARNING and stage != Stage.DONE
	_timer_label.add_theme_color_override("font_color", Color(1.0, 0.45, 0.35) if warn else MainMenu.COLOR_TEXT)


func _refresh_all() -> void:
	for i in dawn.size():
		_refresh_slot("dawn%d" % i, dawn[i], i == 0)
	for i in dusk.size():
		_refresh_slot("dusk%d" % i, dusk[i], false)
	for key in _tiles:
		_refresh_tile(key)
	if _lock_button != null:
		var can_lock := not locked and not selected.is_empty() and _is_free(selected)
		_lock_button.disabled = not can_lock
		_lock_button.modulate.a = 1.0 if can_lock else 0.45
		var sub := _lock_button.get_node("Sub") as Label
		if locked:
			sub.text = "Выбрано: " + menu.hero_name(dawn[0])
		else:
			sub.text = menu.hero_name(selected) if not selected.is_empty() else "Отметьте героя"
		_random_button.disabled = locked
		_random_button.visible = not locked
	_refresh_timer()


# --- Экран выбора: сетка героев -------------------------------------------------------------

func _build_pick_screen() -> void:
	_pick_screen = Control.new()
	_pick_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_pick_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_pick_screen)
	move_child(_pick_screen, 0)
	var shade := ColorRect.new()
	shade.color = Color(0.0, 0.0, 0.0, 0.72)
	shade.set_anchors_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pick_screen.add_child(shade)

	var area := CenterContainer.new()
	area.set_anchors_preset(Control.PRESET_FULL_RECT)
	area.offset_top = HEADER_HEIGHT
	area.offset_bottom = -140.0
	area.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pick_screen.add_child(area)
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", menu._box(MainMenu.COLOR_PANEL, MainMenu.COLOR_PANEL_EDGE, 20))
	area.add_child(panel)
	var rows := VBoxContainer.new()
	rows.add_theme_constant_override("separation", 14)
	panel.add_child(rows)

	var attributes := [Hero.Attribute.STRENGTH, Hero.Attribute.AGILITY, Hero.Attribute.INTELLIGENCE]
	for attribute in attributes:
		var keys: Array = Game.HEROES.keys().filter(
			func(key: String) -> bool: return menu._heroes[key].primary_attribute == attribute)
		if keys.is_empty():
			continue
		if rows.get_child_count() > 0:
			rows.add_child(menu._separator())
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		rows.add_child(row)
		var title := HBoxContainer.new()
		title.custom_minimum_size.x = 150.0
		title.add_theme_constant_override("separation", 8)
		title.add_child(menu._attribute_dot(attribute, 14.0))
		var name_label := menu._label(MainMenu.ATTRIBUTE_NAMES[attribute], 17,
			MainMenu.ATTRIBUTE_COLORS[attribute], menu._title_font)
		name_label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		title.add_child(name_label)
		row.add_child(title)
		for key in keys:
			row.add_child(_make_tile(key))

	_lock_button = menu._play_button(_lock, "ВЫБРАТЬ", "")
	_pick_screen.add_child(_lock_button)
	_random_button = menu._flat_button("СЛУЧАЙНЫЙ", 17)
	menu._place(_random_button, Control.PRESET_BOTTOM_RIGHT, Rect2(-600.0, -100.0, 160.0, 36.0))
	_random_button.pressed.connect(_pick_random)
	_pick_screen.add_child(_random_button)
	_leave_button = menu._flat_button("‹  ПОКИНУТЬ", 16)
	menu._place(_leave_button, Control.PRESET_BOTTOM_LEFT, Rect2(28.0, -64.0, 160.0, 34.0))
	_leave_button.pressed.connect(func() -> void: cancelled.emit())
	_pick_screen.add_child(_leave_button)


func _make_tile(key: String) -> Button:
	var tile := Button.new()
	tile.custom_minimum_size = MainMenu.TILE_SIZE
	tile.focus_mode = Control.FOCUS_NONE
	tile.clip_contents = true
	var picture := TextureRect.new()
	picture.texture = menu.portrait(key)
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
	var name_label := menu._label(menu.hero_name(key), 13, MainMenu.COLOR_TEXT)
	name_label.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	name_label.offset_top = -23.0
	name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tile.add_child(name_label)
	# Занятый герой: затемнение и чья команда его взяла.
	var taken := ColorRect.new()
	taken.name = "Taken"
	taken.color = Color(0, 0, 0, 0.68)
	taken.set_anchors_preset(Control.PRESET_FULL_RECT)
	taken.mouse_filter = Control.MOUSE_FILTER_IGNORE
	tile.add_child(taken)
	var tag := menu._label("", 15, MainMenu.COLOR_TEXT, menu._title_font)
	tag.name = "Tag"
	tag.set_anchors_preset(Control.PRESET_FULL_RECT)
	tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	taken.add_child(tag)
	tile.pressed.connect(func() -> void: _select(key))
	_tiles[key] = tile
	return tile


func _refresh_tile(key: String) -> void:
	var tile: Button = _tiles[key]
	menu._style_tile(tile, key == selected and not locked or locked and dawn[0] == key)
	var taken := tile.get_node("Taken") as ColorRect
	var tag := taken.get_node("Tag") as Label
	var owner_team := ""
	var color := MainMenu.COLOR_TEXT
	if dawn.has(key):
		owner_team = "ВЫ" if dawn[0] == key else "ЗАРЯ"
		color = MainMenu.COLOR_GOLD if dawn[0] == key else HeroHud.COLOR_DAWN
	elif dusk.has(key):
		owner_team = "МГЛА"
		color = HeroHud.COLOR_DUSK
	taken.visible = not owner_team.is_empty()
	tag.text = owner_team
	tag.add_theme_color_override("font_color", color)
	tile.disabled = locked or not owner_team.is_empty()
	tile.mouse_default_cursor_shape = Control.CURSOR_ARROW if tile.disabled else Control.CURSOR_POINTING_HAND


# --- Стратегия -----------------------------------------------------------------------------

func _build_strategy_screen() -> void:
	_strategy_screen = Control.new()
	_strategy_screen.set_anchors_preset(Control.PRESET_FULL_RECT)
	_strategy_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_strategy_screen)
	move_child(_strategy_screen, 0)
	_shop = StrategyShop.new(menu, dawn[0])
	_shop.position = Vector2(40.0, HEADER_HEIGHT + 24.0)
	_strategy_screen.add_child(_shop)
	var go := menu._play_button(_launch, "В БОЙ", "или дождитесь конца таймера")
	_strategy_screen.add_child(go)
