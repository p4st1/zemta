class_name MapLayout
extends RefCounted
## Геометрия карты: только данные и расчёты, без 3D-объектов.
##
## Система координат (вид сверху, камера смотрит «на север» = -Z):
##   +X — вправо (восток), +Z — вниз по экрану (юг).
##   База Зари — в левом нижнем углу, база Мглы — в правом верхнем.
## Карта симметрична относительно центра: позиция Мглы = (-x, -z) от позиции Зари.
##
##   (-80,-80) ┌────────── верхняя линия ──────────┐
##             │ ╲                        ▲ Мгла  │
##             │   ╲ река            мид ╱         │
##   верхняя   │     ╲               ╱             │ нижняя
##   линия     │       ╲   ╱ ╲   ╱                 │ линия
##             │       ╱     ╲                     │
##             │ Заря ╱        ╲ река              │
##             └────────── нижняя линия ──────────┘ (80,80)

enum Lane { TOP, MID, BOT }
enum Tier { T1 = 1, T2 = 2, T3 = 3, CORE_GUARD = 4 }

## Половина стороны квадратной карты: карта от -80 до 80.
const MAP_HALF := 80.0
## Ширина кольца деревьев по краю карты.
const BORDER_WIDTH := 4.0

## Ширина дорожки линии (на ней не растут деревья).
const LANE_WIDTH := 7.0
const RIVER_WIDTH := 8.0
const JUNGLE_PATH_WIDTH := 4.5
## Радиус свободной от деревьев зоны базы вокруг главного здания.
const BASE_RADIUS := 24.0
const FOUNTAIN_CLEAR_RADIUS := 12.0

const DAWN_CORE := Vector3(-58.0, 0.0, 58.0)
const DAWN_FOUNTAIN := Vector3(-68.0, 0.0, 68.0)
const SHOP_RADIUS := 10.0

## Маршруты линий для Зари (от её трона к трону Мглы).
## Нижняя линия — зеркальное отражение верхней через главную диагональ.
const TOP_LANE_DAWN := [
	Vector3(-58.0, 0.0, 58.0),
	Vector3(-62.0, 0.0, 44.0),
	Vector3(-66.0, 0.0, 30.0),
	Vector3(-66.0, 0.0, -56.0),
	Vector3(-56.0, 0.0, -66.0),
	Vector3(30.0, 0.0, -66.0),
	Vector3(44.0, 0.0, -62.0),
	Vector3(58.0, 0.0, -58.0),
]

const MID_LANE_DAWN := [
	Vector3(-58.0, 0.0, 58.0),
	Vector3(-44.0, 0.0, 44.0),
	Vector3(44.0, 0.0, -44.0),
	Vector3(58.0, 0.0, -58.0),
]

## Башни Зари. Для Мглы позиции отражаются через центр.
const DAWN_TOWERS := [
	{ "lane": Lane.TOP, "tier": Tier.T1, "position": Vector3(-66.0, 0.0, -28.0) },
	{ "lane": Lane.TOP, "tier": Tier.T2, "position": Vector3(-66.0, 0.0, 8.0) },
	{ "lane": Lane.TOP, "tier": Tier.T3, "position": Vector3(-62.0, 0.0, 40.0) },
	{ "lane": Lane.MID, "tier": Tier.T1, "position": Vector3(-17.0, 0.0, 17.0) },
	{ "lane": Lane.MID, "tier": Tier.T2, "position": Vector3(-31.0, 0.0, 31.0) },
	{ "lane": Lane.MID, "tier": Tier.T3, "position": Vector3(-45.0, 0.0, 45.0) },
	{ "lane": Lane.BOT, "tier": Tier.T1, "position": Vector3(28.0, 0.0, 66.0) },
	{ "lane": Lane.BOT, "tier": Tier.T2, "position": Vector3(-8.0, 0.0, 66.0) },
	{ "lane": Lane.BOT, "tier": Tier.T3, "position": Vector3(-40.0, 0.0, 62.0) },
	{ "lane": Lane.MID, "tier": Tier.CORE_GUARD, "position": Vector3(-51.0, 0.0, 56.0) },
	{ "lane": Lane.MID, "tier": Tier.CORE_GUARD, "position": Vector3(-56.0, 0.0, 51.0) },
]

