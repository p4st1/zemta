class_name Hero
extends Actor
## Герой: атрибуты, уровни, опыт, золото, смерть и возрождение, слоты предметов.
##
## Атрибуты (как в классических MOBA):
##   Сила         → +22 здоровья и +0.1 регенерации здоровья за единицу
##   Ловкость     → +1/6 брони и +1 скорость атаки за единицу
##   Интеллект    → +12 маны и +0.05 регенерации маны за единицу
##   Главный атрибут героя дополнительно даёт +1 урона за единицу.
##
## Награды за убийства раздаёт статическая функция Hero.on_unit_died —
## Game подключает её к сигналу died каждого юнита.
##
## Конкретные герои наследуются от Hero, задают атрибуты, способности и внешний вид.

signal gold_changed(gold: int)
## Герой добил врага и получил за него золото (для эффектов: звук монет, «+N» над целью).
signal bounty_earned(dead: Unit, gold: int)
## Герой добил своего крипа (денай).
signal denied_unit(dead: Unit)
signal experience_changed(experience: int, level: int)
signal leveled_up(level: int)
signal respawned(hero: Hero)
signal ability_cast(ability: Ability)
## Попытка применить способность не удалась (для сообщения в интерфейсе).
signal cast_failed(ability: Ability, reason: String)
## Купили, потратили или выбросили предмет.
signal inventory_changed()
## Куплен предмет (в сумку или в тайник).
signal item_bought(item_id: StringName)
## Предмет продан у лавки за gold золота.
signal item_sold(item_id: StringName, gold: int)
## Предметы в слотах a и b сумки поменялись местами (перетаскивание).
signal items_swapped(a: int, b: int)

enum Attribute { STRENGTH, AGILITY, INTELLIGENCE }

const MAX_LEVEL := 25
## Суммарный опыт, нужный для каждого уровня (индекс = уровень - 1).
const XP_TABLE := [
	0, 240, 640, 1160, 1760, 2440, 3200, 4000, 4900, 5900,
	7000, 8200, 9500, 10900, 12400, 14000, 15700, 17500, 19400, 21400,
	23600, 26000, 28600, 31400, 34400,
]

const HEALTH_PER_STRENGTH := 22.0
const REGEN_PER_STRENGTH := 0.1
const ARMOR_PER_AGILITY := 1.0 / 6.0
const ATTACK_SPEED_PER_AGILITY := 1.0
const MANA_PER_INTELLIGENCE := 12.0
const MANA_REGEN_PER_INTELLIGENCE := 0.05
const DAMAGE_PER_PRIMARY := 1.0

const STARTING_GOLD := 600
## Пассивный доход после 0:00.
const GOLD_PER_SECOND := 1.5
const INVENTORY_SIZE := 6
## Тайник у фонтана: сюда попадают покупки, сделанные вдали от фонтана.
const STASH_SIZE := 6
## Покупать можно у своего фонтана (в этом радиусе) — или пока мёртв.
const SHOP_RADIUS := 12.0
## Продавать можно только в этом же радиусе у своего фонтана — даже мёртвому.
const SELL_AWAY_ERROR := "Продать можно только у лавки"

## Радиус, в котором герои получают опыт за смерть врага.
const XP_SHARE_RADIUS := 12.0
## Доля опыта каждому, когда опыт делят N героев (индекс — N-1). Делить выгоднее, чем
## поровну: в 2x2 на одной линии иначе герои еле доходят до ульты.
const XP_SHARE_PER_HERO := [1.0, 0.7, 0.5, 0.4, 0.35]
## Если союзник добил своего крипа — враги получают только часть опыта.
const DENIED_XP_FACTOR := 0.5
const HERO_KILL_GOLD_BASE := 110
const HERO_KILL_GOLD_PER_LEVEL := 8
const HERO_KILL_XP_BASE := 60
const HERO_KILL_XP_PER_LEVEL := 30
## Сколько золота теряет погибший герой (за каждый его уровень).
const DEATH_GOLD_LOSS_PER_LEVEL := 20
const RESPAWN_BASE := 4.0
const RESPAWN_PER_LEVEL := 2.0
## Где появляется герой: на столько шагнуть от фонтана в сторону центра карты.
const RESPAWN_OFFSET := 4.0

