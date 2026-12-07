class_name DuelWindow
extends CanvasLayer
## Окно мини-файтинга «Дуэль» поверх MOBA (DESIGN.md 2.1, 2.9).
##
## Держит DuelMatch и шагает его с частотой 60 Гц, рисует через DuelView в SubViewport
## 320×180 и показывает его целым множителем с nearest по центру экрана. Мир MOBA под
## окном продолжает идти; клавиатура и мышь, пока окно открыто, в игру не проходят.
##
## Управление игрока: W — прыжок, A/D — влево/вправо, S — присед, U — сильная рука (HP),
## J — быстрая рука (LP), I — сильная нога (HK), K — быстрая нога (LK), L — блок (BL).
##
##   var window := DuelWindow.new()
##   window.setup(duel, 0)                     # игрок управляет бойцом A
##   window.input_sources[1] = ai.next_input   # ввод соперника (шаг ИИ) — Callable -> int
##   add_child(window)
##   window.finished -> результат (DuelMatch.result), окно закроется само.

signal finished(result: Dictionary)

const TICK := 1.0 / 60.0
## Не больше стольких тиков за кадр (после подвисания не «догоняем» бой рывком).
const MAX_STEPS := 4
## Какую долю экрана может занять окно; множитель — наибольший целый в этих пределах.
const SCREEN_SHARE := 0.85
const BACKDROP := Color(0.0, 0.0, 0.0, 0.6)
const LAYER := 60
const PORTRAIT := 24

const KEYS := {
	KEY_W: DuelFighter.IN_UP, KEY_A: DuelFighter.IN_LEFT, KEY_S: DuelFighter.IN_DOWN,
	KEY_D: DuelFighter.IN_RIGHT, KEY_U: DuelFighter.IN_HP, KEY_J: DuelFighter.IN_LP,
	KEY_I: DuelFighter.IN_HK, KEY_K: DuelFighter.IN_LK, KEY_L: DuelFighter.IN_BL,
}

## Звуки-заглушки: [файл, громкость дБ, высота].
const SOUNDS := {
	&"hit": ["res://assets/heroes/rock_star/sounds/attack_left_hit.wav", -4.0, 1.1],
	&"hit_heavy": ["res://assets/heroes/rock_star/sounds/e_heavy_hit.wav", -2.0, 1.0],
	&"block": ["res://assets/heroes/authority/sounds/attack_hit_1.wav", -9.0, 1.5],
	&"clash": ["res://assets/heroes/arya/sounds/e_needle_hit.wav", -6.0, 0.8],
	&"knockout": ["res://assets/heroes/rock_star/sounds/r_rock_and_roll_hit.wav", 0.0, 1.0],
}

var duel: DuelMatch = null
var view: DuelView = null
## Каким бойцом управляет игрок с клавиатуры: 0, 1 или -1 (никаким — смотрит бой).
var player_side := 0
## Ввод бойцов, не управляемых игроком: Callable() -> int (биты DuelFighter.IN_*).
var input_sources: Array[Callable] = [Callable(), Callable()]

var _viewport: SubViewport = null
var _screen: TextureRect = null
var _backdrop: ColorRect = null
var _sounds := {}
var _accumulator := 0.0
var _done := false


func _init() -> void:
	layer = LAYER
	view = DuelView.new()


## Задать бой и сторону игрока; names/portraits/variants — для A и B.
func setup(p_duel: DuelMatch, p_player_side := 0) -> void:
	duel = p_duel
	player_side = p_player_side
	view.setup(duel)


func set_fighters(names: Array[String], portraits: Array[Texture2D], variants: Array[String] = ["tyler", "opponent"]) -> void:
	view.names = names
	for i in 2:
		view.portraits[i] = make_portrait(portraits[i]) if i < portraits.size() else null
	view.variants = variants


