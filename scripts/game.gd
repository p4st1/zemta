class_name Game
extends Node3D
## Корень игры: собирает окружение (небо, свет, туман), карту и дальше —
## юнитов, игрока и интерфейс.
## Матч, принятый в меню (Game.pregame), начинается с подготовки поверх карты: выбор
## героя и стратегия (Pregame). Часы стоят, пока героев нет.
##
## Отладочные параметры командной строки (после «--»):
##   --screenshot=<путь.png>  сделать скриншот, когда карта готова, и выйти
##   --focus=<x>,<z>          куда смотрит камера (по умолчанию — база Зари)
##   --height=<h>             высота камеры (18–46)
##   --time=<секунды>         начать матч с этого времени (например, 600 = 10:00)
##   --hero=<arya|rock_star|authority|inkwell|hummingbird|tyler|alchemist>  за кого играть (противник — другой герой)
##   --mode=<1v1|2v2>         режим: один на один или двое на двое (союзник и враги — боты)
##   --ally=<герой>           союзник в режиме 2v2 (по умолчанию — случайный)
##   --no-bot                 противник без бота (стоит на месте)
##   --no-fog                 без тумана войны

signal map_ready
## Отсчёт кончился (0:00): выходят крипы, звучит рог.
signal match_started
## Игра окончена: трон одной из команд разрушен.
signal game_over(winner: Unit.Team)

static var instance: Game = null
## Герой, выбранный в меню (ключ из HEROES). Пусто — по умолчанию или из --hero.
static var chosen_hero := ""
## Режим матча из меню: MODE_1V1 или MODE_2V2 (или из --mode).
static var chosen_mode := MODE_1V1
## Союзник в режиме 2v2 (ключ из HEROES). Пусто — случайный.
static var chosen_ally := ""
## Противники (ключи HEROES), заранее выпавшие в меню. Пусто — случайные (или из --enemy=a,b).
static var chosen_enemies: Array = []
## Стартовый закуп со стадии стратегии (ид предметов по порядку): покупается герою игрока
## на старте матча из его стартового золота.
static var chosen_items: Array = []
## Матч принят в меню: перед игрой — выбор героя и стратегия поверх карты (Pregame).
## Флаг одноразовый: игра сбрасывает его, когда начинает подготовку.
static var pregame := false

const MODE_1V1 := "1v1"
const MODE_2V2 := "2v2"
## Как далеко друг от друга появляются герои одной команды (в сторону от оси база—центр).
const TEAM_SPAWN_SPREAD := 1.6

## Время до первой волны крипов: часы матча стартуют с -0:30.
const PREGAME_TIME := 30.0
## Рог начала матча (в 0:00, как в Dota).
const MATCH_START_SOUND := preload("res://assets/sounds/match/match-start-warhorn-long.wav")
const MATCH_INTRO_SOUND := preload("res://assets/sounds/match/match-intro-ambience.wav")
const MATCH_INTRO_FADE := 0.8
const PLAYER_DEATH_SOUND := preload("res://assets/sounds/match/player-death-choir.wav")

var map: MapBuilder = null
var camera_rig: CameraRig = null
## Сюда добавляются все юниты (и их снаряды).
var units_root: Node3D = null
var towers: Array[Tower] = []
var cores := {}  # Unit.Team -> Core
var fountains := {}  # Unit.Team -> Fountain
var couriers: Array[Courier] = []
var is_game_over := false
var winner: Unit.Team = Unit.Team.NEUTRAL
var lighting: WorldLighting = null
var sun: DirectionalLight3D = null
var is_map_ready := false
## Часы матча (сек). Отрицательные — предматчевое время.
var match_time := -PREGAME_TIME
var creep_spawner: CreepSpawner = null
## Режим этого матча (MODE_1V1 / MODE_2V2).
var mode := MODE_1V1
## Герой игрока, его союзник (в 2v2, иначе null) и противники.
var player_hero: Hero = null
var ally_hero: Hero = null
## Первый противник (в 1v1 — единственный).
var enemy_hero: Hero = null
var enemy_heroes: Array[Hero] = []
var player_controller: PlayerController = null
## Слой интерфейса поверх 3D.
var hud_layer: CanvasLayer = null
var last_hit_feedback: LastHitFeedback = null
var hero_hud: HeroHud = null
var minimap: Minimap = null
var chat: GameChat = null
var match_overlay: MatchOverlay = null
## Проявление из чёрного в начале и эффект смерти своего героя.
var screen_fx: ScreenFx = null
## Туман войны для команды игрока (null — выключен: --no-fog).
var fog: FogOfWar = null
## Команды для тестов в чате (-gold, -wtf, …), пока PlayerController.CHEATS_ENABLED.
var cheats: CheatCommands = null

