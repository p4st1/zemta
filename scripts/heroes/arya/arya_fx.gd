class_name AryaFx
extends RefCounted
## Эффекты Арьи (только картинка; логика — в Arya):
##   dress_dagger() — снаряд атаки в виде кувыркающегося кинжала (крит — крупный и красный);
##   heal_flash()   — вспышка лечения волкодава на хозяине.
##   wolf_summon(), wolf_leave() — появление, уход и гибель волкодава.

const WOLF_MIST := Color(0.65, 0.79, 0.93)
const WOLF_DEATH := Color(0.89, 0.54, 0.31)


## Шарик-снаряд превращаем в кувыркающийся кинжал (усиленный — крупный и красный).
static func dress_dagger(projectile: Projectile, crit: bool) -> void:
	var sphere := projectile.get_node_or_null("Visual") as Node3D
	if sphere != null:
		sphere.visible = false
	var dagger := Node3D.new()
	var blade := AryaModel.mesh(AryaModel.box(Vector3(0.05, 0.02, 0.32)), Arya.CRIT_COLOR if crit else Arya.DAGGER_COLOR, Vector3(0, 0, -0.12), crit)
	var hilt := AryaModel.mesh(AryaModel.box(Vector3(0.12, 0.03, 0.04)), Arya.LEATHER_COLOR, Vector3(0, 0, 0.04))
	var grip := AryaModel.mesh(AryaModel.box(Vector3(0.035, 0.035, 0.12)), Arya.LEATHER_COLOR, Vector3(0, 0, 0.11))
	dagger.add_child(blade)
	dagger.add_child(hilt)
	dagger.add_child(grip)
	if crit:
		dagger.scale = Vector3.ONE * 1.7
	projectile.add_child(dagger)
	var tween := dagger.create_tween().set_loops()
	tween.tween_property(dagger, "rotation:x", -TAU, 0.25).from(0.0)


## Зелёное кольцо поднимается по хозяину, когда волкодав его лечит.
static func heal_flash(master: Hero) -> void:
	var ring := MeshInstance3D.new()
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.55
	mesh.outer_radius = 0.65
	ring.mesh = mesh
	var material := StandardMaterial3D.new()
	material.albedo_color = Color(0.4, 1.0, 0.5, 0.8)
	material.emission_enabled = true
	material.emission = Color(0.4, 1.0, 0.5)
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	ring.material_override = material
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	master.add_child(ring)
	ring.position.y = 0.2
	var tween := ring.create_tween().set_parallel()
	tween.tween_property(ring, "position:y", 1.6, 0.6)
	tween.tween_property(ring, "scale", Vector3.ONE * 0.4, 0.6)
	tween.tween_property(material, "albedo_color:a", 0.0, 0.6)
	tween.chain().tween_callback(ring.queue_free)


## Холодная дымка собирается вокруг нового волкодава, от земли расходится кольцо.
static func wolf_summon(wolf: Unit) -> void:
	var fx := _wolf_burst(wolf, "WolfSummon", 0.95)
	if fx == null:
		return
	var team_color := _wolf_team_color(wolf)
	CombatFx.ground_ring(fx, Vector3.UP * 0.12, team_color, 0.34, 1.15, 0.5, 0.02)
	CombatFx.flash(fx, Vector3.UP * 0.4, WOLF_MIST, 1.65, 2.45, 0.33)
	_wolf_mist(fx, 16, 0.60, 0.74)
	var light := CombatFx.part(fx, CombatFx.beam_mesh(),
		CombatFx.glow_material(WOLF_MIST, 1.35, "beam"), Vector3.UP * 0.57)
	light.scale = Vector3(0.50, 0.5, 0.50)
	light.create_tween().tween_property(light, "scale", Vector3(0.18, 0.66, 0.18), 0.5) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	CombatFx.fade(light, 0.35, 0.12)


## По времени волкодав растворяется в дымке. При гибели сохраняется анимация падения.
static func wolf_leave(wolf: Unit, killed: bool) -> void:
	var fx := _wolf_burst(wolf, "WolfDeath" if killed else "WolfLeave", 1.0)
	if fx == null:
		return
	var team_color := _wolf_team_color(wolf)
	if killed:
		CombatFx.flash(fx, Vector3.UP * 0.55, WOLF_DEATH, 1.3, 2.9, 0.15)
		CombatFx.ground_ring(fx, Vector3.UP * 0.10, team_color, 0.45, 0.95, 0.24, 0.0)
		CombatFx.sparks(fx, Vector3.UP * 0.45, Vector3.UP, WOLF_DEATH, 14, 1.15, 145.0)
		return
	CombatFx.ground_ring(fx, Vector3.UP * 0.10, team_color, 1.08, 0.35, 0.53, 0.0)
	_wolf_mist(fx, 22, 0.78, 0.52)
	var visual := wolf.get_node_or_null("Visual") as Node3D
	if visual == null:
		return
	var dissolve := visual.create_tween().set_parallel()
	for child in visual.find_children("*", "MeshInstance3D", true, false):
		dissolve.tween_property(child, "transparency", 1.0, 0.68).set_trans(Tween.TRANS_SINE)


static func _wolf_burst(wolf: Unit, fx_name: String, life: float) -> Fx:
	if not is_instance_valid(wolf) or not wolf.is_inside_tree():
		return null
	var fx := Fx.make(wolf.get_parent(), Terrain.on_ground(wolf.global_position), life, wolf)
	if fx != null:
		fx.name = fx_name
	return fx


static func _wolf_mist(fx: Fx, amount: int, duration: float, burst: float) -> void:
	var fog := CombatFx.particles(fx, CombatFx.rising_process(),
		CombatFx.glow_material(WOLF_MIST, 1.55, "dot", true), CombatFx.quad(0.48), amount, duration, burst)
	fog.position.y = 0.26


static func _wolf_team_color(wolf: Unit) -> Color:
	return Color(0.40, 0.85, 0.40) if wolf.team == Unit.Team.DAWN else Color(0.90, 0.35, 0.30)
