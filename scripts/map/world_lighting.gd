class_name WorldLighting
extends Node3D
## Свет и атмосфера карты: небо, солнце, мягкая подсветка теней, цветокоррекция,
## виньетка по краям экрана и летающие в воздухе частицы.
##
## Настроение сторон: над Зарёй — тёплый золотистый день с пыльцой в воздухе,
## над Мглой — холодные лиловые сумерки с блуждающими огоньками. Настроение плавно
## перетекает за камерой: зависит от точки, на которую она смотрит.
##
## Ночью (DayNight) поверх настроения сторон — лунный свет: тусклое холодное «солнце»,
## тёмное небо, глубже виньетка, вместо пыльцы — светлячки. Кристаллы башен и эффекты
## способностей ночью заметнее.
##
## Использование:
##   var lighting := WorldLighting.new()
##   add_child(lighting)
##   lighting.camera_rig = camera_rig   # без него — всегда настроение Зари

## Настроение стороны. Цвета — в sRGB, как и всё остальное в коде.
const DAWN_MOOD := {
	sun_color = Color(1.0, 0.93, 0.80),
	sun_energy = 1.5,
	fill_color = Color(0.60, 0.72, 0.95),
	fill_energy = 0.25,
	ambient_color = Color(0.66, 0.74, 0.88),
	ambient_energy = 0.62,
	fog_color = Color(0.85, 0.82, 0.72),
	saturation = 1.15,
	brightness = 1.04,
	vignette = Color(0.14, 0.08, 0.02, 0.32),
	motes = Color(1.0, 0.86, 0.48),
}
const DUSK_MOOD := {
	sun_color = Color(0.84, 0.86, 1.0),
	sun_energy = 1.25,
	fill_color = Color(0.62, 0.55, 0.92),
	fill_energy = 0.3,
	ambient_color = Color(0.56, 0.56, 0.80),
	ambient_energy = 0.6,
	fog_color = Color(0.45, 0.43, 0.62),
	saturation = 1.05,
	brightness = 0.97,
	vignette = Color(0.05, 0.02, 0.12, 0.45),
	motes = Color(0.72, 0.55, 1.0),
}
## Ночь: одна на обе стороны, накладывается на настроение стороны по DayNight.
const NIGHT_MOOD := {
	sun_color = Color(0.58, 0.68, 1.0),
	sun_energy = 0.5,
	fill_color = Color(0.32, 0.38, 0.78),
	fill_energy = 0.22,
	ambient_color = Color(0.34, 0.40, 0.66),
	ambient_energy = 0.42,
	fog_color = Color(0.12, 0.14, 0.27),
	saturation = 0.82,
	brightness = 0.8,
	vignette = Color(0.0, 0.02, 0.09, 0.62),
	motes = Color(0.72, 1.0, 0.45),
}
const DAY_SKY_TOP := Color(0.30, 0.47, 0.76)
const DAY_SKY_HORIZON := Color(0.86, 0.80, 0.70)
const NIGHT_SKY_TOP := Color(0.03, 0.05, 0.13)
const NIGHT_SKY_HORIZON := Color(0.12, 0.14, 0.26)
## Ширина полосы перехода между настроениями (по расстоянию от диагонали карты).
const MOOD_BLEND := 22.0
## Как быстро настроение догоняет камеру (долей в секунду).
const MOOD_SPEED := 0.8
## Высота, на которой летают частицы.
const MOTE_HEIGHT := 2.5

const MOTE_COUNT := 140
const MOTE_AREA := Vector3(46.0, 5.0, 34.0)

var camera_rig: CameraRig = null
var environment: Environment = null
var sun: DirectionalLight3D = null
## Слабый свет без теней с другой стороны: подсвечивает тени цветом неба.
var fill: DirectionalLight3D = null

## 0 — Заря, 1 — Мгла (сглаженное значение).
var mood := 0.0
## 0 — день, 1 — ночь (из часов матча).
var night := 0.0

var _sky_material: ProceduralSkyMaterial = null
var _vignette: ShaderMaterial = null
var _motes: GPUParticles3D = null
var _mote_material: StandardMaterial3D = null


func _ready() -> void:
	_build_environment()
	_build_lights()
	_build_vignette()
	_build_motes()
	night = DayNight.current_night_amount()
	_apply_mood(mood)


