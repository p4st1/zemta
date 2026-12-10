class_name PlayerController
extends Node3D
## Управление героем игрока (классическая схема MOBA).
##
##   ПКМ по земле         — идти (зажать — идти за курсором)
##   ПКМ по врагу         — атаковать (по своему почти мёртвому крипу — добить)
##   A, затем ЛКМ         — атака с ходу в точку / атака цели
##   S                    — стоп
##   H                    — стоять на месте
##   Q W E R              — способности: без цели — сразу, с целью — выбрать ЛКМ
##                          (ПКМ или Esc — отмена; двойное нажатие — на себя)
##   Ctrl + Q/W/E/R       — изучить способность
##   Пробел               — камера к герою (см. CameraRig)
##   ЛКМ по юниту         — выбрать его: башню, врага, союзника, крипа — интерфейс
##                          покажет его (приказы по-прежнему получает свой герой)
##   ЛКМ по земле / Esc   — снова выбран свой герой
##
## Читы для проверки (пока CHEATS_ENABLED):
##   =                    — +1 уровень героя (Shift + = — сразу 25-й)
##   -                    — обновить: полное здоровье и мана, перезарядки сброшены
##   команды в чате       — -gold, -wtf, -tp и другие (CheatCommands, список: -help)
##
## Клавиши читаются по физическому положению, поэтому работают и в русской раскладке.

## Сообщение игроку («Недостаточно маны» и т.п.) — покажет интерфейс.
signal message(text: String)
## Режим выбора цели изменился (для курсора/подсказок в интерфейсе).
signal targeting_changed(ability_index: int)
## Выбран другой юнит (свой герой — тоже выбор): его показывает интерфейс.
signal selection_changed(unit: Unit)

enum Targeting { NONE, ABILITY, ATTACK, ITEM }

## Клавиши способностей, предметов, атаки и т.п. — из настроек (Settings.keys).
## Пятая — доп. способность (у кого она есть, например подрыв зарядов).
const ABILITY_ACTIONS: Array[StringName] = [&"ability_1", &"ability_2", &"ability_3", &"ability_4", &"ability_5"]
const ITEM_ACTIONS: Array[StringName] = [&"item_1", &"item_2", &"item_3", &"item_4", &"item_5", &"item_6"]
## Двойное нажатие клавиши способности быстрее этого — применить на себя.
const DOUBLE_TAP_TIME := 0.35
## Пока зажата ПКМ, приказ «идти» повторяется с таким интервалом.
const HOLD_MOVE_INTERVAL := 0.12
## Насколько «толще» юнита область, по которой засчитывается клик (в радиусах).
const PICK_RADIUS_SCALE := 1.6
const PICK_HEIGHT := 1.0
## Отладочные клавиши (уровень, обновление). Выключить перед «настоящими» матчами.
const CHEATS_ENABLED := true

var hero: Hero = null
var camera_rig: CameraRig = null
## Юнит под курсором (обновляется каждый кадр).
var hovered_unit: Unit = null
## Выбранный юнит (ЛКМ): его показывает нижняя панель. По умолчанию — свой герой.
var selected_unit: Unit = null

var targeting: Targeting = Targeting.NONE
var targeting_ability := -1
## Слот предмета, для которого выбираем точку (свиток телепортации), или -1.
var targeting_item := -1

var _rmb_held := false
var _hold_move_timer := 0.0
var _last_key_index := -1
var _last_key_time := -10.0
var _last_item_slot := -1
var _last_item_time := -10.0

var _range_ring: MeshInstance3D = null
var _aoe_ring: MeshInstance3D = null
## Кольцо под выбранным чужим юнитом.
var _selection_ring: MeshInstance3D = null


func setup(p_hero: Hero, p_camera_rig: CameraRig) -> void:
	hero = p_hero
	camera_rig = p_camera_rig
	hero.is_player = true
	hero.cast_failed.connect(func(_ability: Ability, reason: String) -> void: message.emit(reason))
	hero.items_swapped.connect(_on_items_swapped)
	camera_rig.follow_target = hero
	selected_unit = hero


func _ready() -> void:
	_range_ring = _make_ring(Color(0.4, 0.8, 1.0, 0.5))
	_aoe_ring = _make_ring(Color(1.0, 0.6, 0.2, 0.6))
	_selection_ring = _make_ring(Color.WHITE)
	(_selection_ring.mesh as TorusMesh).inner_radius = 0.9


func _process(delta: float) -> void:
	if hero == null or camera_rig == null:
		return
	hovered_unit = pick_unit(get_viewport().get_mouse_position())

	if _rmb_held and targeting == Targeting.NONE:
		_hold_move_timer -= delta
		if _hold_move_timer <= 0.0:
			_hold_move_timer = HOLD_MOVE_INTERVAL
			_issue_smart_order(get_viewport().get_mouse_position(), false)

	_update_selection()
	_update_indicators()


