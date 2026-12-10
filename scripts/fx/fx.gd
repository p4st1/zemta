class_name Fx
extends Node3D
## Визуальный эффект в мире: корень, под которым висят его части (вспышки, кольца,
## частицы, свет). Только картинка — игровая логика от него не зависит.
##
## Корень сам:
##   • прячется, если игрок не должен его видеть (туман войны, невидимость того,
##     за кем следует, «только для своих» — см. Seen);
##   • следует за узлом (follow_node);
##   • удаляется через lifetime секунд (одноразовые эффекты) или после stop().
##
## Одноразовый эффект из готовых деталей CombatFx:
##   var fx := Fx.make(parent, point, 0.8, caster)
##   CombatFx.flash(fx, Vector3.ZERO, color, 1.5, 3.0, 0.2)
##
## Свой долгий эффект — наследник Fx: части строит в _ready, в конце зовёт stop().
## Правила видимости работают через _notification, поэтому наследнику не нужно
## вызывать super() в _ready/_process.

## Кому виден эффект.
enum Seen {
	FOG,     # как всё в мире: в тумане врага не видно (по умолчанию)
	ALWAYS,  # всем и сквозь туман (телепорт)
	ALLIES,  # только союзникам source (заложенная бомба)
}

var seen_by: Seen = Seen.FOG
## Чей эффект. Эффекты союзников игрока видны всегда; без source решает только туман в точке.
var source: Unit = null
## Больше нуля — эффект сам удалится через столько секунд.
var lifetime := -1.0

var _follow: Node3D = null
## Идём ли за узлом. Отдельный флаг: удалённый узел в Godot 4 равен null, и по _follow
## не понять, исчез он или его не было.
var _following := false
var _follow_offset := Vector3.ZERO
var _age := 0.0
var _stopping := false


## Пустой эффект в точке мира: в него добавляются части. Вернёт null, если parent не в сцене.
static func make(parent: Node, point: Vector3, p_lifetime := -1.0, p_source: Unit = null) -> Fx:
	var fx := Fx.new()
	fx.lifetime = p_lifetime
	fx.source = p_source
	if fx.place(parent, point) == null:
		return null
	fx.name = "Fx"
	return fx


## Долгий эффект на юните: идёт за ним и виден ровно тогда, когда виден сам юнит
## (туман, невидимость). Удаляется сам, если юнит исчез; обычно его гасит модификатор
## (Modifier.with_fx). Части добавляются в локальных координатах от ног юнита.
static func attach(unit: Node3D, offset := Vector3.ZERO) -> Fx:
	if unit == null or not unit.is_inside_tree():
		return null
	var fx := Fx.new()
	if fx.place_on(unit, offset) == null:
		return null
	fx.name = "Fx"
	return fx


## Ставит эффект в мир (для наследников: MyFx.new() → настроить → place()).
func place(parent: Node, point: Vector3) -> Fx:
	if parent == null or not parent.is_inside_tree():
		queue_free()
		return null
	parent.add_child(self)
	global_position = point
	_update()
	return self


## Ставит эффект на юнита (для наследников, см. attach).
func place_on(unit: Node3D, offset := Vector3.ZERO) -> Fx:
	seen_by = Seen.ALWAYS
	if place(unit.get_parent(), unit.global_position + offset) == null:
		return null
	return follow_node(unit, offset)


## Следовать за узлом (обычно юнитом); если тот спрятан (невидимость, туман) — прятаться тоже.
func follow_node(node: Node3D, offset := Vector3.ZERO) -> Fx:
	_follow = node
	_following = node != null
	_follow_offset = offset
	_update()
	return self


func seen(rule: Seen) -> Fx:
	seen_by = rule
	_update()
	return self


## Закончить эффект: части гаснут за fade_time, корень удаляется ещё через linger
## (чтобы успели доиграть одноразовые детали: искры, кольца). Свои части наследник гасит в _on_stop.
func stop(fade_time := 0.3, linger := 0.0) -> void:
	_finish(fade_time, linger)


## Сам конец эффекта (stop наследник может переопределить, это — нет).
func _finish(fade_time: float, linger: float) -> void:
	if _stopping or not is_inside_tree():
		return
	_stopping = true
	_follow = null
	_following = false
	_on_stop(fade_time)
	var tween := create_tween()
	tween.tween_interval(fade_time + linger + 0.05)
	tween.tween_callback(queue_free)


func is_stopping() -> bool:
	return _stopping


## Гасит свои части (переопределяется). По умолчанию части гаснут сами.
func _on_stop(_fade_time: float) -> void:
	pass


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_READY:
			set_process(true)
		NOTIFICATION_PROCESS:
			_age += get_process_delta_time()
			if lifetime > 0.0 and _age >= lifetime:
				queue_free()
				return
			_update()


func _update() -> void:
	if not is_inside_tree():
		return
	if _following:
		if is_instance_valid(_follow) and _follow.is_inside_tree():
			global_position = _follow.global_position + _follow_offset
		else:
			# Тот, за кем шли, исчез — эффекту больше незачем жить.
			_follow = null
			_following = false
			_finish(0.2, 0.0)
	# Хозяин эффекта мог уже исчезнуть (крип умер и удалён) — тогда как без хозяина.
	var shown := is_seen(seen_by, source if is_instance_valid(source) else null, global_position)
	if shown and _following and not _follow.is_visible_in_tree():
		shown = false
	visible = shown


## Видит ли игрок то, что происходит в point (правило rule, хозяин p_source).
## Без игры, тумана или героя игрока (меню, поединок, прогон без экрана) — видно всё.
static func is_seen(rule: Seen, p_source: Unit, point: Vector3) -> bool:
	if rule == Seen.ALWAYS:
		return true
	var game := Game.instance
	if game == null or game.player_hero == null or not is_instance_valid(game.player_hero):
		return true
	var source_valid := p_source != null and is_instance_valid(p_source)
	if source_valid and not game.player_hero.is_enemy_of(p_source):
		return true
	if rule == Seen.ALLIES:
		return not source_valid
	return game.fog == null or game.fog.is_point_visible(point)
