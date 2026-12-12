class_name HeroBot
extends Node
## Бот, который управляет героем теми же приказами, что и игрок.
##
## Каждые THINK_INTERVAL секунд выбирает одно из состояний:
##   RETREAT — мало здоровья: к фонтану (по пути — защитные способности), там до 90%;
##   FIGHT   — враг слаб и не под своей башней: способности + атака до победного;
##   LANE    — стоит за своей волной крипов на миде, добивает вражеских крипов,
##             денаит своих, бьёт подставившегося героя, ломает башню, когда её танкуют крипы.
## Под вражескую башню без своих крипов не лезет; если башня бьёт его — отходит.
## Очки навыков вкладывает сам: ульта, когда можно, остальное — по приоритету героя.
##
## Использование:  var bot := HeroBot.new(); hero.add_child(bot); bot.setup(hero)

enum State { LANE, FIGHT, RETREAT, DEAD }

const THINK_INTERVAL := 0.15
const LANE := MapLayout.Lane.MID

## Здоровье (доля), ниже которого уходит лечиться, и при котором возвращается.
const RETREAT_HEALTH := 0.25
const RETREAT_HEALTH_PRESSURED := 0.40
## Врагов рядом больше, чем нас (2 на 1), — уходим раньше.
const RETREAT_HEALTH_OUTNUMBERED := 0.55
const RETURN_HEALTH := 0.85
const RETURN_MANA := 0.60
## Насколько стоит позади своего фронта крипов (по линии).
const BEHIND_WAVE := 1.5
const RANGED_EXTRA_BEHIND := 2.0
## Запас к радиусу вражеской башни, чтобы не заходить под неё.
const TOWER_MARGIN := 1.5
## Сбоку от линии — чтобы не толкаться со своими крипами.
const LANE_SIDE_OFFSET := 1.2
## Насколько далеко (сверх радиуса атаки) готов подойти ради добивания.
const LAST_HIT_REACH := 2.5
## Сколько вражеских крипов, бьющих нас, заставляет отойти (сбросить агро).
const CREEP_AGGRO_LIMIT := 2
## Насколько отходить за свой фронт, сбрасывая агро.
const AGGRO_DROP_DISTANCE := 4.0
## Небольшой запас к предсказанию (сек): реакция и неточность.
const LAST_HIT_TIME_MARGIN := 0.1
## Бить героя «между делом», если своего здоровья не меньше этого.
const HARASS_MIN_HEALTH := 0.55
## Враг считается добиваемым при таком здоровье (доля) или если сильно слабее нас.
const KILL_HEALTH := 0.35
const KILL_HEALTH_RATIO := 0.55
const FIGHT_MIN_HEALTH := 0.35
const FIGHT_RANGE := 10.0
## Враг дальше — бой прекращаем.
const CHASE_LIMIT := 14.0
## Командная игра (2 на 2): в каком радиусе считаем своих и чужих героев.
const TEAM_RADIUS := 9.0
## Помогаем союзнику в драке, если у нас самих здоровья не меньше этого.
const ASSIST_MIN_HEALTH := 0.4
## Драка «числом»: нас больше, у нас здоровья не меньше этого, а враг не полный.
const ADVANTAGE_MIN_HEALTH := 0.5
const ADVANTAGE_ENEMY_HEALTH := 0.85
## Расстояние между союзниками на линии (поперёк линии).
const TEAM_LANE_SPREAD := 1.8
## «Под шконку» союзника, если у него меньше этого здоровья и рядом враг.
const BUNK_ALLY_HEALTH := 0.35
## Чифир «просто так» — если обоим не хватает хотя бы такой доли его лечения.
const CHIFIR_HEAL_USE := 0.8

## Что делать со способностью (по её id). Неизвестные — по типу цели.
const ABILITY_TAGS := {
	&"rock_hideout": "defensive",
	&"spare_brain": "brain",
	&"rock_roll": "roll",
	&"summon_wolfhound": "summon",
	&"thousand_faces": "execute",
	&"riddle": "nuke_harass",
	&"under_the_bunk": "bunk",
	&"chifir": "ally_hero",
	&"humiliate": "nuke",
	&"tentacle_grab": "nuke",
	&"ink_cloud": "cloud",
	&"cut_tentacle": "self_heal",
	&"wrap_ally": "wrap",
	&"flower_bed": "flowers",
	&"swift_dash": "dash",
	&"nectar_rush": "rush",
	&"frenzy": "frenzy",
	&"brepsi": "brepsi",
	&"nitroglycerin": "nitro",
	&"detonate": "detonate",
	&"soap": "soap",
	&"fight_club": "fight_club",
}
## Способности с магическим уроном — их усиливает «Запасной мозг» Rock Star.
const MAGIC_ABILITIES: Array[StringName] = [&"riddle", &"humiliate", &"tentacle_grab"]
## «Рок-н-ролл»: врываемся, если враг не дальше этого; убегаем, если здоровья меньше.
const ROLL_ENGAGE_DISTANCE := 7.0
const ROLL_ESCAPE_HEALTH := 0.35
## Тайно Дернул. Брепси — герою (себе или союзнику), у кого меньше этой доли здоровья,
## если лечение не пропадёт зря (недостаёт хотя бы BREPSI_USE его размера).
const BREPSI_HEALTH := 0.5
const BREPSI_USE := 0.8
## Нитроглицерин на линии — по герою, если маны больше этой доли (держим на ульту).
const NITRO_HARASS_MANA := 0.6
## Дуэль при отступлении — если догоняющий не дальше этого: в поединке здоровье свежее.
const DUEL_ESCAPE_DISTANCE := 5.0
## Колибри. Цветы при отступлении — если догоняющий не дальше этого.
const FLOWERS_ESCAPE_DISTANCE := 6.0
## Рывок прочь: враг не дальше этого и здоровья меньше доли.
const DASH_ESCAPE_DISTANCE := 8.0
const DASH_ESCAPE_HEALTH := 0.5
## Рывок вдогонку: враг дальше удара на столько, но ближе DASH_CHASE_MAX.
const DASH_CHASE_GAP := 2.5
const DASH_CHASE_MAX := 6.5
## Рывок только туда, куда Колибри уже смотрит (рывок летит вперёд по взгляду).
const DASH_FACING := 0.8
## «Нектарный прилив»: в драке, когда враг ближе этого; при отступлении — от погони.
const RUSH_DISTANCE := 6.0
## Ульта: враг слабее этой доли здоровья (или нас больше), сами не ниже FRENZY_MIN_HEALTH.
const FRENZY_ENEMY_HEALTH := 0.55
const FRENZY_MIN_HEALTH := 0.3
## Сколько расходников держать в сумке (докупаются у фонтана, пока хватает золота).
const SALVE_STOCK := 2
const TEA_STOCK := 2
const TP_STOCK := 1
## Предметы на характеристики на лишнее золото: сначала сапоги, потом по очереди (здоровье, броня, урон).
## Три слота оставляем под мазь, чай и свиток телепортации.
const STAT_ITEMS: Array[StringName] = [&"vitality_amulet", &"chain_mail", &"cleaver"]
const CONSUMABLE_SLOTS := 3
## Свиток на линию: если переносит вперёд по линии хотя бы на столько (м).
const TP_LANE_SAVING := 30.0
## Свиток домой при отступлении: если до фонтана дальше этого (м) и рядом никого.
const TP_HOME_DISTANCE := 40.0
## Враг ближе этого (м) — свиток не читаем: собьёт или догонит, пока стоим.
const TP_SAFE_DISTANCE := 12.0
## Ближе к фонтану курьера не зовём — быстрее дойти самому.
const COURIER_MIN_DISTANCE := 25.0
## Пить, только если враждебный герой не ближе этого (его урон сбивает лечение).
const DRINK_SAFE_DISTANCE := 8.0
## Пить, если не хватает хотя бы такой доли того, что восстановит расходник.
const DRINK_MISSING_SHARE := 0.8
## Мана, с которой можно потратить способность на харас на линии.
const HARASS_MANA := 0.7

