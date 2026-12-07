class_name RiddleDialog
extends Control
## Окно загадки Authority для игрока: «Два стула — на какой сядешь?»
##
## Появляется, когда Authority загадывает загадку герою игрока. Два стула-карточки:
##   1 — магический урон сразу,
##   2 — лечение от союзников слабее на время.
## Выбор — клавишей 1/2 или кликом. Игра не ставится на паузу; полоска внизу показывает,
## сколько осталось. Не успел — стул выбирается случайно.

const CARD_SIZE := Vector2(214.0, 170.0)
const CARD_GAP := 24.0
const TOP_MARGIN := 92.0
const TITLE_HEIGHT := 34.0
const TIMER_HEIGHT := 8.0
## Сколько секунд показывать выбранный стул после ответа.
const RESULT_TIME := 0.9

const COLOR_BACK := Color(0.07, 0.08, 0.10, 0.9)
const COLOR_EDGE := Color(0.32, 0.30, 0.26)
const COLOR_TEXT := Color(0.92, 0.90, 0.85)
const COLOR_DIM := Color(0.60, 0.60, 0.58)
const COLOR_TITLE := Color(0.95, 0.78, 0.40)
const COLOR_WOOD := Color(0.55, 0.36, 0.2)
const COLOR_WOOD_DARK := Color(0.36, 0.22, 0.12)
const CARD_COLORS := [Color(0.9, 0.35, 0.28), Color(0.45, 0.75, 0.3)]

var hero: Hero = null

var _question: Authority.RiddleQuestion = null
var _answerer := Callable()
var _font: Font = null
var _cards: Array[ChairCard] = []
## Выбранный стул (после ответа) и сколько ещё его показывать.
var _chosen := -1
var _result_left := 0.0


func setup(p_hero: Hero) -> void:
	hero = p_hero


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = ThemeDB.fallback_font
	for i in 2:
		var card := ChairCard.new()
		card.dialog = self
		card.chair = i
		card.size = CARD_SIZE
		card.mouse_filter = Control.MOUSE_FILTER_STOP
		add_child(card)
		_cards.append(card)
	_answerer = _offer
	Authority.Riddle.answerers.append(_answerer)
	_set_shown(false)


func _exit_tree() -> void:
	Authority.Riddle.answerers.erase(_answerer)


## Отвечающий для Riddle: берёт вопрос, только если он адресован герою игрока.
func _offer(question: Authority.RiddleQuestion) -> bool:
	if hero == null or not is_instance_valid(hero) or hero.is_dead:
		return false
	if question.target != hero:
		return false
	_question = question
	_chosen = -1
	_result_left = 0.0
	question.resolved.connect(_on_resolved.bind(question))
	_set_shown(true)
	return true


func _on_resolved(chair: int, question: Authority.RiddleQuestion) -> void:
	if question != _question:
		return
	_chosen = chair
	_result_left = RESULT_TIME


## Ответ игрока (клавиша или клик).
func choose(chair: int) -> void:
	if _question != null and _question.is_open():
		_question.answer(chair)


func _input(event: InputEvent) -> void:
	if _question == null or not _question.is_open() or GameChat.typing:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var chair := -1
	match key.physical_keycode:
		KEY_1, KEY_KP_1:
			chair = Authority.Riddle.Chair.DAMAGE
		KEY_2, KEY_KP_2:
			chair = Authority.Riddle.Chair.NO_HEAL
	if chair >= 0:
		choose(chair)
		get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if _question == null:
		return
	# Цель умерла или вопрос отменён — просто закрываемся.
	if _question.chair == -2:
		_close()
		return
	if not _question.is_open():
		_result_left -= delta
		if _result_left <= 0.0:
			_close()
			return
	var screen := get_viewport_rect().size
	var total := CARD_SIZE.x * 2.0 + CARD_GAP
	var left := roundf((screen.x - total) * 0.5)
	var top := TOP_MARGIN + TITLE_HEIGHT
	for i in _cards.size():
		_cards[i].position = Vector2(left + i * (CARD_SIZE.x + CARD_GAP), top)
		_cards[i].queue_redraw()
	queue_redraw()


func _close() -> void:
	_question = null
	_chosen = -1
	_set_shown(false)


func _set_shown(shown: bool) -> void:
	visible = shown
	for card in _cards:
		card.visible = shown


func _draw() -> void:
	if _question == null:
		return
	var screen := get_viewport_rect().size
	var total := CARD_SIZE.x * 2.0 + CARD_GAP
	var back := Rect2(roundf((screen.x - total) * 0.5) - 14.0, TOP_MARGIN - 8.0,
		total + 28.0, TITLE_HEIGHT + CARD_SIZE.y + TIMER_HEIGHT + 30.0)
	draw_rect(back, COLOR_BACK)
	draw_rect(back, COLOR_EDGE, false, 2.0)
	var title := "Загадка: два стула — на какой сядешь?"
	if not _question.is_open():
		title = "Выбран стул %d" % (_chosen + 1)
	_text_centered(self, _font, title, Vector2(screen.x * 0.5, TOP_MARGIN + 18.0), 20, COLOR_TITLE)

	# Полоска оставшегося времени под карточками.
	var bar := Rect2(back.position.x + 14.0, back.end.y - TIMER_HEIGHT - 10.0, total, TIMER_HEIGHT)
	draw_rect(bar, Color(0.0, 0.0, 0.0, 0.6))
	var fraction := _question.get_time_fraction() if _question.is_open() else 0.0
	var bar_color := COLOR_TITLE.lerp(Color(0.95, 0.3, 0.25), 1.0 - fraction)
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * fraction, bar.size.y)), bar_color)