## Точки выхода крипов (у казарм перед башней T3) для Зари.
const DAWN_CREEP_SPAWNS := {
	Lane.TOP: Vector3(-61.0, 0.0, 47.0),
	Lane.MID: Vector3(-49.0, 0.0, 49.0),
	Lane.BOT: Vector3(-47.0, 0.0, 61.0),
}

## Лесные тропы Зари (её половина карты). Для Мглы отражаются через центр.
const DAWN_JUNGLE_PATHS := [
	# От мида (между T1 и T2) вниз к нижней линии.
	[Vector3(-24.0, 0.0, 24.0), Vector3(-14.0, 0.0, 40.0), Vector3(2.0, 0.0, 50.0), Vector3(12.0, 0.0, 66.0)],
	# От мида к реке ниже по течению (в реку — поперёк русла, по середине переправы).
	[Vector3(-14.0, 0.0, 40.0), Vector3(14.0, 0.0, 34.0), Vector3(22.0, 0.0, 32.5),
		Vector3(27.0, 0.0, 27.0)],
	# От мида вверх к верхней линии.
	[Vector3(-24.0, 0.0, 24.0), Vector3(-40.0, 0.0, 14.0), Vector3(-52.0, 0.0, -4.0), Vector3(-66.0, 0.0, -10.0)],
	# От базы в лес верхней стороны.
	[Vector3(-44.0, 0.0, 44.0), Vector3(-48.0, 0.0, 26.0), Vector3(-40.0, 0.0, 14.0)],
	# От базы в нижний лес.
	[Vector3(-44.0, 0.0, 44.0), Vector3(-26.0, 0.0, 48.0), Vector3(-14.0, 0.0, 40.0)],
	# Выход из верхнего леса к реке. В реку спускается поперёк русла, по середине
	# переправы (RIVER_CROSSINGS): наискось тропа задевала бы её крутой борт.
	[Vector3(-52.0, 0.0, -4.0), Vector3(-40.0, 0.0, -26.0), Vector3(-34.0, 0.0, -23.5),
		Vector3(-28.5, 0.0, -28.5)],
]

## Поляны для будущих лагерей нейтральных крипов (Заря).
const DAWN_CAMP_SPOTS := [
	Vector3(-6.0, 0.0, 44.0),
	Vector3(16.0, 0.0, 52.0),
	Vector3(-44.0, 0.0, 6.0),
	Vector3(-46.0, 0.0, -18.0),
]
const CAMP_CLEAR_RADIUS := 4.5

# --- Ярусы ----------------------------------------------------------------------------
# Три уровня земли: река внизу, обычная земля (линии, лес) и хай-граунд — плато баз
# от T3 и глубже. Между уровнями — обрывы (круче, чем могут ходить юниты: навмеш их
# выкидывает сам), спуститься можно только по пандусам: с баз — по линиям и двум лесным
# тропам, в реку — коридорами на переправах.

## Высота плато баз и дна реки (обычная земля — 0).
const HIGH_GROUND := 2.4
const RIVER_BED := -1.3
## Плато — круг вокруг трона (T3 стоят у его кромки, обрыв — по бордюру базы) и площадка фонтана.
const HIGH_GROUND_RADIUS := 23.0
## Ширина обрыва плато и береговых обрывов реки.
const CLIFF_WIDTH := 1.0
const RIVER_CLIFF_WIDTH := 0.8
## Пандус с плато: начинается чуть внутри кромки и идёт вниз на эту длину.
const RAMP_INSET := 1.0
const RAMP_LENGTH := 8.0
## Спуск в реку: дно на этом расстоянии от середины русла, верх — на втором.
const RIVER_RAMP_FROM := 2.0
const RIVER_RAMP_TO := 6.5
## Переправы: [положение вдоль русла (м от центра карты), полуширина коридора].
## Мид, две лесные тропы к реке, верхняя и нижняя линии.
const RIVER_CROSSINGS := [[0.0, 5.0], [39.6, 5.5], [-39.6, 5.5], [86.3, 5.0], [-86.3, 5.0]]