var hero: Hero = null
var state: State = State.LANE
## Последнее решение (для отладки и тестов).
var last_decision := ""

var _route: Array[Vector3] = []
var _think_timer := 0.0
var _harass_cooldown := 0.0
var _last_move_point := Vector3.INF
var _riddle_answerer := Callable()


func setup(p_hero: Hero) -> void:
	hero = p_hero
	hero.is_player = false
	# Сам решает, кого бить: иначе герой сам цеплялся бы к ближайшим врагам.
	hero.auto_attack = false
	_route = MapLayout.get_creep_route(hero.team, LANE)
	hero.attack_landed.connect(_on_attack_landed)
	_riddle_answerer = _answer_riddle
	Authority.Riddle.answerers.append(_riddle_answerer)


func _exit_tree() -> void:
	Authority.Riddle.answerers.erase(_riddle_answerer)


func _physics_process(delta: float) -> void:
	if hero == null or (Game.instance != null and Game.instance.is_game_over):
		return
	_harass_cooldown = maxf(0.0, _harass_cooldown - delta)
	_think_timer -= delta
	if _think_timer > 0.0:
		return
	_think_timer = THINK_INTERVAL
	_think()


# =====================================================================================
# Решения
# =====================================================================================

func _think() -> void:
	_learn_abilities()
	_shop()
	if hero.is_dead:
		state = State.DEAD
		_last_move_point = Vector3.INF
		return
	if state == State.DEAD:
		state = State.RETREAT  # после возрождения — сначала долечиться у фонтана

	var enemy := _find_enemy_hero()
	var health := hero.get_health_fraction()

	# В поединке «Бойцовского клуба» герой пропал с карты — тут делать нечего.
	if FightClub.is_dueling(hero):
		_decide("бойцовский клуб")
		return
	# Катание на камне (The Rock Star) — только рулим.
	if hero is RockStar and (hero as RockStar).is_rolling():
		_steer_roll(enemy)
		return
	# Идёт применение способности — не мешаем.
	if hero.order == Actor.Order.CAST:
		return
	# Колибри в «Неистовстве» сама бьёт цель; бот только добавляет способности по ней.
	if hero is Hummingbird and (hero as Hummingbird).frenzy.active:
		var frenzy_target := (hero as Hummingbird).frenzy.target as Hero
		if frenzy_target == null or not _use_abilities(frenzy_target, "fight"):
			_decide("неистовство")
		return

	# Схватило щупальце Inkwell — бьём щупальце (4 удара его ломают).
	var grip := _tentacle_holding_me()
	if grip != null:
		if hero.can_attack_target(grip):
			_decide("бью щупальце")
			if hero.order != Actor.Order.ATTACK or hero.order_target != grip:
				hero.order_attack(grip)
				_last_move_point = Vector3.INF
			return

	# Мазь и чай — мгновенно, без отдельного хода.
	_use_consumables()

	# --- Отступление ---
	# Под давлением: враг рядом и здоровее нас. В меньшинстве: врагов рядом больше, чем нас.
	var pressured := enemy != null and hero.flat_distance_to(enemy.global_position) < 9.0 \
		and enemy.get_health_fraction() > health
	var outnumbered := _enemies_near(hero.global_position, TEAM_RADIUS).size() \
		> _allies_near(hero.global_position, TEAM_RADIUS).size() + 1
	var retreat_at := RETREAT_HEALTH
	if outnumbered:
		retreat_at = RETREAT_HEALTH_OUTNUMBERED
	elif pressured:
		retreat_at = RETREAT_HEALTH_PRESSURED
	# С выпитой мазью/чаем считаем и то, что ещё восстановится: можно не ходить к фонтану.
	var health_soon := (hero.health + _pending_regen(&"heal_per_tick")) / hero.get_max_health()
	var mana_soon := (hero.mana + _pending_regen(&"mana_per_tick")) / maxf(hero.get_max_mana(), 1.0)
	if state == State.RETREAT:
		if health_soon >= RETURN_HEALTH and (hero.get_max_mana() <= 0.0 or mana_soon >= RETURN_MANA):
			state = State.LANE
	elif health_soon < retreat_at:
		state = State.RETREAT
	if state == State.RETREAT:
		if not _teleport_home():
			_retreat(enemy)
		return

	# --- Стоим в чернилах — выходим (там мажем и медленно ходим) ---
	var escape := _ink_cloud_escape()
	if escape != Vector3.INF and hero.can_move():
		_decide("выхожу из чернил")
		_move_to(escape)
		return

	# --- Башня бьёт нас — уходим из-под неё ---
	var hostile_tower := _tower_attacking_me()
	if hostile_tower != null:
		state = State.LANE
		_decide("ухожу из-под башни")
		_move_to(_point_outside_tower(hostile_tower))
		return

	# --- Крипы переключились на нас — отходим за своих ---
	var aggro := _creeps_attacking_me()
	if aggro >= CREEP_AGGRO_LIMIT + (1 if health > 0.8 else 0) and state != State.FIGHT:
		state = State.LANE
		_decide("сбрасываю агро крипов")
		_move_to(_point_at(_progress(hero.global_position) - AGGRO_DROP_DISTANCE, LANE_SIDE_OFFSET))
		return

	# --- Бой ---
	if enemy != null and _should_fight(enemy, health):
		state = State.FIGHT
		_fight(enemy)
		return

	state = State.LANE
	if _teleport_to_lane():
		return
	_lane(enemy)


# --- Свиток телепортации --------------------------------------------------------------

## Слот готового к применению свитка (или -1).
func _teleport_slot() -> int:
	for slot in hero.items.size():
		var item := hero.get_item(slot)
		if item is TeleportScroll and item.can_cast():
			return slot
	return -1


## Можно ли спокойно постоять 3 секунды: рядом нет врагов, нас не бьют крипы и башня.
## До начала матча свиток не тратим — за отсчёт до линии можно дойти пешком.
func _safe_to_channel() -> bool:
	if Game.instance != null and Game.instance.match_time < 0.0:
		return false
	return _enemies_near(hero.global_position, TP_SAFE_DISTANCE).is_empty() \
		and _creeps_attacking_me() == 0 and _tower_attacking_me() == null


## От фонтана (после возрождения, лечения) — на линию к своей башне, если так сильно ближе.
func _teleport_to_lane() -> bool:
	var slot := _teleport_slot()
	if slot == -1 or not _safe_to_channel():
		return false
	var spot := _lane_spot()
	var landing := TeleportScroll.landing_point(hero, spot)
	# Только вперёд по линии, и чтобы это заметно сокращало дорогу: назад к своей волне
	# (у базы появились крипы) — пешком.
	if _progress(landing) - _progress(hero.global_position) < TP_LANE_SAVING:
		return false
	# Не прыгаем прямо к врагу.
	if not _enemies_near(landing, TP_SAFE_DISTANCE).is_empty():
		return false
	if hero.order_use_item(slot, null, spot):
		_decide("свиток: на линию")
		_last_move_point = Vector3.INF
		return true
	return false


## Отступаем издалека и погони нет — домой свитком, а не пешком.
func _teleport_home() -> bool:
	if hero.flat_distance_to(hero.get_respawn_point()) < TP_HOME_DISTANCE:
		return false
	var slot := _teleport_slot()
	if slot == -1 or not _safe_to_channel():
		return false
	if hero.order_use_item(slot, null, MapLayout.get_fountain_position(hero.team)):
		_decide("свиток: домой")
		_last_move_point = Vector3.INF
		return true
	return false


