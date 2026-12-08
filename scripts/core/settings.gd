class_name Settings
extends RefCounted
## Настройки игрока: хранятся в user://settings.cfg, читаются один раз при запуске.
##
## Графика:
##   fullscreen — полный экран или окно;
##   resolution — размер окна (в полноэкранном режиме не используется).
## Управление:
##   cursor_size — размер курсора (GameCursor.SIZES, 0 — системный);
##   keys — клавиши действий (KEY_ACTIONS): Settings.key(&"shop") и т.п. Клавиши
##          физические (по месту на клавиатуре), поэтому работают в любой раскладке.
## Игра:
##   auto_attack  — герой игрока сам бьёт врагов рядом, когда стоит без приказа;
##   edge_pan     — камера едет, когда мышь у края экрана;
##   camera_speed — множитель скорости прокрутки камеры (CAMERA_SPEED_MIN..MAX).
## Звук (громкость 0..1, 0 — выключено):
##   volume_master    — всё сразу (шина Master);
##   volume_effects   — бой: герои, способности, предметы (шина BUS_EFFECTS);
##   volume_interface — интерфейс и оповещения: магазин, добивания, начало матча
##                      (шина BUS_INTERFACE).
## Профиль (левая колонка главного меню):
##   nickname — ник игрока (пусто — имя пользователя системы, см. get_nickname());
##   avatar   — ключ героя, чей портрет на аватарке (пусто — буквы ника);
##   friends  — ники друзей.
##
## Settings.ensure_loaded() — прочитать файл и применить (вызывает главное меню);
## после изменения — Settings.apply(window) и Settings.save().

const PATH := "user://settings.cfg"
## Размеры окна на выбор (больше экрана — не предлагаем).
const RESOLUTIONS: Array[Vector2i] = [
	Vector2i(1280, 720),
	Vector2i(1366, 768),
	Vector2i(1600, 900),
	Vector2i(1920, 1080),
	Vector2i(2560, 1440),
]
const DEFAULT_RESOLUTION := Vector2i(1600, 900)
## Действия, которым можно назначить клавишу: [id, название, клавиша по умолчанию].
const KEY_ACTIONS := [
	[&"ability_1", "Способность 1", KEY_Q],
	[&"ability_2", "Способность 2", KEY_W],
	[&"ability_3", "Способность 3", KEY_E],
	[&"ability_4", "Способность 4 (ульта)", KEY_R],
	[&"item_1", "Предмет 1", KEY_1],
	[&"item_2", "Предмет 2", KEY_2],
	[&"item_3", "Предмет 3", KEY_3],
	[&"item_4", "Предмет 4", KEY_4],
	[&"item_5", "Предмет 5", KEY_5],
	[&"item_6", "Предмет 6", KEY_6],
	[&"ability_5", "Доп. способность (подрыв)", KEY_D],
	[&"attack", "Атака с ходу", KEY_A],
	[&"stop", "Стоп", KEY_S],
	[&"hold", "Стоять на месте", KEY_H],
	[&"shop", "Магазин", KEY_B],
	[&"courier", "Курьер: доставить", KEY_F],
	[&"camera", "Камера к герою", KEY_SPACE],
]
const CAMERA_SPEED_MIN := 0.5
const NICKNAME_MAX_LENGTH := 20
const FRIENDS_MAX := 30
## Друзья для начала (пока игра без сети — для вида).
const DEFAULT_FRIENDS := ["Мглистый", "Тень_у_башни", "Колибрятина", "Чифирчик", "Добивальщик", "Северный_ветер"]
const BUS_EFFECTS := &"Effects"
const BUS_INTERFACE := &"Interface"
const CAMERA_SPEED_MAX := 2.0
## Эти клавиши назначить нельзя: Esc — пауза и отмена, Enter — чат, модификаторы —
## Ctrl+клавиша и т.п.
const RESERVED_KEYS := [KEY_ESCAPE, KEY_ENTER, KEY_KP_ENTER, KEY_CTRL, KEY_SHIFT, KEY_ALT, KEY_META, KEY_CAPSLOCK]
const KEY_NAMES := {
	KEY_SPACE: "Пробел", KEY_TAB: "Tab", KEY_ENTER: "Enter", KEY_BACKSPACE: "Backspace",
	KEY_QUOTELEFT: "`", KEY_MINUS: "-", KEY_EQUAL: "=",
}

