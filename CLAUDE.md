# CLAUDE.md

## Godot

Godot 4.7.2 (Steam build), установлен по пути:

```
~/Library/Application Support/Steam/steamapps/common/Godot Engine/Godot.app
```

Исполняемый файл (путь с пробелами — всегда в кавычках):

```bash
"$HOME/Library/Application Support/Steam/steamapps/common/Godot Engine/Godot.app/Contents/MacOS/Godot" --path /Users/andrewzemcov/dota-2
```

Полезные флаги: `--headless --import` (импорт ресурсов и обновление кэша `class_name`), `--headless --quit-after <кадры>` (быстрый прогон на ошибки скриптов), `--version`.
