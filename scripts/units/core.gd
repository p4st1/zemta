class_name Core
extends Unit
## Трон — главное здание команды. Разрушен трон — команда проиграла.
##
## Правила:
##   • Неуязвим, пока жив хотя бы один страж трона (башня CORE_GUARD).
##   • Сам не атакует, но медленно восстанавливает здоровье.
##
## Сигнал destroyed(team) ловит Game и объявляет победителя.

signal destroyed(team: Unit.Team)

const MAX_HEALTH := 4500.0
const ARMOR := 15.0
const HEALTH_REGEN := 3.0
const CRYSTAL_HEIGHT := 5.6

## Стражи трона. Пока жив ЛЮБОЙ из них — трон неуязвим.
var guards: Array[Tower] = []

var _protection: Modifier = null
var _crystal: Node3D = null
var _light: OmniLight3D = null
var _visual: Node3D = null
## Вращающиеся кольца вокруг кристалла.
var _rings: Array[Node3D] = []
## Обелиски по углам (падают при разрушении) и их кристаллы.
var _pillars: Array[Node3D] = []
var _altar: Node3D = null
var _rune: MeshInstance3D = null


static func create(p_team: Unit.Team, p_guards: Array[Tower]) -> Core:
	var core := Core.new()
	core.team = p_team
	core.kind = Kind.BUILDING
	core.position = MapLayout.get_core_position(p_team)
	core.unit_name = "Трон Зари" if p_team == Unit.Team.DAWN else "Трон Мглы"
	core.name = "Core_Dawn" if p_team == Unit.Team.DAWN else "Core_Dusk"
	core.base_max_health = MAX_HEALTH
	core.base_health_regen = HEALTH_REGEN
	core.base_armor = ARMOR
	core.base_magic_resist = 0.0
	core.base_damage_min = 0.0
	core.base_damage_max = 0.0
	core.collision_radius = MapBuilder.CORE_FOOTPRINT
	core.guards = p_guards
	return core


func _ready() -> void:
	super()
	add_to_group("cores")
	for guard in guards:
		guard.died.connect(func(_unit: Unit, _killer: Unit) -> void: _update_protection())
	_build_visual()
	_update_protection()


func _process(delta: float) -> void:
	if _crystal != null and not is_dead:
		_crystal.rotate_y(delta * 0.5)
		var t := Time.get_ticks_msec() * 0.0015
		_crystal.position.y = CRYSTAL_HEIGHT + sin(t) * 0.25
		_light.light_energy = 1.5 + sin(t * 2.0) * 0.3
		for i in _rings.size():
			_rings[i].rotate_y(delta * (0.7 if i == 0 else -0.5))
			_rings[i].position.y = _crystal.position.y


# --- Защита -------------------------------------------------------------------

func is_protected() -> bool:
	for guard in guards:
		if not guard.is_dead:
			return true
	return false


func _update_protection() -> void:
	if is_dead:
		return
	if is_protected() and _protection == null:
		_protection = Modifier.invulnerable(self).named("Защита трона")
		_protection.apply_to(self)
	elif not is_protected() and _protection != null:
		remove_modifier(_protection)
		_protection = null


# --- Разрушение -----------------------------------------------------------------

func _on_death(_killer: Unit) -> void:
	_protection = null
	remove_from_group("units")
	BuildingFx.collapse(self)
	_shatter()
	destroyed.emit(team)


## Трон рушится: кристалл взрывается осколками, кольца падают, обелиски валятся наружу,
## алтарь разлетается камнями, поднимается столб пыли.
func _shatter() -> void:
	var s := BuildingKit.style(team)
	var color: Color = s.crystal
	if _light != null:
		var light_tween := create_tween()
		light_tween.tween_property(_light, "light_energy", 6.0, 0.15)
		light_tween.tween_property(_light, "light_energy", 0.0, 1.5)
	if _crystal != null:
		BuildingKit.shatter_crystal(_visual, _crystal.position, color, 16, 0.5)
		_crystal.queue_free()
		_crystal = null
	for ring in _rings:
		var tween := ring.create_tween().set_parallel()
		tween.tween_property(ring, "position:y", 1.4, 0.7).set_trans(Tween.TRANS_BOUNCE).set_ease(Tween.EASE_OUT)
		tween.tween_property(ring, "rotation:x", randf_range(-0.4, 0.4), 0.7)
		tween.chain().tween_property(ring, "scale", Vector3.ZERO, 0.8).set_delay(0.8)
		tween.chain().tween_callback(ring.queue_free)
	_rings.clear()
	for pillar in _pillars:
		var outward := Vector3(pillar.position.x, 0.0, pillar.position.z).normalized()
		var axis := Vector3.UP.cross(outward).normalized()
		var fall := pillar.create_tween()
		fall.tween_interval(randf_range(0.1, 0.5))
		fall.tween_property(pillar, "quaternion", Quaternion(axis, PI * 0.47), 0.9) \
				.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN)
	_pillars.clear()
	var materials := [BuildingKit.stone(team, global_position), BuildingKit.stone(team, global_position, true),
			BuildingKit.trim(team)]
	if _altar != null:
		_altar.queue_free()
		_altar = null
		BuildingKit.spawn_debris(_visual, Vector3(0.0, 1.4, 0.0), materials, 26, 4.5, 1.2, 0.3, 0.8)
	if _rune != null:
		_rune.queue_free()
	BuildingKit.spawn_dust(_visual, Vector3(0.0, 1.5, 0.0), s.dark.lightened(0.3), 3.0, 48)