var _args := {}
## Идёт подготовка (Pregame): часы матча стоят, героев ещё нет, интерфейс скрыт.
var in_pregame := false
var _match_intro_player: AudioStreamPlayer = null


func _enter_tree() -> void:
	instance = self


func _exit_tree() -> void:
	if instance == self:
		instance = null


func _ready() -> void:
	_args = _parse_user_args()
	_build_lighting()
	_build_map()
	_build_camera()
	lighting.camera_rig = camera_rig
	_build_hud()


# --- Свет ----------------------------------------------------------------------------

func _build_lighting() -> void:
	lighting = WorldLighting.new()
	lighting.name = "Lighting"
	add_child(lighting)
	sun = lighting.sun


# --- Карта ------------------------------------------------------------------------

func _build_map() -> void:
	map = MapBuilder.new()
	map.name = "Map"
	add_child(map)
	map.navigation_baked.connect(_on_navigation_baked)
	map.build()

	units_root = Node3D.new()
	units_root.name = "Units"
	add_child(units_root)
	# Каждый новый юнит: награды за его смерть раздаёт Hero.on_unit_died.
	units_root.child_entered_tree.connect(_on_unit_added)
	towers = Tower.spawn_all(units_root)
	for team in [Unit.Team.DAWN, Unit.Team.DUSK]:
		var guards: Array[Tower] = []
		for tower in towers:
			if tower.team == team and tower.tier == MapLayout.Tier.CORE_GUARD:
				guards.append(tower)
		var core := Core.create(team, guards)
		core.destroyed.connect(_on_core_destroyed)
		units_root.add_child(core)
		cores[team] = core
		var fountain := Fountain.create(team)
		units_root.add_child(fountain)
		fountains[team] = fountain


func _on_unit_added(node: Node) -> void:
	var unit := node as Unit
	# Здания стоят на своём ярусе (T3 и база — на плато); ходячие встают на землю сами.
	if unit != null and unit.kind == Unit.Kind.BUILDING:
		unit.position.y = Terrain.height_at(unit.position)
	if unit != null and not unit.died.is_connected(Hero.on_unit_died):
		unit.died.connect(Hero.on_unit_died)


func _on_core_destroyed(loser: Unit.Team) -> void:
	if is_game_over:
		return
	is_game_over = true
	winner = MapLayout.get_enemy_team(loser)
	print("Игра окончена! Победила команда ", "Зари" if winner == Unit.Team.DAWN else "Мглы")
	game_over.emit(winner)


func _physics_process(delta: float) -> void:
	if is_map_ready and not is_game_over and not in_pregame:
		var before := match_time
		match_time += delta
		if before < 0.0 and match_time >= 0.0:
			_on_match_started()


func _on_match_started() -> void:
	# При старте посреди отсчёта окружение ещё может звучать.
	var intro := _match_intro_player
	_match_intro_player = null
	if is_instance_valid(intro):
		var fade := intro.create_tween()
		fade.tween_property(intro, "volume_db", -60.0, MATCH_INTRO_FADE)
		fade.tween_callback(intro.queue_free)
	_play_match_sound(&"MatchStartHorn", MATCH_START_SOUND, -3.0)
	match_started.emit()


func _on_player_hero_died(_hero: Unit, _killer: Unit) -> void:
	_play_match_sound(&"PlayerDeathChoir", PLAYER_DEATH_SOUND, -3.0)


