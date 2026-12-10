class_name StatusFx
extends Fx
## Общие картинки состояний на юните: оглушение выглядит одинаково, от кого бы оно ни было.
##
## Подключаются к модификатору: Modifier.stun(...) уже рисует звёзды (with_fx(StatusFx.stun)).
## По одной картинке каждого состояния на юнита, пока действует хотя бы один источник.

const STUN_COLOR := Color(1.0, 0.86, 0.3)
const STUN_STARS := 4
const STUN_RADIUS := 0.42
const STUN_SPIN := 3.2
## Насколько ниже полосок здоровья кружат звёзды.
const BELOW_BARS := 0.5
const ROOT_COLOR := Color(0.55, 0.95, 0.33)
const SLOW_COLOR := Color(0.34, 0.74, 1.0)
const SILENCE_ICON := """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
<path d="M10 15H54V43H30L18 54V43H10Z" fill="#362041" stroke="#e9b3ff" stroke-width="4" stroke-linejoin="round"/>
<path d="M19 29h5m5 0h5m5 0h5" stroke="#e9b3ff" stroke-width="4" stroke-linecap="round"/>
<path d="M12 52 52 11" stroke="#362041" stroke-width="10" stroke-linecap="round"/>
<path d="M12 52 52 11" stroke="#efc7ff" stroke-width="5" stroke-linecap="round"/>
</svg>"""
const DISARM_ICON := """<svg xmlns="http://www.w3.org/2000/svg" width="64" height="64" viewBox="0 0 64 64">
<path d="m9 50 10-10-6-6 5-5 15 15-5 5-5-5-10 10Z M24 33l8-8 1 7 9 2-8 8Z M37 20l11-11 9-2-2 9-11 11-2-7Z"
fill="#ffc592" stroke="#643624" stroke-width="4" stroke-linejoin="round"/>
</svg>"""

static var _icons := {}

## Сколько модификаторов сейчас держат эту картинку.
var _users := 0
var _orbit: Node3D = null
var _visual: Node3D = null
var _spin := 0.0


## Звёзды над головой оглушённого.
static func stun(unit: Unit) -> Fx:
	return _shared(unit, &"stun", _build_stun)


static func silence(unit: Unit) -> Fx:
	return _shared(unit, &"silence", _build_silence)


static func root(unit: Unit) -> Fx:
	return _shared(unit, &"root", _build_root)


static func slow(unit: Unit) -> Fx:
	return _shared(unit, &"slow", _build_slow)


static func disarm(unit: Unit) -> Fx:
	return _shared(unit, &"disarm", _build_disarm)


## Картинка kind на юните: берёт уже висящую (и считает ещё одного пользователя) или строит новую.
static func _shared(unit: Unit, kind: StringName, build: Callable) -> StatusFx:
	if unit == null or not unit.is_inside_tree():
		return null
	var meta := StringName("status_fx_" + kind)
	var existing: Variant = unit.get_meta(meta) if unit.has_meta(meta) else null
	if existing != null and is_instance_valid(existing) and existing is StatusFx \
			and not (existing as StatusFx).is_stopping():
		(existing as StatusFx)._users += 1
		return existing
	var fx := StatusFx.new()
	fx._users = 1
	if fx.place_on(unit) == null:
		return null
	fx.name = "StatusFx_" + kind
	build.call(fx, unit)
	unit.set_meta(meta, fx)
	return fx


