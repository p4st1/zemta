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
	saturation = 1.06,
	brightness = 1.0,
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
	sun_energy = 0.65,
	fill_color = Color(0.32, 0.38, 0.78),
	fill_energy = 0.22,
	ambient_color = Color(0.34, 0.40, 0.66),
	ambient_energy = 0.55,
	fog_color = Color(0.12, 0.14, 0.27),
	saturation = 0.82,
	brightness = 0.9,
	vignette = Color(0.0, 0.02, 0.09, 0.62),
	motes = Color(0.72, 1.0, 0.45),
}
const ENVIRONMENT: Environment = preload("res://scenes/map/environment.tres")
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
## Небо днём — как в environment.tres; ночью — к NIGHT_SKY_*.
var _day_sky_top := Color.WHITE
var _day_sky_horizon := Color.WHITE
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

## Окружение — из scenes/map/environment.tres (правится в редакторе: небо, тонмаппинг,
## SSAO, свечение, дымка, контраст). Цвета рассеянного света и дымки, насыщенность,
## яркость и цвета неба в файле — для дня Зари; в игре их ведёт настроение (_apply_mood).
## Копия: файл в игре не меняется.
func _build_environment() -> void:
	environment = ENVIRONMENT.duplicate(true)
	_sky_material = environment.sky.sky_material as ProceduralSkyMaterial
	_day_sky_top = _sky_material.sky_top_color
	_day_sky_horizon = _sky_material.sky_horizon_color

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
	sun.shadow_blur = 1.0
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
		_sky_material.sky_top_color = _day_sky_top.lerp(NIGHT_SKY_TOP, night)
		_sky_material.sky_horizon_color = _day_sky_horizon.lerp(NIGHT_SKY_HORIZON, night)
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