@export_group("Hero")
@export var primary_attribute: Attribute = Attribute.STRENGTH
@export var base_strength := 20.0
@export var base_agility := 20.0
@export var base_intelligence := 20.0
@export var strength_gain := 2.5
@export var agility_gain := 2.0
@export var intelligence_gain := 1.8

## Управляет ли героем живой игрок (а не бот).
## Картинка для портрета на панели героя. Если нет — рисуется звезда.
var portrait: Texture2D = null
var is_player := false
var level := 1
var experience := 0
var gold := STARTING_GOLD
var skill_points := 1
var kills := 0
var deaths := 0
var last_hits := 0
var denies := 0
## Слоты предметов (null — пустой слот).
var items: Array = []
## Тайник у фонтана (null — пустой слот). Предметы оттуда не дают бонусов, пока не попадут
## в сумку: сам герой забирает их у фонтана, издалека — привезёт курьер.
var stash: Array = []
## Перезарядка предметов, которых сейчас нет (истратили последний заряд): id -> секунды.
## Купил такой же заново — перезарядка продолжается, а не сбрасывается (как в Dota).
var _item_cooldowns := {}
## Свой курьер (Game создаёт его вместе с героем).
var courier: Courier = null
## Способности героя (заполняются наследниками через add_ability): Q, W, E, R.
var abilities: Array[Ability] = []
## Способность, которая применяется прямо сейчас.
var current_cast: Ability = null
var respawn_time_left := 0.0

var _gold_accumulator := 0.0
var _visual: Node3D = null
## Модель и анимация (HeroModel): наследник отдаёт её в _init через use_model().
## Без модели — заглушка.
var _model: HeroModel = null


func _init() -> void:
	kind = Kind.HERO
	base_max_health = 120.0
	base_health_regen = 0.25
	base_max_mana = 75.0
	base_mana_regen = 0.0
	base_magic_resist = 0.25
	base_move_speed = 3.0
	acquisition_range = 6.0
	collision_radius = 0.5
	items.resize(INVENTORY_SIZE)
	stash.resize(STASH_SIZE)


func _ready() -> void:
	super()
	add_to_group("heroes")
	_give_starting_items()
	attack_started.connect(_on_attack_started_aggro)
	_visual = _build_visual()
	if _visual != null:
		_visual.name = "Visual"
		add_child(_visual)
	if _model != null:
		attack_started.connect(_model.play_attack)
		ability_cast.connect(_model.play_cast)
		respawned.connect(func(_hero: Hero) -> void: _model.on_respawned())
		_model.start()


## Наследник: model = use_model(XModel.new(self)) as XModel — дальше Hero сам строит
## модель, анимирует её каждый кадр и сообщает об ударах, способностях, смерти, возрождении.
func use_model(p_model: HeroModel) -> HeroModel:
	_model = p_model
	return p_model


func _process(delta: float) -> void:
	if _model != null:
		_model.animate(delta)



## Как в Dota, каждый герой начинает матч со свитком телепортации — в последнем слоте сумки.
func _give_starting_items() -> void:
	if items[INVENTORY_SIZE - 1] != null:
		return
	var scroll := TeleportScroll.new()
	scroll.owner = self
	scroll.charges = 1
	items[INVENTORY_SIZE - 1] = scroll
	invalidate_stats()

func _physics_process(delta: float) -> void:
	super(delta)
	if is_dead:
		_tick_respawn(delta)
		return
	_earn_passive_gold(delta)
	for ability in abilities:
		ability.tick(delta)
	for item in items:
		if item != null:
			(item as Item).tick(delta)
	for item_id in _item_cooldowns.keys():
		_item_cooldowns[item_id] -= delta
		if _item_cooldowns[item_id] <= 0.0:
			_item_cooldowns.erase(item_id)
	if has_stash_items() and is_in_shop_range():
		take_stash()


