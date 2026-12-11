class_name Minimap
extends Control
## Миникарта в левом нижнем углу.
##
## Фон (трава, лес, линии, река, базы) рисуется один раз в картинку при старте —
## в фоновом потоке (это ~0,4 с), пока он не готов, под значками просто трава.
## Поверх каждый кадр: здания, крипы, герои (свои — зелёные, враги — красные,
## свой герой — с белой обводкой) и рамка того, что сейчас видит камера.
##
##   ЛКМ (можно тянуть) — перенести камеру
##   ПКМ                — отправить героя в точку
##   A + ЛКМ            — атака с ходу в точку на миникарте
##   способность «в точку» + ЛКМ — применить в точку на миникарте

const MAP_SIZE := 240.0
const MARGIN := 8.0
const FRAME := 3.0
## Разрешение фоновой картинки (пикселей на сторону).
const IMAGE_RESOLUTION := 200

const COLOR_GRASS := Color(0.24, 0.38, 0.17)
const COLOR_FOREST := Color(0.11, 0.22, 0.10)
const COLOR_LANE := Color(0.55, 0.45, 0.30)
const COLOR_JUNGLE_PATH := Color(0.32, 0.40, 0.21)
const COLOR_WATER := Color(0.20, 0.42, 0.62)
const COLOR_DAWN_BASE := Color(0.55, 0.50, 0.40)
const COLOR_DUSK_BASE := Color(0.33, 0.28, 0.36)

const COLOR_ALLY := Color(0.30, 0.90, 0.30)
const COLOR_ENEMY := Color(0.95, 0.28, 0.22)
## Рамка — в цвет золотистой каймы панелей HUD (HeroHud.COLOR_TRIM, чуть темнее).
const COLOR_FRAME := Color(0.50, 0.41, 0.25)
const PING_TIME := 0.6

var hero: Hero = null
var controller: PlayerController = null
var camera_rig: CameraRig = null

var _texture: ImageTexture = null
var _background_task := -1
var _background: Image = null
var _dragging := false
var _ping_point := Vector2.ZERO
var _ping_time := 0.0
var _ping_color := Color.WHITE
## Туман войны (null — выключен): затемняет невидимое, враги в тумане не рисуются сами
## (они спрятаны, unit.visible == false).
var fog: FogOfWar = null


func setup(p_map: MapBuilder, p_camera_rig: CameraRig) -> void:
	camera_rig = p_camera_rig
	# Деревья копируем здесь: поток не трогает узлы сцены.
	var trees: Array[Vector3] = []
	if p_map != null:
		trees.assign(p_map.tree_positions)
	_background_task = WorkerThreadPool.add_task(func() -> void:
		_background = _render_background(trees))


func set_fog(p_fog: FogOfWar) -> void:
	fog = p_fog


func set_player(p_hero: Hero, p_controller: PlayerController) -> void:
	hero = p_hero
	controller = p_controller


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_STOP
	size = Vector2(MAP_SIZE, MAP_SIZE)


func _process(delta: float) -> void:
	if _background_task >= 0 and WorkerThreadPool.is_task_completed(_background_task):
		_finish_background()
	position = Vector2(MARGIN + FRAME, get_viewport_rect().size.y - MAP_SIZE - MARGIN - FRAME)
	_ping_time = maxf(0.0, _ping_time - delta)
	queue_redraw()


# --- Координаты ---------------------------------------------------------------------------

## Мир (x, z) → точка на миникарте. Север (−z) — вверху, как на экране.
func world_to_map(p: Vector3) -> Vector2:
	var half := MapLayout.MAP_HALF
	return Vector2((p.x + half) / (half * 2.0), (p.z + half) / (half * 2.0)) * MAP_SIZE


func map_to_world(point: Vector2) -> Vector3:
	var half := MapLayout.MAP_HALF
	var t := (point / MAP_SIZE).clamp(Vector2.ZERO, Vector2.ONE)
	return Vector3(t.x * half * 2.0 - half, 0.0, t.y * half * 2.0 - half)