func _unhandled_input(event: InputEvent) -> void:
	if hero == null:
		return
	if event is InputEventMouseButton:
		_handle_mouse_button(event)
	elif event is InputEventKey and event.pressed and not event.echo and not GameChat.typing:
		_handle_key(event)


# --- Мышь -----------------------------------------------------------------------

func _handle_mouse_button(event: InputEventMouseButton) -> void:
	match event.button_index:
		MOUSE_BUTTON_RIGHT:
			_rmb_held = event.pressed
			if not event.pressed:
				return
			if targeting != Targeting.NONE:
				cancel_targeting()
				return
			_hold_move_timer = HOLD_MOVE_INTERVAL
			_issue_smart_order(event.position, true)
		MOUSE_BUTTON_LEFT:
			if not event.pressed:
				return
			match targeting:
				Targeting.ABILITY:
					_confirm_ability_target(event.position)
				Targeting.ATTACK:
					_confirm_attack_target(event.position)
				Targeting.ITEM:
					_confirm_item_target(event.position)
				Targeting.NONE:
					# Просто клик: выбрать юнит под курсором (по земле — снова свой герой).
					var unit := pick_unit(event.position)
					select_unit(unit if unit != null else hero)


## ПКМ: по врагу (или своему крипу на добивание) — атака, иначе — идти.
func _issue_smart_order(screen_position: Vector2, show_marker: bool) -> void:
	if hero.is_dead:
		return
	var unit := pick_unit(screen_position)
	if unit != null and unit != hero and hero.can_attack_target(unit):
		hero.order_attack(unit)
		if show_marker:
			_flash_marker(unit.global_position, Color(1.0, 0.25, 0.2))
		return
	var point: Variant = camera_rig.screen_to_ground(screen_position)
	if point != null:
		hero.order_move(point)
		if show_marker:
			_flash_marker(point, Color(0.3, 1.0, 0.4))


func _confirm_attack_target(screen_position: Vector2) -> void:
	var unit := pick_unit(screen_position)
	if unit != null and unit != hero and hero.can_attack_target(unit):
		hero.order_attack(unit)
		_flash_marker(unit.global_position, Color(1.0, 0.25, 0.2))
	else:
		var point: Variant = camera_rig.screen_to_ground(screen_position)
		if point != null:
			hero.order_attack_move(point)
			_flash_marker(point, Color(1.0, 0.25, 0.2))
	cancel_targeting()


func _confirm_ability_target(screen_position: Vector2) -> void:
	var ability := hero.get_ability(targeting_ability)
	if ability == null:
		cancel_targeting()
		return
	var unit := pick_unit(screen_position)
	var point: Variant = camera_rig.screen_to_ground(screen_position)
	match ability.target_type:
		Ability.TargetType.UNIT:
			if unit == null or not ability.is_valid_target(unit):
				message.emit(Ability.error_text(Ability.CastError.BAD_TARGET))
				return  # остаёмся в режиме выбора цели
			hero.order_cast(targeting_ability, unit)
		Ability.TargetType.POINT:
			if point == null:
				return
			hero.order_cast(targeting_ability, null, point)
	cancel_targeting()


func _confirm_item_target(screen_position: Vector2) -> void:
	var point: Variant = camera_rig.screen_to_ground(screen_position)
	if point == null:
		return
	use_item_at(targeting_item, point)


## Предмет из слота — в точку (клик по земле или мини-карте).
func use_item_at(slot: int, point: Vector3) -> void:
	cancel_targeting()
	if hero.order_use_item(slot, null, point):
		_flash_marker(point, Color(0.4, 0.75, 1.0))


# --- Клавиатура -----------------------------------------------------------------------

func _handle_key(event: InputEventKey) -> void:
	var key := event.physical_keycode
	var action := Settings.action_for(key)
	var slot := ITEM_ACTIONS.find(action)
	if slot != -1:
		use_item(slot)
		get_viewport().set_input_as_handled()
		return
	var index := ABILITY_ACTIONS.find(action)
	if index != -1:
		if event.ctrl_pressed or event.meta_pressed:
			if hero.learn_ability(index):
				message.emit("Изучено: %s (ур. %d)" % [hero.get_ability(index).display_name, hero.get_ability(index).level])
			elif hero.get_ability(index) != null:
				message.emit("Сейчас нельзя изучить")
		else:
			use_ability(index)
		get_viewport().set_input_as_handled()
		return
	match action:
		&"attack":
			cancel_targeting()
			targeting = Targeting.ATTACK
			Input.set_default_cursor_shape(GameCursor.attack_shape())
			targeting_changed.emit(-1)
			get_viewport().set_input_as_handled()
			return
		&"stop":
			cancel_targeting()
			hero.order_stop()
			get_viewport().set_input_as_handled()
			return
		&"hold":
			cancel_targeting()
			hero.order_hold()
			get_viewport().set_input_as_handled()
			return
	match key:
		KEY_ESCAPE:
			# Esc без выбора цели: сначала снимает выбор чужого юнита, а дальше — не наш:
			# его ловит меню паузы (MatchOverlay).
			if targeting == Targeting.NONE:
				if selected_unit == hero:
					return
				select_unit(hero)
			else:
				cancel_targeting()
		KEY_EQUAL when CHEATS_ENABLED:
			cheat_level_up(Hero.MAX_LEVEL if event.shift_pressed else hero.level + 1)
		KEY_MINUS when CHEATS_ENABLED:
			cheat_refresh()
		_:
			return
	get_viewport().set_input_as_handled()


