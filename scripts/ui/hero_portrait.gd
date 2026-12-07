class_name HeroPortrait
extends SubViewport
## Живой портрет героя, как в Доте: отдельная камера снимает крупным планом ту же
## модель, что бегает по карте, — с её анимациями, обрубками щупалец и т.п.
##
## Как: меши модели героя (узел "Visual") дополнительно кладутся в слой PORTRAIT_LAYER,
## а камера портрета видит только этот слой — ни земли, ни деревьев, ни других юнитов.
## Фон прозрачный: под ним интерфейс рисует свой градиент.
##
## Использование: var p := HeroPortrait.new(); add_child(p); p.setup(hero);
##                потом рисовать p.get_display_texture().
##
## Мёртвого героя на карте не видно, поэтому в момент смерти портрет «фотографируется»
## и до возрождения показывается этот снимок — серым.

## Слой 20 (биты считаются с нуля).
const PORTRAIT_LAYER := 1 << 19
const PIXELS := Vector2i(224, 224)
const FOV := 26.0
## Снимаем не в лоб, а чуть сбоку — так модель объёмнее.
const SIDE_ANGLE := 0.45
## Сколько высоты модели помещается в кадр (голова и плечи).
const FRAME_SHARE := 0.5
## На какой доле высоты модели — центр кадра (примерно лицо).
const FOCUS_SHARE := 0.83
## Новые меши (появились у модели позже) подхватываем раз в столько секунд.
const RETAG_INTERVAL := 0.3
## Подстройка центра кадра для отдельных героев: доля высоты модели.
const FOCUS_OVERRIDES := {
	&"RockStar": 0.64,
	&"Authority": 0.87,
	&"Inkwell": 0.47,
}

var hero: Hero = null
var camera: Camera3D = null
## Размер картинки; для маленьких портретов (верхняя панель) задать до добавления в дерево.
var pixels := PIXELS

var _height := 2.0
var _measured := false
var _retag_left := 0.0
var _yaw := 0.0
## Серый снимок портрета в момент смерти (пока герой мёртв).
var _dead_texture: ImageTexture = null


func setup(p_hero: Hero) -> void:
	if hero != null and is_instance_valid(hero) and hero.died.is_connected(_on_hero_died):
		hero.died.disconnect(_on_hero_died)
	hero = p_hero
	_measured = false
	_retag_left = 0.0
	_dead_texture = null
	if hero != null:
		_yaw = hero.global_rotation.y if hero.is_inside_tree() else 0.0
		hero.died.connect(_on_hero_died)


## Что рисовать: живой портрет, а у мёртвого — серый снимок.
func get_display_texture() -> Texture2D:
	if hero != null and is_instance_valid(hero) and hero.is_dead and _dead_texture != null:
		return _dead_texture
	return get_texture()


## Модель сейчас спрячется — последний кадр портрета ещё в текстуре: снимаем и обесцвечиваем.
func _on_hero_died(_unit: Unit, _killer: Unit) -> void:
	var image := get_texture().get_image()
	if image == null or image.is_empty():
		_dead_texture = null
		return
	# Серый светлее обычного: зелёные и красные модели после обесцвечивания слишком тёмные.
	image.adjust_bcs(1.35, 0.85, 0.0)
	_dead_texture = ImageTexture.create_from_image(image)


func _ready() -> void:
	size = pixels
	transparent_bg = true
	msaa_3d = Viewport.MSAA_4X
	render_target_update_mode = SubViewport.UPDATE_ALWAYS
	gui_disable_input = true
	camera = Camera3D.new()
	camera.fov = FOV
	camera.near = 0.05
	camera.far = 40.0
	camera.cull_mask = PORTRAIT_LAYER
	camera.environment = _make_environment()
	add_child(camera)
	camera.current = true


func _process(delta: float) -> void:
	if hero == null or not is_instance_valid(hero) or not hero.is_inside_tree():
		return
	var visual := hero.get_node_or_null("Visual") as Node3D
	if visual == null:
		return
	_retag_left -= delta
	if _retag_left <= 0.0:
		_retag_left = RETAG_INTERVAL
		_tag(visual)
		if not _measured:
			_measure(visual)
	_frame(delta)


## Камера смотрит в лицо героя и поворачивается вместе с ним (плавно).
func _frame(delta: float) -> void:
	_yaw = lerp_angle(_yaw, hero.global_rotation.y, minf(1.0, delta * 8.0))
	var share: float = FOCUS_OVERRIDES.get(hero.get_script().get_global_name(), FOCUS_SHARE)
	var focus := hero.global_position + Vector3(0.0, _height * share, 0.0)
	# Вперёд у героя — это -Z.
	var forward := Vector3(-sin(_yaw), 0.0, -cos(_yaw)).rotated(Vector3.UP, SIDE_ANGLE)
	var distance := (_height * FRAME_SHARE * 0.5) / tan(deg_to_rad(FOV * 0.5))
	camera.global_position = focus + forward * distance + Vector3(0.0, distance * 0.12, 0.0)
	camera.look_at(focus, Vector3.UP)


## Все меши модели — ещё и в слой портрета (в игре они остаются видны как были).
func _tag(node: Node) -> void:
	if node is VisualInstance3D:
		(node as VisualInstance3D).layers |= PORTRAIT_LAYER
	for child in node.get_children():
		_tag(child)


## Высота модели — по рамкам её мешей (в координатах героя).
func _measure(visual: Node3D) -> void:
	var to_hero := hero.global_transform.affine_inverse()
	var top := 0.0
	var found := false
	for mesh in visual.find_children("*", "GeometryInstance3D", true, false):
		var geometry := mesh as GeometryInstance3D
		if not geometry.is_visible_in_tree():
			continue
		var box := (to_hero * geometry.global_transform) * geometry.get_aabb()
		top = maxf(top, box.end.y)
		found = true
	if found and top > 0.3:
		_height = top
		_measured = true


## Свет как в мире (тон, рассеянный свет), но без тумана, свечения и неба.
func _make_environment() -> Environment:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_CLEAR_COLOR
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color(0.62, 0.62, 0.7)
	environment.ambient_light_energy = 0.9
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 1.15
	environment.tonemap_white = 6.0
	var world := find_world_3d()
	if world != null and world.environment != null:
		environment.ambient_light_color = world.environment.ambient_light_color
		environment.ambient_light_energy = world.environment.ambient_light_energy * 1.2
	return environment
