class_name DuelData
extends RefCounted
## Данные мини-файтинга «Дуэль» (assets/duel): приёмы, анимации и зоны кадров.
##
##   moves.json       — приёмы: фазы (startup/active/recovery), урон, уровень, оглушение…
##   animations.json  — анимации: длительности кадров в тиках (60 Гц), цикл или один раз;
##   boxes.json       — зоны кадров (tools/duel/extract_boxes.py из NN_boxes.png):
##                      hurt — тело, hit — удар, push — толкание; [x0, y0, x1, y1) на холсте
##                      128×128, опора (64,120), взгляд вправо.
##
## Читается один раз (DuelData.get_shared()). Правила — assets/duel/DESIGN.md.

const ROOT := "res://assets/duel/"
const CANVAS := 128
const PIVOT := Vector2i(64, 120)

## id приёма -> словарь из moves.json.
var moves := {}
## id анимации -> {ticks: Array[int], loop: bool}.
var animations := {}
## id анимации -> массив кадров -> {hurt: [...], hit: [...], push: [...]}; плюс "projectile".
var boxes := {}

static var _shared: DuelData = null


static func get_shared() -> DuelData:
	if _shared == null:
		_shared = DuelData.new()
		_shared._load()
	return _shared


func _load() -> void:
	for move: Dictionary in _read_json(ROOT + "fighters/moves.json"):
		moves[move["id"]] = move
	for animation: Dictionary in _read_json(ROOT + "fighters/animations.json")["animations"]:
		var ticks: Array[int] = []
		for value in animation["ticks"]:
			ticks.append(int(value))
		animations[animation["id"]] = {"ticks": ticks, "loop": bool(animation["loop"])}
	boxes = _read_json(ROOT + "fighters/boxes.json")


static func _read_json(path: String) -> Variant:
	var text := FileAccess.get_file_as_string(path)
	var data: Variant = JSON.parse_string(text)
	if data == null:
		push_error("DuelData: не прочитать %s" % path)
	return data


func get_move(id: String) -> Dictionary:
	return moves.get(id, {})


## Длительности кадров анимации в тиках.
func get_ticks(animation: String) -> Array[int]:
	return animations[animation]["ticks"] if animations.has(animation) else [1] as Array[int]


func is_loop(animation: String) -> bool:
	return animations.has(animation) and animations[animation]["loop"]


## Зоны кадра: {hurt, hit, push} — списки [x0, y0, x1, y1].
func get_boxes(animation: String, frame: int) -> Dictionary:
	var frames: Array = boxes.get(animation, [])
	if frames.is_empty():
		return {"hurt": [], "hit": [], "push": []}
	return frames[clampi(frame, 0, frames.size() - 1)]


## Габарит толкания анимации — из её кадра 00 (DESIGN 2.3); пусто — толкания нет.
func get_push_box(animation: String) -> Array:
	var push: Array = get_boxes(animation, 0)["push"]
	return push[0] if not push.is_empty() else []


# --- Длительности --------------------------------------------------------------------

## Раскладывает total тиков по кадрам пропорционально базовым длительностям методом
## наибольших остатков: каждому кадру минимум 1, при равном остатке — более раннему.
static func distribute(base: Array[int], total: int) -> Array[int]:
	var count := base.size()
	var result: Array[int] = []
	if count == 0:
		return result
	total = maxi(total, count)
	var base_sum := 0
	for value in base:
		base_sum += value
	var remainders: Array[float] = []
	var given := 0
	for i in count:
		var exact := float(total) * base[i] / maxf(base_sum, 1.0)
		var whole := maxi(floori(exact + 0.000001), 1)
		result.append(whole)
		remainders.append(exact - whole)
		given += whole
	var order: Array[int] = []
	for i in count:
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		return remainders[a] > remainders[b] + 0.000001 or \
			(absf(remainders[a] - remainders[b]) <= 0.000001 and a < b))
	# Не хватает — добавляем по наибольшим остаткам; лишнее (из-за минимума 1) — снимаем
	# с самых длинных кадров.
	var k := 0
	while given < total:
		result[order[k % count]] += 1
		given += 1
		k += 1
	while given > total:
		var longest := 0
		for i in count:
			if result[i] > result[longest]:
				longest = i
		result[longest] -= 1
		given -= 1
	return result


## Длительность фазы при множителе скорости: max(кадров, ceil(базовые / скорость)).
static func scaled_phase(base_ticks: int, frames: int, speed: float) -> int:
	return maxi(frames, ceili(base_ticks / speed - 0.0001))
