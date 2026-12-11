class_name AryaFx
extends RefCounted
## Эффекты Арьи (только картинка; логика — в Arya):
##   dress_dagger() — снаряд атаки в виде кувыркающегося кинжала (крит — крупный и красный);
##   heal_flash()   — вспышка лечения волкодава на хозяине.
##   wolf_summon(), wolf_leave() — появление, уход и гибель волкодава.
##   faces_mark(), faces_steal(), faces_borrowed(), faces_restore() — стадии R.
##   water_dance() — лёгкие брызги под ногами при беге.

const WOLF_MIST := Color(0.65, 0.79, 0.93)
const WOLF_DEATH := Color(0.89, 0.54, 0.31)
const FACES_MARK_COLOR := Color(0.90, 0.67, 1.0)
const FACES_BORROWED_COLOR := Color(0.59, 0.31, 0.94)
const FACE_TRANSFER_TIME := 0.54
const WATER_DANCE_META := &"arya_water_dance_fx"

static var _water_step_process: ParticleProcessMaterial


## Пока действует пассивка, один эффект на героя. При её утрате вызывающий код зовёт stop().
static func water_dance(arya: Hero) -> Fx:
	if not is_instance_valid(arya) or not arya.is_inside_tree():
		return null
	var existing: Variant = arya.get_meta(WATER_DANCE_META) if arya.has_meta(WATER_DANCE_META) else null
	if is_instance_valid(existing) and existing is Fx and not existing.is_stopping():
		return existing as Fx
	var fx := WaterDanceFx.new()
	fx.dancer = arya
	if fx.place_on(arya) == null:
		return null
	fx.name = "WaterDance"
	arya.set_meta(WATER_DANCE_META, fx)
	return fx


static func _water_steps() -> ParticleProcessMaterial:
	if _water_step_process == null:
		var process := ParticleProcessMaterial.new()
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		process.emission_box_extents = Vector3(0.30, 0.04, 0.26)
		process.direction = Vector3.UP
		process.spread = 65.0
		process.initial_velocity_min = 0.45
		process.initial_velocity_max = 1.65
		process.gravity = Vector3.DOWN * 5.2
		process.scale_min = 0.52
		process.scale_max = 1.18
		var gradient := Gradient.new()
		gradient.set_color(1, Color(1.0, 1.0, 1.0, 0.0))
		gradient.add_point(0.34, Color.WHITE)
		var ramp := GradientTexture1D.new()
		ramp.gradient = gradient
		process.color_ramp = ramp
		_water_step_process = process
	return _water_step_process


class WaterDanceFx extends Fx:
	const SPRAY_LIFE := 0.28
	var dancer: Hero
	var _spray: GPUParticles3D

	func _ready() -> void:
		var tint := Color(0.62, 0.89, 1.0, 0.76).lerp(CombatFx.team_color(dancer.team), 0.16)
		_spray = CombatFx.particles(self, AryaFx._water_steps(), CombatFx.glow_material(tint, 1.5, "dot", true),
			CombatFx.quad(0.24), 10, SPRAY_LIFE, 0.0)
		_spray.name = "FootSpray"
		_spray.one_shot = false
		_spray.emitting = false

	func _process(_delta: float) -> void:
		if is_stopping() or not is_instance_valid(dancer):
			return
		_spray.position.y = Terrain.height_at(dancer.global_position) - global_position.y + 0.12
		var walking := visible and dancer.is_walking()
		if _spray.emitting != walking:
			_spray.emitting = walking

	func stop(fade_time := 0.3, linger := 0.0) -> void:
		super.stop(fade_time, maxf(linger, SPRAY_LIFE))

	func _on_stop(_fade_time: float) -> void:
		seen_by = Seen.FOG
		_spray.visible = visible
		_spray.emitting = false
		if is_instance_valid(dancer) and dancer.has_meta(WATER_DANCE_META) and dancer.get_meta(WATER_DANCE_META) == self:
			dancer.remove_meta(WATER_DANCE_META)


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
	var team_color := CombatFx.team_color(wolf.team)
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
	var team_color := CombatFx.team_color(wolf.team)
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


## Одна печать под Арьей, пока она может украсть способности.
static func faces_mark(arya: Hero) -> Fx:
	return _faces_aura(arya, false)


## Три осколка у ног Арьи, пока действуют украденные способности.
static func faces_borrowed(arya: Hero) -> Fx:
	return _faces_aura(arya, true)


static func _faces_aura(arya: Hero, borrowed: bool) -> Fx:
	if not is_instance_valid(arya) or not arya.is_inside_tree():
		return null
	var fx := FacesAuraFx.new()
	fx.borrowed = borrowed
	fx.team_color = CombatFx.team_color(arya.team)
	if fx.place_on(arya) == null:
		return null
	fx.name = "FacesBorrowed" if borrowed else "FacesMark"
	return fx


