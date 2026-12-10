class_name GameChat
extends Control
## Чат матча над миникартой: события игры строками, как в Dota.
##
##   убийство героя    — «[3:42] Арья Старк убивает The Rock Star (+134 золота)»;
##   герой погиб иначе — от крипов, башни, волкодава или сам по себе;
##   разрушено здание  — кто разрушил и сколько золота получил каждый враг;
##   первая кровь      — первое убийство героя врагом за матч;
##   убит курьер       — «Арья Старк убивает курьера The Rock Star (+100 золота)»;
##   серии убийств     — с 3 убийств подряд без смерти (STREAK_TITLES), и кто серию прервал.
##
## Enter — написать своё сообщение, Enter — отправить, Esc — отменить. Пока игрок пишет
## (GameChat.typing), горячие клавиши не срабатывают, а чат показывает и старые строки.
##
## Имена героев — цветом команды. Строка живёт MESSAGE_TIME секунд и тает.
## add_message(части) — добавить свою строку: части — [текст, цвет] по очереди.
##
## Строка с «-» в начале — команда для тестов (CheatCommands, пока включены читы):
## в чат идёт не она, а ответ команды.

const WIDTH := 680.0
const LINE_HEIGHT := 22.0
const FONT_SIZE := 15
const MAX_LINES := 8
const MESSAGE_TIME := 12.0
const FADE_TIME := 1.5
## Отступ над миникартой.
const GAP := 10.0
const PADDING := 6.0
const INPUT_HEIGHT := 28.0
const INPUT_WIDTH := 420.0
const MAX_TEXT_LENGTH := 120
## С какой серии убийств пишем о ней (и о том, кто её прервал).
const STREAK_MIN := 3
## Названия серий: 3 убийства подряд, 4, ... последнее — и для всех больших.
const STREAK_TITLES: Array[String] = [
	"Серия убийств", "Доминирование", "Мега-убийство", "Неудержимость",
	"Безумие", "Монстр-убийство", "Божественность", "За гранью божественного",
]

const COLOR_TEXT := Color(0.90, 0.88, 0.84)
const COLOR_TIME := Color(0.62, 0.62, 0.60)
const COLOR_GOLD := Color(1.0, 0.80, 0.18)
const COLOR_BLOOD := Color(1.0, 0.30, 0.22)
const COLOR_STREAK := Color(1.0, 0.62, 0.20)
const COLOR_CHEAT := Color(0.55, 0.80, 1.0)
const COLOR_INPUT_BACK := Color(0.05, 0.06, 0.08, 0.88)
const COLOR_INPUT_EDGE := Color(0.85, 0.70, 0.35)
const COLOR_BACK := Color(0.0, 0.0, 0.0, 0.45)
const COLOR_OUTLINE := Color(0.0, 0.0, 0.0, 0.85)
const TEAM_COLORS := {
	Unit.Team.DAWN: Color(0.40, 0.85, 0.40),
	Unit.Team.DUSK: Color(0.90, 0.35, 0.30),
}
const TEAM_GENITIVE := {
	Unit.Team.DAWN: "Зари",
	Unit.Team.DUSK: "Мглы",
}

## Игрок сейчас пишет в чат: горячие клавиши игры молчат.
static var typing := false

var game: Game = null

var _font: Font = null
## Строки: {parts: [[текст, цвет], ...], age}. Старые не удаляются, пока их не вытеснят
## новые (MAX_LINES): при открытом вводе их снова видно.
var _messages: Array[Dictionary] = []
var _input: LineEdit = null
var _first_blood := false
## Убийства подряд без смерти: герой → число.
var _streaks := {}


func setup(p_game: Game) -> void:
	game = p_game
	for child in game.units_root.get_children():
		_watch(child)
	game.units_root.child_entered_tree.connect(_watch)


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = UiFonts.bold()
	_input = _build_input()
	add_child(_input)


func _exit_tree() -> void:
	typing = false


func _process(delta: float) -> void:
	for message in _messages:
		message.age += delta
	var viewport := get_viewport_rect().size
	var bottom := viewport.y - Minimap.MAP_SIZE - Minimap.MARGIN - Minimap.FRAME * 2.0 - GAP
	size = Vector2(WIDTH, LINE_HEIGHT * MAX_LINES + INPUT_HEIGHT + 4.0)
	position = Vector2(Minimap.MARGIN, bottom - size.y)
	_input.position = Vector2(0.0, size.y - INPUT_HEIGHT)
	_input.size = Vector2(INPUT_WIDTH, INPUT_HEIGHT)
	queue_redraw()


# --- Ввод сообщения ----------------------------------------------------------------------

func _unhandled_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo or typing:
		return
	if key.keycode == KEY_ENTER or key.keycode == KEY_KP_ENTER:
		open_input()
		get_viewport().set_input_as_handled()