static var fullscreen := false
static var resolution := DEFAULT_RESOLUTION
static var cursor_size := 0
static var keys := default_keys()
static var auto_attack := true
static var edge_pan := true
static var camera_speed := 1.0
static var volume_master := 1.0
static var volume_effects := 1.0
static var volume_interface := 1.0
static var nickname := ""
static var avatar := ""
static var friends: Array = DEFAULT_FRIENDS.duplicate()

static var _loaded := false


## Читает файл (один раз за запуск) и применяет к окну игры.
static func ensure_loaded(window: Window) -> void:
	if _loaded:
		return
	_loaded = true
	load_file()
	apply(window)


static func load_file() -> void:
	var config := ConfigFile.new()
	if config.load(PATH) != OK:
		return
	fullscreen = config.get_value("graphics", "fullscreen", fullscreen)
	resolution = config.get_value("graphics", "resolution", resolution)
	cursor_size = config.get_value("controls", "cursor_size", cursor_size)
	for entry in KEY_ACTIONS:
		keys[entry[0]] = config.get_value("keys", String(entry[0]), keys[entry[0]])
	auto_attack = config.get_value("game", "auto_attack", auto_attack)
	edge_pan = config.get_value("game", "edge_pan", edge_pan)
	camera_speed = clampf(config.get_value("game", "camera_speed", camera_speed), CAMERA_SPEED_MIN, CAMERA_SPEED_MAX)
	volume_master = clampf(config.get_value("audio", "master", volume_master), 0.0, 1.0)
	volume_effects = clampf(config.get_value("audio", "effects", volume_effects), 0.0, 1.0)
	volume_interface = clampf(config.get_value("audio", "interface", volume_interface), 0.0, 1.0)
	nickname = str(config.get_value("profile", "nickname", nickname)).left(NICKNAME_MAX_LENGTH)
	avatar = str(config.get_value("profile", "avatar", avatar))
	var saved_friends = config.get_value("profile", "friends", friends)
	if saved_friends is Array:
		friends = saved_friends.map(func(name) -> String: return str(name)).slice(0, FRIENDS_MAX)


static func save() -> void:
	var config := ConfigFile.new()
	config.set_value("graphics", "fullscreen", fullscreen)
	config.set_value("graphics", "resolution", resolution)
	config.set_value("controls", "cursor_size", cursor_size)
	for entry in KEY_ACTIONS:
		config.set_value("keys", String(entry[0]), keys[entry[0]])
	config.set_value("game", "auto_attack", auto_attack)
	config.set_value("game", "edge_pan", edge_pan)
	config.set_value("game", "camera_speed", camera_speed)
	config.set_value("audio", "master", volume_master)
	config.set_value("audio", "effects", volume_effects)
	config.set_value("audio", "interface", volume_interface)
	config.set_value("profile", "nickname", nickname)
	config.set_value("profile", "avatar", avatar)
	config.set_value("profile", "friends", friends)
	config.save(PATH)


## Ник для показа: заданный игроком или имя пользователя системы.
static func get_nickname() -> String:
	if not nickname.strip_edges().is_empty():
		return nickname
	var system_name := OS.get_environment("USER")
	return system_name.capitalize().left(NICKNAME_MAX_LENGTH) if not system_name.is_empty() else "Игрок"


## Применяет всё: графику, курсор, звук и игровые настройки.
static func apply(window: Window) -> void:
	apply_graphics(window)
	GameCursor.apply(cursor_size)
	apply_audio()
	apply_game()


## Громкость шин. Шины эффектов и интерфейса создаются здесь же (идут в Master);
## пока их нет, проигрыватели с такой шиной звучат через Master.
static func apply_audio() -> void:
	for bus_name in [BUS_EFFECTS, BUS_INTERFACE]:
		if AudioServer.get_bus_index(bus_name) < 0:
			AudioServer.add_bus()
			var index := AudioServer.bus_count - 1
			AudioServer.set_bus_name(index, bus_name)
			AudioServer.set_bus_send(index, &"Master")
	_set_bus_volume(&"Master", volume_master)
	_set_bus_volume(BUS_EFFECTS, volume_effects)
	_set_bus_volume(BUS_INTERFACE, volume_interface)