func _ready() -> void:
	_backdrop = ColorRect.new()
	_backdrop.color = BACKDROP
	_backdrop.set_anchors_preset(Control.PRESET_FULL_RECT)
	_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_backdrop)

	_viewport = SubViewport.new()
	_viewport.size = DuelView.SIZE
	_viewport.disable_3d = true
	_viewport.transparent_bg = false
	_viewport.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.add_child(view)
	add_child(_viewport)

	_screen = TextureRect.new()
	_screen.texture = _viewport.get_texture()
	_screen.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_screen.stretch_mode = TextureRect.STRETCH_SCALE
	_screen.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_backdrop.add_child(_screen)

	for kind: StringName in SOUNDS:
		var entry: Array = SOUNDS[kind]
		if not ResourceLoader.exists(entry[0]):
			continue
		var player := AudioStreamPlayer.new()
		player.stream = load(entry[0])
		player.volume_db = entry[1]
		player.pitch_scale = entry[2]
		player.bus = Settings.BUS_EFFECTS
		player.max_polyphony = 3
		add_child(player)
		_sounds[kind] = player
	view.sound.connect(_play_sound)

	get_viewport().size_changed.connect(_layout)
	_layout()


## Целый множитель в реальных пикселях экрана, окно по центру.
func _layout() -> void:
	if _screen == null:
		return
	var canvas_size := get_viewport().get_visible_rect().size
	var window_pixels := Vector2(DisplayServer.window_get_size())
	var pixels_per_unit := window_pixels.x / maxf(canvas_size.x, 1.0)
	var fit := minf(window_pixels.x / DuelView.SIZE.x, window_pixels.y / DuelView.SIZE.y) * SCREEN_SHARE
	var factor := maxf(floorf(fit), 1.0)
	var size := Vector2(DuelView.SIZE) * factor / maxf(pixels_per_unit, 0.001)
	_screen.size = size
	_screen.position = ((canvas_size - size) * 0.5).round()


func _process(delta: float) -> void:
	if duel == null or _done:
		return
	_accumulator += delta
	var steps := 0
	while _accumulator >= TICK and steps < MAX_STEPS and not _done:
		_accumulator -= TICK
		steps += 1
		_tick()
	if steps >= MAX_STEPS:
		_accumulator = 0.0


func _tick() -> void:
	duel.step([_input_for(0), _input_for(1)])
	view.observe()
	if duel.is_done():
		_done = true
		finished.emit(duel.result)
		queue_free()


func _input_for(side: int) -> int:
	if side == player_side:
		return read_keyboard()
	var source := input_sources[side]
	return int(source.call()) if source.is_valid() else 0


static func read_keyboard() -> int:
	var bits := 0
	for key: Key in KEYS:
		if Input.is_physical_key_pressed(key):
			bits |= KEYS[key]
	return bits


## Пока окно открыто, клавиши в MOBA не уходят (W/A/S/D там — способности и приказы).
func _input(event: InputEvent) -> void:
	if event is InputEventKey:
		get_viewport().set_input_as_handled()


func _play_sound(kind: StringName) -> void:
	var player: AudioStreamPlayer = _sounds.get(kind)
	if player != null:
		player.play()


## Портрет MOBA -> 24×24 (уменьшение с качественной фильтрацией, дальше — nearest).
static func make_portrait(texture: Texture2D) -> Texture2D:
	if texture == null:
		return null
	var image := texture.get_image()
	if image == null:
		return texture
	image = image.duplicate()
	if image.is_compressed():
		image.decompress()
	image.resize(PORTRAIT, PORTRAIT, Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(image)


## Портрет из кадра бойца дуэли (голова из idle/00), если у MOBA портрета нет.
static func variant_portrait(variant: String) -> Texture2D:
	var path := DuelView.ROOT + "fighters/%s/idle/00.png" % variant
	if not ResourceLoader.exists(path):
		return null
	var texture: Texture2D = load(path)
	var image := texture.get_image().get_region(Rect2i(53, 38, PORTRAIT, PORTRAIT))
	return ImageTexture.create_from_image(image)