func is_input_open() -> bool:
	return _input != null and _input.visible


func open_input() -> void:
	_input.text = ""
	_input.visible = true
	_input.grab_focus()
	typing = true


func close_input() -> void:
	_input.visible = false
	_input.release_focus()
	typing = false


## Отправить сообщение от героя игрока (пустое — просто закрыть ввод).
func send(text: String) -> void:
	text = text.strip_edges()
	close_input()
	if text.is_empty() or game == null or game.player_hero == null:
		return
	if game.cheats != null:
		var reply := game.cheats.run(text)
		if not reply.is_empty():
			for line in reply.split("\n"):
				add_message([[line, COLOR_CHEAT]])
			return
	add_message([[game.player_hero.unit_name + ": ", _team_color(game.player_hero.team)], [text, COLOR_TEXT]])


func _build_input() -> LineEdit:
	var line := LineEdit.new()
	line.name = "ChatInput"
	line.visible = false
	line.max_length = MAX_TEXT_LENGTH
	line.placeholder_text = "Сообщение всем (Enter — отправить, Esc — отмена)" \
		+ ("  ·  -help — команды" if PlayerController.CHEATS_ENABLED else "")
	line.context_menu_enabled = false
	line.add_theme_font_override("font", _font)
	line.add_theme_font_size_override("font_size", FONT_SIZE)
	line.add_theme_color_override("font_color", COLOR_TEXT)
	line.add_theme_color_override("font_placeholder_color", COLOR_TIME)
	for state in ["normal", "focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color = COLOR_INPUT_BACK
		box.border_color = COLOR_INPUT_EDGE
		box.set_border_width_all(1)
		box.set_content_margin_all(5.0)
		box.content_margin_left = PADDING
		line.add_theme_stylebox_override(state, box)
	line.text_submitted.connect(send)
	line.gui_input.connect(func(event: InputEvent) -> void:
		var key := event as InputEventKey
		if key != null and key.pressed and key.keycode == KEY_ESCAPE:
			close_input()
			line.accept_event())
	# Щелчок мимо (по карте) не закрывает ввод: так и в Dota. Потеря фокуса иначе — закрывает.
	line.focus_exited.connect(func() -> void:
		if line.visible:
			close_input())
	return line


## Добавить строку: parts — массив [текст, цвет]. Время матча ставится само.
func add_message(parts: Array) -> void:
	var line: Array = []
	if game != null:
		line.append(["[%s] " % Game.format_time(game.match_time), COLOR_TIME])
	line.append_array(parts)
	_messages.append({parts = line, age = 0.0})
	while _messages.size() > MAX_LINES:
		_messages.pop_front()


## Видимые строки чата обычным текстом (для тестов и отладки).
func get_lines() -> Array[String]:
	var result: Array[String] = []
	for message in _messages:
		if _alpha(message) <= 0.0:
			continue
		var text := ""
		for part in message.parts:
			text += part[0]
		result.append(text)
	return result


# --- События -----------------------------------------------------------------------------

func _watch(node: Node) -> void:
	var unit := node as Unit
	if unit == null or unit.died.is_connected(_on_unit_died):
		return
	if unit is Hero or unit.kind == Unit.Kind.BUILDING or unit.kind == Unit.Kind.COURIER:
		unit.died.connect(_on_unit_died)


func _on_unit_died(dead: Unit, killer: Unit) -> void:
	if not is_instance_valid(dead):
		return
	if not is_instance_valid(killer):
		killer = null
	if dead is Hero:
		_on_hero_died(dead as Hero, killer)
	elif dead.kind == Unit.Kind.BUILDING:
		_on_building_destroyed(dead, killer)
	elif dead is Courier:
		_on_courier_died(dead as Courier, killer)


func _on_hero_died(victim: Hero, killer: Unit) -> void:
	var victim_part := _name_part(victim)
	var ended_streak: int = _streaks.get(victim, 0)
	_streaks[victim] = 0
	if killer == null or killer == victim or killer.team == victim.team:
		add_message([victim_part, [" погибает", COLOR_TEXT]])
		return
	var parts: Array = []
	if not _first_blood:
		_first_blood = true
		parts.append(["Первая кровь! ", COLOR_BLOOD])
	parts.append_array([_name_part(killer), [" %s " % _verb(killer, "убивает", "убивают"), COLOR_TEXT], victim_part])
	if killer is Hero:
		var gold := Hero.HERO_KILL_GOLD_BASE + Hero.HERO_KILL_GOLD_PER_LEVEL * victim.level
		parts.append([" (+%d золота)" % gold, COLOR_GOLD])
	add_message(parts)
	if ended_streak >= STREAK_MIN:
		add_message([_name_part(killer), [" %s серию " % _verb(killer, "прерывает", "прерывают"), COLOR_TEXT],
			victim_part, [" (%s)" % _kills_text(ended_streak), COLOR_STREAK]])
	var hero := killer as Hero
	if hero != null:
		var streak: int = _streaks.get(hero, 0) + 1
		_streaks[hero] = streak
		if streak >= STREAK_MIN:
			var title: String = STREAK_TITLES[mini(streak - STREAK_MIN, STREAK_TITLES.size() - 1)]
			add_message([_name_part(hero), [": %s! " % title, COLOR_STREAK], ["(%s подряд)" % _kills_text(streak), COLOR_TEXT]])


func _on_courier_died(courier: Courier, killer: Unit) -> void:
	var owner_name := courier.owner_hero.unit_name if is_instance_valid(courier.owner_hero) else ""
	var courier_part := ["курьера " + owner_name, _team_color(courier.team)]
	if killer == null or killer.team == courier.team:
		add_message([["Погибает курьер " + owner_name, _team_color(courier.team)]])
		return
	var parts: Array = [_name_part(killer), [" %s " % _verb(killer, "убивает", "убивают"), COLOR_TEXT], courier_part]
	if killer is Hero:
		parts.append([" (+%d золота)" % Courier.KILL_GOLD, COLOR_GOLD])
	add_message(parts)


func _on_building_destroyed(building: Unit, killer: Unit) -> void:
	var building_part := _name_part(building)
	if killer != null and killer.team == building.team:
		add_message([building_part, [" — добита своими, врагу без золота", COLOR_TEXT]])
		return
	# «Разрушено: Башня Мглы (мид, T1) — Арья Старк»: названия зданий не склоняем.
	var parts: Array = [["Разрушено: ", COLOR_TEXT], building_part]
	if killer != null:
		parts.append([" — ", COLOR_TEXT])
		parts.append(_name_part(killer))
	var enemy := MapLayout.get_enemy_team(building.team)
	if building.bounty_gold_min > 0:
		parts.append([" (+%d золота каждому герою %s)" % [building.bounty_gold_min, TEAM_GENITIVE[enemy]], COLOR_GOLD])
	add_message(parts)


## Имя участника цветом его команды. Крипы — «Крипы Зари»: по одному их не различить.
## Призванное существо — с именем хозяина: «Волкодав (Арья Старк)».
func _name_part(unit: Unit) -> Array:
	var color: Color = TEAM_COLORS.get(unit.team, COLOR_TEXT)
	if unit.kind == Unit.Kind.CREEP:
		return ["Крипы " + TEAM_GENITIVE.get(unit.team, ""), color]
	var master = unit.get("master")
	if master is Hero and is_instance_valid(master):
		return ["%s (%s)" % [unit.unit_name, master.unit_name], color]
	return [unit.unit_name, color]


func _team_color(team: int) -> Color:
	return TEAM_COLORS.get(team, COLOR_TEXT)


## «3 убийства», «5 убийств», «21 убийство».
static func _kills_text(count: int) -> String:
	var word := "убийств"
	if count % 10 == 1 and count % 100 != 11:
		word = "убийство"
	elif count % 10 in [2, 3, 4] and not (count % 100 in [12, 13, 14]):
		word = "убийства"
	return "%d %s" % [count, word]


## Глагол в настоящем времени (так не нужен род): крипы — во множественном числе.
static func _verb(unit: Unit, single: String, plural: String) -> String:
	return plural if unit.kind == Unit.Kind.CREEP else single


## Прозрачность строки: тает к концу MESSAGE_TIME; при открытом вводе видны все.
func _alpha(message: Dictionary) -> float:
	if is_input_open():
		return 1.0
	return clampf((MESSAGE_TIME - message.age) / FADE_TIME, 0.0, 1.0)


func _draw() -> void:
	# Новые строки снизу (над полем ввода), старые уходят вверх.
	var count := _messages.size()
	var bottom := size.y - INPUT_HEIGHT - 4.0
	for i in count:
		var message: Dictionary = _messages[i]
		var alpha := _alpha(message)
		if alpha <= 0.0:
			continue
		var y := bottom - (count - i) * LINE_HEIGHT
		var width := PADDING * 2.0
		for part in message.parts:
			width += _font.get_string_size(part[0], HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
		draw_rect(Rect2(0.0, y, width, LINE_HEIGHT - 2.0), Color(COLOR_BACK, COLOR_BACK.a * alpha))
		var x := PADDING
		var baseline := y + LINE_HEIGHT * 0.5 + FONT_SIZE * 0.32
		for part in message.parts:
			var text: String = part[0]
			var color: Color = part[1]
			draw_string_outline(_font, Vector2(x, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE,
				3, Color(COLOR_OUTLINE, COLOR_OUTLINE.a * alpha))
			draw_string(_font, Vector2(x, baseline), text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE,
				Color(color, alpha))
			x += _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE).x
