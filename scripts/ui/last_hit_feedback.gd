class_name LastHitFeedback
extends Node3D
## Эффекты добивания для героя игрока.
##
##   добил врага (крипа или героя) — звон монет (случайный из COIN_SOUNDS), над целью
##                                   всплывает «+N» золотом и разлетаются монетки;
##   денай своего крипа            — над крипом всплывает «!» и короткий щелчок.
## И криты всех героев (watch_crits) — над целью красная цифра урона «123!», её видно всем,
## как в Dota.
##
## Звон монет — файлы в assets/sounds/last_hit/, щелчок деная синтезируется в коде.
## Видит и слышит это только сам игрок: эффекты подключаются к одному герою.

const RISE_TIME := 1.4
const RISE_HEIGHT := 1.5
const POP_TIME := 0.16
const FADE_TIME := 0.5
const OUTLINE_SIZE := 8

const COIN_COUNT := 6
const COIN_COUNT_HERO := 14
const COIN_LIFE := 0.9
const COIN_GRAVITY := 11.0

const COLOR_GOLD := Color(1.0, 0.80, 0.18)
const COLOR_GOLD_OUTLINE := Color(0.30, 0.16, 0.02)
const COLOR_DENY := Color(0.95, 0.95, 0.95)
const COLOR_DENY_OUTLINE := Color(0.05, 0.05, 0.05)
const COLOR_CRIT := Color(1.0, 0.22, 0.16)
const COLOR_CRIT_OUTLINE := Color(0.22, 0.02, 0.0)
const CRIT_FONT_SIZE := 44
## Цифра крита — чуть ниже «+N», чтобы при добивании критом обе читались.
const CRIT_SHIFT := Vector2(0.0, 40.0)

const SAMPLE_RATE := 44100
## Варианты звона монет: на каждое добивание — случайный, один и тот же два раза подряд не звучит.
const COIN_SOUNDS: Array[AudioStream] = [
	preload("res://assets/sounds/last_hit/01-original-extended-settled.wav"),
	preload("res://assets/sounds/last_hit/02-bright-clatter-settled.wav"),
	preload("res://assets/sounds/last_hit/03-double-clink-settled.wav"),
	preload("res://assets/sounds/last_hit/04-soft-jingle-settled.wav"),
	preload("res://assets/sounds/last_hit/05-heavy-drop-settled.wav"),
]

var hero: Hero = null

var _font: SystemFont = null
var _coin_sound: AudioStreamRandomizer = null
var _deny_sound: AudioStreamWAV = null
var _audio: AudioStreamPlayer = null
var _coin_mesh: CylinderMesh = null
## Летящие монетки: {node, velocity, spin, age}.
var _coins: Array[Dictionary] = []
## Всплывающие надписи: {text, world, shift, color, outline, size, age}.
var _popups: Array[Dictionary] = []
var _canvas: PopupCanvas = null


## overlay — слой интерфейса, куда класть надписи; above — узел, поверх которого их рисовать
## (полоски здоровья). Без overlay заводится свой CanvasLayer.
func setup(p_hero: Hero, overlay: Node = null, above: Node = null) -> void:
	hero = p_hero
	hero.bounty_earned.connect(_on_bounty_earned)
	hero.denied_unit.connect(_on_denied)
	if overlay == null:
		overlay = CanvasLayer.new()
		add_child(overlay)
	_canvas = PopupCanvas.new()
	_canvas.name = "LastHitPopups"
	_canvas.owner_node = self
	overlay.add_child(_canvas)
	if above != null and above.get_parent() == overlay:
		overlay.move_child(_canvas, above.get_index() + 1)


## Показывать криты этого героя (любой команды).
func watch_crits(p_hero: Hero) -> void:
	p_hero.critical_hit.connect(_on_critical_hit)


