class_name CreepFx
extends RefCounted
## Смерть линейного крипа (VFX-17): «пыль и прах».
##
##   CreepFx.death(creep) — вызывать в начале Creep._on_death, пока крип на месте.
##
## Как выглядит (время — от смерти, совпадает с анимацией в Creep._on_death):
##   Creep.DEATH_HIT_TIME   тело ударяется о землю: низкое облачко пыли расходится по земле;
##   …                      тело лежит;
##   Creep.DISSOLVE_START   тело оседает и рассыпается: из него поднимаются хлопья праха
##                          (серые с оттенком команды) и несколько тусклых искр цвета команды;
##   + Creep.DISSOLVE_TIME  тела нет: на земле тёмная кучка пепла, она тает, прах догорает.
##
## В реке (тело под водой) вместо пыли — брызги и круг по воде, прах поднимается от поверхности,
## пятна пепла нет (под водой его не видно).
##
## Тихий фоновый эффект: на линии одновременно умирает до 8–12 крипов.
## ~32 частицы на крипа, все ресурсы общие (кэш): пыль одна на всех, прах и искры — по команде.

## Пыль от падения — цвет утоптанной земли, полупрозрачная.
const DUST_COLOR := Color(0.74, 0.67, 0.56, 0.72)
## Прах: серый пепел, на четверть подкрашенный цветом команды.
const ASH_GREY := Color(0.58, 0.56, 0.55)
const ASH_TEAM_TINT := 0.25
const ASH_ALPHA := 0.75
## Кучка пепла на земле: остаётся, когда тело исчезло, и тает.
const PILE_COLOR := Color(0.30, 0.28, 0.27, 0.55)
const PILE_FADE_TIME := 0.7
## Искры праха — цвет отделки доспехов команды (Creep.TEAM_COLORS.trim), без яркого свечения.
const EMBER_ENERGY := 1.3

## Где лежит тело в координатах крипа: падает ничком вперёд (-Z), рост около 1,5 м.
const BODY_CENTER := Vector3(0.0, 0.12, -0.72)
const BODY_EXTENTS := Vector3(0.24, 0.08, 0.62)

## Брызги и круги по воде, если крип умер в реке.
const SPLASH_COLOR := Color(0.80, 0.92, 1.0, 0.8)
## Рябь: тусклая, кольцо на воде светится сложением цветов — яркое читается как пузырь.
const RIPPLE_COLOR := Color(0.30, 0.42, 0.48, 0.32)
const SPLASH_AMOUNT := 16

const DUST_AMOUNT := 12
const ASH_AMOUNT := 22
const EMBER_AMOUNT := 6

static var _dust_material: StandardMaterial3D
static var _pile_material: StandardMaterial3D
static var _dust_process: ParticleProcessMaterial
static var _ash_materials := {}
static var _ash_processes := {}
static var _ember_process: ParticleProcessMaterial
static var _splash_material: StandardMaterial3D
static var _splash_process: ParticleProcessMaterial


static func death(creep: Creep) -> void:
	if not is_instance_valid(creep) or not creep.is_inside_tree():
		return
	var lifetime := Creep.DISSOLVE_START + Creep.DISSOLVE_TIME + 1.0
	var fx := Fx.make(creep.get_parent(), Terrain.on_ground(creep.global_position), lifetime, creep)
	if fx == null:
		return
	fx.name = "CreepDeath"
	# Повёрнут как крип: тело ляжет вдоль его -Z.
	fx.rotation.y = creep.global_rotation.y
	var team := creep.team
	# Высота воды над дном в точке смерти (0 — суша).
	var depth := water_depth(fx.global_position)
	var tween := fx.create_tween()
	tween.tween_interval(Creep.DEATH_HIT_TIME)
	if depth > 0.0:
		tween.tween_callback(_splash.bind(fx, depth))
	else:
		tween.tween_callback(_dust.bind(fx))
	tween.tween_interval(Creep.DISSOLVE_START - Creep.DEATH_HIT_TIME)
	tween.tween_callback(_ash.bind(fx, team, depth))
	if depth <= 0.0:
		tween.tween_interval(Creep.DISSOLVE_TIME * 0.5)
		tween.tween_callback(_pile.bind(fx))


