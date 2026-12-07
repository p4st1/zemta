class_name TeleportScroll
extends Item
## Свиток телепортации: герой несколько секунд готовится, потом переносится к своему
## зданию — башне, трону или фонтану, — ближайшему к выбранной точке.
##
## Как в Dota:
##   • цель — точка на земле или на мини-карте; двойное нажатие — к фонтану;
##   • пока идёт подготовка, герой стоит; любой приказ, оглушение или смерть её прерывают;
##   • свиток тратится и уходит на перезарядку уже при начале подготовки;
##   • свет в точке прибытия видят все — и союзники, и враги.

const CHANNEL_SOUND := preload("res://assets/sounds/items/teleport-channel.wav")
const ARRIVE_SOUND := preload("res://assets/sounds/items/teleport-arrive.wav")
## Насколько дальше края здания встаёт герой.
const LANDING_GAP := 1.2

## Идёт подготовка к переходу.
var is_channeling := false
## Сколько осталось до перехода (с).
var channel_left := 0.0
## Куда целились (по этой точке выбирается здание).
var aim_point := Vector3.ZERO

var _origin_fx: TeleportFx = null
var _target_fx: TeleportFx = null
var _origin_sound: AudioStreamPlayer3D = null
var _target_sound: AudioStreamPlayer3D = null


func _init() -> void:
	super()
	id = &"teleport_scroll"
	display_name = "Свиток телепортации"
	icon_color = Color(0.4, 0.75, 1.0)
	price = 100
	is_consumable = true
	max_charges = 10
	target_type = TargetType.POINT
	cooldowns = [80.0]
	cast_ranges = [INF]
	values = {
		"channel": [3.0],
	}
	description = "Через {channel} сек. переносит к своему зданию — башне, трону или фонтану, " \
		+ "ближайшему к выбранной точке (можно указать на мини-карте). Двойное нажатие — к фонтану. " \
		+ "Подготовку прерывают оглушение и любой приказ."


func get_channel_time() -> float:
	return get_value("channel")


## Доля готовности перехода (0..1), для полоски в интерфейсе.
func get_channel_progress() -> float:
	if not is_channeling:
		return 0.0
	return 1.0 - channel_left / get_channel_time()


# --- Применение --------------------------------------------------------------------------

## Подготовка идёт, пока герой держит этот приказ (Hero._process_cast).
func update_cast(delta: float) -> bool:
	if not is_channeling:
		if not can_cast():
			return false
		_start(_target_point)
		return true
	if not owner.can_act():
		_stop(false)
		return false
	channel_left -= delta
	_update_effects()
	if channel_left > 0.0:
		return true
	_stop(true)
	return false


## Любой другой приказ, оглушение (герой при нём не обрабатывает приказы) — прерывают.
func _on_tick(_delta: float) -> void:
	if is_channeling and (owner.order != Actor.Order.CAST or owner.current_cast != self or not owner.can_act()):
		_stop(false)


func _start(point: Vector3) -> void:
	aim_point = point
	is_channeling = true
	channel_left = get_channel_time()
	cooldown_left = get_cooldown()
	# Тратим заряд сразу (как в Dota), а убираем пустой свиток — когда подготовка закончится.
	charges -= 1
	if not owner.died.is_connected(_on_owner_died):
		owner.died.connect(_on_owner_died)
	var color := team_color(owner.team)
	var parent := owner.get_parent()
	_origin_fx = TeleportFx.spawn(parent, owner.global_position, color)
	_target_fx = TeleportFx.spawn(parent, landing_point(owner, point), color)
	_origin_sound = SoundFx.play(owner, CHANNEL_SOUND, -4.0)
	_target_sound = SoundFx.play_at(owner, _target_fx.global_position, CHANNEL_SOUND, -8.0)
	cast.emit(self)


func _update_effects() -> void:
	var progress := get_channel_progress()
	if is_instance_valid(_origin_fx):
		_origin_fx.global_position = Vector3(owner.global_position.x, 0.0, owner.global_position.z)
		_origin_fx.set_progress(progress)
	if is_instance_valid(_target_fx):
		_target_fx.set_progress(progress)


## Конец подготовки: arrived — перенестись, иначе — прервали.
func _stop(arrived: bool) -> void:
	if not is_channeling:
		return
	is_channeling = false
	if owner.died.is_connected(_on_owner_died):
		owner.died.disconnect(_on_owner_died)
	for sound in [_origin_sound, _target_sound]:
		if is_instance_valid(sound):
			SoundFx.fade_out(sound, 0.15 if arrived else 0.3)
	_origin_sound = null
	_target_sound = null
	if arrived:
		# Пока шла подготовка, башня могла пасть — встаём у ближайшего живого здания.
		var landing := landing_point(owner, aim_point)
		var from := owner.global_position
		owner.global_position = landing
		owner.rotation.y = _facing_away_from_base(owner.team, landing)
		if is_instance_valid(_origin_fx):
			_origin_fx.global_position = Vector3(from.x, 0.0, from.z)
			_origin_fx.burst()
		if is_instance_valid(_target_fx):
			_target_fx.global_position = Vector3(landing.x, 0.0, landing.z)
			_target_fx.burst()
		SoundFx.play_at(owner, landing, ARRIVE_SOUND, -2.0)
	else:
		for fx in [_origin_fx, _target_fx]:
			if is_instance_valid(fx):
				fx.cancel()
	_origin_fx = null
	_target_fx = null
	if charges <= 0 and owner != null:
		owner.remove_item(self)


