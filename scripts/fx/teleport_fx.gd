class_name TeleportFx
extends Node3D
## Телепортация: круг света на земле, столб и огоньки, которые кружат и поднимаются.
## Ставится у героя и в точке прибытия; разгорается по мере подготовки (set_progress).
##
##   var fx := TeleportFx.spawn(parent, point, color)
##   fx.set_progress(0.5)   — каждый кадр подготовки (0..1)
##   fx.burst()             — переход состоялся: вспышка и затухание
##   fx.cancel()            — прервали: быстро гаснет

const ORB_COUNT := 3
const ORB_RADIUS := 1.15
const SPIN_SPEED := 2.2

var color := Color.WHITE
var progress := 0.0

var _ring: MeshInstance3D = null
var _glow: MeshInstance3D = null
var _beam: MeshInstance3D = null
var _orbs: Array[MeshInstance3D] = []
var _particles: GPUParticles3D = null
var _light: OmniLight3D = null
var _spin := 0.0
var _ending := false


static func spawn(parent: Node, point: Vector3, p_color: Color) -> TeleportFx:
	var fx := TeleportFx.new()
	fx.name = "TeleportFx"
	fx.color = p_color
	parent.add_child(fx)
	fx.global_position = Vector3(point.x, 0.0, point.z)
	return fx


func _ready() -> void:
	var bright := color.lerp(Color.WHITE, 0.3)
	_glow = _part(CombatFx._plane(), CombatFx.glow_material(color, 1.6, "dot"), Vector3(0, 0.06, 0))
	_ring = _part(CombatFx._plane(), CombatFx.glow_material(bright, 2.8, "ring"), Vector3(0, 0.08, 0))
	_beam = _part(CombatFx._beam_mesh(), CombatFx.glow_material(bright, 2.6, "beam"), Vector3(0, 3.0, 0))
	for k in ORB_COUNT:
		_orbs.append(_part(CombatFx._quad(0.5), CombatFx.glow_material(Color.WHITE.lerp(color, 0.5), 4.0, "dot", true), Vector3.ZERO))
	_particles = GPUParticles3D.new()
	_particles.amount = 24
	_particles.lifetime = 1.1
	_particles.local_coords = false
	_particles.process_material = CombatFx._rising_process()
	_particles.draw_pass_1 = CombatFx._quad(0.14)
	_particles.material_override = CombatFx.glow_material(bright, 3.0, "dot", true)
	_particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_particles.visibility_aabb = AABB(Vector3(-3, -1, -3), Vector3(6, 8, 6))
	_particles.position = Vector3(0, 0.2, 0)
	add_child(_particles)
	_light = OmniLight3D.new()
	_light.light_color = color
	_light.omni_range = 5.0
	_light.shadow_enabled = false
	_light.position = Vector3(0, 1.2, 0)
	add_child(_light)
	set_progress(0.0)


func _process(delta: float) -> void:
	if _ending:
		return
	_spin += delta * SPIN_SPEED * (1.0 + 1.5 * progress)
	var pulse := 1.0 + 0.06 * sin(_spin * 3.0)
	_ring.scale = Vector3.ONE * (2.4 - 0.5 * progress) * pulse
	_ring.rotation.y = _spin * 0.3
	for k in _orbs.size():
		var angle := _spin + TAU * k / _orbs.size()
		var radius := ORB_RADIUS * (1.0 - 0.35 * progress)
		var height := 0.3 + 2.2 * progress + 0.25 * sin(_spin * 2.0 + k)
		_orbs[k].position = Vector3(cos(angle) * radius, height, sin(angle) * radius)


## Насколько готов переход (0..1): всё разгорается.
func set_progress(value: float) -> void:
	progress = clampf(value, 0.0, 1.0)
	_glow.scale = Vector3.ONE * (1.6 + 1.2 * progress)
	_glow.set_instance_shader_parameter("fade", 0.35 + 0.65 * progress)
	_beam.scale = Vector3(0.5 + 0.4 * progress, 0.2 + 0.8 * progress, 0.5 + 0.4 * progress)
	_beam.set_instance_shader_parameter("fade", 0.3 + 0.7 * progress)
	for orb in _orbs:
		orb.set_instance_shader_parameter("fade", 0.5 + 0.5 * progress)
	_light.light_energy = 0.6 + 3.0 * progress
	_particles.amount_ratio = 0.3 + 0.7 * progress
	_particles.emitting = true


## Переход состоялся: вспышка, кольцо расходится, всё гаснет.
func burst() -> void:
	if _ending:
		return
	var bright := color.lerp(Color.WHITE, 0.4)
	CombatFx._ground_ring(self, global_position + Vector3(0, 0.1, 0), bright, 0.6, 4.2, 0.6, 0.0)
	CombatFx._flash(self, global_position + Vector3(0, 1.3, 0), bright, 3.2, 3.0, 0.4)
	CombatFx._light_flash(self, global_position + Vector3(0, 1.5, 0), color, 8.0, 7.0, 0.7)
	_end(0.5)


## Прервали: быстро гаснет.
func cancel() -> void:
	_end(0.25)


func _end(time: float) -> void:
	if _ending:
		return
	_ending = true
	_particles.emitting = false
	var tween := create_tween().set_parallel()
	tween.tween_method(_set_fade_all, 1.0, 0.0, time)
	tween.tween_property(_light, "light_energy", 0.0, time)
	tween.tween_property(_beam, "scale:y", _beam.scale.y * 1.6, time)
	tween.chain().tween_interval(0.8)
	tween.chain().tween_callback(queue_free)


func _set_fade_all(value: float) -> void:
	_glow.set_instance_shader_parameter("fade", value * (0.35 + 0.65 * progress))
	_beam.set_instance_shader_parameter("fade", value)
	_ring.set_instance_shader_parameter("fade", value)
	for orb in _orbs:
		orb.set_instance_shader_parameter("fade", value)


func _part(mesh: Mesh, material: Material, at: Vector3) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.position = at
	add_child(part)
	return part
