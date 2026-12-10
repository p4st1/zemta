class_name CheatCommands
extends Node
## Команды для тестов — пишутся в чат (Enter), начинаются с «-», как в Dota.
## Работают, пока PlayerController.CHEATS_ENABLED. В чат не уходят: вместо сообщения
## там появляется ответ команды.
##
##   -help                 список команд
##   -gold [сумма]         выдать золото (по умолчанию 10000; можно отрицательное)
##   -lvlup [N]            +N уровней (по умолчанию 1)
##   -wtf / -unwtf         способности и предметы без перезарядки и без маны (у всех героев)
##   -refresh              полное здоровье и мана, перезарядки сброшены
##   -god / -ungod         свой герой не получает урон
##   -teleport (-tp)       свой герой — в точку под курсором
##   -respawn              мгновенно возродиться
##   -item <id>            предмет в сумку бесплатно (без id — список предметов)
##   -kill                 убить врага под курсором (или выбранного)
##   -killenemies          убить всех героев Мглы
##   -time <м:сс | сек>    перевести часы матча (волны и день/ночь — по новому времени)
##   -spawncreeps          выпустить волну крипов сейчас
##   -creeps on|off        включить или выключить волны крипов
##   -bots on|off          включить или выключить ботов (выключенные стоят на месте)
##   -fog / -nofog         вернуть или убрать туман войны
##   -speed <x>            скорость игры (0.1–8, 1 — обычная)
##
## run(текст) — выполнить, вернуть ответ для чата ("" — это не команда; строки — через \n).

const DEFAULT_GOLD := 10000
const SPEED_RANGE := Vector2(0.1, 8.0)
const GOD_MODIFIER := &"cheat_god"
## Сколько пунктов списка (-help, -item) в одной строке чата.
const LIST_PER_LINE := 3

const HELP := [
	["-gold [сумма]", "золото"], ["-lvlup [N]", "уровни"], ["-wtf / -unwtf", "без перезарядки и маны"],
	["-refresh", "здоровье, мана, перезарядки"], ["-god / -ungod", "неуязвимость"],
	["-tp", "телепорт к курсору"], ["-respawn", "возродиться"], ["-item <id>", "предмет"],
	["-kill", "убить врага под курсором"], ["-killenemies", "убить вражеских героев"],
	["-time <м:сс>", "часы матча"], ["-spawncreeps", "волна сейчас"], ["-creeps on|off", "волны крипов"],
	["-bots on|off", "боты"], ["-fog / -nofog", "туман войны"], ["-speed <x>", "скорость игры"],
]

var game: Game = null
## Без перезарядки и маны (у всех героев).
var wtf := false
## Свой герой неуязвим.
var god := false


func setup(p_game: Game) -> void:
	game = p_game


func _exit_tree() -> void:
	# Скорость игры — общая для движка: в меню и следующем матче она должна быть обычной.
	Engine.time_scale = 1.0


func _physics_process(_delta: float) -> void:
	if wtf:
		for hero in _all_heroes():
			_refresh_cooldowns(hero)
			hero.restore_mana(hero.get_max_mana())
	var hero := game.player_hero
	if god and hero != null and not hero.is_dead and _god_modifier(hero) == null:
		Modifier.new(GOD_MODIFIER, hero).named("Неуязвимость (тест)") \
			.with_state(Unit.State.INVULNERABLE).apply_to(hero)


## Выполнить команду. "" — текст не команда (обычное сообщение в чат).
func run(text: String) -> String:
	var words := text.strip_edges().split(" ", false)
	if words.is_empty() or not words[0].begins_with("-") or words[0].length() < 2:
		return ""
	var command := words[0].substr(1).to_lower()
	var arg := words[1] if words.size() > 1 else ""
	var hero := game.player_hero
	if hero == null:
		return "Герой ещё не появился"
	match command:
		"help", "?":
			var parts: Array[String] = []
			for entry in HELP:
				parts.append("%s — %s" % entry)
			return "Команды:\n" + _columns(parts, ";   ")
		"gold":
			var amount := DEFAULT_GOLD if arg.is_empty() else arg.to_int()
			if not arg.is_empty() and not arg.is_valid_int():
				return "Сумма — целое число: -gold 5000"
			if amount >= 0:
				hero.add_gold(amount)
			else:
				hero.spend_gold(mini(-amount, hero.gold))
			return "Золото: %d" % hero.gold
		"lvlup", "level":
			var levels := 1 if arg.is_empty() else maxi(arg.to_int(), 1)
			var target := mini(hero.level + levels, Hero.MAX_LEVEL)
			if target <= hero.level:
				return "Уже максимальный уровень"
			hero.add_experience(Hero.XP_TABLE[target - 1] - hero.experience)
			return "Уровень %d (очков навыков: %d)" % [hero.level, hero.skill_points]
		"wtf":
			wtf = true
			return "WTF включён: без перезарядки и маны"
		"unwtf":
			wtf = false
			return "WTF выключен"
		"refresh":
			if hero.is_dead:
				return "Герой мёртв: -respawn"
			hero.heal(hero.get_max_health())
			hero.restore_mana(hero.get_max_mana())
			_refresh_cooldowns(hero)
			return "Обновлено: здоровье, мана, перезарядки"
		"god":
			god = true
			return "Неуязвимость включена"
		"ungod":
			god = false
			var modifier := _god_modifier(hero)
			if modifier != null:
				modifier.expire()
			return "Неуязвимость выключена"
		"teleport", "tp":
			return _teleport(hero)
		"respawn":
			if not hero.is_dead:
				return "Герой и так жив"
			hero.respawn()
			game.camera_rig.focus_on(hero.global_position)
			return "Возрождён"
		"item":
			return _give_item(hero, arg)
		"kill":
			var target := _kill_target()
			if target == null:
				return "Наведите курсор на врага (или выберите его)"
			target.die(hero)
			return "Убит: " + target.unit_name
		"killenemies":
			var killed := 0
			for enemy in game.enemy_heroes:
				if is_instance_valid(enemy) and not enemy.is_dead:
					enemy.die(hero)
					killed += 1
			return "Убито вражеских героев: %d" % killed
		"time":
			return _set_time(arg)
		"spawncreeps":
			game.creep_spawner.spawn_wave(game.match_time)
			return "Волна крипов выпущена"
		"creeps":
			if arg != "on" and arg != "off":
				return "-creeps on или -creeps off"
			game.creep_spawner.enabled = arg == "on"
			return "Волны крипов " + ("включены" if arg == "on" else "выключены")
		"bots":
			if arg != "on" and arg != "off":
				return "-bots on или -bots off"
			return _set_bots(arg == "on")
		"fog", "nofog":
			if game.fog == null:
				return "Тумана в этом матче нет (--no-fog)"
			game.fog.reveal_all = command == "nofog"
			return "Туман войны " + ("убран" if game.fog.reveal_all else "включён")
		"speed":
			if not arg.is_valid_float():
				return "Скорость — число: -speed 2 (сейчас ×%s)" % snappedf(Engine.time_scale, 0.01)
			Engine.time_scale = clampf(arg.to_float(), SPEED_RANGE.x, SPEED_RANGE.y)
			return "Скорость игры: ×%s" % snappedf(Engine.time_scale, 0.01)
	return "Нет такой команды: -%s (список: -help)" % command