func _retreat(enemy: Hero) -> void:
	if _use_abilities(enemy, "retreat"):
		return
	var fountain := hero.get_respawn_point()
	if hero.flat_distance_to(fountain) > 1.5:
		_decide("отступаю к фонтану")
		_move_to(fountain)
	else:
		_decide("лечусь у фонтана")
		_stop()


func _should_fight(enemy: Hero, health: float) -> bool:
	if health < FIGHT_MIN_HEALTH:
		return false
	var distance := hero.flat_distance_to(enemy.global_position)
	var limit := CHASE_LIMIT if state == State.FIGHT else FIGHT_RANGE
	if distance > limit:
		return false
	# Под его башню за ним не идём — и сами под неё не лезем.
	if _enemy_tower_covering(enemy.global_position, 0.5) != null \
			or _enemy_tower_covering(hero.global_position, 0.0) != null:
		return false
	var weak := enemy.get_health_fraction() < KILL_HEALTH \
		or enemy.health < hero.health * KILL_HEALTH_RATIO
	# Командный счёт: сколько нас рядом и сколько их у цели.
	var ours := _allies_near(hero.global_position, TEAM_RADIUS).size() + 1
	var theirs := _enemies_near(enemy.global_position, TEAM_RADIUS).size()
	# Их больше — в драку не лезем (кроме добивания почти мёртвого).
	if theirs > ours and enemy.get_health_fraction() >= KILL_HEALTH * 0.6:
		return false
	# Союзник уже бьёт этого героя или этот герой гонится за союзником — помогаем.
	var assist := (_ally_focus() == enemy or _ally_attacker() == enemy) and health >= ASSIST_MIN_HEALTH
	# Нас больше — давим.
	var advantage := ours > theirs and health >= ADVANTAGE_MIN_HEALTH \
		and enemy.get_health_fraction() < ADVANTAGE_ENEMY_HEALTH
	return weak or assist or advantage


func _fight(enemy: Hero) -> void:
	if _use_abilities(enemy, "fight"):
		return
	_decide("бой с %s" % enemy.unit_name)
	if hero.order != Actor.Order.ATTACK or hero.order_target != enemy:
		hero.order_attack(enemy)
		_last_move_point = Vector3.INF


func _lane(enemy: Hero) -> void:
	if _use_abilities(enemy, "lane"):
		return

	# Добить/денайнуть — главное занятие на линии.
	var last_hit := _pick_last_hit()
	if last_hit != null:
		_decide(("денай " if last_hit.team == hero.team else "добиваю ") + last_hit.unit_name)
		if hero.order != Actor.Order.ATTACK or hero.order_target != last_hit:
			hero.order_attack(last_hit)
			_last_move_point = Vector3.INF
		return
	# Уже бьём крипа/героя/башню — даём закончить удар.
	if hero.order == Actor.Order.ATTACK and Unit.is_valid_target(hero.order_target) \
			and (hero._in_windup or hero.order_target.kind == Unit.Kind.BUILDING):
		return

	# Подставился — бьём разок.
	if enemy != null and _can_harass(enemy):
		_decide("бью героя")
		_harass_cooldown = hero.get_attack_interval() * 2.5
		hero.order_attack(enemy)
		_last_move_point = Vector3.INF
		return

	# Крипы танкуют башню — помогаем ломать.
	var siege := _tower_to_siege(enemy)
	if siege != null:
		_decide("ломаю башню")
		if hero.order != Actor.Order.ATTACK or hero.order_target != siege:
			hero.order_attack(siege)
			_last_move_point = Vector3.INF
		return

	var spot := _lane_spot()
	if hero.flat_distance_to(spot) > 1.0:
		_decide("иду на позицию")
		_move_to(spot)
	else:
		_decide("жду крипов")
		_stop()


func _can_harass(enemy: Hero) -> bool:
	if _harass_cooldown > 0.0 or hero.get_health_fraction() < HARASS_MIN_HEALTH:
		return false
	if not hero.can_attack_target(enemy) or not hero.is_in_attack_range(enemy, 0.3):
		return false
	# Атака по герою под вражеской башней = башня бьёт нас.
	return _enemy_tower_covering(hero.global_position, TOWER_MARGIN) == null


# =====================================================================================
# Способности
# =====================================================================================

# =====================================================================================
# Предметы: покупка у фонтана и мазь/чай
# =====================================================================================

## У фонтана (или мёртвым) докупаем мазь и чай до запаса.
## Покупки. У фонтана (или мёртвым) — сразу в сумку; на линии — в тайник, а привезёт курьер.
## Считаем всё своё: сумку, тайник и то, что уже везёт курьер.
func _shop() -> void:
	var at_shop := hero.can_shop_here()
	for want: Array in [[&"teleport_scroll", TP_STOCK], [&"healing_salve", SALVE_STOCK], [&"mana_tea", TEA_STOCK]]:
		# С линии расходники докупаем, только когда кончились: не гоняем курьера за каждой банкой.
		if not at_shop and _owned(want[0]) > 0:
			continue
		while _owned(want[0]) < want[1] and hero.get_buy_error(want[0]).is_empty():
			hero.buy_item(want[0])
	# Остаток — в характеристики: сначала сапоги (одни), потом каждый раз того,
	# чего у нас меньше всего.
	while _stat_item_count() < hero.items.size() - CONSUMABLE_SLOTS:
		var pick := STAT_ITEMS[0]
		for item_id in STAT_ITEMS:
			if _owned(item_id) < _owned(pick):
				pick = item_id
		if _owned(&"boots") == 0:
			pick = &"boots"
		if not hero.get_buy_error(pick).is_empty() or not hero.buy_item(pick):
			break
	_call_courier()


## Зовём курьера, если в тайнике есть что-то, что влезет в сумку. Не зовём, когда сами
## идём к фонтану (заберём тайник там) или уже рядом с ним.
func _call_courier() -> void:
	var courier := hero.courier
	if courier == null or hero.is_dead or not hero.has_stash_items() or not hero.stash_fits_bag():
		return
	if state == State.RETREAT or hero.flat_distance_to(MapLayout.get_fountain_position(hero.team)) < COURIER_MIN_DISTANCE:
		return
	if courier.get_deliver_error().is_empty() and courier.order_deliver():
		_decide("зову курьера")


## Сколько штук предмета у нас всего: в сумке, в тайнике и у курьера.
func _owned(item_id: StringName) -> int:
	var total := hero.count_item(item_id) + hero.count_in_stash(item_id)
	if hero.courier != null:
		for item in hero.courier.cargo:
			if item.id == item_id:
				total += maxi(item.charges, 1)
	return total


func _stat_item_count() -> int:
	var total := _owned(&"boots")
	for item_id in STAT_ITEMS:
		total += _owned(item_id)
	return total


## Пьём мазь/чай, когда не хватает здоровья/маны, лечение не пропадёт зря, рядом нет
## врага, чей урон его собьёт, и мы не у фонтана (там лечит фонтан).
func _use_consumables() -> void:
	if hero.is_in_shop_range():
		return
	if not _enemies_near(hero.global_position, DRINK_SAFE_DISTANCE).is_empty() or _tower_attacking_me() != null:
		return
	_drink(&"healing_salve", "heal", hero.get_max_health() - hero.health)
	if hero.get_max_mana() > 0.0:
		_drink(&"mana_tea", "mana", hero.get_max_mana() - hero.mana)


