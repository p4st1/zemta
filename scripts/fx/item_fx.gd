class_name ItemFx
extends RefCounted
## Картинки восстановления от мази и чая. Их длительность задают модификаторы.

const SALVE_GREEN := Color(0.45, 0.96, 0.41)
const TEA_BLUE := Color(0.42, 0.68, 1.0)


static func salve(unit: Unit) -> Fx:
	return _regen(unit, false)


static func tea(unit: Unit) -> Fx:
	return _regen(unit, true)


## Вызвать при прерывающем уроне, пока модификатор ещё держит ссылку на fx.
static func interrupt(fx: Fx) -> void:
	if is_instance_valid(fx) and fx is RegenFx:
		fx.stop(0.0)


static func _regen(unit: Unit, mana: bool) -> Fx:
	if not is_instance_valid(unit) or not unit.is_inside_tree():
		return null
	var fx := RegenFx.new()
	fx.mana = mana
	fx.radius = unit.collision_radius + (0.53 if mana else 0.26)
	if fx.place_on(unit) == null:
		return null
	fx.name = "TeaRegen" if mana else "SalveRegen"
	return fx


class RegenFx extends Fx:
	var mana := false
	var radius := 0.8
	var _aura: Node3D

	func _ready() -> void:
		_aura = Node3D.new()
		add_child(_aura)
		var color := TEA_BLUE if mana else SALVE_GREEN
		var rim := CombatFx.part(_aura, CombatFx.plane(), CombatFx.glow_material(color, 1.12, "ring"),
			Vector3.UP * (0.15 if mana else 0.10))
		rim.scale = Vector3.ONE * radius * 2.2
		var material := CombatFx.glow_material(color, 2.1, "streak" if mana else "star", true)
		for i in 3:
			var angle := TAU * float(i) / 3.0 + (PI * 0.33 if mana else 0.0)
			var point := Vector3(cos(angle) * radius, 0.24, sin(angle) * radius)
			var mote := CombatFx.part(_aura, CombatFx.quad(0.42), material, point)
			if mana:
				mote.scale = Vector3(0.58, 1.26, 1.0)
			var rise := mote.create_tween().set_loops().set_parallel()
			rise.tween_property(mote, "position:y", 1.08 if mana else 0.86, 1.05).from(0.24).set_delay(i * 0.14)
			rise.tween_method(func(alpha: float) -> void: mote.set_instance_shader_parameter("fade", alpha),
				1.0, 0.0, 0.58).set_delay(0.47 + i * 0.14)

	func _on_stop(fade_time: float) -> void:
		if fade_time <= 0.0:
			_aura.hide()
			hide()
			queue_free()
			return
		_aura.visible = visible
		seen_by = Seen.FOG
		_aura.create_tween().tween_property(_aura, "scale", Vector3.ONE * 0.06, fade_time) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN)