# --- Ввод ---------------------------------------------------------------------------------

func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		var point := map_to_world(event.position)
		if event.button_index == MOUSE_BUTTON_LEFT:
			if event.pressed:
				if not _try_targeted_order(point):
					_dragging = true
					_move_camera(point)
			else:
				_dragging = false
			accept_event()
		elif event.button_index == MOUSE_BUTTON_RIGHT and event.pressed:
			if controller != null and controller.targeting != PlayerController.Targeting.NONE:
				controller.cancel_targeting()
			elif hero != null and not hero.is_dead:
				hero.order_move(point)
				_ping(point, COLOR_ALLY)
			accept_event()
	elif event is InputEventMouseMotion and _dragging:
		_move_camera(map_to_world(event.position))
		accept_event()


## ЛКМ в режиме выбора цели: атака с ходу или способность в точку. true — приказ отдан.
func _try_targeted_order(point: Vector3) -> bool:
	if controller == null or hero == null:
		return false
	match controller.targeting:
		PlayerController.Targeting.ATTACK:
			hero.order_attack_move(point)
			_ping(point, COLOR_ENEMY)
			controller.cancel_targeting()
			return true
		PlayerController.Targeting.ABILITY:
			var ability := hero.get_ability(controller.targeting_ability)
			if ability != null and ability.target_type == Ability.TargetType.POINT:
				hero.order_cast(controller.targeting_ability, null, point)
				_ping(point, Color(1.0, 0.6, 0.2))
				controller.cancel_targeting()
				return true
		PlayerController.Targeting.ITEM:
			controller.use_item_at(controller.targeting_item, point)
			_ping(point, Color(0.4, 0.75, 1.0))
			return true
	return false


func _move_camera(point: Vector3) -> void:
	if camera_rig != null:
		camera_rig.focus_on(point)


func _ping(point: Vector3, color: Color) -> void:
	_ping_point = world_to_map(point)
	_ping_time = PING_TIME
	_ping_color = color


# --- Рисование ----------------------------------------------------------------------------

func _draw() -> void:
	var rect := Rect2(Vector2.ZERO, size)
	draw_rect(rect.grow(FRAME), COLOR_FRAME)
	if _texture != null:
		draw_texture_rect(_texture, rect, false)
	else:
		draw_rect(rect, COLOR_GRASS)
	if fog != null:
		# Сглаженный туман: чёрный с альфой там, где не видно (сетка с запасом — берём карту).
		draw_texture_rect_region(fog.texture_smooth, rect, fog.get_map_region(),
				Color(1.0, 1.0, 1.0, FogOfWar.FOG_ALPHA / 255.0))

	var player_team := hero.team if hero != null else Unit.Team.DAWN
	var heroes: Array[Hero] = []
	for node in get_tree().get_nodes_in_group("units"):
		var unit := node as Unit
		if unit == null or unit.is_dead or unit is Fountain or not unit.visible:
			continue
		if unit is Hero:
			heroes.append(unit)
			continue
		var color := COLOR_ALLY if unit.team == player_team else COLOR_ENEMY
		var p := world_to_map(unit.global_position)
		if unit is Core:
			_draw_square(p, 11.0, color)
		elif unit.kind == Unit.Kind.BUILDING:
			_draw_square(p, 7.0, color)
		elif unit is Courier:
			_draw_courier(p, color)
		else:
			draw_rect(Rect2(p - Vector2(1.5, 1.5), Vector2(3.0, 3.0)), color)

	# Герои — поверх всего, свой — последним.
	heroes.sort_custom(func(a: Hero, b: Hero) -> bool: return not a.is_player and b.is_player)
	for other in heroes:
		var p := world_to_map(other.global_position)
		var color := COLOR_ALLY if other.team == player_team else COLOR_ENEMY
		draw_circle(p, 6.5, Color.WHITE if other.is_player else Color(0, 0, 0, 0.85))
		draw_circle(p, 5.0, color)

	_draw_camera_view()

	if _ping_time > 0.0:
		var t := _ping_time / PING_TIME
		draw_arc(_ping_point, 4.0 + 10.0 * (1.0 - t), 0.0, TAU, 24, Color(_ping_color, t), 2.0)