func _play_match_sound(player_name: StringName, stream: AudioStream, volume_db: float) -> AudioStreamPlayer:
	var player := AudioStreamPlayer.new()
	player.bus = Settings.BUS_INTERFACE
	player.name = player_name
	player.stream = stream
	player.volume_db = volume_db
	add_child(player)
	player.finished.connect(player.queue_free)
	player.play()
	return player


## 754.2 → «12:34», -12 → «-0:12».
static func format_time(seconds: float) -> String:
	var prefix := "-" if seconds < 0.0 else ""
	var total := int(absf(seconds))
	return "%s%d:%02d" % [prefix, total / 60, total % 60]


func _on_navigation_baked() -> void:
	is_map_ready = true
	if _args.has("time"):
		match_time = _args["time"].to_float()
	# Крипам нужна навигационная сетка, поэтому спавнер включаем только сейчас.
	creep_spawner = CreepSpawner.new()
	creep_spawner.name = "CreepSpawner"
	add_child(creep_spawner)
	creep_spawner.setup(units_root)
	if pregame and not _args.has("hero"):
		pregame = false
		_start_pregame()
	else:
		_begin_match()


## Подготовка поверх карты: выбор героя → стратегия → представление сторон (Pregame).
## Камера смотрит на свою базу и не двигается; интерфейс матча скрыт до появления героев.
func _start_pregame() -> void:
	in_pregame = true
	hud_layer.visible = false
	camera_rig.edge_pan_enabled = false
	camera_rig.process_mode = Node.PROCESS_MODE_DISABLED
	screen_fx.reveal()
	var layer := CanvasLayer.new()
	layer.name = "PregameLayer"
	layer.layer = 10
	add_child(layer)
	var pregame_ui := Pregame.new(chosen_mode)
	pregame_ui.name = "Pregame"
	layer.add_child(pregame_ui)
	pregame_ui.finished.connect(func() -> void:
		in_pregame = false
		hud_layer.visible = true
		camera_rig.process_mode = Node.PROCESS_MODE_INHERIT
		camera_rig.edge_pan_enabled = true
		_begin_match()
		pregame_ui.fade_out(layer))


## Герои на карте (составы — из Game.chosen_* или аргументов), туман, звук — матч пошёл.
func _begin_match() -> void:
	_spawn_heroes()
	if not _args.has("no-fog"):
		fog = FogOfWar.new()
		fog.name = "FogOfWar"
		add_child(fog)
		fog.setup(player_hero.team, map.tree_positions, units_root)
		minimap.set_fog(fog)
	screen_fx.start(player_hero, _args.has("screenshot"))
	if match_time < 0.0 and not _args.has("screenshot"):
		_match_intro_player = _play_match_sound(&"MatchIntroAmbience", MATCH_INTRO_SOUND, -3.0)
	map_ready.emit()
	if _args.has("screenshot"):
		_take_screenshot_and_quit(_args["screenshot"])


# --- Герои -------------------------------------------------------------------------------

## Герои, за которых можно играть (--hero=<ключ>).
const HEROES := {
	"arya": preload("res://scripts/heroes/arya/arya.gd"),
	"rock_star": preload("res://scripts/heroes/rock_star/rock_star.gd"),
	"authority": preload("res://scripts/heroes/authority/authority.gd"),
	"inkwell": preload("res://scripts/heroes/inkwell/inkwell.gd"),
	"hummingbird": preload("res://scripts/heroes/hummingbird/hummingbird.gd"),
	"tyler": preload("res://scripts/heroes/tyler/tyler.gd"),
	"alchemist": preload("res://scripts/heroes/alchemist/alchemist.gd"),
}
const DEFAULT_HERO := "arya"


