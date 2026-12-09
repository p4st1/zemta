class_name UnitBars
extends Control
## Полоски здоровья (и маны у героев) над всеми юнитами.
##
## Рисуются одним узлом поверх 3D: каждый кадр позиция юнита проецируется на экран.
## Цвета как в доте: свои и союзники — зелёные, враги — красные.
##   • герой: полоска здоровья с делениями по 250 ед., под ней мана, слева — уровень;
##   • крип: узкая полоска;
##   • здание: широкая полоска, голубая рамка — пока неуязвимо (защищено).
## Только что потерянное здоровье какое-то время видно светлым «хвостом».

const HERO_SIZE := Vector2(96.0, 9.0)
const HERO_MANA_HEIGHT := 4.0
const CREEP_SIZE := Vector2(46.0, 5.0)
const TOWER_SIZE := Vector2(120.0, 8.0)
const CORE_SIZE := Vector2(160.0, 10.0)
const HERO_TICK_HEALTH := 250.0
const LEVEL_BOX_SIZE := Vector2(17.0, 15.0)

## Высота над юнитом (в мире), где висит полоска.
const HERO_BAR_HEIGHT := 2.7
const CREEP_BAR_HEIGHT := 1.8
const TOWER_BAR_HEIGHT := 7.2
const CORE_BAR_HEIGHT := 9.6

const COLOR_PLAYER := Color(0.30, 0.86, 0.26)
const COLOR_ALLY := Color(0.22, 0.70, 0.22)
const COLOR_ENEMY := Color(0.86, 0.20, 0.18)
const COLOR_NEUTRAL := Color(0.86, 0.72, 0.20)
const COLOR_MANA := Color(0.25, 0.50, 1.0)
const COLOR_BACK := Color(0.0, 0.0, 0.0, 0.75)
const COLOR_TRAIL := Color(1.0, 0.92, 0.65)
const COLOR_PROTECTED := Color(0.45, 0.85, 1.0)

## Хвост потерянного здоровья: сначала держится, потом сползает.
const TRAIL_DELAY := 0.4
const TRAIL_SPEED := 0.8  # доля полоски в секунду

var _trails := {}  # Unit -> [доля в хвосте, задержка, доля в прошлом кадре]
var _font: Font = null


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_font = UiFonts.numbers()


func _process(delta: float) -> void:
	_update_trails(delta)
	queue_redraw()


func _draw() -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	var player_team := _get_player_team()
	var screen := get_viewport_rect().grow(80.0)

	# Порядок: здания, крипы, герои, свой герой — последним, поверх всех.
	var buckets: Array[Array] = [[], [], [], []]
	for node in get_tree().get_nodes_in_group("units"):
		var unit := node as Unit
		if unit == null or unit.is_dead or not unit.is_visible_in_tree() or unit is Fountain:
			continue
		var anchor := unit.global_position + Vector3(0.0, _get_bar_height(unit), 0.0)
		if camera.is_position_behind(anchor):
			continue
		var point := camera.unproject_position(anchor)
		if not screen.has_point(point):
			continue
		var order := 0
		match unit.kind:
			Unit.Kind.CREEP:
				order = 1
			Unit.Kind.HERO:
				order = 3 if (unit as Hero).is_player else 2
		buckets[order].append([unit, point])

	for bucket in buckets:
		for entry in bucket:
			_draw_unit_bar(entry[0], entry[1], player_team)


# --- Рисование ---------------------------------------------------------------------------

func _draw_unit_bar(unit: Unit, center: Vector2, player_team: Unit.Team) -> void:
	var size := _get_bar_size(unit)
	var rect := Rect2(center - Vector2(size.x * 0.5, size.y), size)
	var color := _get_team_color(unit, player_team)
	var fraction := _get_health_fraction(unit)

	# Фон и рамка (у защищённых зданий — голубая).
	var outer := rect.grow(1.0)
	if unit is Hero:
		outer = outer.merge(Rect2(rect.position.x, rect.end.y, rect.size.x, HERO_MANA_HEIGHT + 1.0).grow(1.0))
	draw_rect(outer, COLOR_BACK)
	if unit.kind == Unit.Kind.BUILDING and unit.is_invulnerable():
		draw_rect(outer.grow(1.0), COLOR_PROTECTED, false, 1.5)

	# Хвост только что потерянного здоровья.
	var trail: float = _trails[unit][0] if _trails.has(unit) else fraction
	if trail > fraction:
		draw_rect(Rect2(rect.position, Vector2(rect.size.x * trail, rect.size.y)), COLOR_TRAIL)
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * fraction, rect.size.y)), color)
	# Блик сверху — чтобы полоска выглядела объёмной.
	draw_rect(Rect2(rect.position, Vector2(rect.size.x * fraction, maxf(1.0, rect.size.y * 0.3))),
			Color(1.0, 1.0, 1.0, 0.18))

	if unit is Hero:
		_draw_hero_extras(unit as Hero, rect, color)