enum Level { RIVER, GROUND, HIGH }

## Пандусы с плато: [центр кромки (Vector2), направление вниз (Vector2), полуширина].
static var _ramps: Array = []


# --- Отражения --------------------------------------------------------------

## Позиция Зари → позиция Мглы (отражение через центр карты).
static func mirror(p: Vector3) -> Vector3:
	return Vector3(-p.x, p.y, -p.z)


## Отражение через диагональ, соединяющую базы (верхняя линия ↔ нижняя).
static func reflect_diagonal(p: Vector3) -> Vector3:
	return Vector3(-p.z, p.y, -p.x)


static func for_team(p: Vector3, team: Unit.Team) -> Vector3:
	return mirror(p) if team == Unit.Team.DUSK else p


# --- Базы ----------------------------------------------------------------------

static func get_core_position(team: Unit.Team) -> Vector3:
	return for_team(DAWN_CORE, team)


static func get_fountain_position(team: Unit.Team) -> Vector3:
	return for_team(DAWN_FOUNTAIN, team)


static func get_creep_spawn(team: Unit.Team, lane: Lane) -> Vector3:
	return for_team(DAWN_CREEP_SPAWNS[lane], team)


static func get_enemy_team(team: Unit.Team) -> Unit.Team:
	return Unit.Team.DUSK if team == Unit.Team.DAWN else Unit.Team.DAWN


# --- Линии -----------------------------------------------------------------------

## Маршрут линии от трона Зари к трону Мглы.
static func get_lane_points(lane: Lane) -> Array[Vector3]:
	var points: Array[Vector3] = []
	match lane:
		Lane.TOP:
			points.assign(TOP_LANE_DAWN)
		Lane.MID:
			points.assign(MID_LANE_DAWN)
		Lane.BOT:
			for p in TOP_LANE_DAWN:
				points.append(reflect_diagonal(p))
	return points


## Маршрут крипов команды: от её казарм до вражеского трона.
static func get_creep_route(team: Unit.Team, lane: Lane) -> Array[Vector3]:
	var points := get_lane_points(lane)
	if team == Unit.Team.DUSK:
		points.reverse()
	# Первая точка маршрута — трон своей команды; крипы стартуют от казарм.
	points[0] = get_creep_spawn(team, lane)
	return points


# --- Башни ---------------------------------------------------------------------------

## Список башен команды: [{lane, tier, position}].
static func get_towers(team: Unit.Team) -> Array[Dictionary]:
	var towers: Array[Dictionary] = []
	for data in DAWN_TOWERS:
		towers.append({
			"lane": data.lane,
			"tier": data.tier,
			"position": for_team(data.position, team),
		})
	return towers


# --- Река и лес --------------------------------------------------------------------

## Река течёт по диагонали из левого верхнего угла в правый нижний (z = x).
static func get_river_points() -> Array[Vector3]:
	return [Vector3(-MAP_HALF, 0.0, -MAP_HALF), Vector3(MAP_HALF, 0.0, MAP_HALF)]


static func get_jungle_paths() -> Array:
	var paths := []
	for path in DAWN_JUNGLE_PATHS:
		paths.append(path)
		var mirrored := []
		for p in path:
			mirrored.append(mirror(p))
		paths.append(mirrored)
	return paths


static func get_camp_spots() -> Array[Vector3]:
	var spots: Array[Vector3] = []
	for p in DAWN_CAMP_SPOTS:
		spots.append(p)
		spots.append(mirror(p))
	return spots


static func is_in_river(p: Vector3) -> bool:
	return distance_to_polyline(p, get_river_points()) <= RIVER_WIDTH * 0.5


static func is_in_base(p: Vector3) -> bool:
	for team in [Unit.Team.DAWN, Unit.Team.DUSK]:
		if flat_distance(p, get_core_position(team)) <= BASE_RADIUS:
			return true
		if flat_distance(p, get_fountain_position(team)) <= FOUNTAIN_CLEAR_RADIUS:
			return true
	return false


static func distance_to_lanes(p: Vector3) -> float:
	var best := INF
	for lane in [Lane.TOP, Lane.MID, Lane.BOT]:
		best = minf(best, distance_to_polyline(p, get_lane_points(lane)))
	return best