## Осколки вылетают из жертвы и догоняют движущуюся Арью.
static func faces_steal(arya: Hero, victim: Unit) -> void:
	if not is_instance_valid(arya) or not arya.is_inside_tree() \
			or not is_instance_valid(victim) or not victim.is_inside_tree():
		return
	var origin := victim.global_position + Vector3.UP
	var fx := Fx.make(victim.get_parent(), origin, FACE_TRANSFER_TIME + 0.16)
	if fx == null:
		return
	fx.name = "FacesSteal"
	var initial_destination := arya.global_position + Vector3.UP
	var shard := CombatFx.glow_material(FACES_BORROWED_COLOR, 3.2, "star", true)
	for i in 3:
		var fragment := CombatFx.part(fx, CombatFx.quad(0.72 - i * 0.12), shard)
		fragment.position = Vector3(0.0, i * 0.13, 0.0)
	var transfer := fx.create_tween()
	transfer.tween_method(func(t: float) -> void:
		var destination := initial_destination
		if is_instance_valid(arya) and arya.is_inside_tree():
			destination = arya.global_position + Vector3.UP
		fx.global_position = origin.lerp(destination, t) + Vector3.UP * sin(PI * t) * 0.95
		for i in fx.get_child_count():
			var fragment := fx.get_child(i) as Node3D
			var trail := (origin - destination) * 0.065 * i * sin(t * PI)
			fragment.position = trail + Vector3.UP * (0.12 * i)
		, 0.0, 1.0, FACE_TRANSFER_TIME).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	transfer.tween_callback(func() -> void:
		CombatFx.flash(fx, Vector3.ZERO, FACES_MARK_COLOR, 1.08, 2.4, 0.14))
	for fragment: MeshInstance3D in fx.get_children():
		CombatFx.fade(fragment, 0.17, FACE_TRANSFER_TIME - 0.03)


## Когда свои способности возвращаются, печать распадается на короткие искры.
static func faces_restore(arya: Hero) -> void:
	if not is_instance_valid(arya) or not arya.is_inside_tree():
		return
	var fx := Fx.make(arya.get_parent(), Terrain.on_ground(arya.global_position), 0.84, arya)
	if fx == null:
		return
	fx.name = "FacesRestore"
	CombatFx.ground_ring(fx, Vector3.UP * 0.12, CombatFx.team_color(arya.team), 0.36, 1.3, 0.36, 0.0)
	CombatFx.flash(fx, Vector3.UP * 0.75, FACES_MARK_COLOR, 1.28, 2.3, 0.22)
	CombatFx.sparks(fx, Vector3.UP * 0.64, Vector3.UP, FACES_MARK_COLOR, 12, 0.85, 125.0)


class FacesAuraFx extends Fx:
	var borrowed := false
	var team_color := Color.WHITE
	var _seal: Node3D

	func _ready() -> void:
		_seal = Node3D.new()
		add_child(_seal)
		var ring := CombatFx.part(_seal, CombatFx.plane(), CombatFx.glow_material(team_color, 1.25, "ring"),
			Vector3.UP * 0.11)
		ring.scale = Vector3.ONE * 2.12
		if borrowed:
			var orbit := Node3D.new()
			_seal.add_child(orbit)
			var material := CombatFx.glow_material(FACES_BORROWED_COLOR, 2.7, "star", true)
			for i in 3:
				var angle := TAU * float(i) / 3.0
				CombatFx.part(orbit, CombatFx.quad(0.54), material,
					Vector3(cos(angle) * 0.95, 0.48, sin(angle) * 0.95))
			orbit.create_tween().set_loops().tween_property(orbit, "rotation:y", TAU, 2.6).from(0.0)
		else:
			var material := CombatFx.glow_material(FACES_MARK_COLOR, 2.7, "streak")
			for i in 4:
				var angle := float(i) * PI * 0.5 + PI * 0.25
				var stroke := CombatFx.part(_seal, CombatFx.plane(), material,
					Vector3(cos(angle) * 0.81, 0.13, sin(angle) * 0.81))
				stroke.scale = Vector3(0.25, 1.0, 1.02)
				stroke.rotation.y = -angle
			var points := CombatFx.glow_material(FACES_MARK_COLOR, 1.9, "star", true)
			for x in [-1.04, 1.04]:
				CombatFx.part(_seal, CombatFx.quad(0.37), points, Vector3(x, 0.22, 0.0))
		_seal.create_tween().tween_property(_seal, "scale", Vector3.ONE, 0.18).from(Vector3.ONE * 0.55)

	func _on_stop(fade_time: float) -> void:
		_seal.visible = visible
		seen_by = Seen.FOG
		_seal.create_tween().tween_property(_seal, "scale", Vector3.ONE * 0.06, fade_time) \
			.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
