class_name StatusFx
extends Fx
## Общие картинки состояний на юните: оглушение выглядит одинаково, от кого бы оно ни было.
##
## Подключаются к модификатору: Modifier.stun(...) уже рисует звёзды (with_fx(StatusFx.stun)).
## Одна картинка на юнита: если на нём два оглушения от разных источников, звёзды одни
## и гаснут, когда снято последнее.

const STUN_COLOR := Color(1.0, 0.86, 0.3)
const STUN_STARS := 4
const STUN_RADIUS := 0.42
const STUN_SPIN := 3.2
## Насколько ниже полосок здоровья кружат звёзды.
const BELOW_BARS := 0.5

## Сколько модификаторов сейчас держат эту картинку.
var _users := 0
var _orbit: Node3D = null
var _spin := 0.0


## Звёзды над головой оглушённого.
static func stun(unit: Unit) -> Fx:
	return _shared(unit, &"stun", _build_stun)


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
	fx.name = "StatusFx_" + kind
	fx._users = 1
	if fx.place_on(unit) == null:
		return null
	build.call(fx, unit)
	unit.set_meta(meta, fx)
	return fx


static func _build_stun(fx: StatusFx, unit: Unit) -> void:
	fx._orbit = Node3D.new()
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
	if _orbit != null:
		_orbit.create_tween().tween_property(_orbit, "scale", Vector3.ONE * 0.05, fade_time) \
			.set_ease(Tween.EASE_IN)