static func is_inside_map(p: Vector3) -> bool:
	return absf(p.x) <= MAP_HALF and absf(p.z) <= MAP_HALF


## Внешнее кольцо деревьев, через которое нельзя пройти.
static func is_border(p: Vector3) -> bool:
	return absf(p.x) > MAP_HALF - BORDER_WIDTH or absf(p.z) > MAP_HALF - BORDER_WIDTH


## Может ли в точке расти дерево: не на линиях, тропах, в реке, на базах и полянах.
## margin — дополнительный отступ (радиус кроны).
static func is_tree_allowed(p: Vector3, margin := 0.0) -> bool:
	if not is_inside_map(p):
		return false
	if is_border(p):
		return true
	if is_in_base(p):
		return false
	# Не на склонах, обрывах и в коридорах к реке.
	if absf(height_at(p)) > 0.05:
		return false
	if distance_to_lanes(p) <= LANE_WIDTH * 0.5 + margin:
		return false
	if distance_to_polyline(p, get_river_points()) <= RIVER_WIDTH * 0.5 + margin:
		return false
	for path in get_jungle_paths():
		if distance_to_polyline(p, path) <= JUNGLE_PATH_WIDTH * 0.5 + margin:
			return false
	for spot in get_camp_spots():
		if flat_distance(p, spot) <= CAMP_CLEAR_RADIUS + margin:
			return false
	return true


# --- Рельеф -------------------------------------------------------------------------------

## Высота земли в точке (без кэша — для каждого кадра есть Terrain.height_at).
static func height_at(p: Vector3) -> float:
	return HIGH_GROUND * _high_ground_amount(p) + RIVER_BED * _river_amount(p)


## Ярус по высоте: середина склона — граница.
static func level_of(height: float) -> Level:
	if height < RIVER_BED * 0.5:
		return Level.RIVER
	if height > HIGH_GROUND * 0.5:
		return Level.HIGH
	return Level.GROUND


## 0..1: насколько точка поднята на плато базы (1 — наверху).
static func _high_ground_amount(p: Vector3) -> float:
	var point := Vector2(p.x, p.z)
	var reach := HIGH_GROUND_RADIUS + RAMP_LENGTH + 4.0
	var cliff := 0.0
	var near := false
	var to_base := INF
	for team in [Unit.Team.DAWN, Unit.Team.DUSK]:
		var core := get_core_position(team)
		var fountain := get_fountain_position(team)
		var to_core := point.distance_to(Vector2(core.x, core.z))
		var to_fountain := point.distance_to(Vector2(fountain.x, fountain.z))
		if to_core < reach:
			near = true
		to_base = minf(to_base, to_core)
		cliff = maxf(cliff, _edge(HIGH_GROUND_RADIUS - to_core, CLIFF_WIDTH))
		cliff = maxf(cliff, _edge(FOUNTAIN_CLEAR_RADIUS - to_fountain, CLIFF_WIDTH))
	if not near:
		return cliff
	# Пандусы спускаются не вдоль своей оси, а по расстоянию от трона: от кромки плато
	# (там, где пандус начинается) до земли за RAMP_LENGTH. Так у всех пандусов на одном
	# расстоянии от трона одна высота. У Т3 с плато веером сходят три пандуса (линия и две
	# лесные тропы) и перекрываются: если бы каждый опускался вдоль своей оси, на стыке
	# у них была бы разная высота, и поперёк линии стояла бы невидимая стенка.
	var descent := clampf(1.0 - (to_base - (HIGH_GROUND_RADIUS - RAMP_INSET)) / RAMP_LENGTH, 0.0, 1.0)
	if descent <= 0.0:
		return cliff
	# Насколько точка на пандусе (1 — на нём, по бокам — такой же обрыв, как у плато).
	var cover := 0.0
	for ramp: Array in _get_ramps():
		var start: Vector2 = ramp[0]
		var direction: Vector2 = ramp[1]
		# Лесная тропа сходит с плато наискось, поэтому вдоль оси её пандус длиннее
		# RAMP_LENGTH, но не вдвое. Дальше ось уже ничего не значит (и не задевает чужую базу).
		var along := (point - start).dot(direction)
		if along < -3.0 or along > RAMP_LENGTH * 2.0:
			continue
		var side := absf((point - start).cross(direction))
		cover = maxf(cover, clampf(1.0 - (side - float(ramp[2])) / CLIFF_WIDTH, 0.0, 1.0))
	return lerpf(cliff, descent, cover)