# --- Внешний вид -------------------------------------------------------------------
# Ступенчатый постамент, четыре обелиска с кристаллами, алтарь с когтями и большой
# парящий кристалл в двух вращающихся кольцах. Цвета — по стилю команды.

func _build_visual() -> void:
	var s := BuildingKit.style(team)
	var stone := BuildingKit.stone(team, global_position)
	var dark := BuildingKit.stone(team, global_position, true)
	var trim := BuildingKit.trim(team)
	var color: Color = s.crystal

	_visual = Node3D.new()
	_visual.name = "Visual"
	add_child(_visual)

	_rune = BuildingKit.part(_visual, BuildingKit.rune_ring_mesh(4.75, 4.95, 12, 64), BuildingKit.rune(color, 0.5),
			Vector3(0.0, 0.04, 0.0))
	_rune.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

	# Три ступени.
	BuildingKit.part(_visual, BuildingKit.prism(8, 4.6, 4.4, 0.4, PI / 8.0), dark)
	BuildingKit.part(_visual, BuildingKit.prism(8, 3.7, 3.5, 0.4, PI / 8.0), stone, Vector3(0.0, 0.4, 0.0))
	BuildingKit.part(_visual, BuildingKit.band(8, 3.75, 3.3, 0.08, PI / 8.0), trim, Vector3(0.0, 0.78, 0.0))
	BuildingKit.part(_visual, BuildingKit.prism(8, 2.6, 2.45, 0.35, PI / 8.0), stone, Vector3(0.0, 0.8, 0.0))

	# Обелиски по углам: поворачиваются вокруг основания, когда падают.
	var small_crystal := BuildingKit.crystal(color, 2.6)
	for i in 4:
		var angle := TAU * i / 4.0 + PI / 4.0
		var pillar := Node3D.new()
		pillar.position = Vector3(cos(angle) * 3.05, 0.8, sin(angle) * 3.05)
		_visual.add_child(pillar)
		BuildingKit.part(pillar, BuildingKit.prism(4, 0.5, 0.5, 0.3, PI / 4.0), dark)
		BuildingKit.part(pillar, BuildingKit.prism(4, 0.4, 0.27, 3.4, PI / 4.0), stone, Vector3(0.0, 0.3, 0.0))
		BuildingKit.part(pillar, BuildingKit.prism(4, 0.3, 0.0, 0.45, PI / 4.0), trim, Vector3(0.0, 3.7, 0.0))
		BuildingKit.part(pillar, BuildingKit.crystal_mesh(0.22, 0.75, 4), small_crystal, Vector3(0.0, 4.65, 0.0))
		_pillars.append(pillar)

	# Алтарь с когтями.
	_altar = Node3D.new()
	_altar.name = "Altar"
	_visual.add_child(_altar)
	BuildingKit.part(_altar, BuildingKit.prism(6, 1.5, 1.05, 1.0), dark, Vector3(0.0, 1.15, 0.0))
	BuildingKit.part(_altar, BuildingKit.prism(6, 1.12, 1.12, 0.12), trim, Vector3(0.0, 2.1, 0.0))
	for i in 6:
		var angle := TAU * i / 6.0
		BuildingKit.part(_altar, BuildingKit.prism(4, 0.2, 0.03, 2.2), trim,
				Vector3(cos(angle) * 0.95, 2.1, sin(angle) * 0.95), Vector3(0.0, -angle, 0.42))

	# Большой кристалл и кольца.
	_crystal = Node3D.new()
	_crystal.name = "Crystal"
	_crystal.position.y = CRYSTAL_HEIGHT
	_visual.add_child(_crystal)
	BuildingKit.part(_crystal, BuildingKit.crystal_mesh(1.05, 3.6, 6), BuildingKit.crystal(color, 2.4))
	for i in 2:
		var holder := Node3D.new()
		holder.position.y = CRYSTAL_HEIGHT
		_visual.add_child(holder)
		var torus := TorusMesh.new()
		torus.inner_radius = 1.75 + i * 0.45
		torus.outer_radius = 1.85 + i * 0.45
		torus.rings = 48
		torus.ring_segments = 6
		BuildingKit.part(holder, torus, BuildingKit.crystal(color.lerp(s.trim, 0.5), 1.4), Vector3.ZERO,
				Vector3(0.35 if i == 0 else -0.5, 0.0, 0.2 if i == 0 else -0.15))
		_rings.append(holder)

	_light = OmniLight3D.new()
	_light.light_color = color
	_light.light_energy = 1.5
	_light.omni_range = 8.0
	_light.position.y = CRYSTAL_HEIGHT
	_visual.add_child(_light)
