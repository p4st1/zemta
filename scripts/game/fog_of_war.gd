class_name FogOfWar
extends Node3D
## Туман войны для команды игрока.
##
## Карта делится на клетки 1×1 м. Каждый живой юнит команды «светит» на свою дальность
## обзора (vision_radius): из его клетки расходятся лучи, деревья их обрывают (за деревом
## не видно, само дерево видно), а с нижнего яруса не видно верхний (из реки — берег,
## снизу — плато базы; сверху вниз видно). Раз в UPDATE_INTERVAL сетка пересчитывается:
##
##   • враги (кроме зданий — их расположение известно) вне обзора прячутся
##     (Unit.set_hidden_by(&"fog")): их не видно, у них нет полосок, по ним нельзя кликнуть,
##     их нет на мини-карте;
##   • сетка уходит в текстуру RGBA8 (чёрный, альфа — плотность тумана). Её каждый кадр
##     сглаживает fog_of_war_smooth.gdshader в texture_smooth: край размыт на ~4 м, область
##     открывается за OPEN_TIME и затягивается за CLOSE_TIME. texture_smooth рисуют затемнение
##     мира (шейдер fog_of_war.gdshader на весь экран) и мини-карта. Мягкость только для глаз:
##     кто кого видит (is_point_visible, прятанье врагов) решает сама сетка, без задержек.
##
## Боты пока видят всё — туман только для игрока.

const CELL := 1.0
## Запас клеток вокруг карты: лучи не выходят за сетку, проверки границ не нужны.
const PAD := 24
const MAP_CELLS := int(MapLayout.MAP_HALF * 2.0)
const SIZE := MAP_CELLS + PAD * 2
const ORIGIN := -MapLayout.MAP_HALF - PAD
const UPDATE_INTERVAL := 0.1
## Альфа клетки в тумане (0 — видно). Мини-карта рисует текстуру как есть.
const FOG_ALPHA := 150
## Клетки, чей центр ближе этого к дереву, закрывают обзор.
const TREE_BLOCK_RADIUS := 0.85
## Деревья у самого юнита не мешают (он стоит рядом с лесом, а не за ним).
const BLOCK_FREE_DISTANCE := 1.5
const SHADER := preload("res://shaders/fog_of_war.gdshader")
const SMOOTH_SHADER := preload("res://shaders/fog_of_war_smooth.gdshader")
## За сколько секунд туман над открывшейся областью рассеивается и над закрывшейся — затягивается.
const OPEN_TIME := 0.2
const CLOSE_TIME := 0.6

## Видно всё (команда -fog для тестов): тумана нет, враги не прячутся.
var reveal_all := false

var team: Unit.Team = Unit.Team.DAWN
## Текстуры тумана: прошлый и текущий расчёт (смешиваются за UPDATE_INTERVAL).
var texture_now: ImageTexture = null
var texture_prev: ImageTexture = null
## Сглаженный туман (альфа 0..1: 0 — видно, 1 — туман) — то, что видит игрок.
var texture_smooth: Texture2D = null

var _units_root: Node = null
var _block := PackedByteArray()
## Ярус клетки (MapLayout.Level): лучи не поднимаются выше яруса смотрящего.
var _level := PackedByteArray()
var _vis := PackedByteArray()
var _fogged := PackedByteArray()
## Лучи по радиусу (в целых метрах): [Array[PackedInt32Array] смещений, PackedInt32Array
## «с какого шага дерево обрывает луч»].
var _templates := {}
## Здания не двигаются: их видимые клетки считаются один раз. id юнита -> PackedInt32Array.
var _static_cells := {}
var _recorded := PackedInt32Array()
var _timer := 0.0
var _material: ShaderMaterial = null
## Два буфера сглаживания по очереди: каждый кадр один дорисовывается из другого.
var _buffers: Array[SubViewport] = []
var _smooth_materials: Array[ShaderMaterial] = []
var _front := 0
## Первые кадры туман встаёт сразу, без плавного затягивания всей карты.
var _snap_frames := 2
## Сколько миллисекунд занял последний пересчёт (для отладки).
var last_update_msec := 0.0


## Ночью герои видят ближе (здания, крипы и вызванные — как днём).
const HERO_NIGHT_VISION := 11.0


## Дальность обзора юнита в метрах (как в Dota: 1 м = 100 единиц).
static func vision_radius(unit: Unit) -> float:
	if unit is Fountain:
		return 16.0
	if unit is Core:
		return 12.0
	match unit.kind:
		Unit.Kind.HERO:
			return HERO_NIGHT_VISION if DayNight.is_night_now() else 18.0
		Unit.Kind.BUILDING:
			return 18.0
		Unit.Kind.COURIER:
			return 6.0
		Unit.Kind.WARD:
			return 6.0
	return 8.0