func _process(delta: float) -> void:
	var focus := camera_rig.global_position if camera_rig != null else Vector3.ZERO
	mood = move_toward(mood, mood_at(focus), MOOD_SPEED * delta)
	night = DayNight.current_night_amount()
	_apply_mood(mood)
	if _motes != null:
		_motes.global_position = Vector3(focus.x, MOTE_HEIGHT, focus.z)


## Настроение в точке: 0 — сторона Зари (z > x), 1 — сторона Мглы.
static func mood_at(point: Vector3) -> float:
	return smoothstep(-MOOD_BLEND, MOOD_BLEND, point.x - point.z)


# --- Окружение ----------------------------------------------------------------------------

func _build_environment() -> void:
	var sky_material := ProceduralSkyMaterial.new()
	_sky_material = sky_material
	sky_material.sky_top_color = DAY_SKY_TOP
	sky_material.sky_horizon_color = DAY_SKY_HORIZON
	sky_material.sky_curve = 0.12
	sky_material.ground_horizon_color = Color(0.50, 0.50, 0.44)
	sky_material.ground_bottom_color = Color(0.20, 0.22, 0.18)
	sky_material.sun_angle_max = 20.0

	var sky := Sky.new()
	sky.sky_material = sky_material

	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	environment.sky = sky
	# Рассеянный свет — смесь неба и своего цвета: тени получаются цветными, а не серыми.
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY

	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 1.05
	environment.tonemap_white = 6.0

	# Мягкие тени в щелях, у подножий и под кронами.
	environment.ssao_enabled = true
	environment.ssao_radius = 1.8
	environment.ssao_intensity = 2.0
	environment.ssao_power = 1.6
	environment.ssao_detail = 0.6
	environment.ssao_light_affect = 0.15

	# Свечение: кристаллы, снаряды, эффекты способностей, огоньки в воздухе.
	environment.glow_enabled = true
	environment.glow_intensity = 0.55
	environment.glow_strength = 1.0
	environment.glow_bloom = 0.04
	environment.glow_hdr_threshold = 1.0
	environment.glow_blend_mode = Environment.GLOW_BLEND_MODE_SCREEN
	environment.set_glow_level(2, 1.0)
	environment.set_glow_level(3, 0.6)
	environment.set_glow_level(5, 0.3)

	# Дымка вдали: на высоких зумах край экрана слегка тонет в цвете настроения.
	environment.fog_enabled = true
	environment.fog_density = 0.0014
	environment.fog_sky_affect = 0.3
	environment.fog_aerial_perspective = 0.15

	environment.adjustment_enabled = true
	environment.adjustment_contrast = 1.08

	var world_environment := WorldEnvironment.new()
	world_environment.name = "WorldEnvironment"
	world_environment.environment = environment
	add_child(world_environment)


func _build_lights() -> void:
	# Солнце пониже и сбоку — длинные тени, объёмные кроны.
	sun = DirectionalLight3D.new()
	sun.name = "Sun"
	sun.rotation_degrees = Vector3(-48.0, 38.0, 0.0)
	sun.shadow_enabled = true
	sun.shadow_blur = 1.8
	sun.shadow_opacity = 0.85
	sun.light_angular_distance = 1.5
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
	sun.directional_shadow_max_distance = 90.0
	add_child(sun)

	fill = DirectionalLight3D.new()
	fill.name = "Fill"
	fill.rotation_degrees = Vector3(-35.0, 38.0 + 180.0, 0.0)
	fill.shadow_enabled = false
	fill.light_specular = 0.0
	add_child(fill)


func _apply_mood(t: float) -> void:
	var m := _blend(_blend(DAWN_MOOD, DUSK_MOOD, t), NIGHT_MOOD, night)
	sun.light_color = m.sun_color
	sun.light_energy = m.sun_energy
	fill.light_color = m.fill_color
	fill.light_energy = m.fill_energy
	environment.ambient_light_color = m.ambient_color
	environment.ambient_light_energy = m.ambient_energy
	environment.fog_light_color = m.fog_color
	environment.adjustment_saturation = m.saturation
	environment.adjustment_brightness = m.brightness
	if _sky_material != null:
		_sky_material.sky_top_color = DAY_SKY_TOP.lerp(NIGHT_SKY_TOP, night)
		_sky_material.sky_horizon_color = DAY_SKY_HORIZON.lerp(NIGHT_SKY_HORIZON, night)
	if _vignette != null:
		_vignette.set_shader_parameter("tint", m.vignette)
	if _mote_material != null:
		var color: Color = m.motes
		_mote_material.albedo_color = color
		_mote_material.emission = color
		# Огоньки Мглы светятся ярче пыльцы Зари, светлячки ночью — ярче всех.
		_mote_material.emission_energy_multiplier = lerpf(lerpf(1.2, 3.0, t), 4.0, night)


