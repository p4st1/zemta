class_name TylerFx
extends RefCounted
## Эффекты способностей Тайлера (только картинка; логика — в Tyler):
##   show_bottle() — бутылка Брепси Q над головой цели;
##   NitroFx, nitro() — заряд Нитроглицерина W (видят только союзники).


## Бутылка взлетает над головой цели, кружится и тает.
static func show_bottle(unit: Unit) -> void:
	var bottle := Node3D.new()
	var glass := TylerModel.part(CylinderMesh.new(), Tyler.BREPSI_COLOR, Vector3(0, 0.22, 0))
	(glass.mesh as CylinderMesh).top_radius = 0.11
	(glass.mesh as CylinderMesh).bottom_radius = 0.13
	(glass.mesh as CylinderMesh).height = 0.44
	bottle.add_child(glass)
	var neck := TylerModel.part(CylinderMesh.new(), Tyler.BREPSI_COLOR.lightened(0.2), Vector3(0, 0.52, 0))
	(neck.mesh as CylinderMesh).top_radius = 0.04
	(neck.mesh as CylinderMesh).bottom_radius = 0.1
	(neck.mesh as CylinderMesh).height = 0.18
	bottle.add_child(neck)
	var label := TylerModel.part(CylinderMesh.new(), Color(0.9, 0.15, 0.15), Vector3(0, 0.24, 0))
	(label.mesh as CylinderMesh).top_radius = 0.135
	(label.mesh as CylinderMesh).bottom_radius = 0.135
	(label.mesh as CylinderMesh).height = 0.1
	bottle.add_child(label)
	unit.add_child(bottle)
	bottle.position = Vector3(0, 2.0, 0)
	var tween := bottle.create_tween().set_parallel()
	tween.tween_property(bottle, "position:y", 2.8, 0.9).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	tween.tween_property(bottle, "rotation:y", TAU, 0.9)
	tween.tween_property(bottle, "scale", Vector3.ONE * 0.2, 0.35).set_delay(0.55)
	tween.chain().tween_callback(bottle.queue_free)


## Картинка заряда (Tyler.NitroCharge.with_fx): видят только союзники Тайлера.
static func nitro(area: AreaEffect) -> Fx:
	var fx := NitroFx.new()
	fx.name = "NitroFx"
	fx.seen_by = Fx.Seen.ALLIES
	fx.source = area.get_caster()
	return fx.place(area.get_parent(), area.global_position)


## Три шашки и мигающий огонёк.
class NitroFx extends Fx:
	const STICK_COLOR := Color(0.75, 0.16, 0.12)
	const LIGHT_COLOR := Color(1.0, 0.3, 0.1)

	var _light: Node3D = null
	var _blink := 0.0

	func _ready() -> void:
		for i in 3:
			var stick := TylerModel.part(CylinderMesh.new(), STICK_COLOR, Vector3((i - 1) * 0.09, 0.07, 0))
			(stick.mesh as CylinderMesh).top_radius = 0.05
			(stick.mesh as CylinderMesh).bottom_radius = 0.05
			(stick.mesh as CylinderMesh).height = 0.32
			stick.rotation.x = PI * 0.5
			add_child(stick)
		_light = CombatFx.part(self, CombatFx.quad(0.24),
			CombatFx.glow_material(LIGHT_COLOR, 3.0, "dot", true), Vector3(0, 0.17, 0))

	func _process(delta: float) -> void:
		_blink = fmod(_blink + delta, 1.0)
		_light.visible = _blink < 0.25