## Глубина воды над землёй в точке (0 — не в реке или на мелком берегу, где вода не покрывает).
static func water_depth(point: Vector3) -> float:
	if not MapLayout.is_in_river(point):
		return 0.0
	return maxf(MapBuilder.Y_RIVER - Terrain.height_at(point), 0.0)


## Тело падает в воду: брызги вверх и круг по воде.
static func _splash(fx: Fx, depth: float) -> void:
	var surface := Vector3(BODY_CENTER.x, depth + 0.02, BODY_CENTER.z)
	var drops := CombatFx.particles(fx, _splash_steps(), _splash_mat(), CombatFx.quad(0.2),
		SPLASH_AMOUNT, 0.55, 0.95)
	drops.name = "Splash"
	drops.position = surface
	CombatFx.free_after(drops, 0.7)
	CombatFx.ground_ring(fx, surface, RIPPLE_COLOR, 0.4, 1.0, 0.5, 0.0)


## Облачко пыли от удара тела о землю: стелется в стороны и оседает.
static func _dust(fx: Fx) -> void:
	var dust := CombatFx.particles(fx, _dust_steps(), _dust_mat(), CombatFx.quad(0.7),
		DUST_AMOUNT, 0.8, 0.95)
	dust.name = "Dust"
	dust.position = BODY_CENTER + Vector3.DOWN * 0.08
	CombatFx.free_after(dust, 0.8)


## Тело рассыпается: хлопья праха тянутся вверх всё время, пока оно оседает.
## В реке прах выходит из-под воды: источник на поверхности, плюс тихий круг по воде.
static func _ash(fx: Fx, team: Unit.Team, depth: float) -> void:
	var from := BODY_CENTER
	if depth > 0.0:
		from.y = depth + 0.05
		CombatFx.ground_ring(fx, Vector3(BODY_CENTER.x, depth + 0.02, BODY_CENTER.z), RIPPLE_COLOR * Color(1, 1, 1, 0.7),
			0.25, 0.7, Creep.DISSOLVE_TIME, 0.0)
	var ash := CombatFx.particles(fx, _ash_steps(team), _ash_mat(team), CombatFx.quad(0.2),
		ASH_AMOUNT, 0.95, 0.25)
	ash.name = "Ash"
	ash.position = from
	CombatFx.free_after(ash, Creep.DISSOLVE_TIME + 1.0)
	var trim: Color = Creep.TEAM_COLORS[team].trim
	var embers := CombatFx.particles(fx, _embers(), CombatFx.glow_material(trim, EMBER_ENERGY, "dot", true),
		CombatFx.quad(0.09), EMBER_AMOUNT, 0.85, 0.35)
	embers.name = "Embers"
	embers.position = from
	CombatFx.free_after(embers, Creep.DISSOLVE_TIME + 1.0)


## Тёмное пятно пепла там, где лежало тело: проявляется, пока тело сжимается, потом тает.
static func _pile(fx: Fx) -> void:
	var pile := CombatFx.part(fx, CombatFx.plane(), _pile_mat(), Vector3(0.0, 0.05, BODY_CENTER.z))
	pile.name = "AshPile"
	pile.scale = Vector3(0.75, 1.0, 1.05)
	pile.transparency = 1.0
	var tween := pile.create_tween()
	tween.tween_property(pile, "transparency", 0.0, Creep.DISSOLVE_TIME * 0.5)
	tween.tween_property(pile, "transparency", 1.0, PILE_FADE_TIME).set_ease(Tween.EASE_IN)
	tween.tween_callback(pile.queue_free)


# --- Кэш ------------------------------------------------------------------------------

## Полупрозрачные мягкие пятна (пыль, прах): не светятся, а закрывают фон.
static func _soft_material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.vertex_color_use_as_albedo = true
	material.albedo_color = color
	material.albedo_texture = CombatFx.mask_texture("dot")
	material.disable_receive_shadows = true
	material.cull_mode = BaseMaterial3D.CULL_DISABLED
	return material


static func _dust_mat() -> StandardMaterial3D:
	if _dust_material == null:
		_dust_material = _soft_material(DUST_COLOR)
	return _dust_material


static func _splash_mat() -> StandardMaterial3D:
	if _splash_material == null:
		_splash_material = _soft_material(SPLASH_COLOR)
	return _splash_material


static func _pile_mat() -> StandardMaterial3D:
	if _pile_material == null:
		_pile_material = _soft_material(PILE_COLOR)
		# Лежит на земле, а не смотрит в камеру.
		_pile_material.billboard_mode = BaseMaterial3D.BILLBOARD_DISABLED
	return _pile_material