func _on_owner_died(_unit: Unit, _killer: Unit) -> void:
	_stop(false)


# --- Куда переносит -----------------------------------------------------------------------

## Здание своей команды, ближайшее к point: {position, radius}. Фонтан есть всегда.
static func pick_anchor(team: Unit.Team, point: Vector3, tree: SceneTree) -> Dictionary:
	var fountain := MapLayout.get_fountain_position(team)
	var best := {position = fountain, radius = MapBuilder.FOUNTAIN_FOOTPRINT}
	var best_distance := _flat_distance(fountain, point)
	for group in ["towers", "cores"]:
		for node in tree.get_nodes_in_group(group):
			var building := node as Unit
			if building == null or building.is_dead or building.team != team:
				continue
			var distance := _flat_distance(building.global_position, point)
			if distance < best_distance:
				best_distance = distance
				best = {position = building.global_position, radius = building.collision_radius}
	return best


## Где встанет hero, телепортируясь к зданию у point: у края здания со стороны точки
## (если ткнули в само здание — со стороны центра карты), на свободном месте.
static func landing_point(hero: Hero, point: Vector3) -> Vector3:
	var anchor := pick_anchor(hero.team, point, hero.get_tree())
	var center: Vector3 = anchor.position
	center.y = 0.0
	var radius: float = anchor.radius
	var side := Vector3(point.x - center.x, 0.0, point.z - center.z)
	if side.length() < radius + 0.5:
		side = -Vector3(center.x, 0.0, center.z)
	side = side.normalized() if side.length() > 0.001 else Vector3.FORWARD
	var map := hero.get_world_3d().navigation_map
	var distance := radius + hero.collision_radius + LANDING_GAP
	# Ищем свободное место по кругу вокруг здания, начиная со стороны точки.
	for ring in 3:
		for step in 9:
			var turn := 0.0 if step == 0 else (0.35 * ceilf(step / 2.0) * (1.0 if step % 2 == 1 else -1.0))
			var candidate := center + side.rotated(Vector3.UP, turn) * (distance + ring * 1.0)
			var on_mesh := NavigationServer3D.map_get_closest_point(map, candidate)
			on_mesh.y = 0.0
			if on_mesh.distance_to(candidate) > 0.2:
				continue
			if _is_free(hero, on_mesh):
				return on_mesh
	var fallback := NavigationServer3D.map_get_closest_point(map, center + side * distance)
	fallback.y = 0.0
	return fallback


static func _is_free(hero: Hero, point: Vector3) -> bool:
	for other in UnitCollision.nearby(hero, point, hero.collision_radius + Actor.MAX_COLLISION_RADIUS):
		if _flat_distance(other.global_position, point) < hero.collision_radius + other.collision_radius:
			return false
	return true


## Прибыв, герой смотрит от своей базы — в сторону линии.
static func _facing_away_from_base(team: Unit.Team, at: Vector3) -> float:
	var away := at - MapLayout.get_fountain_position(team)
	away.y = 0.0
	if away.length() < 0.01:
		return 0.0
	return atan2(-away.x, -away.z)


static func team_color(team: Unit.Team) -> Color:
	return Color(1.0, 0.78, 0.35) if team == Unit.Team.DAWN else Color(0.72, 0.45, 1.0)


static func _flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


# --- Значок -------------------------------------------------------------------------------

## Свёрнутый пергамент с синей печатью-вихрем.
func draw_icon(canvas: CanvasItem, rect: Rect2) -> void:
	canvas.draw_rect(rect, Color(0.10, 0.14, 0.24))
	var c := rect.get_center()
	var s := rect.size.x / 44.0
	var paper := Color(0.93, 0.86, 0.68)
	var shade := Color(0.72, 0.62, 0.44)
	# Лист наискосок и два свёрнутых края.
	var sheet := PackedVector2Array([c + Vector2(-13, -6) * s, c + Vector2(6, -15) * s,
		c + Vector2(13, 6) * s, c + Vector2(-6, 15) * s])
	canvas.draw_colored_polygon(sheet, paper)
	canvas.draw_line(c + Vector2(-13, -6) * s, c + Vector2(6, -15) * s, shade, 5.0 * s)
	canvas.draw_line(c + Vector2(-6, 15) * s, c + Vector2(13, 6) * s, shade, 5.0 * s)
	canvas.draw_circle(c + Vector2(-13, -6) * s, 2.6 * s, paper)
	canvas.draw_circle(c + Vector2(13, 6) * s, 2.6 * s, paper)
	# Печать-вихрь.
	canvas.draw_circle(c, 6.5 * s, Color(0.25, 0.55, 0.95))
	var points := PackedVector2Array()
	for k in 18:
		var t := k / 17.0
		var angle := t * TAU * 1.4
		points.append(c + Vector2(cos(angle), sin(angle)) * (1.0 + 4.5 * t) * s)
	canvas.draw_polyline(points, Color(0.85, 0.95, 1.0), 1.4 * s)
