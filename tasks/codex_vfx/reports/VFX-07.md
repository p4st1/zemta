# VFX-07 · Rock Star · R «Рок-н-ролл»

## Что сделано

За камнем остаются клубы пыли и отлетают мелкие камешки. Отскок выбрасывает крошку от препятствия и даёт короткое кольцо, на задетом герое видна отдельная вспышка с искрами.

## Файлы

- `scripts/heroes/rock_star/rock_star_fx.gd` — шлейф, отскок и удар с камня.
- `tools/vfx/roll_preview.gd` — стенд и автоматическая проверка.

## Подключение

В `scripts/heroes/rock_star/rock_star.gd`:

- В `RockRoll._on_cast` добавить `.with_fx(RockStarFx.roll_trail)` в цепочку создания `_speed_modifier`. `stop_roll()` уже снимает этот модификатор при окончании, оглушении и смерти. Вызов `stop()` выключит эмиттеры и даст оставшейся пыли рассеяться.
- В `RockRoll._bounce_off_obstacles()` рядом с `SOUND_ROLL_BOUNCE` вызвать `RockStarFx.roll_bounce(closest, normal, owner)`. `closest` — край проходимой земли у препятствия, `normal` направлена от препятствия, `owner` задаёт команду и видимость.
- В `RockStar._on_attack_landed_sound(target, _damage)` в ветке `is_rolling()` вызвать `RockStarFx.roll_hit(target, self)` рядом с `SOUND_ROLL_HIT`. Сейчас первый аргумент называется `_target`.

## Как проверить

```bash
godot --path . --script res://tools/vfx/roll_preview.gd -- --no-bot --time=0
```

Два прогона `--headless` с `--check`, с `--river` и без него, дали `VFX-07: OK`. Проверены движение и удаление шлейфа, рельеф под отскоком, удар и видимость в тумане. После подключения нажать R в матче, направить Rock Star в дерево и прокатиться рядом с вражеским героем.

## Скриншоты

- [Шлейф камня, отскок и удар в реке](img/VFX-07_river.png)

## Вопросы и ограничения

На стенде препятствие и удар запускаются по сценарию. Реальные столкновения проверяются после подключения в `RockRoll`.