func _drink(item_id: StringName, value_key: String, missing: float) -> void:
	if Modifier.find_on(hero, item_id) != null:
		return  # уже действует
	for slot in hero.items.size():
		var item := hero.get_item(slot)
		if item == null or item.id != item_id:
			continue
		if missing >= item.get_value(value_key) * DRINK_MISSING_SHARE and hero.order_use_item(slot):
			_decide("пью: " + item.display_name)
		return


## Сколько ещё восстановят действующие мазь/чай (поле heal_per_tick или mana_per_tick).
func _pending_regen(field: StringName) -> float:
	var total := 0.0
	for modifier in hero.modifiers:
		if modifier is Item.RegenModifier and not modifier.is_expired() and modifier.remaining > 0.0:
			total += float(modifier.get(field)) * modifier.remaining / modifier.tick_interval
	return total


## Применяет одну подходящую способность. true — приказ отдан.
func _use_abilities(enemy: Hero, mode: String) -> bool:
	for i in _ability_order():
		var ability := hero.get_ability(i)
		if ability == null or not ability.can_cast():
			continue
		var tag := _ability_tag(ability)
		var distance := hero.flat_distance_to(enemy.global_position) if enemy != null else INF
		match tag:
			"summon":
				var existing: Variant = ability.get("wolf")
				var alive: bool = existing != null and is_instance_valid(existing) and not existing.is_dead
				if not alive and _mana_fraction() > 0.4:
					return _cast(i, null, Vector3.ZERO, "призываю: " + ability.display_name)
			"defensive":
				var threatened := distance < 8.0 or _tower_attacking_me() != null
				if mode == "retreat" and threatened and hero.get_health_fraction() < RETREAT_HEALTH:
					return _cast(i, null, Vector3.ZERO, "прячусь: " + ability.display_name)
			"buff_self":
				if mode == "fight" and distance < hero.get_attack_range() + 3.0 and ability.is_valid_target(hero):
					return _cast(i, hero, Vector3.ZERO, "бафф: " + ability.display_name)
			"engage":
				if mode == "fight" and distance < 5.0:
					return _cast(i, null, Vector3.ZERO, "врываюсь: " + ability.display_name)
			"roll":
				# На камне быстро: догнать врага в драке или укатиться от погони.
				if mode == "fight" and distance < ROLL_ENGAGE_DISTANCE:
					return _cast(i, null, Vector3.ZERO, "врываюсь: " + ability.display_name)
				if mode == "retreat" and distance < 6.0 and hero.get_health_fraction() < ROLL_ESCAPE_HEALTH:
					return _cast(i, null, Vector3.ZERO, "укатываюсь: " + ability.display_name)
			"brain":
				var thinker := _ally_for_brain(ability)
				if thinker != null:
					return _cast(i, thinker, Vector3.ZERO, "мозг союзнику: " + ability.display_name)
			"execute":
				if mode == "fight" and enemy.get_health_fraction() < 0.45 \
						and hero.is_in_attack_range(enemy, 1.5):
					return _cast(i, null, Vector3.ZERO, "добиваю ультой: " + ability.display_name)
			"nuke_harass":
				# В бою — всегда; на линии — если маны с запасом и враг не под своей башней.
				var harass := mode == "lane" and _mana_fraction() > HARASS_MANA \
					and _enemy_tower_covering(enemy.global_position if enemy != null else hero.global_position, 0.5) == null \
					and _enemy_tower_covering(hero.global_position, TOWER_MARGIN) == null
				if (mode == "fight" or harass) and enemy != null and ability.is_valid_target(enemy) \
						and distance < ability.get_cast_range() + 0.5:
					return _cast(i, enemy, Vector3.ZERO, "загадка: " + ability.display_name)
			"bunk":
				if _use_bunk(i, ability, enemy, mode, distance):
					return true
			"ally_hero":
				var buddy := _ally_to_share_with(ability, enemy)
				if buddy != null:
					return _cast(i, buddy, Vector3.ZERO, "с союзником: " + ability.display_name)
			"nuke":
				if mode == "fight" and ability.is_valid_target(enemy) \
						and distance < ability.get_cast_range() + 1.0:
					return _cast(i, enemy, Vector3.ZERO, "способность в героя: " + ability.display_name)
			"nuke_point":
				if mode == "fight" and distance < ability.get_cast_range() + 1.0:
					return _cast(i, null, enemy.global_position, "способность в точку: " + ability.display_name)
			"cloud":
				# В бою — под врага; при отступлении — в догоняющего, чтобы мазал и отстал.
				var chasing := mode == "retreat" and distance < 5.0
				if (mode == "fight" or chasing) and enemy != null and distance < ability.get_cast_range() + 1.0:
					return _cast(i, null, enemy.global_position, "чернила: " + ability.display_name)
			"self_heal":
				if _should_self_heal(ability, mode, distance):
					return _cast(i, null, Vector3.ZERO, "лечусь: " + ability.display_name)
			"wrap":
				var friend := _ally_to_wrap(ability, enemy)
				if friend != null:
					return _cast(i, friend, Vector3.ZERO, "спасаю союзника: " + ability.display_name)
			"flowers":
				if enemy == null:
					continue
				# В бою — под ноги врагу; при отступлении — между собой и догоняющим.
				if mode == "fight" and distance < ability.get_cast_range() + 1.0:
					return _cast(i, null, enemy.global_position, "цветы под врага: " + ability.display_name)
				if mode == "retreat" and distance < FLOWERS_ESCAPE_DISTANCE:
					var behind := hero.global_position + hero.global_position.direction_to(enemy.global_position) * 1.5
					return _cast(i, null, behind, "цветы от погони: " + ability.display_name)
			"dash":
				if _should_dash(ability, enemy, mode, distance):
					return _cast(i, null, Vector3.ZERO,
						("рывок прочь: " if mode == "retreat" else "рывок вдогонку: ") + ability.display_name)
			"rush":
				if enemy != null and distance < RUSH_DISTANCE and (mode == "fight" or mode == "retreat"):
					return _cast(i, null, Vector3.ZERO, "ускоряюсь: " + ability.display_name)
			"frenzy":
				if mode == "fight" and _should_frenzy(ability, enemy, distance):
					return _cast(i, enemy, Vector3.ZERO, "неистовство: " + ability.display_name)
			"brepsi":
				var drinker := _hero_to_heal(ability, enemy)
				if drinker != null:
					return _cast(i, drinker, Vector3.ZERO, "брепси: " + drinker.unit_name)
			"detonate":
				if _charges_near_enemy(ability) > 0:
					return _cast(i, null, Vector3.ZERO, "подрыв зарядов")
			"nitro":
				var spot := _nitro_spot(ability, enemy, mode, distance)
				if spot != Vector3.INF:
					return _cast(i, null, spot, "закладываю заряд")
			"soap":
				if _should_soap(ability, enemy, mode, distance):
					return _cast(i, enemy, Vector3.ZERO,
						("мыло в " if (ability as Tyler.Soap).has_soap else "липосакция: ") + enemy.unit_name)
			"fight_club":
				if _should_duel(ability, enemy, mode, distance):
					return _cast(i, enemy, Vector3.ZERO, "вызываю на дуэль: " + enemy.unit_name)
	return false


## В каком порядке перебирать способности. Колибри: цветы (обездвижить), сразу ульта —
## пока на неё есть мана, потом прилив и рывок.
func _ability_order() -> Array:
	if hero is Hummingbird:
		return [0, 3, 2, 1]
	# Дернул: спасти Брепси, подорвать готовое, дуэль (в ней здоровье карты не важно —
	# тратить на врага урон до неё незачем), потом мыло и заряды.
	if hero is Tyler:
		return [0, 4, 3, 2, 1]
	return range(hero.abilities.size())