# --- Атрибуты -------------------------------------------------------------------

func get_strength() -> float:
	return base_strength + strength_gain * (level - 1) + super.get_flat_bonus(Stat.STRENGTH)


func get_agility() -> float:
	return base_agility + agility_gain * (level - 1) + super.get_flat_bonus(Stat.AGILITY)


func get_intelligence() -> float:
	return base_intelligence + intelligence_gain * (level - 1) + super.get_flat_bonus(Stat.INTELLIGENCE)


func get_primary_value() -> float:
	match primary_attribute:
		Attribute.AGILITY:
			return get_agility()
		Attribute.INTELLIGENCE:
			return get_intelligence()
	return get_strength()


## Плоские бонусы = бонусы от эффектов/предметов + бонусы от атрибутов.
func get_flat_bonus(stat: Stat) -> float:
	var bonus := super(stat)
	match stat:
		Stat.MAX_HEALTH:
			bonus += get_strength() * HEALTH_PER_STRENGTH
		Stat.HEALTH_REGEN:
			bonus += get_strength() * REGEN_PER_STRENGTH
		Stat.ARMOR:
			bonus += get_agility() * ARMOR_PER_AGILITY
		Stat.ATTACK_SPEED:
			bonus += get_agility() * ATTACK_SPEED_PER_AGILITY
		Stat.MAX_MANA:
			bonus += get_intelligence() * MANA_PER_INTELLIGENCE
		Stat.MANA_REGEN:
			bonus += get_intelligence() * MANA_REGEN_PER_INTELLIGENCE
		Stat.DAMAGE:
			bonus += get_primary_value() * DAMAGE_PER_PRIMARY
	return bonus


## Эффекты + предметы.
func get_bonus_sources() -> Array:
	var sources := modifiers.duplicate()
	var unique_seen: Array[StringName] = []
	for item in items:
		if item == null:
			continue
		# Одинаковые «уникальные» предметы (сапоги) работают за один.
		if (item as Item).is_unique:
			if unique_seen.has((item as Item).id):
				continue
			unique_seen.append((item as Item).id)
		sources.append(item)
	return sources


# --- Опыт и уровни -----------------------------------------------------------------

func add_experience(amount: int) -> void:
	if amount <= 0 or level >= MAX_LEVEL:
		return
	experience += amount
	while level < MAX_LEVEL and experience >= XP_TABLE[level]:
		level += 1
		# Атрибуты выросли — бонусы от них тоже.
		invalidate_stats()
		skill_points += 1
		leveled_up.emit(level)
		CombatFx.level_up(self)
	experience_changed.emit(experience, level)


## Прогресс внутри текущего уровня: 0..1 (для полоски опыта).
func get_level_progress() -> float:
	if level >= MAX_LEVEL:
		return 1.0
	var start: int = XP_TABLE[level - 1]
	var end: int = XP_TABLE[level]
	return float(experience - start) / float(end - start)


# --- Способности -------------------------------------------------------------------

func add_ability(ability: Ability) -> Ability:
	ability.owner = self
	abilities.append(ability)
	ability.cast.connect(func(a: Ability) -> void:
		CombatFx.cast_burst(self, a.icon_color)
		ability_cast.emit(a))
	return ability


func get_ability(index: int) -> Ability:
	return abilities[index] if index >= 0 and index < abilities.size() else null


func can_learn(index: int) -> bool:
	var ability := get_ability(index)
	return ability != null and skill_points > 0 and ability.can_level_up(level)


## Вложить очко навыка в способность. Возвращает true при успехе.
func learn_ability(index: int) -> bool:
	if not can_learn(index):
		return false
	skill_points -= 1
	get_ability(index).level_up()
	return true


## Приказ применить способность. Для UNIT нужен target_unit, для POINT — target_point.
## Возвращает false (и шлёт cast_failed), если применить сейчас нельзя.
func order_cast(index: int, target_unit: Unit = null, target_point := Vector3.ZERO) -> bool:
	return _order_ability(get_ability(index), target_unit, target_point)


