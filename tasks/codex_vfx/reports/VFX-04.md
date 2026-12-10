# VFX-04 · Арья · R «Тысяча лиц»

## Что сделано

На время ожидания добивания под Арьей видна светлая угловая печать. При добивании три фиолетовых осколка летят от жертвы к Арье, даже если она двигается. Пока действуют украденные способности, три осколка кружат у её ног. Возврат своих способностей отмечают кольцо и короткая вспышка с искрами.

## Файлы

- `scripts/heroes/arya/arya_fx.gd` — печать, перенос, аура и вспышка возврата.
- `tools/vfx/faces_preview.gd` — стенд всех стадий на игровой карте.

## Подключение

В `scripts/heroes/arya/arya.gd`:

- В `ThousandFaces._on_cast` добавить `_mark.with_fx(AryaFx.faces_mark)` перед `_mark.apply_to(owner)`. Метка погаснет при истечении времени или добивании, когда `Modifier` остановит `Fx`.
- В `ThousandFaces._on_enemy_died(victim, killer)` рядом с `SOUND_STEAL` вызвать `AryaFx.faces_steal(owner, victim)` после проверки добивания.
- В `Arya.steal_abilities` задать `badge.with_fx(AryaFx.faces_borrowed)` у модификатора `&"stolen_faces"` перед `badge.apply_to(self)`. Снятие `badge` в `restore_abilities` останавливает ауру.
- В `Arya.restore_abilities` вызвать `AryaFx.faces_restore(self)` в том же условии, где сейчас проигрывается `SOUND_RESTORE`. При тихой замене украденных способностей используется `restore_abilities(false)`, вспышка в этом случае не нужна.

## Как проверить

```bash
godot --path . --script res://tools/vfx/faces_preview.gd -- --no-bot --time=0
godot --path . --script res://tools/vfx/faces_preview.gd -- --no-bot --time=0 --river
```

Проверки `--headless` с `--check` на Godot 4.7.2 Steam подтвердили, что печать стоит на нужном ярусе, осколки летят к Арье, аура следует за ней, временные эффекты очищаются и скрываются в тумане. После подключения нажать R в матче, добить вражеского героя до конца метки и дождаться возврата своих Q, W и E.

## Скриншоты

- [Плато — печать ожидания добивания](img/VFX-04_mark.png)
- [Река — осколки в полёте и аура вокруг Арьи](img/VFX-04_steal.png)
- [Река — вспышка возврата](img/VFX-04_restore.png)

## Вопросы и ограничения

Стенд проверяет VFX и их модификаторы. Проверка полного сценария с заменой способностей зависит от подключения в логике R.