func _draw_hero_extras(hero: Hero, rect: Rect2, color: Color) -> void:
	# Деления каждые 250 здоровья.
	var max_health := hero.get_max_health()
	var tick := HERO_TICK_HEALTH
	while tick < max_health:
		var x := rect.position.x + rect.size.x * tick / max_health
		draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), Color(0.0, 0.0, 0.0, 0.55), 1.0)
		tick += HERO_TICK_HEALTH

	# Мана.
	var max_mana := hero.get_max_mana()
	if max_mana > 0.0:
		var mana_rect := Rect2(rect.position.x, rect.end.y + 1.0, rect.size.x, HERO_MANA_HEIGHT)
		draw_rect(Rect2(mana_rect.position, Vector2(mana_rect.size.x * clampf(hero.mana / max_mana, 0.0, 1.0),
				mana_rect.size.y)), COLOR_MANA)

	# Уровень в квадратике слева.
	var box := Rect2(Vector2(rect.position.x - LEVEL_BOX_SIZE.x - 3.0, rect.position.y - 1.0), LEVEL_BOX_SIZE)
	draw_rect(box, COLOR_BACK)
	draw_rect(box, color.darkened(0.1), false, 1.0)
	var text := str(hero.level)
	var font_size := 11
	var text_size := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
	var baseline := Vector2(box.get_center().x - text_size.x * 0.5,
			box.get_center().y + (_font.get_ascent(font_size) - _font.get_descent(font_size)) * 0.5)
	draw_string(_font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)


# --- Хвосты потерянного здоровья ---------------------------------------------------------

func _update_trails(delta: float) -> void:
	for unit in _trails.keys():
		if not is_instance_valid(unit) or unit.is_dead:
			_trails.erase(unit)
	for node in get_tree().get_nodes_in_group("units"):
		var unit := node as Unit
		if unit == null or unit.is_dead:
			continue
		var fraction := _get_health_fraction(unit)
		if not _trails.has(unit):
			_trails[unit] = [fraction, 0.0, fraction]  # хвост, задержка, здоровье в прошлом кадре
			continue
		var trail: Array = _trails[unit]
		if fraction < trail[2]:
			trail[1] = TRAIL_DELAY  # новый урон — хвост снова замирает
		trail[2] = fraction
		if fraction >= trail[0]:
			trail[0] = fraction  # лечение — хвоста нет
		elif trail[1] > 0.0:
			trail[1] -= delta
		else:
			trail[0] = maxf(fraction, trail[0] - TRAIL_SPEED * delta)


# --- Помощники ---------------------------------------------------------------------------

func _get_health_fraction(unit: Unit) -> float:
	var max_health := unit.get_max_health()
	return clampf(unit.health / max_health, 0.0, 1.0) if max_health > 0.0 else 0.0


func _get_bar_size(unit: Unit) -> Vector2:
	if unit is Hero:
		return HERO_SIZE
	if unit is Core:
		return CORE_SIZE
	if unit.kind == Unit.Kind.BUILDING:
		return TOWER_SIZE
	return CREEP_SIZE


func _get_bar_height(unit: Unit) -> float:
	return bar_height(unit)


## На какой высоте над ногами юнита висят его полоски (над головой).
static func bar_height(unit: Unit) -> float:
	if unit is Hero:
		return HERO_BAR_HEIGHT
	if unit is Core:
		return CORE_BAR_HEIGHT
	if unit.kind == Unit.Kind.BUILDING:
		return TOWER_BAR_HEIGHT
	if unit is Courier:
		return Courier.BAR_HEIGHT
	return CREEP_BAR_HEIGHT


func _get_team_color(unit: Unit, player_team: Unit.Team) -> Color:
	if unit.team == Unit.Team.NEUTRAL:
		return COLOR_NEUTRAL
	if unit.team != player_team:
		return COLOR_ENEMY
	if unit is Hero and (unit as Hero).is_player:
		return COLOR_PLAYER
	return COLOR_ALLY


func _get_player_team() -> Unit.Team:
	if Game.instance != null and Game.instance.player_hero != null:
		return Game.instance.player_hero.team
	return Unit.Team.DAWN
