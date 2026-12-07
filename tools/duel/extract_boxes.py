#!/usr/bin/env python3
"""Переводит зоны бойцов файтинга (NN_boxes.png) в assets/duel/fighters/boxes.json.

Цвета по DESIGN.md 2.3: #0000FF — тело (hurt), #FF0000 — удар (hit), #00FF00 — толкание
(push). Каждая зона раскладывается на прямоугольники [x0, y0, x1, y1) в пикселях холста
128×128 (полуоткрытые границы). Перекраски геометрически одинаковы — берём tyler.

Запуск из корня проекта (нужен Pillow):  python3 tools/duel/extract_boxes.py
"""
import json
import os
import sys

from PIL import Image

ROOT = os.path.join(os.path.dirname(__file__), "..", "..", "assets", "duel", "fighters")
COLORS = {"hurt": (0, 0, 255), "hit": (255, 0, 0), "push": (0, 255, 0)}


def rectangles(mask, width, height):
    """Жадно режет маску на прямоугольники: вправо по строке, потом вниз, пока строка целая."""
    used = [[False] * width for _ in range(height)]
    result = []
    for y in range(height):
        for x in range(width):
            if not mask[y][x] or used[y][x]:
                continue
            x1 = x
            while x1 + 1 < width and mask[y][x1 + 1] and not used[y][x1 + 1]:
                x1 += 1
            y1 = y
            while y1 + 1 < height and all(mask[y1 + 1][i] and not used[y1 + 1][i] for i in range(x, x1 + 1)):
                y1 += 1
            for yy in range(y, y1 + 1):
                for xx in range(x, x1 + 1):
                    used[yy][xx] = True
            result.append([x, y, x1 + 1, y1 + 1])
    return result


def read_boxes(path):
    image = Image.open(path).convert("RGBA")
    width, height = image.size
    pixels = image.load()
    zones = {}
    for name, color in COLORS.items():
        mask = [[pixels[x, y][3] == 255 and pixels[x, y][:3] == color for x in range(width)]
                for y in range(height)]
        zones[name] = rectangles(mask, width, height)
    stray = {pixels[x, y] for y in range(height) for x in range(width)
             if pixels[x, y][3] != 0 and pixels[x, y][:3] not in COLORS.values()}
    if stray:
        sys.exit("%s: посторонние цвета %s" % (path, sorted(stray)[:4]))
    return zones


def main():
    result = {}
    tyler = os.path.join(ROOT, "tyler")
    for animation in sorted(os.listdir(tyler)):
        folder = os.path.join(tyler, animation)
        if not os.path.isdir(folder) or animation == "projectiles":
            continue
        frames = sorted(f for f in os.listdir(folder) if f.endswith("_boxes.png"))
        result[animation] = [read_boxes(os.path.join(folder, f)) for f in frames]
    pulse = os.path.join(tyler, "projectiles", "pulse", "fly")
    result["projectile"] = [read_boxes(os.path.join(pulse, f))
                            for f in sorted(os.listdir(pulse)) if f.endswith("_boxes.png")]
    out = os.path.join(ROOT, "boxes.json")
    with open(out, "w") as handle:
        json.dump(result, handle, separators=(",", ":"))
    print("%s: %d анимаций" % (out, len(result)))


if __name__ == "__main__":
    main()