## Текст карточки стула.
func get_card_lines(chair: int) -> PackedStringArray:
	if _question == null:
		return PackedStringArray()
	if chair == Authority.Riddle.Chair.DAMAGE:
		return PackedStringArray(["Урон", "%d магического урона" % roundi(_question.damage)])
	return PackedStringArray(["Без лечения",
		"Лечение от союзников −%d%%" % roundi(_question.heal_reduction * 100.0),
		"на %d сек." % roundi(_question.duration)])


static func _text_centered(canvas: CanvasItem, font: Font, text: String, baseline_center: Vector2,
		font_size: int, color: Color) -> void:
	var width := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	canvas.draw_string(font, Vector2(roundf(baseline_center.x - width * 0.5), baseline_center.y), text,
		HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)


## Карточка одного стула: рисунок стула, номер-клавиша, что он делает.
class ChairCard extends Control:
	var dialog: RiddleDialog = null
	var chair := 0
	var _hovered := false

	func _ready() -> void:
		mouse_entered.connect(func() -> void: _hovered = true)
		mouse_exited.connect(func() -> void: _hovered = false)

	func _gui_input(event: InputEvent) -> void:
		var click := event as InputEventMouseButton
		if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT:
			dialog.choose(chair)
			accept_event()

	func _draw() -> void:
		var question := dialog._question
		if question == null:
			return
		var accent: Color = RiddleDialog.CARD_COLORS[chair]
		var rect := Rect2(Vector2.ZERO, size)
		var chosen := dialog._chosen
		var dimmed := chosen >= 0 and chosen != chair
		var back := Color(0.13, 0.13, 0.15, 0.95)
		if _hovered and question.is_open():
			back = back.lerp(accent, 0.18)
		if chosen == chair:
			back = back.lerp(accent, 0.35)
		draw_rect(rect, back)
		draw_rect(rect, accent if (_hovered or chosen == chair) else RiddleDialog.COLOR_EDGE, false,
			3.0 if chosen == chair else 2.0)

		var font := dialog._font
		# Клавиша в углу.
		var key_rect := Rect2(8.0, 8.0, 24.0, 24.0)
		draw_rect(key_rect, Color(0.0, 0.0, 0.0, 0.5))
		draw_rect(key_rect, accent, false, 1.5)
		RiddleDialog._text_centered(self, font, str(chair + 1), Vector2(20.0, 26.0), 16, RiddleDialog.COLOR_TEXT)

		_draw_chair(Vector2(size.x * 0.5, 86.0), accent)

		var lines := dialog.get_card_lines(chair)
		var y := 118.0
		for i in lines.size():
			var font_size := 18 if i == 0 else 13
			var color: Color = accent if i == 0 else RiddleDialog.COLOR_DIM
			RiddleDialog._text_centered(self, font, lines[i], Vector2(size.x * 0.5, y), font_size, color)
			y += 22.0 if i == 0 else 17.0

		if dimmed:
			draw_rect(rect, Color(0.0, 0.0, 0.0, 0.55))

	## Простой деревянный стул сбоку-спереди; у «урона» — гвоздь торчит, у «без лечения» — шатается.
	func _draw_chair(bottom_center: Vector2, accent: Color) -> void:
		var wood := RiddleDialog.COLOR_WOOD
		var dark := RiddleDialog.COLOR_WOOD_DARK
		var x := bottom_center.x
		var floor_y := bottom_center.y
		var tilt := 0.0 if chair == 0 else -0.12
		var xf := Transform2D(tilt, Vector2(x, floor_y))
		draw_set_transform_matrix(xf)
		# Ножки.
		draw_rect(Rect2(-26.0, -28.0, 6.0, 28.0), dark)
		draw_rect(Rect2(20.0, -28.0, 6.0, 28.0), dark)
		draw_rect(Rect2(-16.0, -26.0, 5.0, 22.0), dark.darkened(0.25))
		draw_rect(Rect2(12.0, -26.0, 5.0, 22.0), dark.darkened(0.25))
		# Сиденье и спинка.
		draw_rect(Rect2(-30.0, -34.0, 60.0, 8.0), wood)
		draw_rect(Rect2(-28.0, -72.0, 6.0, 40.0), wood)
		draw_rect(Rect2(22.0, -72.0, 6.0, 40.0), wood)
		draw_rect(Rect2(-28.0, -72.0, 56.0, 8.0), wood)
		draw_rect(Rect2(-28.0, -56.0, 56.0, 5.0), wood.darkened(0.15))
		if chair == 0:
			# Гвоздь из сиденья.
			draw_colored_polygon(PackedVector2Array([Vector2(-3.0, -34.0), Vector2(3.0, -34.0), Vector2(0.0, -48.0)]),
				Color(0.8, 0.8, 0.85))
			draw_circle(Vector2(0.0, -48.0), 2.0, accent)
		else:
			# Трещина на сиденье.
			draw_polyline(PackedVector2Array([Vector2(-6.0, -34.0), Vector2(-1.0, -30.0), Vector2(4.0, -33.0),
				Vector2(9.0, -27.0)]), Color(0.1, 0.06, 0.03), 1.5)
		draw_set_transform_matrix(Transform2D.IDENTITY)