## 0..1: насколько точка опущена в русло (1 — дно).
static func _river_amount(p: Vector3) -> float:
	# Русло — прямая z = x: расстояние до неё и положение вдоль неё.
	var across := absf(p.z - p.x) / sqrt(2.0)
	if across > RIVER_RAMP_TO + 1.0:
		return 0.0
	var along := (p.x + p.z) / sqrt(2.0)
	var cliff := _edge(RIVER_WIDTH * 0.5 - across, RIVER_CLIFF_WIDTH)
	var ramp := clampf((RIVER_RAMP_TO - across) / (RIVER_RAMP_TO - RIVER_RAMP_FROM), 0.0, 1.0)
	var mask := 0.0
	for crossing: Array in RIVER_CROSSINGS:
		var center: float = crossing[0]
		var half_width: float = crossing[1]
		mask = maxf(mask, clampf(1.0 - (absf(along - center) - half_width) / RIVER_CLIFF_WIDTH, 0.0, 1.0))
	return lerpf(cliff, ramp, mask)


## Профиль обрыва: inside — насколько точка внутри кромки (м); 1 внутри, 0 снаружи.
static func _edge(inside: float, width: float) -> float:
	return clampf(inside / width + 0.5, 0.0, 1.0)


## Пандусы обеих команд: где линии и лесные тропы базы пересекают кромку плато.
static func _get_ramps() -> Array:
	if not _ramps.is_empty():
		return _ramps
	var routes := []
	for lane in [Lane.TOP, Lane.MID, Lane.BOT]:
		routes.append([get_lane_points(lane), LANE_WIDTH * 0.5 + 0.5])
	for i in [3, 4]:
		routes.append([DAWN_JUNGLE_PATHS[i], JUNGLE_PATH_WIDTH * 0.5 + 0.5])
	for route: Array in routes:
		var exit: Variant = _circle_exit(route[0], DAWN_CORE, HIGH_GROUND_RADIUS - RAMP_INSET)
		if exit == null:
			continue
		var start: Vector3 = exit[0]
		var direction: Vector3 = exit[1]
		for team in [Unit.Team.DAWN, Unit.Team.DUSK]:
			var p := for_team(start, team)
			var d := direction if team == Unit.Team.DAWN else -direction
			_ramps.append([Vector2(p.x, p.z), Vector2(d.x, d.z).normalized(), route[1]])
	return _ramps


## Где ломаная впервые выходит из круга: [точка, направление отрезка] или null.
static func _circle_exit(points: Array, center: Vector3, radius: float) -> Variant:
	for i in points.size() - 1:
		var a: Vector3 = points[i]
		var b: Vector3 = points[i + 1]
		if flat_distance(a, center) > radius or flat_distance(b, center) <= radius:
			continue
		# Бинарный поиск точки на кромке.
		var lo := 0.0
		var hi := 1.0
		for k in 24:
			var mid := (lo + hi) * 0.5
			if flat_distance(a.lerp(b, mid), center) <= radius:
				lo = mid
			else:
				hi = mid
		return [a.lerp(b, lo), (b - a).normalized()]
	return null


# --- Геометрия ----------------------------------------------------------------------

static func flat_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))


static func distance_to_polyline(p: Vector3, points: Array) -> float:
	var best := INF
	var point := Vector2(p.x, p.z)
	for i in points.size() - 1:
		var a := Vector2(points[i].x, points[i].z)
		var b := Vector2(points[i + 1].x, points[i + 1].z)
		var closest := Geometry2D.get_closest_point_to_segment(point, a, b)
		best = minf(best, point.distance_to(closest))
	return best


## Длина ломаной (для расчёта положения точки вдоль линии).
static func polyline_length(points: Array) -> float:
	var total := 0.0
	for i in points.size() - 1:
		total += flat_distance(points[i], points[i + 1])
	return total
