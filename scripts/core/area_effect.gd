class_name AreaEffect
extends Node3D
## Зона в точке мира: заряд, облако, цветок, лужа, аура на земле.
##
## Только логика (работает и без экрана): радиус, время жизни, «взвод» (не действует,
## пока не прошло arm_time), тик раз в tick_interval с юнитами внутри, досрочный конец.
## Картинка — отдельный Fx (with_fx или свой в _on_start); при конце зоны он гаснет.
##
## Конкретная зона наследуется и переопределяет хуки:
##   _on_start()            — зона поставлена (звук, свой Fx);
##   _on_armed()            — зона начала действовать;
##   _on_tick(units)        — каждые tick_interval сек, units — кто сейчас внутри;
##   _on_end(expired)       — конец: expired = true, если вышло время, false — если end().
##
## Пример:
##   var cloud := InkCloudArea.new()
##   cloud.caster = owner
##   cloud.radius = 2.4
##   cloud.place(owner.get_parent(), point)

## Кого задевает зона (относительно команды хозяина).
enum Affects { ENEMIES, ALLIES, ALL }

## Кто поставил (может умереть раньше зоны — команда запомнена отдельно).
var caster: Unit = null
var team: Unit.Team = Unit.Team.NEUTRAL
var radius := 2.0
## Время действия после взвода; меньше нуля — пока не вызовут end().
var duration := -1.0
## Задержка перед началом действия (сгусток летит, цветок распускается).
var arm_time := 0.0
## Как часто зовётся _on_tick; 0 — каждый физический кадр.
var tick_interval := 0.0
var affects: Affects = Affects.ENEMIES
var include_buildings := false
var heroes_only := false
## Какая часть тела юнита должна заходить в зону: 1 — достаточно коснуться краем,
## 0 — нужен центр внутри.
var edge_overlap := 1.0

## Картинка зоны (см. with_fx).
var fx: Fx = null
var _fx_factory: Callable = Callable()

var _arm_left := 0.0
var _life := 0.0
var _tick_left := 0.0
var _armed := false
var _ended := false


## Ставит зону в мир (parent — обычно родитель юнитов) и запускает её.
func place(parent: Node, point: Vector3) -> AreaEffect:
	if caster != null and is_instance_valid(caster) and team == Unit.Team.NEUTRAL:
		team = caster.team
	parent.add_child(self)
	global_position = point
	_arm_left = arm_time
	_life = duration
	_tick_left = 0.0
	if _fx_factory.is_valid():
		fx = _fx_factory.call(self)
	_on_start()
	if arm_time <= 0.0:
		_arm()
	return self


## Картинка на время зоны: factory(area: AreaEffect) -> Fx вызывается при place(),
## при конце зоны эффект гаснет через stop().
func with_fx(factory: Callable) -> AreaEffect:
	_fx_factory = factory
	return self


## Зона ещё не кончилась (в том числе пока взводится).
func is_active() -> bool:
	return not _ended and is_inside_tree()


func is_armed() -> bool:
	return _armed and not _ended


## Досрочный конец (подорвали, наступили, заменили новой).
func end() -> void:
	_finish(false)


## Задевает ли зона этого юнита (команда, вид, расстояние).
func affects_unit(unit: Unit) -> bool:
	if not Unit.is_valid_target(unit):
		return false
	if unit.kind == Unit.Kind.BUILDING and not include_buildings:
		return false
	if heroes_only and not unit is Hero:
		return false
	var enemy := unit.team != team
	if (affects == Affects.ENEMIES and not enemy) or (affects == Affects.ALLIES and enemy):
		return false
	return contains(unit)


## Стоит ли юнит в зоне (без проверки команды).
func contains(unit: Unit) -> bool:
	return unit.flat_distance_to(global_position) - unit.collision_radius * edge_overlap <= radius


## Все юниты, которых зона сейчас задевает.
func units_inside() -> Array[Unit]:
	var result: Array[Unit] = []
	if not is_inside_tree():
		return result
	for node in get_tree().get_nodes_in_group("units"):
		var unit := node as Unit
		if unit != null and affects_unit(unit):
			result.append(unit)
	return result


## Хозяин зоны, если он ещё существует (для урона и модификаторов).
func get_caster() -> Unit:
	return caster if caster != null and is_instance_valid(caster) else null


func _physics_process(delta: float) -> void:
	if _ended:
		return
	if not _armed:
		_arm_left -= delta
		if _arm_left <= 0.0:
			_arm()
		return
	if duration >= 0.0:
		_life -= delta
		if _life <= 0.0:
			_finish(true)
			return
	if tick_interval <= 0.0:
		_on_tick(units_inside())
		return
	_tick_left -= delta
	if _tick_left <= 0.0:
		_tick_left += tick_interval
		_on_tick(units_inside())


func _arm() -> void:
	_armed = true
	_on_armed()
	# Первый тик — сразу, как зона начала действовать.
	if not _ended:
		_tick_left = 0.0


func _finish(expired: bool) -> void:
	if _ended:
		return
	_ended = true
	_on_end(expired)
	if fx != null and is_instance_valid(fx) and not fx.is_stopping():
		fx.stop(_fx_fade_time(expired))
	fx = null
	queue_free()


# --- Переопределяется в конкретных зонах ---------------------------------------------

func _on_start() -> void:
	pass


func _on_armed() -> void:
	pass


func _on_tick(_units: Array[Unit]) -> void:
	pass


func _on_end(_expired: bool) -> void:
	pass


## За сколько гаснет картинка при конце зоны.
func _fx_fade_time(_expired: bool) -> float:
	return 0.3