func _ready() -> void:
	_font = SystemFont.new()
	_font.font_names = PackedStringArray(["Optima", "Helvetica Neue", "Arial"])
	_font.font_weight = 800

	_coin_sound = AudioStreamRandomizer.new()
	_coin_sound.playback_mode = AudioStreamRandomizer.PLAYBACK_RANDOM_NO_REPEATS
	for stream in COIN_SOUNDS:
		_coin_sound.add_stream(-1, stream)
	_deny_sound = _make_deny_sound()
	_audio = AudioStreamPlayer.new()
	_audio.bus = Settings.BUS_INTERFACE
	_audio.max_polyphony = 6
	_audio.volume_db = -4.0
	add_child(_audio)

	_coin_mesh = CylinderMesh.new()
	_coin_mesh.top_radius = 0.3
	_coin_mesh.bottom_radius = 0.3
	_coin_mesh.height = 0.08
	_coin_mesh.radial_segments = 14
	_coin_mesh.rings = 1
	var material := StandardMaterial3D.new()
	material.albedo_color = COLOR_GOLD
	material.metallic = 0.85
	material.roughness = 0.3
	material.emission_enabled = true
	material.emission = COLOR_GOLD * 0.45
	_coin_mesh.material = material


func _process(delta: float) -> void:
	_update_popups(delta)
	for i in range(_coins.size() - 1, -1, -1):
		var coin := _coins[i]
		var node: MeshInstance3D = coin.node
		coin.age += delta
		if coin.age >= COIN_LIFE:
			node.queue_free()
			_coins.remove_at(i)
			continue
		coin.velocity.y -= COIN_GRAVITY * delta
		node.position += coin.velocity * delta
		node.rotate_object_local(Vector3.FORWARD, coin.spin * delta)
		var t: float = coin.age / COIN_LIFE
		node.scale = Vector3.ONE * (1.0 if t < 0.6 else 1.0 - (t - 0.6) / 0.4)


# --- События ----------------------------------------------------------------------------

func _on_bounty_earned(dead: Unit, gold: int) -> void:
	if dead == null or not is_instance_valid(dead):
		return
	var big := dead is Hero
	var top := _top_of(dead)
	_spawn_label("+%d" % gold, top, COLOR_GOLD, COLOR_GOLD_OUTLINE, 52 if big else 40)
	_spawn_coins(top, COIN_COUNT_HERO if big else COIN_COUNT)
	_play(_coin_sound, randf_range(0.96, 1.05) * (0.85 if big else 1.0))


func _on_denied(dead: Unit) -> void:
	if dead == null or not is_instance_valid(dead):
		return
	_spawn_label("!", _top_of(dead), COLOR_DENY, COLOR_DENY_OUTLINE, 52)
	_play(_deny_sound, randf_range(0.95, 1.05))


func _on_critical_hit(target: Unit, damage: float) -> void:
	if target == null or not is_instance_valid(target) or damage < 1.0:
		return
	_spawn_label("%d!" % roundi(damage), _top_of(target), COLOR_CRIT, COLOR_CRIT_OUTLINE,
		CRIT_FONT_SIZE, CRIT_SHIFT)


func _top_of(unit: Unit) -> Vector3:
	var height := 3.2 if unit is Hero else 2.2
	return unit.global_position + Vector3.UP * height


# --- Всплывающая надпись ------------------------------------------------------------------
# Рисуется в 2D поверх полосок здоровья, но привязана к точке в мире.

func _spawn_label(text: String, at: Vector3, color: Color, outline: Color, font_size: int,
		shift := Vector2.ZERO) -> void:
	_popups.append({
		text = text, world = at, shift = shift, color = color, outline = outline,
		size = font_size, age = 0.0,
	})


func _update_popups(delta: float) -> void:
	for i in range(_popups.size() - 1, -1, -1):
		_popups[i].age += delta
		if _popups[i].age >= RISE_TIME:
			_popups.remove_at(i)
	if _canvas != null:
		_canvas.queue_redraw()


