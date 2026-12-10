class_name FountainFx
extends RefCounted
## Граница восстановления, эффект на союзнике и оформление выстрела фонтана.

const PERIMETER_SHADER := preload("res://shaders/fx/fountain_perimeter.gdshader")
const PERIMETER_STEPS := 128
const PERIMETER_LIFT := 0.08
const REGEN_COLOR := Color(0.46, 0.92, 0.89)

static var _perimeter_materials := {}
static var _water_mesh: SphereMesh


## Внешний край точно совпадает с радиусом, который использует Fountain._heal_allies.
static func zone(fountain: Fountain, radius := Fountain.HEAL_RADIUS) -> Fx:
	if not is_instance_valid(fountain) or not fountain.is_inside_tree() or radius <= 0.0:
		return null
	var existing := fountain.get_node_or_null("FountainZone") as Fx
	if existing != null:
		return existing
	var center := Terrain.on_ground(fountain.global_position)
	var fx := Fx.make(fountain, center, -1.0, fountain)
	if fx == null:
		return null
	fx.name = "FountainZone"
	var color := CombatFx.team_color(fountain.team)
	var rim := CombatFx.part(fx, _perimeter_mesh(fx, center, radius), _perimeter_material(color))
	rim.name = "Perimeter"
	return fx


static func _perimeter_mesh(fx: Fx, center: Vector3, radius: float) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	var inner := maxf(radius - 1.15, radius * 0.76)
	for i in range(PERIMETER_STEPS + 1):
		var turn := float(i) / PERIMETER_STEPS
		var angle := turn * TAU
		var direction := Vector3(cos(angle), 0.0, sin(angle))
		for edge in [0.0, 1.0]:
			var point := Terrain.on_ground(center + direction * lerpf(inner, radius, edge))
			surface.set_uv(Vector2(turn, edge))
			surface.add_vertex(fx.to_local(point + Vector3.UP * PERIMETER_LIFT))
	return surface.commit()


static func _perimeter_material(color: Color) -> ShaderMaterial:
	if not _perimeter_materials.has(color):
		var material := ShaderMaterial.new()
		material.shader = PERIMETER_SHADER
		material.set_shader_parameter("tint", color)
		_perimeter_materials[color] = material
	return _perimeter_materials[color]


## Привязка к модификатору, который обновляется при каждом тике лечения.
static func regen(unit: Unit) -> Fx:
	if not is_instance_valid(unit) or not unit.is_inside_tree():
		return null
	var fx := FountainRegenFx.new()
	fx.radius = unit.collision_radius + 0.39
	if fx.place_on(unit) == null:
		return null
	fx.name = "FountainRegen"
	return fx


## Водяная капля с тремя последовательно уменьшающимися световыми следами.
static func dress_shot(projectile: Projectile) -> void:
	if not is_instance_valid(projectile) or not projectile.is_inside_tree() or projectile.has_node("FountainShot"):
		return
	for node_name in ["Visual", "Trail"]:
		var orb_part := projectile.get_node_or_null(node_name) as Node3D
		if orb_part != null:
			orb_part.hide()
	var source := projectile.source if is_instance_valid(projectile.source) else null
	var fx := Fx.make(projectile, projectile.global_position, Projectile.MAX_LIFETIME, source)
	if fx == null:
		return
	fx.name = "FountainShot"
	if _water_mesh == null:
		_water_mesh = SphereMesh.new()
		_water_mesh.radius = 0.5
		_water_mesh.height = 1.0
		_water_mesh.radial_segments = 8
		_water_mesh.rings = 4
	var color := projectile.color
	var drop := CombatFx.part(fx, _water_mesh, CombatFx.glow_material(color, 2.45))
	drop.scale = Vector3(0.32, 0.32, 0.71)
	var glint := CombatFx.glow_material(color.lerp(Color.WHITE, 0.35), 2.15, "dot", true)
	for i in 3:
		CombatFx.part(fx, CombatFx.quad(0.37 - i * 0.07), glint,
			Vector3(0.0, 0.0, 0.42 + i * 0.29))


class FountainRegenFx extends Fx:
	var radius := 0.85
	var _aura: Node3D

	func _ready() -> void:
		_aura = Node3D.new()
		add_child(_aura)
		var material := CombatFx.glow_material(REGEN_COLOR, 1.65, "dot", true)
		for i in 3:
			var angle := TAU * float(i) / 3.0
			var droplet := CombatFx.part(_aura, CombatFx.quad(0.35), material,
				Vector3(cos(angle) * radius, 0.25, sin(angle) * radius))
			droplet.scale = Vector3(0.63, 1.0, 1.0)
			var pulse := droplet.create_tween().set_loops().set_parallel()
			pulse.tween_property(droplet, "position:y", 0.93, 1.05).from(0.22).set_delay(i * 0.16)
			pulse.tween_method(func(alpha: float) -> void: droplet.set_instance_shader_parameter("fade", alpha),
				1.0, 0.0, 0.58).set_delay(0.47 + i * 0.16)

	func _on_stop(fade_time: float) -> void:
		_aura.visible = visible
		seen_by = Seen.FOG
		_aura.create_tween().tween_property(_aura, "scale", Vector3.ONE * 0.05, fade_time)