## Громкость шины (&"Master", BUS_EFFECTS, BUS_INTERFACE) — для окна настроек.
static func get_volume(bus_name: StringName) -> float:
	match bus_name:
		BUS_EFFECTS: return volume_effects
		BUS_INTERFACE: return volume_interface
	return volume_master


static func set_volume(bus_name: StringName, volume: float) -> void:
	volume = clampf(volume, 0.0, 1.0)
	match bus_name:
		BUS_EFFECTS: volume_effects = volume
		BUS_INTERFACE: volume_interface = volume
		_: volume_master = volume
	apply_audio()


static func _set_bus_volume(bus_name: StringName, volume: float) -> void:
	var index := AudioServer.get_bus_index(bus_name)
	if index < 0:
		return
	AudioServer.set_bus_mute(index, volume <= 0.0)
	AudioServer.set_bus_volume_db(index, linear_to_db(maxf(volume, 0.0001)))


## Автоатака — герою игрока в идущем матче (камера читает свои настройки сама).
static func apply_game() -> void:
	if Game.instance != null and Game.instance.player_hero != null:
		apply_to_player_hero(Game.instance.player_hero)


static func apply_to_player_hero(hero: Hero) -> void:
	hero.auto_attack = auto_attack


## Применяет графику к окну: режим и размер (окно — по центру экрана).
static func apply_graphics(window: Window) -> void:
	if window == null or DisplayServer.get_name() == "headless":
		return
	if fullscreen:
		window.mode = Window.MODE_FULLSCREEN
		return
	if window.mode != Window.MODE_WINDOWED:
		window.mode = Window.MODE_WINDOWED
	window.size = resolution
	window.move_to_center()


## Размеры окна, которые помещаются на текущий экран.
static func available_resolutions(window: Window) -> Array[Vector2i]:
	var screen := DisplayServer.screen_get_size(window.current_screen if window != null else -1)
	var result: Array[Vector2i] = []
	for size in RESOLUTIONS:
		if size.x <= screen.x and size.y <= screen.y:
			result.append(size)
	if result.is_empty():
		result.append(RESOLUTIONS[0])
	return result


# --- Клавиши ------------------------------------------------------------------------------

static func default_keys() -> Dictionary:
	var result := {}
	for entry in KEY_ACTIONS:
		result[entry[0]] = entry[2]
	return result


## Клавиша действия (физическая, как InputEventKey.physical_keycode).
static func key(action: StringName) -> Key:
	return keys.get(action, KEY_NONE)


## Какое действие на этой клавише (&"" — никакого).
static func action_for(physical_key: Key) -> StringName:
	for action in keys:
		if keys[action] == physical_key:
			return action
	return &""


## Название клавиши для подписей: «Q», «1», «Пробел».
static func key_name(action: StringName) -> String:
	return key_label(key(action))


static func key_label(physical_key: Key) -> String:
	if KEY_NAMES.has(physical_key):
		return KEY_NAMES[physical_key]
	return OS.get_keycode_string(physical_key)


static func can_bind(physical_key: Key) -> bool:
	return physical_key != KEY_NONE and not RESERVED_KEYS.has(physical_key)


## Назначает клавишу. Если она уже занята другим действием — меняет их местами.
## Возвращает действие, у которого клавиша сменилась заодно (или &"").
static func bind(action: StringName, physical_key: Key) -> StringName:
	if not keys.has(action) or not can_bind(physical_key):
		return &""
	var other := action_for(physical_key)
	if other == action:
		return &""
	if other != &"":
		keys[other] = keys[action]
	keys[action] = physical_key
	return other


static func reset_keys() -> void:
	keys = default_keys()


static func action_title(action: StringName) -> String:
	for entry in KEY_ACTIONS:
		if entry[0] == action:
			return entry[1]
	return String(action)