## Применить предмет из слота (клавиши 1–6 или клик по слоту).
func use_item(slot: int) -> void:
	var item := hero.get_item(slot)
	if item == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	var double_tap := slot == _last_item_slot and now - _last_item_time < DOUBLE_TAP_TIME
	_last_item_slot = slot
	_last_item_time = now
	if item.target_type == Ability.TargetType.POINT:
		var error := item.check_cast()
		if error != Ability.CastError.OK:
			message.emit(item.get_error_text(error))
			return
		# Двойное нажатие — к своему фонтану (свиток телепортации).
		if double_tap:
			use_item_at(slot, MapLayout.get_fountain_position(hero.team))
			return
		cancel_targeting()
		targeting = Targeting.ITEM
		targeting_item = slot
		Input.set_default_cursor_shape(Input.CURSOR_CROSS)
		targeting_changed.emit(-1)
		return
	cancel_targeting()
	hero.order_use_item(slot)


## Продать предмет из слота (меню по ПКМ или перетаскивание в магазин). Вдали от лавки —
## сообщение «Продать можно только у лавки». Возвращает полученное золото (0 — не продан).
func sell_item(slot: int) -> int:
	var error := hero.get_sell_error(slot)
	if not error.is_empty():
		message.emit(error)
		return 0
	if targeting_item == slot:
		cancel_targeting()
	return hero.sell_item(slot)


## Предметы переложили: выбор точки для свитка и «двойное нажатие» едут за предметом.
func _on_items_swapped(a: int, b: int) -> void:
	if targeting_item == a or targeting_item == b:
		targeting_item = b if targeting_item == a else a
	if _last_item_slot == a or _last_item_slot == b:
		_last_item_slot = b if _last_item_slot == a else a


func use_ability(index: int) -> void:
	var ability := hero.get_ability(index)
	if ability == null:
		return
	var now := Time.get_ticks_msec() / 1000.0
	var double_tap := index == _last_key_index and now - _last_key_time < DOUBLE_TAP_TIME
	_last_key_index = index
	_last_key_time = now

	var error := ability.check_cast()
	if error != Ability.CastError.OK:
		if error != Ability.CastError.PASSIVE:
			message.emit(ability.get_error_text(error))
		return

	match ability.target_type:
		Ability.TargetType.NO_TARGET:
			cancel_targeting()
			hero.order_cast(index)
		Ability.TargetType.UNIT, Ability.TargetType.POINT:
			# Двойное нажатие на способность «по союзнику» — применить на себя.
			if double_tap and ability.target_type == Ability.TargetType.UNIT \
					and ability.is_valid_target(hero):
				cancel_targeting()
				hero.order_cast(index, hero)
				return
			targeting = Targeting.ABILITY
			targeting_ability = index
			Input.set_default_cursor_shape(Input.CURSOR_CROSS)
			targeting_changed.emit(index)


# --- Читы для проверки ------------------------------------------------------------------

## Поднять героя до уровня target_level (очки навыков начисляются как обычно).
func cheat_level_up(target_level: int) -> void:
	target_level = mini(target_level, Hero.MAX_LEVEL)
	if hero.level >= target_level:
		message.emit("Уже максимальный уровень")
		return
	hero.add_experience(Hero.XP_TABLE[target_level - 1] - hero.experience)
	message.emit("Уровень %d  (очков навыков: %d)" % [hero.level, hero.skill_points])


## Полное здоровье и мана, все перезарядки сброшены.
func cheat_refresh() -> void:
	if hero.is_dead:
		return
	hero.heal(hero.get_max_health())
	hero.restore_mana(hero.get_max_mana())
	for ability in hero.abilities:
		ability.cooldown_left = 0.0
	message.emit("Обновлено: здоровье, мана, перезарядки")


func cancel_targeting() -> void:
	if targeting == Targeting.NONE:
		return
	targeting = Targeting.NONE
	targeting_ability = -1
	targeting_item = -1
	Input.set_default_cursor_shape(Input.CURSOR_ARROW)
	targeting_changed.emit(-1)


