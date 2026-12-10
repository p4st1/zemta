class_name CreepSpawner
extends Node
## Выпускает волны крипов по линиям через равные промежутки времени.
##
## • Первая волна — в 0:00 по часам матча, дальше каждые 30 секунд.
## • Каждые 7,5 минуты крипы становятся сильнее (здоровье, урон, награда).
## • На 10-й, 20-й и 30-й минуте в волне прибавляется мечник,
##   на 30-й — ещё и лучник.
## • Пока работаем 1 на 1, крипы идут только по миду (active_lanes).
##
## Время берётся из Game.match_time, поэтому спавнер ничего не знает
## о паузах, предматчевом времени и т.п. — просто смотрит на часы.

signal wave_spawned(wave_number: int)

const WAVE_INTERVAL := 30.0
const FIRST_WAVE_TIME := 0.0
## Каждые столько секунд крипы получают «уровень» усиления.
const UPGRADE_INTERVAL := 450.0
const HEALTH_PER_LEVEL := 0.08
const DAMAGE_PER_LEVEL := 2.0
const GOLD_PER_LEVEL := 2

## Минуты, на которых в волне добавляется крип.
const EXTRA_MELEE_MINUTES := [10, 20, 30]
const EXTRA_RANGED_MINUTES := [30]
const BASE_MELEE := 3
const BASE_RANGED := 1

## Расстояние между крипами в строю.
const FORMATION_SPACING := 1.3

var active_lanes: Array[MapLayout.Lane] = [MapLayout.Lane.MID]
var wave_number := 0
var enabled := true

var _next_wave_time := FIRST_WAVE_TIME
var _units_root: Node3D = null


func setup(units_root: Node3D) -> void:
	_units_root = units_root


func _physics_process(_delta: float) -> void:
	var game := Game.instance
	if not enabled or game == null or _units_root == null or game.is_game_over:
		return
	while game.match_time >= _next_wave_time:
		spawn_wave(_next_wave_time)
		_next_wave_time += WAVE_INTERVAL


## Часы матча переведены (тесты): следующая волна — по расписанию от времени at_time,
## пропущенные не выпускаются.
func skip_to(at_time: float) -> void:
	var waves := ceili((at_time - FIRST_WAVE_TIME) / WAVE_INTERVAL)
	_next_wave_time = FIRST_WAVE_TIME + maxi(waves, 0) * WAVE_INTERVAL


## Выпускает волну на всех активных линиях обеих команд.
func spawn_wave(at_time: float) -> void:
	wave_number += 1
	for lane in active_lanes:
		for team in [Unit.Team.DAWN, Unit.Team.DUSK]:
			_spawn_lane_wave(team, lane, at_time)
	wave_spawned.emit(wave_number)


func _spawn_lane_wave(team: Unit.Team, lane: MapLayout.Lane, at_time: float) -> void:
	var route := MapLayout.get_creep_route(team, lane)
	var minutes := at_time / 60.0
	var melee_count := BASE_MELEE + _count_reached(EXTRA_MELEE_MINUTES, minutes)
	var ranged_count := BASE_RANGED + _count_reached(EXTRA_RANGED_MINUTES, minutes)
	var level := int(maxf(at_time, 0.0) / UPGRADE_INTERVAL)

	# Строй: мечники впереди (по направлению маршрута), лучники за ними.
	var start := route[0]
	var forward := (route[1] - route[0]).normalized()
	var side := forward.cross(Vector3.UP).normalized()

	for i in melee_count:
		var offset := forward * FORMATION_SPACING + side * _row_offset(i, melee_count)
		_spawn_creep(team, Creep.CreepType.MELEE, route, start + offset, level)
	for i in ranged_count:
		var offset := -forward * FORMATION_SPACING * 0.5 + side * _row_offset(i, ranged_count)
		_spawn_creep(team, Creep.CreepType.RANGED, route, start + offset, level)


func _spawn_creep(team: Unit.Team, type: Creep.CreepType, route: Array[Vector3],
		at: Vector3, level: int) -> Creep:
	var creep := Creep.create(team, type, route.duplicate())
	creep.position = at
	if level > 0:
		creep.base_max_health *= 1.0 + HEALTH_PER_LEVEL * level
		creep.base_damage_min += DAMAGE_PER_LEVEL * level
		creep.base_damage_max += DAMAGE_PER_LEVEL * level
		creep.bounty_gold_min += GOLD_PER_LEVEL * level
		creep.bounty_gold_max += GOLD_PER_LEVEL * level
	_units_root.add_child(creep)
	return creep


## Смещение i-го крипа в ряду из count штук (ряд по центру маршрута).
func _row_offset(i: int, count: int) -> float:
	return (i - (count - 1) * 0.5) * FORMATION_SPACING


func _count_reached(minute_marks: Array, minutes: float) -> int:
	var count := 0
	for mark in minute_marks:
		if minutes >= mark:
			count += 1
	return count