## Рывок Колибри летит туда, куда она смотрит. Прочь — когда уже бежит от врага
## (смотрит от него); вдогонку — когда смотрит на убегающего. Последний заряд бережём для побега.
func _should_dash(ability: Ability, enemy: Hero, mode: String, distance: float) -> bool:
	if enemy == null or not hero.is_moving:
		return false
	var yaw := hero.rotation.y
	var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var to_enemy := hero.global_position.direction_to(enemy.global_position)
	to_enemy.y = 0.0
	to_enemy = to_enemy.normalized()
	var dash := ability as Hummingbird.SwiftDash
	# Путь упирается в дерево сразу — смысла нет.
	var end := dash._find_end(hero.global_position, forward, ability.get_value("distance"))
	if hero.flat_distance_to(end) < 2.0:
		return false
	match mode:
		"retreat":
			return distance < DASH_ESCAPE_DISTANCE and hero.get_health_fraction() < DASH_ESCAPE_HEALTH \
				and forward.dot(-to_enemy) > DASH_FACING
		"fight":
			var spare := ability.get_charges() >= 2 or enemy.get_health_fraction() < KILL_HEALTH
			return spare and distance > hero.get_attack_range() + DASH_CHASE_GAP \
				and distance < DASH_CHASE_MAX and forward.dot(to_enemy) > DASH_FACING \
				and _enemy_tower_covering(enemy.global_position, 0.5) == null
	return false


# --- Тайно Дернул ------------------------------------------------------------------------

## Брепси: себе или союзнику рядом, у кого здоровья мало и лечение не пропадёт.
func _hero_to_heal(ability: Ability, enemy: Hero) -> Hero:
	var best: Hero = null
	var best_health := BREPSI_HEALTH
	for candidate: Hero in [hero] + _ally_heroes():
		if not ability.is_valid_target(candidate):
			continue
		if hero.flat_distance_to(candidate.global_position) > ability.get_cast_range() + 2.0:
			continue
		var heal := candidate.get_max_health() * ability.get_value("heal") / 100.0
		if candidate.get_max_health() - candidate.health < heal * BREPSI_USE:
			continue
		var health := candidate.get_health_fraction()
		# У фонтана и вдали от врагов лечиться незачем — подождём, пока Брепси нужнее.
		var danger := enemy != null and candidate.flat_distance_to(enemy.global_position) < FIGHT_RANGE
		if health < best_health and (danger or health < RETREAT_HEALTH):
			best = candidate
			best_health = health
	return best


## Сколько вражеских героев в радиусе взрыва хотя бы одного заряда.
func _charges_near_enemy(_ability: Ability) -> int:
	var tyler := hero as Tyler
	if tyler == null or tyler.nitro == null:
		return 0
	var count := 0
	for other in _enemies_near(hero.global_position, 60.0):
		for charge in tyler.nitro.charges:
			if is_instance_valid(charge) and other.flat_distance_to(charge.global_position) \
					<= Tyler.NitroCharge.RADIUS - 0.3:
				count += 1
				break
	return count


## Куда заложить заряд: в бою — под врага (следом подрыв); на линии — если маны с запасом;
## при отступлении — себе под ноги, когда догоняют (подорвём, как догонят).
func _nitro_spot(ability: Ability, enemy: Hero, mode: String, distance: float) -> Vector3:
	if enemy == null or distance > ability.get_cast_range() + 0.5:
		return Vector3.INF
	match mode:
		"fight":
			return enemy.global_position
		"lane":
			if _safe_to_poke(enemy) and _mana_fraction() > NITRO_HARASS_MANA:
				return enemy.global_position
		"retreat":
			if distance < 4.0:
				return hero.global_position
	return Vector3.INF


## Мыло. Липосакция — в бою по врагу рядом, на линии — если маны с запасом (следом мыло
## бьёт в полтора раза больнее). Брошенное мыло ничего не стоит: кидаем, как только враг
## в досягаемости (в бою, при отступлении, на линии — если не под его башней).
func _should_soap(ability: Ability, enemy: Hero, mode: String, distance: float) -> bool:
	if enemy == null or not ability.is_valid_target(enemy) or distance > ability.get_cast_range() + 0.5:
		return false
	if (ability as Tyler.Soap).has_soap:
		return mode != "lane" or _safe_to_poke(enemy)
	match mode:
		"fight":
			return true
		"lane":
			return _mana_fraction() > HARASS_MANA and _safe_to_poke(enemy)
	return false


## Дуэль: здоровье на карте в ней не важно, у Дернула +25% и бомбы — так что вызываем,
## как только враг рядом (в бою и с линии, если он не под своей башней); при отступлении —
## спасение, если догоняют.
func _should_duel(ability: Ability, enemy: Hero, mode: String, distance: float) -> bool:
	if enemy == null or not ability.is_valid_target(enemy) or distance > ability.get_cast_range() + 0.5:
		return false
	match mode:
		"fight", "lane":
			return _safe_to_poke(enemy)
		"retreat":
			return distance < DUEL_ESCAPE_DISTANCE
	return false


## Враг не под своей башней, и мы сами не под ней.
func _safe_to_poke(enemy: Hero) -> bool:
	return _enemy_tower_covering(enemy.global_position, 0.5) == null \
		and _enemy_tower_covering(hero.global_position, TOWER_MARGIN) == null


## Ульта Колибри: по ослабевшему врагу (или когда нас больше) и не под его башней.
func _should_frenzy(ability: Ability, enemy: Hero, distance: float) -> bool:
	if enemy == null or not ability.is_valid_target(enemy) or distance > ability.get_cast_range() + 0.5:
		return false
	if hero.get_health_fraction() < FRENZY_MIN_HEALTH:
		return false
	if _enemy_tower_covering(enemy.global_position, 0.5) != null:
		return false
	var ours := _allies_near(hero.global_position, TEAM_RADIUS).size() + 1
	var theirs := _enemies_near(enemy.global_position, TEAM_RADIUS).size()
	return enemy.get_health_fraction() < FRENZY_ENEMY_HEALTH or ours > theirs


## Отрезать щупальце ради лечения: когда лечение не пропадёт зря и щупалец хватает.
func _should_self_heal(ability: Ability, mode: String, distance: float) -> bool:
	var ink := hero as Inkwell
	if ink == null or ink.get_free_tentacles() < 3:
		return false
	var missing := hero.get_max_health() - hero.health
	if missing < ability.get_value("heal") * 0.8:
		return false
	var health := hero.get_health_fraction()
	match mode:
		"fight":
			return health < 0.5
		"retreat":
			# Каждое щупальце замедляет — режем, только если враг рядом и совсем плохо.
			return health < 0.3 and distance < 8.0
		"lane":
			return health < 0.5
	return false


## Союзник для «Запасного мозга»: у него есть магический урон, мозга ещё нет, и рядом с ним
## враг (драка или харас на линии). Себе мозг бесполезен — у Rock Star урон физический.
func _ally_for_brain(ability: Ability) -> Hero:
	for ally in _ally_heroes():
		if not ability.is_valid_target(ally) or not _has_magic_damage(ally):
			continue
		if Modifier.find_on(ally, &"spare_brain") != null:
			continue
		if hero.flat_distance_to(ally.global_position) > ability.get_cast_range() + 1.0:
			continue
		if not _enemies_near(ally.global_position, TEAM_RADIUS).is_empty():
			return ally
	return null


## Есть ли у героя выученная способность с магическим уроном.
func _has_magic_damage(other: Hero) -> bool:
	for ability in other.abilities:
		if ability != null and ability.level > 0 and MAGIC_ABILITIES.has(ability.id):
			return true
	return false


