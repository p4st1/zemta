class_name DayNight
extends RefCounted
## Смена дня и ночи по часам матча (Game.match_time).
##
## До 0:00 (подготовка) — ночь, с 0:00 — день, дальше день и ночь по PHASE_LENGTH:
##   ... -0:30 ночь | 0:00 день | 5:00 ночь | 10:00 день | 15:00 ночь ...
## Ночью герои видят ближе (FogOfWar.vision_radius), свет мира — лунный (WorldLighting).
## Смена освещения плавная (TRANSITION), а видимость меняется сразу на границе.

const PHASE_LENGTH := 300.0
## За сколько секунд после смены свет перетекает из дня в ночь и обратно.
const TRANSITION := 8.0


## Ночь ли в момент матча time.
static func is_night(time: float) -> bool:
	if time < 0.0:
		return true
	return int(floor(time / PHASE_LENGTH)) % 2 == 1


## 0 — день, 1 — ночь; на смене плавно перетекает за TRANSITION секунд.
static func night_amount(time: float) -> float:
	var current := 1.0 if is_night(time) else 0.0
	if time < 0.0:
		return current
	var since := fmod(time, PHASE_LENGTH)
	return lerpf(1.0 - current, current, smoothstep(0.0, TRANSITION, since))


## Сколько секунд до следующей смены.
static func time_to_change(time: float) -> float:
	if time < 0.0:
		return -time
	return PHASE_LENGTH - fmod(time, PHASE_LENGTH)


## Сейчас в матче (вне матча — день).
static func current_night_amount() -> float:
	if Game.instance == null:
		return 0.0
	return night_amount(Game.instance.match_time)


static func is_night_now() -> bool:
	return Game.instance != null and is_night(Game.instance.match_time)