func setup(p_team: Unit.Team, tree_positions: Array[Vector3], units_root: Node) -> void:
	team = p_team
	_units_root = units_root
	_build_blockers(tree_positions)
	_build_levels()
	# RGBA8, а не LA8: мини-карта (CanvasItem) у LA8 альфу не видит.
	_fogged.resize(SIZE * SIZE * 4)
	_fogged.fill(0)
	for i in SIZE * SIZE:
		_fogged[i * 4 + 3] = FOG_ALPHA
	_vis = _fogged.duplicate()
	var image := Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, _vis)
	texture_now = ImageTexture.create_from_image(image)
	texture_prev = ImageTexture.create_from_image(image)
	_build_smoothing()
	_build_overlay()
	# Новые юниты (крипы новой волны) — сразу под туман, не дожидаясь пересчёта.
	units_root.child_entered_tree.connect(func(node: Node) -> void:
		if node is Unit:
			_apply_to_unit.call_deferred(node))
	_recompute()


func _process(delta: float) -> void:
	_timer -= delta
	if _timer <= 0.0:
		_timer = UPDATE_INTERVAL
		_recompute()
	var blend := 1.0 - clampf(_timer / UPDATE_INTERVAL, 0.0, 1.0)
	_smooth(blend, delta)


## Дорисовать следующий кадр сглаженного тумана: буфер _front читает прошлый кадр из другого.
func _smooth(blend: float, delta: float) -> void:
	_front = 1 - _front
	var material := _smooth_materials[_front]
	material.set_shader_parameter("blend", blend)
	var snap := _snap_frames > 0
	_snap_frames -= 1
	material.set_shader_parameter("open_step", 1.0 if snap else delta / OPEN_TIME)
	material.set_shader_parameter("close_step", 1.0 if snap else delta / CLOSE_TIME)
	_buffers[_front].render_target_update_mode = SubViewport.UPDATE_ONCE
	texture_smooth = _buffers[_front].get_texture()
	_material.set_shader_parameter("fog_smooth", texture_smooth)


## Видна ли команде точка мира.
func is_point_visible(point: Vector3) -> bool:
	return _vis[_cell_of(point) * 4 + 3] == 0


## Виден ли юнит игроку (свои и здания видны всегда).
func is_unit_visible(unit: Unit) -> bool:
	return not unit.is_hidden_by(&"fog")


# --- Расчёт -------------------------------------------------------------------------------

func _recompute() -> void:
	var started := Time.get_ticks_usec()
	_vis = _fogged.duplicate()
	if reveal_all:
		_vis.fill(0)
	for node in get_tree().get_nodes_in_group("units") if not reveal_all else []:
		var unit := node as Unit
		if unit == null or unit.is_dead or unit.team != team or not unit.is_inside_tree():
			continue
		var radius := vision_radius(unit)
		if unit.kind == Unit.Kind.BUILDING:
			_reveal_static(unit, radius)
		else:
			var cell := _cell_of(unit.global_position)
			_trace(cell, radius, _level[cell])
	var previous := texture_now
	texture_now = texture_prev
	texture_prev = previous
	texture_now.update(Image.create_from_data(SIZE, SIZE, false, Image.FORMAT_RGBA8, _vis))
	for material in _smooth_materials:
		material.set_shader_parameter("fog_now", texture_now)
		material.set_shader_parameter("fog_prev", texture_prev)
	for node in get_tree().get_nodes_in_group("units"):
		_apply_to_unit(node)
	last_update_msec = (Time.get_ticks_usec() - started) / 1000.0


func _apply_to_unit(node: Node) -> void:
	var unit := node as Unit
	if unit == null or not is_instance_valid(unit) or not unit.is_inside_tree():
		return
	var hidden := false
	if unit.team != team and unit.kind != Unit.Kind.BUILDING and not unit.is_dead:
		hidden = not is_point_visible(unit.global_position)
	if hidden != unit.is_hidden_by(&"fog"):
		unit.set_hidden_by(&"fog", hidden)


## Лучи из клетки base на radius метров с яруса level; record — ещё и запомнить открытые
## клетки в _recorded (через Variant-параметр Packed-массив копируется, поэтому копим в поле).
func _trace(base: int, radius: float, level: int, record := false) -> void:
	var template: Array = _template(roundi(radius))
	var rays: Array = template[0]
	var starts: PackedInt32Array = template[1]
	var vis := _vis
	var block := _block
	var levels := _level
	for r in rays.size():
		var ray: PackedInt32Array = rays[r]
		var from := starts[r]
		for k in ray.size():
			var i := base + ray[k]
			if levels[i] > level:
				break
			vis[i * 4 + 3] = 0
			if record:
				_recorded.append(i)
			if k >= from and block[i] == 1:
				break
	_vis = vis


func _reveal_static(unit: Unit, radius: float) -> void:
	var key := unit.get_instance_id()
	if not _static_cells.has(key):
		_recorded = PackedInt32Array()
		var cell := _cell_of(unit.global_position)
		_trace(cell, radius, _level[cell], true)
		_static_cells[key] = _recorded
		_recorded = PackedInt32Array()
		return
	var vis := _vis
	for i in _static_cells[key]:
		vis[i * 4 + 3] = 0
	_vis = vis


