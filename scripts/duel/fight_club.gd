class_name FightClub
extends Node
## Поединок ульты Тайно Дернула «Бойцовский клуб» в мире MOBA.
##
## Оба героя на время дуэли пропадают с карты: скрыты, оглушены, неуязвимы и проходят
## сквозь юнитов — вмешаться никто не может, а мир вокруг идёт дальше. Бой —
## мини-файтинг DuelMatch: Дернул — боец A (бордовый пиджак, +25% HP, бомба раз в 5 с),
## цель — боец B. Если в поединке герой игрока, открывается окно DuelWindow и игрок
## дерётся сам, за другую сторону — DuelAI. Бот против бота — тот же бой без окна,
## в реальном времени.
##
## Итог: победитель возвращается туда, где его вызвали, проигравший погибает (убийца —
## победитель: золото и опыт как за обычное убийство). Ничья — оба возвращаются живыми.
##
##   FightClub.start(tyler, target)

signal finished(result: Dictionary)

const TYLER_HP_MULTIPLIER := 1.25
## Сложность ИИ дуэли (настройки сложности ботов в игре пока нет).
const AI_LEVEL := 0.5
const TICK := 1.0 / 60.0
const MAX_STEPS := 4
const MODIFIER_ID := &"fight_club"
const MODIFIER_COLOR := Color(0.62, 0.16, 0.2)

## Идущие поединки (герой в поединке не может быть вызван снова).
static var active: Array[FightClub] = []

var tyler: Hero = null
var target: Hero = null
var duel: DuelMatch = null
var window: DuelWindow = null
## Какой стороной управляет игрок: 0 — Дернул, 1 — цель, -1 — бот против бота.
var player_side := -1

var _ais: Array[DuelAI] = [null, null]
var _modifiers: Array[Modifier] = []
var _accumulator := 0.0
var _done := false


static func start(p_tyler: Hero, p_target: Hero) -> FightClub:
	var club := FightClub.new()
	club.name = "FightClub"
	club.tyler = p_tyler
	club.target = p_target
	var host := p_tyler.get_tree().current_scene
	if host == null:
		host = p_tyler.get_tree().root
	host.add_child(club)
	return club


static func is_dueling(hero: Hero) -> bool:
	for club in active:
		if is_instance_valid(club) and not club._done and (club.tyler == hero or club.target == hero):
			return true
	return false


func _ready() -> void:
	active.append(self)
	duel = DuelMatch.new()
	duel.match_seed = randi() & 0x7FFFFFFF
	duel.fighters[0].has_bomb = true
	duel.fighters[0].set_multipliers(TYLER_HP_MULTIPLIER, 1.0, 1.0)
	for hero in [tyler, target]:
		_take_out(hero)

	player_side = 0 if tyler.is_player else (1 if target.is_player else -1)
	for side in 2:
		if side != player_side:
			_ais[side] = DuelAI.new(duel, side, AI_LEVEL)
	if player_side >= 0:
		window = DuelWindow.new()
		window.setup(duel, player_side)
		window.set_fighters([_short_name(tyler), _short_name(target)] as Array[String],
			[_portrait(tyler, "tyler"), _portrait(target, "opponent")] as Array[Texture2D])
		for side in 2:
			if _ais[side] != null:
				window.input_sources[side] = _ais[side].next_input
		window.finished.connect(_finish)
		add_child(window)


## Бот против бота: шагаем бой сами, 60 тиков в секунду игрового времени.
func _process(delta: float) -> void:
	if window != null or _done or duel == null:
		return
	_accumulator += delta
	var steps := 0
	while _accumulator >= TICK and steps < MAX_STEPS and not _done:
		_accumulator -= TICK
		steps += 1
		step_once()
	if steps >= MAX_STEPS:
		_accumulator = 0.0


## Один глобальный тик боя без окна (и для тестов).
func step_once() -> void:
	duel.step([_ais[0].next_input() if _ais[0] != null else 0,
		_ais[1].next_input() if _ais[1] != null else 0])
	if duel.is_done():
		_finish(duel.result)


func _finish(result: Dictionary) -> void:
	if _done:
		return
	_done = true
	_bring_back()
	var winner: int = result.get("winner", -1)
	var heroes: Array[Hero] = [tyler, target]
	if winner >= 0:
		var winner_hero := heroes[winner]
		var loser := heroes[1 - winner]
		if is_instance_valid(winner_hero):
			TylerFx.duel_return(winner_hero)
		if is_instance_valid(loser) and not loser.is_dead:
			loser.die(winner_hero if is_instance_valid(winner_hero) else null)
	else:
		# Ничья: возвращаются оба.
		for hero in heroes:
			if is_instance_valid(hero):
				TylerFx.duel_return(hero)
	active.erase(self)
	finished.emit(result)
	queue_free()


## Если поединок прерван (конец матча, выход) — герои просто возвращаются.
func _exit_tree() -> void:
	if not _done:
		_done = true
		_bring_back()
	active.erase(self)


func _take_out(hero: Hero) -> void:
	hero.order_stop()
	var modifier := Modifier.new(MODIFIER_ID, tyler, -1.0).named("Бойцовский клуб") \
		.with_state(Unit.State.STUNNED).with_state(Unit.State.INVULNERABLE).with_state(Unit.State.PHASED) \
		.with_fx(TylerFx.duel_marker)
	modifier.icon_color = MODIFIER_COLOR
	for ability in tyler.abilities:
		if ability.id == MODIFIER_ID:
			modifier.from_ability(ability)
	modifier.apply_to(hero)
	_modifiers.append(modifier)
	TylerFx.duel_vanish(hero)
	hero.set_hidden_by(&"fight_club", true)


func _bring_back() -> void:
	var heroes: Array[Hero] = [tyler, target]
	for i in heroes.size():
		var hero := heroes[i]
		if not is_instance_valid(hero):
			continue
		if i < _modifiers.size() and _modifiers[i] != null and hero.modifiers.has(_modifiers[i]):
			hero.remove_modifier(_modifiers[i])
		hero.set_hidden_by(&"fight_club", false)


static func _short_name(hero: Hero) -> String:
	return hero.unit_name.left(DuelView.NAME_LIMIT)


static func _portrait(hero: Hero, variant: String) -> Texture2D:
	return hero.portrait if hero.portrait != null else DuelWindow.variant_portrait(variant)