## Приказ применить предмет из слота инвентаря (как способность).
## Мгновенный предмет без цели (мазь, чай) применяется сразу и не сбивает текущий приказ:
## выпил на бегу — бежишь дальше.
func order_use_item(slot: int, target_unit: Unit = null, target_point := Vector3.ZERO) -> bool:
	var item := get_item(slot)
	if item != null and item.target_type == Ability.TargetType.NO_TARGET and item.cast_point <= 0.0:
		var error := item.check_cast()
		if error != Ability.CastError.OK:
			if error != Ability.CastError.PASSIVE:
				cast_failed.emit(item, item.get_error_text(error))
			return false
		item.begin_cast(null, global_position)
		item._execute(global_position)
		return true
	return _order_ability(item, target_unit, target_point)


func _order_ability(ability: Ability, target_unit: Unit, target_point: Vector3) -> bool:
	if ability == null:
		return false
	var error := ability.check_cast()
	if error == Ability.CastError.OK and ability.target_type == Ability.TargetType.UNIT \
			and not ability.is_valid_target(target_unit):
		error = Ability.CastError.BAD_TARGET
	if error != Ability.CastError.OK:
		if error != Ability.CastError.PASSIVE:
			cast_failed.emit(ability, ability.get_error_text(error))
		return false
	_cancel_windup()
	attack_target = null
	order_target = null
	current_cast = ability
	ability.begin_cast(target_unit, Terrain.on_ground(target_point))
	_set_order(Order.CAST)
	return true


func _process_cast() -> void:
	if current_cast == null or not current_cast.update_cast(_delta):
		current_cast = null
		order_stop()


## Пассивные способности могут менять урон атаки (криты).
func _compute_attack_damage(target: Unit) -> float:
	var damage := super(target)
	for ability in abilities:
		if ability.is_learned():
			damage = ability.run_as_current(ability.modify_attack_damage.bind(target, damage))
	return damage


## Крит ли последняя рассчитанная атака: спрашиваем все способности (и сбрасываем у всех).
func _consume_crit() -> bool:
	var crit := false
	for ability in abilities:
		if ability.consume_crit():
			crit = true
	return crit


## Пассивные способности могут срабатывать при попадании (оглушение, замедление).
func _on_attack_landed(target: Unit, damage: float) -> void:
	super(target, damage)
	for ability in abilities:
		if ability.is_learned():
			ability.run_as_current(ability.on_attack_landed.bind(target, damage))


# --- Золото -----------------------------------------------------------------------

func add_gold(amount: int) -> void:
	if amount == 0:
		return
	gold = maxi(0, gold + amount)
	gold_changed.emit(gold)


## Тратит золото, если хватает. Возвращает true при успехе.
func spend_gold(amount: int) -> bool:
	if gold < amount:
		return false
	add_gold(-amount)
	return true


func _earn_passive_gold(delta: float) -> void:
	if Game.instance == null or Game.instance.match_time < 0.0 or Game.instance.is_game_over:
		return
	_gold_accumulator += GOLD_PER_SECOND * delta
	if _gold_accumulator >= 1.0:
		var whole := int(_gold_accumulator)
		_gold_accumulator -= whole
		add_gold(whole)


# --- Агро крипов ---------------------------------------------------------------------

## Приказ атаковать: вражеского героя — крипы рядом агрятся на нас; союзника — сагрившиеся
## на нас крипы бросают нас (приём «сбросить агро», как в Dota).
func _on_attack_ordered(target: Unit) -> void:
	if target == null or not is_instance_valid(target) or target == self:
		return
	if target is Hero and is_enemy_of(target):
		Creep.aggro_on(self, target)
	elif target.team == team:
		Creep.drop_aggro_on(self)


## Удар по вражескому герою (и автоатакой тоже) снова тянет агро.
func _on_attack_started_aggro(target: Unit) -> void:
	if target is Hero and is_enemy_of(target):
		Creep.aggro_on(self, target)


# --- Предметы -----------------------------------------------------------------------

func get_free_slot() -> int:
	return items.find(null)


func has_free_slot() -> bool:
	return get_free_slot() != -1