## Лучи для радиуса: столько, чтобы на краю между соседними было меньше клетки.
## Каждый луч — смещения клеток от клетки юнита (по порядку, без повторов).
func _template(radius: int) -> Array:
	if _templates.has(radius):
		return _templates[radius]
	var rays: Array = []
	var starts := PackedInt32Array()
	var count := maxi(24, int(TAU * radius * 1.3))
	for r in count:
		var angle := TAU * r / count
		var direction := Vector2(cos(angle), sin(angle))
		var ray := PackedInt32Array()
		var start := -1
		var last := -2147483648
		var t := 0.0
		while t <= radius:
			var p := Vector2(0.5, 0.5) + direction * t
			var offset := int(floor(p.y)) * SIZE + int(floor(p.x))
			if offset != last:
				ray.append(offset)
				last = offset
				if start < 0 and t >= BLOCK_FREE_DISTANCE:
					start = ray.size() - 1
			t += 0.35
		starts.append(start if start >= 0 else ray.size())
		rays.append(ray)
	_templates[radius] = [rays, starts]
	return _templates[radius]


func _build_blockers(tree_positions: Array[Vector3]) -> void:
	_block.resize(SIZE * SIZE)
	_block.fill(0)
	var reach := ceili(TREE_BLOCK_RADIUS)
	for p in tree_positions:
		var cx := int(floor(p.x - ORIGIN))
		var cz := int(floor(p.z - ORIGIN))
		for dz in range(-reach, reach + 1):
			for dx in range(-reach, reach + 1):
				var x := cx + dx
				var z := cz + dz
				if x < 0 or z < 0 or x >= SIZE or z >= SIZE:
					continue
				var center := Vector2(ORIGIN + x + 0.5, ORIGIN + z + 0.5)
				if center.distance_to(Vector2(p.x, p.z)) <= TREE_BLOCK_RADIUS:
					_block[z * SIZE + x] = 1


func _build_levels() -> void:
	_level.resize(SIZE * SIZE)
	for z in SIZE:
		for x in SIZE:
			var center := Vector3(ORIGIN + x + 0.5, 0.0, ORIGIN + z + 0.5)
			_level[z * SIZE + x] = Terrain.level_at(center)


static func _cell_of(point: Vector3) -> int:
	var x := clampi(int(floor(point.x - ORIGIN)), 0, SIZE - 1)
	var z := clampi(int(floor(point.z - ORIGIN)), 0, SIZE - 1)
	return z * SIZE + x


# --- Затемнение мира ----------------------------------------------------------------------

## Два буфера SIZE×SIZE (клетка — пиксель) для сглаживания тумана во времени и по краю.
## Float (use_hdr_2d): медленное закрытие на высокой частоте кадров — шаги меньше 1/255.
func _build_smoothing() -> void:
	for i in 2:
		var material := ShaderMaterial.new()
		material.shader = SMOOTH_SHADER
		material.set_shader_parameter("fog_now", texture_now)
		material.set_shader_parameter("fog_prev", texture_prev)
		material.set_shader_parameter("fog_alpha", FOG_ALPHA / 255.0)
		var buffer := SubViewport.new()
		buffer.name = "FogBuffer%d" % i
		buffer.size = Vector2i(SIZE, SIZE)
		buffer.disable_3d = true
		buffer.transparent_bg = true
		buffer.use_hdr_2d = true
		buffer.render_target_update_mode = SubViewport.UPDATE_DISABLED
		var rect := ColorRect.new()
		rect.size = Vector2(SIZE, SIZE)
		rect.material = material
		buffer.add_child(rect)
		add_child(buffer)
		_buffers.append(buffer)
		_smooth_materials.append(material)
	for i in 2:
		_smooth_materials[i].set_shader_parameter("history", _buffers[1 - i].get_texture())
	texture_smooth = _buffers[0].get_texture()


## Прямоугольник на весь экран: шейдер по глубине восстанавливает точку мира под пикселем
## и затемняет её по текстуре тумана.
func _build_overlay() -> void:
	var quad := QuadMesh.new()
	quad.size = Vector2(2.0, 2.0)
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.render_priority = Material.RENDER_PRIORITY_MAX
	_material.set_shader_parameter("fog_smooth", texture_smooth)
	_material.set_shader_parameter("fog_origin", Vector2(ORIGIN, ORIGIN))
	_material.set_shader_parameter("fog_size", float(SIZE) * CELL)
	var overlay := MeshInstance3D.new()
	overlay.name = "FogOverlay"
	overlay.mesh = quad
	overlay.material_override = _material
	overlay.extra_cull_margin = 16384.0
	overlay.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(overlay)


## Область карты в текстурах тумана (без запаса по краям) — для мини-карты.
func get_map_region() -> Rect2:
	return Rect2(PAD, PAD, MAP_CELLS, MAP_CELLS)
