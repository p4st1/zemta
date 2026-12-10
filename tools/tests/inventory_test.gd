extends SceneTree
## Прогон инвентаря: перекладывание предметов в сумке и продажа у лавки.
##
##   Godot --headless --path . --script res://tools/tests/inventory_test.gd
##   Godot --path . --script res://tools/tests/inventory_test.gd -- --shots=<папка>
##
## Проверяет Hero.swap_items (перезарядка и current_cast не сбрасываются), Hero.sell_item
## у фонтана (половина цены, расходники — за оставшиеся заряды), отказ вдали от лавки
## с сообщением PlayerController.message и перетаскивание мышью по слотам HUD.
## С --shots (не headless) сохраняет скриншоты HUD: перетаскивание и меню «Продать».
## Код выхода 1 — что-то не так.

const MATCH := preload("res://scenes/main.tscn")

var _game: Game
var _hero: Hero
var _failures := 0
var _messages: Array[String] = []
## Где «мышь» сейчас (для relative у событий движения: по нему Godot начинает перетаскивание).
var _mouse_at := Vector2.ZERO


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Game.chosen_hero = "arya"
	_game = MATCH.instantiate() as Game
	root.add_child(_game)
	current_scene = _game
	if not _game.is_map_ready:
		await _game.map_ready
	_hero = _game.player_hero
	_game.creep_spawner.enabled = false
	_game.player_controller.message.connect(func(text: String) -> void: _messages.append(text))
	await create_timer(0.3).timeout

	_test_swap()
	_test_sell_at_fountain()
	_test_sell_away()
	await _test_mouse_drag()
	var shots := _shots_dir()
	if not shots.is_empty():
		await _take_shots(shots)

	print("inventory_test: %s" % ("OK" if _failures == 0 else "%d FAILED" % _failures))
	quit(0 if _failures == 0 else 1)


func _check(ok: bool, what: String) -> void:
	if not ok:
		_failures += 1
		push_error("FAIL: " + what)
	print(("  ok   " if ok else "  FAIL ") + what)


func _clear_bag() -> void:
	for i in _hero.items.size():
		_hero.items[i] = null
	_hero.clear_item_cooldowns()
	_hero.current_cast = null


func _test_swap() -> void:
	print("swap:")
	_clear_bag()
	var cleaver := _hero.give_item(&"cleaver")
	var scroll := _hero.give_item(&"teleport_scroll")
	_check(_hero.items[0] == cleaver and _hero.items[1] == scroll, "предметы легли в слоты 0 и 1")
	scroll.cooldown_left = 20.0
	_check(_hero.swap_items(0, 1), "swap_items(0, 1) удался")
	_check(_hero.items[0] == scroll and _hero.items[1] == cleaver, "занятые слоты поменялись местами")
	_check(is_equal_approx(scroll.cooldown_left, 20.0), "перезарядка свитка не сбросилась")
	_check(_hero.swap_items(1, 4) and _hero.items[4] == cleaver and _hero.items[1] == null, "в пустой слот — переложился")
	_check(not _hero.swap_items(2, 3), "два пустых слота — нечего перекладывать")
	_check(not _hero.swap_items(0, 0) and not _hero.swap_items(0, 9), "тот же слот и слот вне сумки — отказ")
	# Свиток применяется (current_cast) — перекладывание не мешает, продать нельзя.
	_hero.current_cast = scroll
	_check(_hero.swap_items(0, 5) and _hero.current_cast == scroll and _hero.items[5] == scroll,
			"во время применения перекладывается, current_cast тот же")
	_check(_hero.get_sell_error(5) == "Предмет сейчас применяется", "применяемый предмет не продаётся")
	_hero.current_cast = null


func _test_sell_at_fountain() -> void:
	print("sell at fountain:")
	_clear_bag()
	_hero.global_position = Terrain.on_ground(MapLayout.get_fountain_position(_hero.team))
	_check(_hero.is_in_shop_range(), "герой у лавки")
	var cleaver := _hero.give_item(&"cleaver")
	for i in 3:
		_hero.give_item(&"healing_salve")
	var salve_slot := _hero.items.find(_hero.items.filter(func(it: Variant) -> bool:
		return it != null and (it as Item).id == &"healing_salve")[0])
	_check(_hero.get_item(salve_slot).charges == 3, "мазь — 3 заряда в одном слоте")
	var sold: Array = []
	_hero.item_sold.connect(func(id: StringName, gold: int) -> void: sold.append([id, gold]))
	var gold := _hero.gold
	var got := _hero.sell_item(_hero.items.find(cleaver))
	_check(got == 250 and _hero.gold == gold + 250, "тесак продан за половину цены (250)")
	_check(not _hero.items.has(cleaver), "тесак пропал из сумки")
	got = _hero.sell_item(salve_slot)
	_check(got == 165 and _hero.get_item(salve_slot) == null, "мазь ×3 продана за 3 × 110 / 2 = 165")
	_check(sold == [[&"cleaver", 250], [&"healing_salve", 165]], "сигнал item_sold пришёл дважды")
	# Перезарядка проданного продолжается после новой покупки.
	var scroll := _hero.give_item(&"teleport_scroll")
	scroll.cooldown_left = 30.0
	_hero.sell_item(_hero.items.find(scroll))
	var again := _hero.give_item(&"teleport_scroll")
	_check(again.cooldown_left >= 29.0, "перезарядка проданного свитка не сбросилась при новой покупке")


