class_name CameraRig
extends Node3D
## Камера в стиле классических MOBA: смотрит на карту сверху под углом.
##
## Управление:
##   мышь у края экрана / стрелки — двигать камеру (вкл/выкл и скорость — Settings)
##   зажатое колёсико (средняя кнопка) — тянуть карту
##   колёсико — приблизить / отдалить
##   пробел — центрировать на герое (follow_target), удерживать — следовать за ним
##
## Сам узел стоит в точке на земле, на которую смотрит камера (фокус).
## Над фокусом — «уши» (AudioListener3D): звуки мира слышны относительно центра экрана.

const MIN_HEIGHT := 18.0
const MAX_HEIGHT := 46.0
const DEFAULT_HEIGHT := 30.0
const ZOOM_STEP := 3.0
const ZOOM_SMOOTHING := 10.0
## Наклон камеры: ближе — чуть положе, дальше — чуть круче.
const PITCH_NEAR_DEG := -52.0
const PITCH_FAR_DEG := -60.0
## Ширина полосы у края экрана (пикселей), где мышь двигает камеру.
const EDGE_MARGIN := 12
## Скорость прокрутки: доля высоты камеры в секунду.
const PAN_SPEED_FACTOR := 1.4
## Насколько фокус может подойти к краю карты.
const BOUNDS_PADDING := 6.0
## Высота «ушей» над фокусом: звук юнита в центре экрана не оглушает.
const LISTENER_HEIGHT := 8.0

@export var edge_pan_enabled := true
## За кем следить по пробелу (обычно — герой игрока).
var follow_target: Node3D = null

var camera: Camera3D
var listener: AudioListener3D
var _height := DEFAULT_HEIGHT
var _target_height := DEFAULT_HEIGHT
var _dragging := false


func _ready() -> void:
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.fov = 50.0
	camera.near = 0.5
	camera.far = 400.0
	add_child(camera)
	camera.make_current()
	# Смотрят «уши» вдоль карты, как камера (вперёд — вверх по экрану), чтобы лево и право совпадали.
	listener = AudioListener3D.new()
	listener.name = "Listener"
	listener.position = Vector3(0.0, LISTENER_HEIGHT, 0.0)
	add_child(listener)
	listener.make_current()
	_update_camera_transform()


func _process(delta: float) -> void:
	var pan := _keyboard_pan() + _edge_pan()
	if pan != Vector2.ZERO:
		var speed := _height * PAN_SPEED_FACTOR * Settings.camera_speed
		move_focus(Vector3(pan.x, 0.0, pan.y).normalized() * speed * delta)

	if Input.is_physical_key_pressed(Settings.key(&"camera")) and not GameChat.typing:
		center_on_target()

	_height = lerpf(_height, _target_height, 1.0 - exp(-ZOOM_SMOOTHING * delta))
	_update_camera_transform()


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseButton:
		match event.button_index:
			MOUSE_BUTTON_WHEEL_UP:
				if event.pressed:
					zoom_by(-ZOOM_STEP)
			MOUSE_BUTTON_WHEEL_DOWN:
				if event.pressed:
					zoom_by(ZOOM_STEP)
			MOUSE_BUTTON_MIDDLE:
				_dragging = event.pressed
	elif event is InputEventMouseMotion and _dragging:
		_drag(event.relative)


# --- Публичное ----------------------------------------------------------------

## Мгновенно перенести фокус в точку.
func focus_on(point: Vector3) -> void:
	position = _clamp_to_map(Vector3(point.x, 0.0, point.z))


func move_focus(offset: Vector3) -> void:
	focus_on(position + offset)


func center_on_target() -> void:
	if follow_target != null and is_instance_valid(follow_target):
		focus_on(follow_target.global_position)


func zoom_by(amount: float) -> void:
	_target_height = clampf(_target_height + amount, MIN_HEIGHT, MAX_HEIGHT)


func set_height(height: float, instant := true) -> void:
	_target_height = clampf(height, MIN_HEIGHT, MAX_HEIGHT)
	if instant:
		_height = _target_height
		_update_camera_transform()


## Точка на земле (с рельефом) под экранной точкой, или null, если луч не попал в землю.
func screen_to_ground(screen_position: Vector2) -> Variant:
	var origin := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	if Terrain.is_ready():
		return Terrain.intersect_ray(origin, direction)
	return Plane(Vector3.UP, 0.0).intersects_ray(origin, direction)


# --- Внутреннее -------------------------------------------------------------------

func _update_camera_transform() -> void:
	var t := inverse_lerp(MIN_HEIGHT, MAX_HEIGHT, _height)
	var pitch := deg_to_rad(lerpf(PITCH_NEAR_DEG, PITCH_FAR_DEG, t))
	# Камера отодвинута назад (+Z) так, чтобы центр экрана смотрел ровно в фокус.
	var back := _height / tan(-pitch)
	camera.position = Vector3(0.0, _height, back)
	camera.rotation = Vector3(pitch, 0.0, 0.0)


func _keyboard_pan() -> Vector2:
	var pan := Vector2.ZERO
	if GameChat.typing:
		return pan
	if Input.is_key_pressed(KEY_LEFT):
		pan.x -= 1.0
	if Input.is_key_pressed(KEY_RIGHT):
		pan.x += 1.0
	if Input.is_key_pressed(KEY_UP):
		pan.y -= 1.0
	if Input.is_key_pressed(KEY_DOWN):
		pan.y += 1.0
	return pan


func _edge_pan() -> Vector2:
	if not edge_pan_enabled or not Settings.edge_pan or _dragging or not DisplayServer.window_is_focused():
		return Vector2.ZERO
	var viewport := get_viewport()
	var rect := viewport.get_visible_rect()
	var mouse := viewport.get_mouse_position()
	# Мышь за пределами окна — не крутим камеру.
	if not rect.grow(1.0).has_point(mouse):
		return Vector2.ZERO
	var pan := Vector2.ZERO
	if mouse.x <= rect.position.x + EDGE_MARGIN:
		pan.x -= 1.0
	elif mouse.x >= rect.end.x - EDGE_MARGIN:
		pan.x += 1.0
	if mouse.y <= rect.position.y + EDGE_MARGIN:
		pan.y -= 1.0
	elif mouse.y >= rect.end.y - EDGE_MARGIN:
		pan.y += 1.0
	return pan


## Перетаскивание средней кнопкой: точка карты под курсором «прилипает» к нему.
func _drag(relative: Vector2) -> void:
	var viewport_height := get_viewport().get_visible_rect().size.y
	# Сколько единиц мира приходится на пиксель экрана в центре кадра.
	var distance := camera.position.length()
	var world_per_pixel := 2.0 * distance * tan(deg_to_rad(camera.fov) * 0.5) / viewport_height
	var pitch_factor := 1.0 / sin(-camera.rotation.x)
	move_focus(Vector3(-relative.x * world_per_pixel, 0.0, -relative.y * world_per_pixel * pitch_factor))


func _clamp_to_map(point: Vector3) -> Vector3:
	var limit := MapLayout.MAP_HALF - BOUNDS_PADDING
	return Vector3(clampf(point.x, -limit, limit), 0.0, clampf(point.z, -limit, limit))