func _spawn_heroes() -> void:
	var pick: String = _args.get("hero", chosen_hero if not chosen_hero.is_empty() else DEFAULT_HERO)
	if not HEROES.has(pick):
		push_warning("Неизвестный герой «%s», беру %s" % [pick, DEFAULT_HERO])
		pick = DEFAULT_HERO
	mode = _args.get("mode", chosen_mode)
	if mode != MODE_2V2:
		mode = MODE_1V1
	var enemies: Array = Array(_args["enemy"].split(",")) if _args.has("enemy") else chosen_enemies
	var picks := pick_lineup(pick, mode, _args.get("ally", chosen_ally), enemies)
	var dawn: Array = picks[0]
	var dusk: Array = picks[1]

	for i in dawn.size():
		var hero := _spawn_hero(HEROES[dawn[i]].new(), Unit.Team.DAWN, _spawn_offset(i, dawn.size()))
		if i == 0:
			player_hero = hero
		else:
			ally_hero = hero
			_add_bot(hero)
	for i in dusk.size():
		var hero := _spawn_hero(HEROES[dusk[i]].new(), Unit.Team.DUSK, _spawn_offset(i, dusk.size()))
		enemy_heroes.append(hero)
		_add_bot(hero)
	enemy_hero = enemy_heroes[0]

	for item_id in chosen_items:
		if not player_hero.buy_item(StringName(item_id)):
			push_warning("Стартовый закуп: не удалось купить «%s»" % item_id)
	chosen_items = []

	player_hero.died.connect(_on_player_hero_died)
	Settings.apply_to_player_hero(player_hero)
	player_controller = PlayerController.new()
	player_controller.name = "PlayerController"
	add_child(player_controller)
	player_controller.setup(player_hero, camera_rig)
	hero_hud.setup(player_hero, player_controller)
	minimap.set_player(player_hero, player_controller)
	last_hit_feedback = LastHitFeedback.new()
	last_hit_feedback.name = "LastHitFeedback"
	add_child(last_hit_feedback)
	last_hit_feedback.setup(player_hero, hud_layer, hud_layer.get_node("UnitBars"))
	for hero: Hero in [player_hero, ally_hero] + enemy_heroes:
		if hero != null:
			last_hit_feedback.watch_crits(hero)
	# Окно загадки Authority («два стула») — когда загадывают герою игрока.
	var riddle_dialog := RiddleDialog.new()
	riddle_dialog.name = "RiddleDialog"
	riddle_dialog.setup(player_hero)
	hud_layer.add_child(riddle_dialog)
	if PlayerController.CHEATS_ENABLED:
		cheats = CheatCommands.new()
		cheats.name = "CheatCommands"
		cheats.setup(self)
		add_child(cheats)
	if not _args.has("focus"):
		camera_rig.focus_on(player_hero.global_position)


func _spawn_hero(hero: Hero, team: Unit.Team, side_offset := 0.0) -> Hero:
	hero.team = team
	hero.position = hero.get_respawn_point()
	if side_offset != 0.0:
		var to_center := (Vector3.ZERO - hero.position)
		to_center.y = 0.0
		hero.position += to_center.normalized().cross(Vector3.UP) * side_offset
	units_root.add_child(hero)
	# Свой курьер у каждого героя; курьеры союзников стоят по разные стороны фонтана.
	var same_team := couriers.filter(func(c: Courier) -> bool: return c.team == team).size()
	hero.courier = Courier.create(hero, 1.0 if same_team % 2 == 0 else -1.0)
	units_root.add_child(hero.courier)
	couriers.append(hero.courier)
	return hero


## Составы команд: [герои Зари, герои Мглы] (ключи HEROES). Первый у Зари — игрок.
## 2v2: союзник — выбранный (или случайный). Противники — enemy_picks (что подходит: не
## игрок и не союзник), недостающие — случайные из оставшихся героев (если их не хватает —
## повторяются).
static func pick_lineup(pick: String, p_mode: String, ally_pick := "", enemy_picks: Array = []) -> Array:
	var others: Array = HEROES.keys().filter(func(key: String) -> bool: return key != pick)
	var dawn: Array = [pick]
	if p_mode == MODE_2V2:
		var ally := ally_pick
		if ally == pick or not HEROES.has(ally):
			ally = others.pick_random() if not others.is_empty() else pick
		dawn.append(ally)
	return [dawn, pick_enemies(dawn, 2 if p_mode == MODE_2V2 else 1, enemy_picks)]