# --- Команды ---------------------------------------------------------------------------

func _teleport(hero: Hero) -> String:
	if hero.is_dead:
		return "Герой мёртв"
	var mouse := get_viewport().get_mouse_position()
	var point: Variant = game.camera_rig.screen_to_ground(mouse)
	if point == null:
		return "Курсор не над картой"
	# Не в деревья и не в обрыв: ближайшая проходимая точка.
	var landing := WalkGrid.closest_point(hero.get_world_3d().navigation_map, point)
	hero.order_stop()
	hero.global_position = landing
	return "Телепорт: %.0f, %.0f" % [landing.x, landing.z]


func _give_item(hero: Hero, item_id: String) -> String:
	var ids: Array[String] = []
	for item in Item.catalog():
		ids.append(String(item.id))
	if item_id.is_empty():
		return "Предметы (-item <id>):\n" + _columns(ids, ",  ")
	if not ids.has(item_id):
		return "Нет предмета «%s». Есть:\n%s" % [item_id, _columns(ids, ",  ")]
	var item := hero.give_item(StringName(item_id))
	if item == null:
		return "Некуда положить: сумка и тайник полны"
	return "Выдан: " + item.display_name


func _kill_target() -> Unit:
	var controller := game.player_controller
	for unit: Unit in [controller.hovered_unit, controller.selected_unit]:
		if is_instance_valid(unit) and not unit.is_dead and unit.team != game.player_hero.team \
				and unit.kind != Unit.Kind.BUILDING:
			return unit
	return null


## «12:30», «-0:15» или секунды.
func _set_time(arg: String) -> String:
	var seconds := 0.0
	if arg.contains(":"):
		var negative := arg.begins_with("-")
		var parts := arg.trim_prefix("-").split(":")
		if parts.size() != 2 or not parts[0].is_valid_int() or not parts[1].is_valid_int():
			return "Время — «м:сс» или секунды: -time 10:00"
		seconds = parts[0].to_int() * 60.0 + parts[1].to_int()
		if negative:
			seconds = -seconds
	elif arg.is_valid_float():
		seconds = arg.to_float()
	else:
		return "Время — «м:сс» или секунды: -time 10:00"
	game.match_time = seconds
	# Пропущенные волны не выпускаем все разом: следующая — по расписанию от нового времени.
	game.creep_spawner.skip_to(seconds)
	return "Время матча: " + Game.format_time(seconds)


func _set_bots(on: bool) -> String:
	var count := 0
	for hero in _all_heroes():
		var bot := hero.get_node_or_null("Bot") as HeroBot
		if bot == null:
			continue
		bot.process_mode = Node.PROCESS_MODE_INHERIT if on else Node.PROCESS_MODE_DISABLED
		if not on and not hero.is_dead:
			hero.order_stop()
		count += 1
	if count == 0:
		return "Ботов в матче нет"
	return "Боты " + ("включены" if on else "выключены — стоят на месте")


# --- Помощники -------------------------------------------------------------------------

## Пункты по LIST_PER_LINE в строке.
func _columns(entries: Array[String], separator: String) -> String:
	var lines: Array[String] = []
	for i in range(0, entries.size(), LIST_PER_LINE):
		lines.append(separator.join(entries.slice(i, i + LIST_PER_LINE)))
	return "\n".join(lines)


func _all_heroes() -> Array[Hero]:
	var result: Array[Hero] = []
	for hero in [game.player_hero, game.ally_hero] + game.enemy_heroes:
		if hero != null and is_instance_valid(hero):
			result.append(hero)
	return result


func _refresh_cooldowns(hero: Hero) -> void:
	for ability in hero.abilities:
		ability.cooldown_left = 0.0
	for item in hero.items:
		if item != null:
			item.cooldown_left = 0.0
	hero.clear_item_cooldowns()


func _god_modifier(hero: Hero) -> Modifier:
	for modifier in hero.modifiers:
		if modifier is Modifier and modifier.id == GOD_MODIFIER:
			return modifier
	return null