func get_item(slot: int) -> Item:
	return items[slot] as Item if slot >= 0 and slot < items.size() else null


## Сколько штук (зарядов) предмета с этим id в инвентаре.
func count_item(item_id: StringName) -> int:
	return _count_in(items, item_id)


func is_in_shop_range() -> bool:
	return flat_distance_to(MapLayout.get_fountain_position(team)) <= SHOP_RADIUS


## Покупать в сумку можно у своего фонтана или пока герой мёртв; в другом месте —
## покупка уходит в тайник.
func can_shop_here() -> bool:
	return is_dead or is_in_shop_range()


## Почему сейчас нельзя купить предмет ("" — можно).
func get_buy_error(item_id: StringName) -> String:
	var item := Item.create(item_id)
	if item == null:
		return "Такого предмета нет"
	if gold < item.price:
		return "Не хватает золота"
	if _buy_slots(item) == null:
		return "Нет места ни в сумке, ни в тайнике" if can_shop_here() else "Тайник полон"
	return ""


## Покупает предмет: расходник добавляется зарядом к такому же, иначе — в свободный слот.
## У фонтана — в сумку (если в ней нет места — в тайник), вдали — в тайник.
func buy_item(item_id: StringName) -> bool:
	if not get_buy_error(item_id).is_empty():
		return false
	var item := Item.create(item_id)
	spend_gold(item.price)
	_put_into(_buy_slots(item), item)
	inventory_changed.emit()
	item_bought.emit(item_id)
	return true


## Выдать предмет без золота и магазина (тесты): в сумку, если нет места — в тайник.
## null — положить некуда.
func give_item(item_id: StringName) -> Item:
	var item := Item.create(item_id)
	if item == null:
		return null
	var slots: Variant = items if _can_put(items, item) else (stash if _can_put(stash, item) else null)
	if slots == null:
		return null
	_put_into(slots, item)
	inventory_changed.emit()
	return item


## Сбросить перезарядки предметов, лежавших в инвентаре (тесты).
func clear_item_cooldowns() -> void:
	_item_cooldowns.clear()


## Будет ли покупка лежать в тайнике (а не в сумке).
func buys_into_stash(item_id: StringName) -> bool:
	var item := Item.create(item_id)
	return item != null and is_same(_buy_slots(item), stash)


func has_stash_items() -> bool:
	for item in stash:
		if item != null:
			return true
	return false


func get_stash_item(slot: int) -> Item:
	return stash[slot] as Item if slot >= 0 and slot < stash.size() else null


## Сколько штук (зарядов) предмета в тайнике.
func count_in_stash(item_id: StringName) -> int:
	return _count_in(stash, item_id)


## Влезет ли в сумку хоть что-то из тайника (иначе курьер привезёт всё обратно).
func stash_fits_bag() -> bool:
	for item in stash:
		if item != null and _can_put(items, item):
			return true
	return false


## Забирает всё из тайника (для курьера).
func take_all_stash() -> Array[Item]:
	var taken: Array[Item] = []
	for i in stash.size():
		if stash[i] != null:
			taken.append(stash[i])
			stash[i] = null
	if not taken.is_empty():
		inventory_changed.emit()
	return taken


## Кладёт привезённый предмет в сумку. false — не влез.
func receive_item(item: Item) -> bool:
	if not _can_put(items, item):
		return false
	_put_into(items, item)
	inventory_changed.emit()
	return true


## Возвращает предмет в тайник (курьер привёз обратно). false — тайник полон.
func put_into_stash(item: Item) -> bool:
	if not _can_put(stash, item):
		return false
	_put_into(stash, item)
	inventory_changed.emit()
	return true


## Перекладывает предметы из тайника в сумку, сколько влезет. true — что-то переложили.
func take_stash() -> bool:
	var moved := false
	for i in stash.size():
		var item := stash[i] as Item
		if item != null and _can_put(items, item):
			stash[i] = null
			_put_into(items, item)
			moved = true
	if moved:
		inventory_changed.emit()
	return moved