## Союзный герой для «Обвиться»: при смерти, рядом враг.
func _ally_to_wrap(ability: Ability, enemy: Hero) -> Hero:
	if enemy == null:
		return null
	for ally in _ally_heroes():
		if not ability.is_valid_target(ally) or ally.get_health_fraction() >= 0.4:
			continue
		if ally.flat_distance_to(enemy.global_position) > 8.0:
			continue
		if hero.flat_distance_to(ally.global_position) <= ability.get_cast_range() + 3.0:
			return ally
	return null


## «Под шконку» (Authority): себя или союзника — спасти, врага — не дать убежать.
func _use_bunk(index: int, ability: Ability, enemy: Hero, mode: String, distance: float) -> bool:
	var threatened := distance < 8.0 or _tower_attacking_me() != null
	if mode == "retreat" and threatened and hero.get_health_fraction() < RETREAT_HEALTH:
		return _cast(index, hero, Vector3.ZERO, "прячусь: " + ability.display_name)
	for ally in _ally_heroes():
		if ally.get_health_fraction() < BUNK_ALLY_HEALTH \
				and not _enemies_near(ally.global_position, 6.0).is_empty() \
				and hero.flat_distance_to(ally.global_position) < ability.get_cast_range() + 0.5:
			return _cast(index, ally, Vector3.ZERO, "прячу союзника: " + ability.display_name)
	# Слабый враг уходит из-под удара — запираем его, пока подходим.
	if mode == "fight" and enemy != null and ability.is_valid_target(enemy) \
			and enemy.get_health_fraction() < KILL_HEALTH \
			and distance > hero.get_attack_range() + 1.5 and distance < ability.get_cast_range() + 0.5:
		return _cast(index, enemy, Vector3.ZERO, "загоняю под шконку: " + ability.display_name)
	return false


## Союзный герой для «чифира»: рядом бой и кому-то из нас плохо — или оба потрёпаны
## настолько, что лечение не пропадёт зря.
func _ally_to_share_with(ability: Ability, enemy: Hero) -> Hero:
	var heal := ability.get_value("heal")
	var fighting := enemy != null and hero.flat_distance_to(enemy.global_position) < 9.0
	var own_missing := hero.get_max_health() - hero.health
	for ally in _ally_heroes():
		if not ability.is_valid_target(ally):
			continue
		if hero.flat_distance_to(ally.global_position) > ability.get_cast_range() + 1.0:
			continue
		var ally_missing := ally.get_max_health() - ally.health
		if fighting and minf(ally.get_health_fraction(), hero.get_health_fraction()) < 0.5:
			return ally
		if own_missing >= heal * CHIFIR_HEAL_USE and ally_missing >= heal * CHIFIR_HEAL_USE:
			return ally
	return null


## Щупальце, которое держит нашего героя (или null).
func _tentacle_holding_me() -> Unit:
	if Modifier.find_on(hero, &"tentacle_grip") == null:
		return null
	for node in get_tree().get_nodes_in_group("units"):
		var link := node as Inkwell.TentacleLink
		if link != null and not link.is_dead and hero.is_enemy_of(link) \
				and hero.flat_distance_to(link.global_position) < 3.0:
			return link
	return null


## Точка, куда выйти из вражеского чернильного облака (Vector3.INF — мы не в облаке).
func _ink_cloud_escape() -> Vector3:
	for node in get_tree().get_nodes_in_group("ink_clouds"):
		var cloud := node as Inkwell.InkCloudArea
		if cloud == null or not cloud.is_active() or not hero.is_enemy_of(cloud.caster):
			continue
		var center := cloud.global_position
		if hero.flat_distance_to(center) > cloud.radius + 0.3:
			continue
		var away := hero.global_position - center
		away.y = 0.0
		if away.length() < 0.1:
			away = hero.get_respawn_point() - center
			away.y = 0.0
		return center + away.normalized() * (cloud.radius + 1.2)
	return Vector3.INF


func _ally_heroes() -> Array[Hero]:
	var result: Array[Hero] = []
	for node in get_tree().get_nodes_in_group("units"):
		if node is Hero and node != hero and node.team == hero.team and not node.is_dead:
			result.append(node)
	return result


func _ability_tag(ability: Ability) -> String:
	if ABILITY_TAGS.has(ability.id):
		return ABILITY_TAGS[ability.id]
	match ability.target_type:
		Ability.TargetType.PASSIVE:
			return "passive"
		Ability.TargetType.NO_TARGET:
			return "engage"
		Ability.TargetType.UNIT:
			return "buff_self" if ability.target_team == Ability.TargetTeam.ALLY else "nuke"
		Ability.TargetType.POINT:
			return "nuke_point"
	return "passive"


func _cast(index: int, target: Unit, point: Vector3, decision: String) -> bool:
	if hero.order_cast(index, target, point):
		_decide(decision)
		_last_move_point = Vector3.INF
		return true
	return false


## Ульта — как только открылась; остальное — по приоритету героя.
func _learn_abilities() -> void:
	var guard := 0
	while hero.skill_points > 0 and guard < 30:
		guard += 1
		if hero.can_learn(3):
			hero.learn_ability(3)
			continue
		var learned := false
		for index in _skill_priority():
			if hero.can_learn(index):
				hero.learn_ability(index)
				learned = true
				break
		if not learned:
			return


func _skill_priority() -> Array[int]:
	if hero is Arya:
		return [0, 2, 1]  # волкодав (лечит), игла, танец
	if hero is RockStar:
		# Мозг нужен только союзнику с магическим уроном (себе бесполезен).
		if _team_has_magic():
			return _balanced_priority([2, 0, 1])  # тычки, камень, мозг — поровну
		return [2, 0, 1]  # тычки, камень, мозг
	if hero is Authority:
		# 1x1 — союзников нет, чифир бесполезен; 2x2 — загадка и чифир поровну, потом шконка.
		if _has_team_mates():
			return _balanced_priority([0, 2, 1])
		return [0, 1, 2]  # загадка, шконка, чифир
	if hero is Inkwell:
		# Саппорт: качает Q/W/E поровну, при равенстве — Q, E, W.
		return _balanced_priority([0, 2, 1])
	if hero is Tyler:
		# Заряды и мыло — урон; одно очко Брепси, как только W и E по разу выучены.
		if hero.get_ability(0).level == 0 and hero.get_ability(1).level >= 1 and hero.get_ability(2).level >= 1:
			return [0, 1, 2]
		return [1, 2, 0]  # нитроглицерин, мыло, брепси
	if hero is Hummingbird:
		# Цветы и рывок в первую очередь; прилив — одно очко к 4-му уровню (ускоряет и союзников).
		if hero.get_ability(2).level == 0 and hero.get_ability(0).level >= 2 and hero.get_ability(1).level >= 1:
			return [2, 0, 1]
		return [0, 1, 2]  # цветы, рывок, прилив
	if hero is Alchemist:
		# Способности пока заглушки — поровну, чтобы были все три.
		return _balanced_priority([0, 1, 2])
	return [0, 1, 2]


## Способности качаются поровну: сначала та, у которой уровень ниже, при равенстве — по preference.
func _balanced_priority(preference: Array[int]) -> Array[int]:
	var order: Array[int] = preference.duplicate()
	order.sort_custom(func(a: int, b: int) -> bool:
		var la := hero.get_ability(a).level
		var lb := hero.get_ability(b).level
		return la < lb if la != lb else preference.find(a) < preference.find(b))
	return order


## Есть ли в команде герой с магическими способностями (кроме нас).
func _team_has_magic() -> bool:
	for node in get_tree().get_nodes_in_group("heroes"):
		var other := node as Hero
		if other == hero or other.team != hero.team:
			continue
		for ability in other.abilities:
			if ability != null and MAGIC_ABILITIES.has(ability.id):
				return true
	return false