func _test_sell_away() -> void:
	print("sell away from the shop:")
	_clear_bag()
	_hero.global_position = Terrain.on_ground(Vector3.ZERO)
	_check(not _hero.is_in_shop_range(), "герой далеко от лавки")
	var cleaver := _hero.give_item(&"cleaver")
	var gold := _hero.gold
	_messages.clear()
	var got := _game.player_controller.sell_item(_hero.items.find(cleaver))
	_check(got == 0 and _hero.gold == gold and _hero.items.has(cleaver), "вдали не продаётся: золото и предмет на месте")
	_check(_messages == ["Продать можно только у лавки"], "сообщение «Продать можно только у лавки»")
	_hero.global_position = Terrain.on_ground(MapLayout.get_fountain_position(_hero.team))


## Настоящее перетаскивание мышью: нажали на слоте 0, протащили, отпустили над слотом 4.
func _test_mouse_drag() -> void:
	print("mouse drag in the HUD:")
	_clear_bag()
	var knife := _hero.give_item(&"knife")
	var hud := _game.hero_hud
	await process_frame
	var from := hud._item_slots[0].get_global_rect().get_center()
	var to := hud._item_slots[4].get_global_rect().get_center()
	await _drag(from, to, true)
	_check(_hero.items[4] == knife and _hero.items[0] == null, "перетащили ножик мышью со слота 0 на слот 4")
	# Короткий клик без протяжки — не перетаскивание (и ничего не перекладывает).
	_mouse_button(to, true)
	await process_frame
	_mouse_button(to, false)
	await process_frame
	_check(_hero.items[4] == knife, "клик без протяжки предмет не двигает")
	# ПКМ по слоту — меню «Продать».
	_mouse_button(to, true, MOUSE_BUTTON_RIGHT)
	_mouse_button(to, false, MOUSE_BUTTON_RIGHT)
	await process_frame
	_check(hud._item_menu.visible and hud._item_menu.slot == 4, "ПКМ по слоту открыла меню «Продать»")
	var gold := _hero.gold
	var row := hud._item_menu.get_global_rect().position + hud._item_menu._row_rect().get_center()
	_mouse_button(row, true)
	await process_frame
	_check(_hero.items[4] == null and _hero.gold == gold + 150, "кнопка «Продать» в меню у лавки продала ножик за 150")
	_check(not hud._item_menu.visible, "после продажи меню закрылось")


func _take_shots(dir: String) -> void:
	DirAccess.make_dir_recursive_absolute(dir)
	_clear_bag()
	for id in [&"boots", &"cleaver", &"healing_salve", &"healing_salve", &"teleport_scroll"]:
		_hero.give_item(id)
	var hud := _game.hero_hud
	var shop := hud.shop
	shop.set_open(true)
	await create_timer(1.5).timeout
	# 1) Тащим сапоги в слот 4 и держим над ним.
	var from := hud._item_slots[0].get_global_rect().get_center()
	var to := hud._item_slots[4].get_global_rect().get_center()
	await _drag(from, to, false)
	await _save_shot(dir.path_join("hud_drag_slot.png"))
	_mouse_button(to, false)
	# 2) Тащим тесак в окно магазина у лавки.
	await process_frame
	from = hud._item_slots[1].get_global_rect().get_center()
	await _drag(from, shop._window.get_global_rect().get_center(), false)
	await _save_shot(dir.path_join("hud_drag_to_shop.png"))
	_mouse_button(shop._window.get_global_rect().get_center(), false)
	await process_frame
	shop.set_open(false)
	# 3) Меню «Продать» у лавки и вдали.
	var slot := hud._item_slots[2].get_global_rect().get_center()
	_mouse_button(slot, true, MOUSE_BUTTON_RIGHT)
	_mouse_button(slot, false, MOUSE_BUTTON_RIGHT)
	_mouse_motion(hud._item_menu.get_global_rect().position + hud._item_menu._row_rect().get_center())
	await _save_shot(dir.path_join("hud_sell_menu.png"))
	_hero.global_position = Terrain.on_ground(Vector3.ZERO)
	_mouse_button(hud._item_menu.get_global_rect().position + hud._item_menu._row_rect().get_center(), true)
	await _save_shot(dir.path_join("hud_sell_menu_away.png"))


func _save_shot(path: String) -> void:
	for i in 6:
		await process_frame
	var image := root.get_texture().get_image()
	print("  shot %s (error=%d)" % [path, image.save_png(path)])


func _drag(from: Vector2, to: Vector2, release: bool) -> void:
	_mouse_button(from, true)
	await process_frame
	for i in range(1, 11):
		_mouse_motion(from.lerp(to, i / 10.0), MOUSE_BUTTON_MASK_LEFT)
		await process_frame
	if release:
		_mouse_button(to, false)
		await process_frame


func _mouse_button(at: Vector2, pressed: bool, button := MOUSE_BUTTON_LEFT) -> void:
	var event := InputEventMouseButton.new()
	event.position = at
	event.global_position = at
	event.button_index = button
	event.pressed = pressed
	_mouse_at = at
	event.button_mask = (MOUSE_BUTTON_MASK_LEFT if button == MOUSE_BUTTON_LEFT else MOUSE_BUTTON_MASK_RIGHT) \
			if pressed else 0
	root.push_input(event, true)


func _mouse_motion(at: Vector2, mask := 0) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	event.button_mask = mask
	event.relative = at - _mouse_at
	_mouse_at = at
	root.warp_mouse(at)
	root.push_input(event, true)


func _shots_dir() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--shots="):
			return arg.substr(8)
	return ""