# --- Выбранный юнит ---------------------------------------------------------------------

## Выбрать юнит для показа в интерфейсе (null — свой герой).
func select_unit(unit: Unit) -> void:
	if unit == null or not is_instance_valid(unit):
		unit = hero
	if unit == selected_unit:
		return
	selected_unit = unit
	selection_changed.emit(unit)


## Выбранный юнит пропал (снесённая башня, убитый крип, ушёл в туман) — снова свой герой. Погибший
## герой остаётся выбранным: он возродится. Под чужим выбранным — кольцо цвета отношения.
func _update_selection() -> void:
	if selected_unit != hero and (not is_instance_valid(selected_unit)
			or selected_unit.is_dead and not selected_unit is Hero or selected_unit.is_hidden_by(&"fog")):
		select_unit(hero)
	var shown := selected_unit != hero and not selected_unit.is_dead and selected_unit.is_visible_in_tree()
	_selection_ring.visible = shown
	if not shown:
		return
	_selection_ring.global_position = selected_unit.global_position + Vector3(0.0, 0.12, 0.0)
	_selection_ring.scale = Vector3.ONE * maxf(selected_unit.collision_radius * 1.25, 0.6)
	var color := relation_color(selected_unit)
	(_selection_ring.material_override as StandardMaterial3D).albedo_color = Color(color, 0.85)


## Цвет отношения к юниту: враг — красный, союзник — зелёный, нейтральный — жёлтый.
func relation_color(unit: Unit) -> Color:
	if unit.team == hero.team:
		return Color(0.35, 0.9, 0.35)
	if hero.is_enemy_of(unit):
		return Color(0.95, 0.3, 0.25)
	return Color(0.95, 0.8, 0.3)


# --- Выбор юнита под курсором -----------------------------------------------------------

## Юнит под точкой экрана: проецируем центры юнитов на экран и берём ближайший
## к курсору в пределах их экранного радиуса. Физика для этого не нужна.
func pick_unit(screen_position: Vector2) -> Unit:
	var camera := camera_rig.camera
	var best: Unit = null
	var best_distance := INF
	for node in get_tree().get_nodes_in_group("units"):
		var unit := node as Unit
		if unit == null or unit.is_dead or not unit.is_visible_in_tree():
			continue
		var center := unit.global_position + Vector3(0.0, PICK_HEIGHT, 0.0)
		if camera.is_position_behind(center):
			continue
		var screen_center := camera.unproject_position(center)
		var edge := camera.unproject_position(center + camera.global_basis.x * unit.collision_radius * PICK_RADIUS_SCALE)
		var pixel_radius := maxf(screen_center.distance_to(edge), 12.0)
		var distance := screen_center.distance_to(screen_position)
		if distance <= pixel_radius and distance < best_distance:
			best_distance = distance
			best = unit
	return best


# --- Подсказки на земле -------------------------------------------------------------------

func _update_indicators() -> void:
	var ability := hero.get_ability(targeting_ability) if targeting == Targeting.ABILITY else null
	_range_ring.visible = ability != null and not hero.is_dead
	_aoe_ring.visible = false
	if ability == null:
		return
	var cast_range := ability.get_cast_range()
	_range_ring.global_position = hero.global_position + Vector3(0.0, 0.15, 0.0)
	_range_ring.scale = Vector3.ONE * (cast_range + hero.collision_radius)
	if ability.aoe_radius > 0.0:
		var point: Variant = camera_rig.screen_to_ground(get_viewport().get_mouse_position())
		if point != null:
			_aoe_ring.visible = true
			_aoe_ring.global_position = point + Vector3(0.0, 0.15, 0.0)
			_aoe_ring.scale = Vector3.ONE * ability.aoe_radius


## Кольцо радиуса 1 на земле (масштабируется под нужный радиус).
func _make_ring(color: Color) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = 0.97
	mesh.outer_radius = 1.0
	mesh.rings = 48
	mesh.ring_segments = 4
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.no_depth_test = true
	var ring := MeshInstance3D.new()
	ring.mesh = mesh
	ring.material_override = material
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.visible = false
	ring.top_level = true
	add_child(ring)
	return ring


## Короткая вспышка-кольцо в точке приказа (зелёная — идти, красная — атака).
func _flash_marker(point: Vector3, color: Color) -> void:
	var marker := _make_ring(color)
	marker.visible = true
	marker.global_position = Terrain.on_ground(point) + Vector3(0.0, 0.15, 0.0)
	marker.scale = Vector3.ONE * 0.9
	var tween := marker.create_tween().set_parallel()
	tween.tween_property(marker, "scale", Vector3.ONE * 0.2, 0.35)
	tween.tween_property(marker.material_override, "albedo_color:a", 0.0, 0.35)
	tween.chain().tween_callback(marker.queue_free)