## Противники для состава dawn: сначала подходящие из wanted, остальные — случайно.
static func pick_enemies(dawn: Array, count: int, wanted: Array = []) -> Array:
	var pool: Array = HEROES.keys().filter(func(key: String) -> bool: return not dawn.has(key))
	if pool.is_empty():
		pool = HEROES.keys().filter(func(key: String) -> bool: return key != dawn[0])
	if pool.is_empty():
		pool = [dawn[0]]
	var result: Array = []
	for key in wanted:
		if result.size() < count and pool.has(key) and not result.has(key):
			result.append(key)
	var free: Array = pool.filter(func(key: String) -> bool: return not result.has(key))
	free.shuffle()
	while result.size() < count:
		if free.is_empty():
			free = pool.duplicate()
			free.shuffle()
		result.append(free.pop_back())
	return result


## Сдвиг i-го героя команды из count вбок, чтобы герои не появлялись друг в друге.
func _spawn_offset(index: int, count: int) -> float:
	return (index - (count - 1) * 0.5) * TEAM_SPAWN_SPREAD


## Героем управляет бот (--no-bot — стоит на месте, для отладки).
func _add_bot(hero: Hero) -> void:
	if _args.has("no-bot"):
		return
	var bot := HeroBot.new()
	bot.name = "Bot"
	hero.add_child(bot)
	bot.setup(hero)


## Все живые и мёртвые герои команды.
func get_team_heroes(team: Unit.Team) -> Array[Hero]:
	var result: Array[Hero] = []
	for hero in [player_hero, ally_hero] + enemy_heroes:
		if hero != null and hero.team == team:
			result.append(hero)
	return result


# --- Камера ------------------------------------------------------------------------------

func _build_camera() -> void:
	camera_rig = CameraRig.new()
	camera_rig.name = "CameraRig"
	add_child(camera_rig)

	var focus := MapLayout.get_core_position(Unit.Team.DAWN) + Vector3(14.0, 0.0, -14.0)
	if _args.has("focus"):
		var parts: PackedStringArray = _args["focus"].split(",")
		if parts.size() == 2:
			focus = Vector3(parts[0].to_float(), 0.0, parts[1].to_float())
	camera_rig.focus_on(focus)
	if _args.has("height"):
		camera_rig.set_height(_args["height"].to_float())
	# В режиме скриншота мышь может оказаться у края окна — не даём камере уехать.
	if _args.has("screenshot"):
		camera_rig.edge_pan_enabled = false


# --- Интерфейс -----------------------------------------------------------------------------

func _build_hud() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.name = "HUD"
	add_child(hud_layer)
	var bars := UnitBars.new()
	bars.name = "UnitBars"
	hud_layer.add_child(bars)
	hero_hud = HeroHud.new()
	hero_hud.name = "HeroHud"
	hud_layer.add_child(hero_hud)
	minimap = Minimap.new()
	minimap.name = "Minimap"
	hud_layer.add_child(minimap)
	minimap.setup(map, camera_rig)
	chat = GameChat.new()
	chat.name = "Chat"
	hud_layer.add_child(chat)
	chat.setup(self)
	match_overlay = MatchOverlay.new()
	match_overlay.name = "MatchOverlay"
	hud_layer.add_child(match_overlay)
	match_overlay.setup(self)
	screen_fx = ScreenFx.new()
	screen_fx.name = "ScreenFx"
	add_child(screen_fx)
	screen_fx.setup(hud_layer)


# --- Отладка ----------------------------------------------------------------------------

func _parse_user_args() -> Dictionary:
	var result := {}
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--"):
			var parts := arg.substr(2).split("=", true, 1)
			result[parts[0]] = parts[1] if parts.size() > 1 else ""
	return result


func _take_screenshot_and_quit(path: String) -> void:
	# Даём пару кадров на тени и прогрев шейдеров.
	for i in 20:
		await get_tree().process_frame
	var image := get_viewport().get_texture().get_image()
	var error := image.save_png(path)
	print("Screenshot saved to %s (error=%d)" % [path, error])
	get_tree().quit()