## Есть ли в игре союзные герои (живые или мёртвые).
func _has_team_mates() -> bool:
	for node in get_tree().get_nodes_in_group("heroes"):
		if node != hero and (node as Hero).team == hero.team:
			return true
	return false


# =====================================================================================
# Загадка Authority: какой стул выбрать
# =====================================================================================

## Время «на подумать» перед ответом (как у человека).
const RIDDLE_THINK_MIN := 0.5
const RIDDLE_THINK_MAX := 1.2

## Отвечающий для Authority.Riddle: берёт только вопросы своему герою.
func _answer_riddle(question: Authority.RiddleQuestion) -> bool:
	if hero == null or not is_instance_valid(hero) or hero.is_dead or question.target != hero:
		return false
	var timer := get_tree().create_timer(randf_range(RIDDLE_THINK_MIN, RIDDLE_THINK_MAX), false)
	timer.timeout.connect(func() -> void:
		if question.is_open() and is_instance_valid(hero):
			question.answer(choose_riddle_chair(question)))
	return true


## Урон опасен, когда мало здоровья; «без лечения» — когда лечиться есть чем
## (идём к фонтану, рядом свой лечащий призванный).
func choose_riddle_chair(question: Authority.RiddleQuestion) -> int:
	var damage_danger := hero.health < question.damage * 2.0 or hero.get_health_fraction() < 0.4
	if damage_danger:
		return Authority.Riddle.Chair.NO_HEAL
	if state == State.RETREAT or _has_healing_summon():
		return Authority.Riddle.Chair.DAMAGE
	return Authority.Riddle.Chair.NO_HEAL


func _has_healing_summon() -> bool:
	for ability in hero.abilities:
		if ability == null:
			continue
		var summon: Variant = ability.get("wolf")
		if summon != null and is_instance_valid(summon) and not summon.is_dead:
			return true
	return false


func _steer_roll(enemy: Hero) -> void:
	if enemy != null and state != State.RETREAT and hero.flat_distance_to(enemy.global_position) < 12.0:
		_decide("качусь на героя")
		hero.order_attack(enemy)  # во время катания это только поворот
	else:
		_decide("качусь к своим")
		hero.order_move(hero.get_respawn_point() if state == State.RETREAT else _lane_spot())


# =====================================================================================
# Линия: позиция, добивания, башни
# =====================================================================================

## Точка, где стоять: чуть позади своего фронта крипов, но не под вражеской башней.
func _lane_spot() -> Vector3:
	var own_front := -INF
	for creep in _creeps(hero.team):
		own_front = maxf(own_front, _progress(creep.global_position))
	var spot: float
	if own_front == -INF:
		# Своих крипов нет — ждём у своей первой живой башни.
		spot = _own_tower_progress() - 1.0
	else:
		spot = own_front - BEHIND_WAVE - (RANGED_EXTRA_BEHIND if hero.is_ranged else 0.0)
	# Не заходим под живую вражескую башню, если её не танкуют наши крипы.
	var tower_limit := _enemy_tower_limit()
	spot = minf(spot, tower_limit)
	spot = clampf(spot, 0.0, MapLayout.polyline_length(_route))
	return _point_at(spot, LANE_SIDE_OFFSET + _team_lane_offset())


## Союзники на линии стоят рядом, а не друг в друге: каждому — своё место поперёк линии.
func _team_lane_offset() -> float:
	var team: Array[Hero] = []
	for node in get_tree().get_nodes_in_group("heroes"):
		var other := node as Hero
		if other != null and other.team == hero.team:
			team.append(other)
	if team.size() < 2:
		return 0.0
	team.sort_custom(func(a: Hero, b: Hero) -> bool: return a.get_instance_id() < b.get_instance_id())
	return (team.find(hero) - (team.size() - 1) * 0.5) * TEAM_LANE_SPREAD


## Крип, которого можно добить (враг) или денайнуть (свой).
## Предсказываем его здоровье к моменту нашего попадания: пока идёт замах и летит
## кинжал, его бьют другие — иначе добивание «опаздывает».
func _pick_last_hit() -> Unit:
	var best: Unit = null
	var best_score := INF
	for node in get_tree().get_nodes_in_group("creeps"):
		var creep := node as Creep
		if creep == null or not Unit.is_valid_target(creep) or not hero.can_attack_target(creep):
			continue
		if not hero.is_in_attack_range(creep, LAST_HIT_REACH):
			continue
		# Ради добивания под вражескую башню не идём.
		if creep.team != hero.team and _enemy_tower_covering(creep.global_position, 0.0) != null \
				and not hero.is_in_attack_range(creep, 0.0):
			continue
		# Этого крипа уже добивает союзный герой — не отбираем.
		if _ally_is_hitting(creep):
			continue
		var damage := hero.get_damage_min() * creep.get_physical_multiplier()
		var predicted := creep.health - _incoming_dps(creep) * _time_to_hit(creep)
		# Слишком рано — ударим, но не убьём; слишком поздно — его добьют без нас.
		if predicted > damage or predicted < -damage * 0.25:
			continue
		# Свои (денай) — чуть ниже в приоритете.
		var score := predicted + (40.0 if creep.team == hero.team else 0.0)
		if score < best_score:
			best_score = score
			best = creep
	return best


func _ally_is_hitting(target: Unit) -> bool:
	for ally in _ally_heroes():
		if ally.order == Actor.Order.ATTACK and ally.order_target == target:
			return true
	return false


## Через сколько секунд наша атака попадёт в цель, если начать сейчас.
func _time_to_hit(target: Unit) -> float:
	var walk := maxf(0.0, hero.edge_distance_to(target) - hero.get_attack_range()) / maxf(hero.get_move_speed(), 0.1)
	var flight := 0.0
	if hero.is_ranged:
		flight = maxf(0.0, hero.flat_distance_to(target.global_position) - 0.5) / maxf(hero.projectile_speed, 0.1)
	var wait := maxf(0.0, hero._attack_cooldown - walk)
	return walk + wait + hero.get_attack_point_time() + flight + LAST_HIT_TIME_MARGIN


## Сколько урона в секунду цель сейчас получает от других (крипы, башни, герои).
func _incoming_dps(target: Unit) -> float:
	var dps := 0.0
	for node in get_tree().get_nodes_in_group("units"):
		var attacker := node as Actor
		if attacker == null or attacker == hero or attacker.is_dead or attacker.attack_target != target:
			continue
		var average := (attacker.get_damage_min() + attacker.get_damage_max()) * 0.5
		dps += average * target.get_physical_multiplier() / maxf(attacker.get_attack_interval(), 0.1)
	return dps


## Башня, которую можно бить: её бьют наши крипы, а нас она не трогает.
func _tower_to_siege(enemy: Hero) -> Tower:
	for tower in _enemy_towers():
		if not hero.can_attack_target(tower) or tower.is_invulnerable():
			continue
		if hero.flat_distance_to(tower.global_position) > tower.get_attack_range() + 6.0:
			continue
		var target := tower.attack_target
		var tanked := target != null and is_instance_valid(target) and target != hero and target is Creep
		if not tanked:
			continue
		# Рядом живой вражеский герой — осторожно: только если мы здоровы.
		if enemy != null and enemy.flat_distance_to(tower.global_position) < 8.0 \
				and hero.get_health_fraction() < 0.7:
			continue
		return tower
	return null


func _creeps_attacking_me() -> int:
	var count := 0
	for creep in _creeps(MapLayout.get_enemy_team(hero.team)):
		if creep.attack_target == hero and creep.is_in_attack_range(hero, 1.0):
			count += 1
	return count


func _tower_attacking_me() -> Tower:
	for tower in _enemy_towers():
		if tower.attack_target == hero:
			return tower
	return null