func _draw_popups(canvas: Control) -> void:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return
	for popup in _popups:
		var age: float = popup.age
		var t := age / RISE_TIME
		var world: Vector3 = popup.world + Vector3.UP * RISE_HEIGHT * (1.0 - pow(1.0 - t, 3.0))
		if camera.is_position_behind(world):
			continue
		var point: Vector2 = camera.unproject_position(world) + popup.shift
		# «Хлопок»: быстро раздувается и чуть оседает.
		var scale := 1.0
		if age < POP_TIME:
			scale = lerpf(0.4, 1.3, ease(age / POP_TIME, 0.4))
		elif age < POP_TIME + 0.2:
			scale = lerpf(1.3, 1.0, (age - POP_TIME) / 0.2)
		var alpha := clampf((RISE_TIME - age) / FADE_TIME, 0.0, 1.0)
		var text: String = popup.text
		var font_size: int = popup.size
		var width := _font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
		canvas.draw_set_transform(point, 0.0, Vector2(scale, scale))
		var origin := Vector2(-width * 0.5, font_size * 0.35)
		canvas.draw_string_outline(_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
				OUTLINE_SIZE, Color(popup.outline, alpha))
		canvas.draw_string(_font, origin, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size,
				Color(popup.color, alpha))
	canvas.draw_set_transform(Vector2.ZERO)


## Прозрачный холст на весь экран, который просто зовёт _draw_popups.
class PopupCanvas:
	extends Control
	var owner_node: LastHitFeedback

	func _ready() -> void:
		mouse_filter = Control.MOUSE_FILTER_IGNORE
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

	func _draw() -> void:
		owner_node._draw_popups(self)


# --- Монетки ------------------------------------------------------------------------------

func _spawn_coins(at: Vector3, count: int) -> void:
	for i in count:
		var node := MeshInstance3D.new()
		node.mesh = _coin_mesh
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(node)
		node.global_position = at - Vector3.UP * 0.8
		# Ребром к земле, чтобы монетка блестела, кувыркаясь.
		node.rotation = Vector3(PI * 0.5, randf() * TAU, 0.0)
		var angle := TAU * (i + randf() * 0.6) / count
		var speed := randf_range(1.4, 2.6)
		_coins.append({
			node = node,
			velocity = Vector3(cos(angle) * speed, randf_range(4.5, 6.5), sin(angle) * speed),
			spin = randf_range(8.0, 16.0) * (1.0 if randf() < 0.5 else -1.0),
			age = 0.0,
		})


# --- Звук ---------------------------------------------------------------------------------

func _play(stream: AudioStream, pitch: float) -> void:
	_audio.stream = stream
	_audio.pitch_scale = pitch
	_audio.play()


## Короткий сухой щелчок для деная.
static func _make_deny_sound() -> AudioStreamWAV:
	var samples := PackedFloat32Array()
	samples.resize(int(0.15 * SAMPLE_RATE))
	_add_bell(samples, 0.0, 620.0, 0.05, 0.7)
	for i in int(0.008 * SAMPLE_RATE):
		samples[i] += randf_range(-1.0, 1.0) * 0.4
	return _to_wav(samples)


## Колокольчик: основной тон и несколько негармоничных обертонов, каждый затухает сам.
static func _add_bell(samples: PackedFloat32Array, start: float, freq: float, decay: float, gain: float) -> void:
	var partials := [[1.0, 1.0], [2.01, 0.45], [3.03, 0.22], [4.17, 0.12]]
	var first := int(start * SAMPLE_RATE)
	for i in range(first, samples.size()):
		var t := float(i - first) / SAMPLE_RATE
		var attack := minf(1.0, t / 0.002)
		var value := 0.0
		for partial in partials:
			var ratio: float = partial[0]
			var amp: float = partial[1]
			value += sin(TAU * freq * ratio * t) * amp * exp(-t * ratio / decay)
		samples[i] += value * gain * attack


static func _to_wav(samples: PackedFloat32Array) -> AudioStreamWAV:
	var peak := 0.001
	for v in samples:
		peak = maxf(peak, absf(v))
	var data := PackedByteArray()
	data.resize(samples.size() * 2)
	for i in samples.size():
		data.encode_s16(i * 2, int(clampf(samples[i] / peak * 0.85, -1.0, 1.0) * 32767.0))
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = SAMPLE_RATE
	wav.stereo = false
	wav.data = data
	return wav