## Смесь двух настроений: цвета и числа — по t.
static func _blend(a: Dictionary, b: Dictionary, t: float) -> Dictionary:
	var result := {}
	for key: String in a:
		if a[key] is Color:
			result[key] = (a[key] as Color).lerp(b[key], t)
		else:
			result[key] = lerpf(a[key], b[key], t)
	return result


# --- Виньетка -----------------------------------------------------------------------------

## Затемнение по краям экрана — под интерфейсом, поверх мира.
func _build_vignette() -> void:
	var shader := Shader.new()
	shader.code = """
shader_type canvas_item;
uniform vec4 tint : source_color = vec4(0.0, 0.0, 0.0, 0.4);
void fragment() {
	vec2 uv = UV - 0.5;
	uv.x *= 1.25;
	float v = smoothstep(0.32, 0.85, length(uv));
	COLOR = vec4(tint.rgb, tint.a * v);
}
"""
	_vignette = ShaderMaterial.new()
	_vignette.shader = shader

	var layer := CanvasLayer.new()
	layer.name = "Vignette"
	layer.layer = -1
	add_child(layer)
	var rect := ColorRect.new()
	rect.material = _vignette
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	layer.add_child(rect)


# --- Частицы в воздухе --------------------------------------------------------------------

## Пыльца (Заря) или огоньки (Мгла), медленно плывущие вокруг точки камеры.
func _build_motes() -> void:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = MOTE_AREA * 0.5
	process.direction = Vector3(0.3, 1.0, 0.2)
	process.spread = 60.0
	process.initial_velocity_min = 0.1
	process.initial_velocity_max = 0.35
	process.gravity = Vector3(0.0, 0.02, 0.0)
	process.turbulence_enabled = true
	process.turbulence_noise_strength = 0.6
	process.turbulence_noise_scale = 6.0
	process.turbulence_influence_min = 0.05
	process.turbulence_influence_max = 0.15
	process.scale_min = 0.6
	process.scale_max = 1.4
	# Плавно появляются и исчезают.
	var alpha := Gradient.new()
	alpha.set_color(0, Color(1, 1, 1, 0))
	alpha.set_color(1, Color(1, 1, 1, 0))
	alpha.add_point(0.2, Color(1, 1, 1, 1))
	alpha.add_point(0.8, Color(1, 1, 1, 1))
	var ramp := GradientTexture1D.new()
	ramp.gradient = alpha
	process.color_ramp = ramp

	_mote_material = StandardMaterial3D.new()
	_mote_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_mote_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_mote_material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	_mote_material.vertex_color_use_as_albedo = true
	_mote_material.emission_enabled = true
	_mote_material.albedo_texture = _soft_dot_texture()

	var quad := QuadMesh.new()
	quad.size = Vector2(0.22, 0.22)
	quad.material = _mote_material

	_motes = GPUParticles3D.new()
	_motes.name = "Motes"
	_motes.amount = MOTE_COUNT
	_motes.lifetime = 7.0
	_motes.preprocess = 7.0
	_motes.process_material = process
	_motes.draw_pass_1 = quad
	_motes.local_coords = false
	_motes.visibility_aabb = AABB(-MOTE_AREA, MOTE_AREA * 2.0)
	_motes.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_motes.position.y = MOTE_HEIGHT
	add_child(_motes)


## Мягкая круглая точка для частицы.
static func _soft_dot_texture() -> GradientTexture2D:
	var gradient := Gradient.new()
	gradient.set_color(0, Color(1, 1, 1, 1))
	gradient.set_color(1, Color(1, 1, 1, 0))
	gradient.add_point(0.35, Color(1, 1, 1, 0.8))
	var texture := GradientTexture2D.new()
	texture.gradient = gradient
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(0.5, 0.5)
	texture.fill_to = Vector2(1.0, 0.5)
	texture.width = 32
	texture.height = 32
	return texture