static func _ash_mat(team: Unit.Team) -> StandardMaterial3D:
	if not _ash_materials.has(team):
		var trim: Color = Creep.TEAM_COLORS[team].trim
		var color := ASH_GREY.lerp(trim, ASH_TEAM_TINT)
		color.a = ASH_ALPHA
		_ash_materials[team] = _soft_material(color)
	return _ash_materials[team]


## Прозрачность от 0 → 1 → 0: частица проявляется, держится и тает (без вспышки в начале).
static func _swell_ramp(peak: float) -> GradientTexture1D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 0))
	gradient.set_color(1, Color(1, 1, 1, 0))
	gradient.add_point(peak, Color.WHITE)
	var ramp := GradientTexture1D.new()
	ramp.gradient = gradient
	return ramp


static func _grow_curve(from: float, to: float) -> CurveTexture:
	var curve := Curve.new()
	curve.add_point(Vector2(0.0, from))
	curve.add_point(Vector2(1.0, to))
	var texture := CurveTexture.new()
	texture.curve = curve
	return texture


static func _dust_steps() -> ParticleProcessMaterial:
	if _dust_process == null:
		var process := ParticleProcessMaterial.new()
		# Из-под всего тела, в стороны и чуть вверх; быстро тормозит — стелется по земле.
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		process.emission_box_extents = Vector3(BODY_EXTENTS.x, 0.02, BODY_EXTENTS.z * 0.8)
		process.direction = Vector3.UP
		process.spread = 80.0
		process.initial_velocity_min = 1.6
		process.initial_velocity_max = 3.0
		process.gravity = Vector3.DOWN * 0.6
		process.damping_min = 3.5
		process.damping_max = 5.0
		process.scale_min = 0.7
		process.scale_max = 1.2
		process.scale_curve = _grow_curve(0.55, 1.5)
		process.color_ramp = _swell_ramp(0.15)
		_dust_process = process
	return _dust_process


static func _splash_steps() -> ParticleProcessMaterial:
	if _splash_process == null:
		var process := ParticleProcessMaterial.new()
		# Капли из-под всего тела вверх и в стороны, тяжёлые — быстро падают обратно.
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		process.emission_box_extents = Vector3(BODY_EXTENTS.x, 0.02, BODY_EXTENTS.z * 0.8)
		process.direction = Vector3.UP
		process.spread = 35.0
		process.initial_velocity_min = 2.2
		process.initial_velocity_max = 3.6
		process.gravity = Vector3.DOWN * 12.0
		process.scale_min = 0.6
		process.scale_max = 1.3
		process.color_ramp = _swell_ramp(0.1)
		_splash_process = process
	return _splash_process


static func _ash_steps(team: Unit.Team) -> ParticleProcessMaterial:
	if not _ash_processes.has(team):
		var process := ParticleProcessMaterial.new()
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		process.emission_box_extents = BODY_EXTENTS
		process.direction = Vector3.UP
		process.spread = 25.0
		process.initial_velocity_min = 0.35
		process.initial_velocity_max = 0.9
		# Лёгкий восходящий поток и разлёт в стороны, как пепел над костром.
		process.gravity = Vector3.UP * 0.35
		process.damping_min = 0.4
		process.damping_max = 0.8
		process.angle_min = -180.0
		process.angle_max = 180.0
		process.angular_velocity_min = -120.0
		process.angular_velocity_max = 120.0
		process.scale_min = 0.6
		process.scale_max = 1.3
		process.scale_curve = _grow_curve(1.0, 0.45)
		process.color_ramp = _swell_ramp(0.2)
		_ash_processes[team] = process
	return _ash_processes[team]


static func _embers() -> ParticleProcessMaterial:
	if _ember_process == null:
		var process := ParticleProcessMaterial.new()
		process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		process.emission_box_extents = BODY_EXTENTS
		process.direction = Vector3.UP
		process.spread = 18.0
		process.initial_velocity_min = 0.7
		process.initial_velocity_max = 1.4
		process.gravity = Vector3.UP * 0.2
		process.damping_min = 0.6
		process.damping_max = 1.0
		process.scale_min = 0.7
		process.scale_max = 1.2
		process.color_ramp = _swell_ramp(0.25)
		_ember_process = process
	return _ember_process