func _draw_square(center: Vector2, side: float, color: Color) -> void:
	var rect := Rect2(center - Vector2(side, side) * 0.5, Vector2(side, side))
	draw_rect(rect.grow(1.0), Color(0, 0, 0, 0.85))
	draw_rect(rect, color)


## Трапеция — углы экрана, спроецированные на землю.
## Курьер — ромбик с тёмной обводкой (заметнее крипа, мельче героя).
func _draw_courier(p: Vector2, color: Color) -> void:
	var outline := PackedVector2Array([p + Vector2(0, -5), p + Vector2(5, 0), p + Vector2(0, 5), p + Vector2(-5, 0)])
	var inner := PackedVector2Array([p + Vector2(0, -3.5), p + Vector2(3.5, 0), p + Vector2(0, 3.5), p + Vector2(-3.5, 0)])
	draw_colored_polygon(outline, Color(0, 0, 0, 0.85))
	draw_colored_polygon(inner, color.lightened(0.25))


func _draw_camera_view() -> void:
	if camera_rig == null:
		return
	var screen := get_viewport_rect().size
	var corners := [Vector2.ZERO, Vector2(screen.x, 0.0), screen, Vector2(0.0, screen.y)]
	var points := PackedVector2Array()
	for corner in corners:
		var ground: Variant = camera_rig.screen_to_ground(corner)
		if ground == null:
			return
		points.append(world_to_map(ground).clamp(Vector2.ZERO, size))
	points.append(points[0])
	draw_polyline(points, Color(1, 1, 1, 0.9), 1.5)


# --- Фон ----------------------------------------------------------------------------------

func _finish_background() -> void:
	WorkerThreadPool.wait_for_task_completion(_background_task)
	_background_task = -1
	_texture = ImageTexture.create_from_image(_background)
	_background = null
	queue_redraw()


func _exit_tree() -> void:
	# Поток не должен пережить миникарту.
	if _background_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_background_task)
		_background_task = -1


func _render_background(trees: Array[Vector3]) -> Image:
	var n := IMAGE_RESOLUTION
	var image := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var half := MapLayout.MAP_HALF
	var cell := half * 2.0 / n
	var jungle_paths := MapLayout.get_jungle_paths()
	for y in n:
		for x in n:
			var p := Vector3(-half + (x + 0.5) * cell, 0.0, -half + (y + 0.5) * cell)
			image.set_pixel(x, y, _terrain_color(p, jungle_paths))

	# Деревья — тёмные пятна поверх травы.
	for tree in trees:
		var px := int((tree.x + half) / cell)
		var py := int((tree.z + half) / cell)
		for dy in range(-1, 2):
			for dx in range(-1, 2):
				var qx := px + dx
				var qy := py + dy
				if qx < 0 or qy < 0 or qx >= n or qy >= n:
					continue
				var weight := 0.75 if dx == 0 and dy == 0 else 0.35
				image.set_pixel(qx, qy, image.get_pixel(qx, qy).lerp(COLOR_FOREST, weight))
	return image


func _terrain_color(p: Vector3, jungle_paths: Array) -> Color:
	if MapLayout.is_border(p):
		return COLOR_FOREST
	if MapLayout.is_in_river(p):
		return COLOR_WATER
	if MapLayout.distance_to_lanes(p) <= MapLayout.LANE_WIDTH * 0.5:
		return COLOR_LANE
	if MapLayout.is_in_base(p):
		return COLOR_DAWN_BASE if p.z > p.x else COLOR_DUSK_BASE
	for path in jungle_paths:
		if MapLayout.distance_to_polyline(p, path) <= MapLayout.JUNGLE_PATH_WIDTH * 0.5:
			return COLOR_JUNGLE_PATH
	return COLOR_GRASS