static func _build_stun(fx: StatusFx, unit: Unit) -> void:
	fx._orbit = Node3D.new()
	fx._visual = fx._orbit
	fx._orbit.position.y = UnitBars.bar_height(unit) - BELOW_BARS
	fx.add_child(fx._orbit)
	var star := CombatFx.glow_material(STUN_COLOR, 3.2, "star", true)
	var core := CombatFx.glow_material(Color(1, 1, 0.9), 2.5, "dot", true)
	for i in STUN_STARS:
		var angle := TAU * i / STUN_STARS
		var at := Vector3(cos(angle) * STUN_RADIUS, 0.0, sin(angle) * STUN_RADIUS)
		CombatFx.part(fx._orbit, CombatFx.quad(0.3), star, at)
		CombatFx.part(fx._orbit, CombatFx.quad(0.1), core, at)
	# Появляются, раскрываясь из центра.
	fx._orbit.scale = Vector3.ONE * 0.2
	fx._orbit.create_tween().tween_property(fx._orbit, "scale", Vector3.ONE, 0.18) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


static func _build_silence(fx: StatusFx, unit: Unit) -> void:
	_status_icon(fx, unit, &"silence", SILENCE_ICON, -1.0, 0.46)


static func _build_disarm(fx: StatusFx, unit: Unit) -> void:
	_status_icon(fx, unit, &"disarm", DISARM_ICON, 1.0, 0.39)


static func _status_icon(fx: StatusFx, unit: Unit, kind: StringName, svg: String,
		side: float, height_ratio: float) -> void:
	if not _icons.has(kind):
		var image := Image.new()
		if image.load_svg_from_string(svg) != OK:
			return
		var material := StandardMaterial3D.new()
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		material.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		material.albedo_texture = ImageTexture.create_from_image(image)
		_icons[kind] = material
	fx._visual = Node3D.new()
	fx.add_child(fx._visual)
	CombatFx.part(fx._visual, CombatFx.quad(0.76), _icons[kind],
		Vector3(side * (unit.collision_radius + 0.49), UnitBars.bar_height(unit) * height_ratio, 0.0))


static func _build_root(fx: StatusFx, unit: Unit) -> void:
	fx._visual = Node3D.new()
	fx.add_child(fx._visual)
	var material := CombatFx.glow_material(ROOT_COLOR, 1.7)
	var reach := unit.collision_radius + 0.36
	for side in [-1.0, 1.0]:
		var brace := CombatFx.part(fx._visual, CombatFx.plane(), material,
			Vector3(side * reach, 0.11, 0.0))
		brace.scale = Vector3(0.12, 1.0, 0.70)
		for end in [-1.0, 1.0]:
			var crossbar := CombatFx.part(fx._visual, CombatFx.plane(), material,
				Vector3(side * (reach - 0.13), 0.12, end * 0.29))
			crossbar.scale = Vector3(0.37, 1.0, 0.12)


static func _build_slow(fx: StatusFx, unit: Unit) -> void:
	fx._visual = Node3D.new()
	fx.add_child(fx._visual)
	var material := CombatFx.glow_material(SLOW_COLOR, 1.75, "streak")
	for i in 3:
		for side in [-1.0, 1.0]:
			var trail := CombatFx.part(fx._visual, CombatFx.plane(), material,
				Vector3(side * 0.18, 0.13, unit.collision_radius + 0.13 + i * 0.26))
			trail.scale = Vector3(0.16, 1.0, 0.52)
			trail.rotation.y = side * 0.95
			trail.set_instance_shader_parameter("fade", 1.0 - i * 0.19)


func _process(delta: float) -> void:
	if _orbit == null or is_stopping():
		return
	_spin += delta * STUN_SPIN
	_orbit.rotation.y = _spin
	# Звёзды чуть покачиваются, как над головой у мультяшного героя.
	_orbit.rotation.z = sin(_spin * 0.7) * 0.18


## Гаснет, только когда её отпустили все модификаторы.
func stop(fade_time := 0.3, linger := 0.0) -> void:
	_users -= 1
	if _users > 0:
		return
	super.stop(fade_time, linger)


func _on_stop(fade_time: float) -> void:
	if _visual != null:
		_visual.visible = visible
		seen_by = Seen.FOG
		_visual.create_tween().tween_property(_visual, "scale", Vector3.ONE * 0.05, fade_time) \
			.set_ease(Tween.EASE_IN)