## Вражеская живая башня, накрывающая точку (с запасом margin).
func _enemy_tower_covering(point: Vector3, margin: float) -> Tower:
	for tower in _enemy_towers():
		if tower.flat_distance_to(point) <= tower.get_attack_range() + tower.collision_radius + hero.collision_radius + margin:
			return tower
	return null


## Дальше какой точки линии нельзя стоять (из-за башен, которые нас бы били).
func _enemy_tower_limit() -> float:
	var limit := INF
	for tower in _enemy_towers():
		var target := tower.attack_target
		var tanked := target != null and is_instance_valid(target) and target is Creep \
			and _creeps_near(tower.global_position, tower.get_attack_range(), hero.team) >= 2
		if tanked:
			continue
		var reach := tower.get_attack_range() + tower.collision_radius + hero.collision_radius + TOWER_MARGIN
		limit = minf(limit, _progress(tower.global_position) - reach)
	return limit


func _own_tower_progress() -> float:
	var best := 0.0
	if Game.instance == null:
		return best
	for tower in Game.instance.towers:
		if is_instance_valid(tower) and not tower.is_dead and tower.team == hero.team and tower.lane == LANE:
			best = maxf(best, _progress(tower.global_position))
	return best


func _point_outside_tower(tower: Tower) -> Vector3:
	var reach := tower.get_attack_range() + tower.collision_radius + hero.collision_radius + TOWER_MARGIN + 0.5
	return _point_at(_progress(tower.global_position) - reach, LANE_SIDE_OFFSET)


func _enemy_towers() -> Array[Tower]:
	var result: Array[Tower] = []
	if Game.instance == null:
		return result
	for tower in Game.instance.towers:
		if is_instance_valid(tower) and not tower.is_dead and tower.team != hero.team:
			result.append(tower)
	return result


func _creeps(team: Unit.Team) -> Array[Creep]:
	var result: Array[Creep] = []
	for node in get_tree().get_nodes_in_group("creeps"):
		var creep := node as Creep
		if creep != null and not creep.is_dead and creep.team == team:
			result.append(creep)
	return result


func _creeps_near(point: Vector3, radius: float, team: Unit.Team) -> int:
	var count := 0
	for creep in _creeps(team):
		if creep.flat_distance_to(point) <= radius:
			count += 1
	return count


## Враг, на котором сосредоточиться: тот, кого бьёт союзник (если он рядом), иначе —
## самый выгодный: слабый и близкий. Слишком далеко — просто ближайший.
func _find_enemy_hero() -> Hero:
	var focus := _ally_focus()
	if focus == null:
		focus = _ally_attacker()
	if focus != null and hero.flat_distance_to(focus.global_position) < CHASE_LIMIT:
		return focus
	var best: Hero = null
	var best_score := INF
	for node in get_tree().get_nodes_in_group("heroes"):
		var other := node as Hero
		if other == null or other.team == hero.team or not Unit.is_valid_target(other):
			continue
		var distance := hero.flat_distance_to(other.global_position)
		# Метры + «штраф» за здоровье: полный враг в 6 м хуже полуживого в 9 м.
		var score := distance + other.get_health_fraction() * 6.0
		if score < best_score:
			best_score = score
			best = other
	return best


## Вражеский герой, которого сейчас атакует союзный герой (бот или игрок), или null.
func _ally_focus() -> Hero:
	for ally in _ally_heroes():
		if ally.order != Actor.Order.ATTACK:
			continue
		# Союзник-бот должен именно драться, а не просто «покусывать» на линии.
		var ally_bot := ally.get_node_or_null("Bot") as HeroBot
		if ally_bot != null and ally_bot.state != State.FIGHT:
			continue
		var target := ally.order_target as Hero
		if target != null and target.team != hero.team and Unit.is_valid_target(target) \
				and ally.flat_distance_to(target.global_position) < TEAM_RADIUS:
			return target
	return null


## Вражеский герой, который всерьёз (в драке, не разовым тычком на линии) бьёт
## союзного героя рядом с нами, или null.
func _ally_attacker() -> Hero:
	var allies := _ally_heroes()
	for node in get_tree().get_nodes_in_group("heroes"):
		var other := node as Hero
		if other == null or other.team == hero.team or not Unit.is_valid_target(other):
			continue
		if other.order != Actor.Order.ATTACK or not (other.order_target is Hero) or not allies.has(other.order_target):
			continue
		var other_bot := other.get_node_or_null("Bot") as HeroBot
		if other_bot != null and other_bot.state != State.FIGHT:
			continue
		if hero.flat_distance_to(other.global_position) < TEAM_RADIUS:
			return other
	return null


## Живые союзные герои рядом с точкой (без нас самих).
func _allies_near(point: Vector3, radius: float) -> Array[Hero]:
	var result: Array[Hero] = []
	for ally in _ally_heroes():
		if ally.flat_distance_to(point) <= radius:
			result.append(ally)
	return result


## Живые вражеские герои рядом с точкой.
func _enemies_near(point: Vector3, radius: float) -> Array[Hero]:
	var result: Array[Hero] = []
	for node in get_tree().get_nodes_in_group("heroes"):
		var other := node as Hero
		if other != null and other.team != hero.team and Unit.is_valid_target(other) \
				and other.flat_distance_to(point) <= radius:
			result.append(other)
	return result


# =====================================================================================
# Геометрия линии: «прогресс» — расстояние вдоль маршрута от своей базы
# =====================================================================================

func _progress(point: Vector3) -> float:
	var best_distance := INF
	var best_progress := 0.0
	var walked := 0.0
	for i in _route.size() - 1:
		var a := _route[i]
		var b := _route[i + 1]
		var segment := Vector2(b.x - a.x, b.z - a.z)
		var length := segment.length()
		if length < 0.001:
			continue
		var t := clampf(Vector2(point.x - a.x, point.z - a.z).dot(segment) / (length * length), 0.0, 1.0)
		var closest := Vector2(a.x, a.z) + segment * t
		var distance := closest.distance_to(Vector2(point.x, point.z))
		if distance < best_distance:
			best_distance = distance
			best_progress = walked + length * t
		walked += length
	return best_progress


## Точка на маршруте на расстоянии progress от начала, со сдвигом вбок.
func _point_at(progress: float, side_offset := 0.0) -> Vector3:
	var walked := 0.0
	for i in _route.size() - 1:
		var a := _route[i]
		var b := _route[i + 1]
		var length := MapLayout.flat_distance(a, b)
		if walked + length >= progress or i == _route.size() - 2:
			var t := clampf((progress - walked) / maxf(length, 0.001), 0.0, 1.0)
			var direction := Vector3(b.x - a.x, 0.0, b.z - a.z).normalized()
			var side := Vector3(-direction.z, 0.0, direction.x)
			var point := a.lerp(b, t) + side * side_offset
			point.y = 0.0
			return point
		walked += length
	return _route[0]


# =====================================================================================
# Помощники
# =====================================================================================

func _move_to(point: Vector3) -> void:
	# Не дёргаем навигацию, если цель почти не изменилась.
	if hero.order == Actor.Order.MOVE and _last_move_point.distance_to(point) < 0.8:
		return
	_last_move_point = point
	hero.order_move(point)


func _stop() -> void:
	if hero.order != Actor.Order.IDLE:
		hero.order_stop()
	_last_move_point = Vector3.INF


func _mana_fraction() -> float:
	var max_mana := hero.get_max_mana()
	return hero.mana / max_mana if max_mana > 0.0 else 1.0


func _decide(text: String) -> void:
	last_decision = text


## После удара по герою «между делом» — сразу назад на позицию (не гонимся).
func _on_attack_landed(target: Unit, _damage: float) -> void:
	if state == State.LANE and target is Hero:
		hero.order_stop()
		_last_move_point = Vector3.INF