func remove_item(item: Item) -> void:
	var slot := items.find(item)
	if slot == -1:
		return
	items[slot] = null
	invalidate_stats()
	if item.cooldown_left > 0.0:
		_item_cooldowns[item.id] = maxf(_item_cooldowns.get(item.id, 0.0), item.cooldown_left)
	if current_cast == item:
		current_cast = null
	inventory_changed.emit()


## Перекладывает предмет из слота a сумки в слот b; если b занят — меняет их местами.
## Предметы — те же объекты: перезарядка и применение, которое идёт сейчас
## (current_cast), не сбрасываются. false — нечего перекладывать.
func swap_items(a: int, b: int) -> bool:
	if a == b or a < 0 or b < 0 or a >= items.size() or b >= items.size():
		return false
	if items[a] == null and items[b] == null:
		return false
	var moved: Variant = items[a]
	items[a] = items[b]
	items[b] = moved
	items_swapped.emit(a, b)
	inventory_changed.emit()
	return true


## Почему сейчас нельзя продать предмет из слота сумки ("" — можно).
## Продавать можно только у лавки (своего фонтана): мёртвому герою — тоже лишь там.
func get_sell_error(slot: int) -> String:
	var item := get_item(slot)
	if item == null:
		return "Слот пуст"
	if not is_in_shop_range():
		return SELL_AWAY_ERROR
	if item == current_cast:
		return "Предмет сейчас применяется"
	return ""


## Продаёт предмет из слота сумки за Item.get_sell_price(). Возвращает полученное золото
## (0 — продать нельзя, см. get_sell_error). Перезарядка проданного запоминается
## (remove_item): купил такой же заново — она продолжается.
func sell_item(slot: int) -> int:
	if not get_sell_error(slot).is_empty():
		return 0
	var item := get_item(slot)
	var value := item.get_sell_price()
	remove_item(item)
	item.owner = null
	add_gold(value)
	item_sold.emit(item.id, value)
	return value


## Куда ляжет покупка: сумка, тайник или null (некуда).
func _buy_slots(item: Item) -> Variant:
	if can_shop_here() and _can_put(items, item):
		return items
	if _can_put(stash, item):
		return stash
	return null


func _can_put(slots: Array, item: Item) -> bool:
	return _stack_in(slots, item, maxi(item.charges, 1)) != null or slots.has(null)


## Кладёт предмет в слоты: заряды расходника — к такому же, иначе — в свободный слот.
func _put_into(slots: Array, item: Item) -> void:
	item.owner = self
	if _item_cooldowns.has(item.id):
		item.cooldown_left = maxf(item.cooldown_left, _item_cooldowns[item.id])
	if item.is_consumable:
		item.charges = maxi(item.charges, 1)
	var stack := _stack_in(slots, item, item.charges)
	if stack != null:
		stack.charges += item.charges
	else:
		slots[slots.find(null)] = item
	invalidate_stats()


## Тот же расходник, в который влезет ещё amount зарядов (или null).
func _stack_in(slots: Array, item: Item, amount: int) -> Item:
	if not item.is_consumable:
		return null
	for other in slots:
		if other != null and (other as Item).id == item.id and (other as Item).charges + amount <= item.max_charges:
			return other
	return null


func _count_in(slots: Array, item_id: StringName) -> int:
	var total := 0
	for item in slots:
		if item != null and (item as Item).id == item_id:
			total += maxi((item as Item).charges, 1)
	return total


# --- Награды ---------------------------------------------------------------------------

## Раздаёт золото и опыт за смерть юнита. Game подключает к died каждого юнита.
static func on_unit_died(dead: Unit, killer: Unit) -> void:
	if dead == null or not dead.is_inside_tree():
		return
	var tree := dead.get_tree()
	var killer_valid := killer != null and is_instance_valid(killer)
	var killer_hero: Hero = killer as Hero if killer_valid else null
	var denied := killer_valid and killer.team == dead.team

	match dead.kind:
		Kind.CREEP:
			if killer_hero != null and not denied:
				var gold := randi_range(dead.bounty_gold_min, dead.bounty_gold_max)
				killer_hero.add_gold(gold)
				killer_hero.last_hits += 1
				killer_hero.bounty_earned.emit(dead, gold)
			elif killer_hero != null and denied:
				killer_hero.denies += 1
				killer_hero.denied_unit.emit(dead)
			var xp := dead.bounty_xp
			if denied:
				xp = int(xp * DENIED_XP_FACTOR)
			_share_experience(tree, dead, xp)
		Kind.HERO:
			var victim := dead as Hero
			if killer_hero != null and not denied:
				var gold := HERO_KILL_GOLD_BASE + HERO_KILL_GOLD_PER_LEVEL * victim.level
				killer_hero.add_gold(gold)
				killer_hero.kills += 1
				killer_hero.bounty_earned.emit(dead, gold)
			_share_experience(tree, dead, HERO_KILL_XP_BASE + HERO_KILL_XP_PER_LEVEL * victim.level)
		Kind.COURIER:
			if killer_hero != null and not denied:
				killer_hero.add_gold(Courier.KILL_GOLD)
				killer_hero.bounty_earned.emit(dead, Courier.KILL_GOLD)
		Kind.BUILDING:
			# Здание: награду получает вся вражеская команда, если его не добили свои.
			if not denied and dead.bounty_gold_min > 0:
				for node in tree.get_nodes_in_group("heroes"):
					var hero := node as Hero
					if hero.team != dead.team:
						hero.add_gold(dead.bounty_gold_min)


## Делит опыт между живыми вражескими героями рядом с погибшим (с бонусом за дележ).
static func _share_experience(tree: SceneTree, dead: Unit, amount: int) -> void:
	if amount <= 0:
		return
	var receivers: Array[Hero] = []
	for node in tree.get_nodes_in_group("heroes"):
		var hero := node as Hero
		if hero.team != dead.team and not hero.is_dead \
				and hero.flat_distance_to(dead.global_position) <= XP_SHARE_RADIUS:
			receivers.append(hero)
	if receivers.is_empty():
		return
	var share: float = XP_SHARE_PER_HERO[mini(receivers.size(), XP_SHARE_PER_HERO.size()) - 1]
	for hero in receivers:
		hero.add_experience(int(float(amount) * share))


# --- Смерть и возрождение -----------------------------------------------------------------

func get_respawn_time() -> float:
	return RESPAWN_BASE + RESPAWN_PER_LEVEL * level


func _on_death(killer: Unit) -> void:
	super(killer)
	deaths += 1
	add_gold(-DEATH_GOLD_LOSS_PER_LEVEL * level)
	respawn_time_left = get_respawn_time()
	CombatFx.hero_death(self)
	if _visual != null:
		_visual.visible = false
	if _model != null:
		_model.on_death()


func _tick_respawn(delta: float) -> void:
	respawn_time_left -= delta
	if respawn_time_left <= 0.0:
		respawn()


func respawn() -> void:
	respawn_time_left = 0.0
	global_position = get_respawn_point()
	revive()
	if _visual != null:
		_visual.visible = true
	CombatFx.hero_respawn(self)
	respawned.emit(self)


## Точка возрождения — рядом с фонтаном своей команды, со стороны центра карты.
func get_respawn_point() -> Vector3:
	var fountain := MapLayout.get_fountain_position(team)
	var to_center := (Vector3.ZERO - fountain).normalized()
	return fountain + to_center * RESPAWN_OFFSET


# --- Внешний вид ---------------------------------------------------------------------------

## Модель героя (model.build()). Без модели — простая заглушка цвета команды.
func _build_visual() -> Node3D:
	if _model != null:
		return _model.build()
	var color := Color(1.0, 0.7, 0.2) if team == Team.DAWN else Color(0.65, 0.35, 1.0)
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	var capsule := CapsuleMesh.new()
	capsule.radius = 0.45
	capsule.height = 1.8
	var body := MeshInstance3D.new()
	body.mesh = capsule
	body.material_override = material
	body.position.y = 0.9
	var visual := Node3D.new()
	visual.add_child(body)
	return visual
