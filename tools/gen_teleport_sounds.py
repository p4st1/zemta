#!/usr/bin/env python3
"""Звуки свитка телепортации. Только стандартная библиотека Python.

  teleport-channel.wav — 3 с подготовки: низкий гул, который поднимается и светлеет,
                         мерцающие колокольчики учащаются к концу;
  teleport-arrive.wav  — прибытие: мягкий удар, вспышка-колокол и «вдох» воздуха.

Запуск: python3 tools/gen_teleport_sounds.py [--out папка] [--seed число]
"""
import argparse
import math
import random
import struct
import wave
from pathlib import Path

RATE = 44100
OUT = Path(__file__).resolve().parents[1] / "assets" / "sounds" / "items"
CHANNEL_TIME = 3.0
ARRIVE_TIME = 1.4


def smoothstep(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3.0 - 2.0 * x)


class Lowpass:
    """Простой однополюсный фильтр для шума."""

    def __init__(self):
        self.y = 0.0

    def step(self, x, cutoff):
        a = 1.0 - math.exp(-2.0 * math.pi * cutoff / RATE)
        self.y += a * (x - self.y)
        return self.y


def channel(rng):
    n = int(RATE * CHANNEL_TIME)
    left = [0.0] * n
    right = [0.0] * n
    # Гул: основной тон ползёт вверх на квинту, к нему — расстроенные призвуки.
    phases = [0.0] * 6
    partials = ((1.0, 0.0, 0.55), (1.003, 0.6, 0.35), (2.0, -0.4, 0.22), (2.997, 0.3, 0.12),
                (4.01, -0.7, 0.07), (0.5, 0.0, 0.25))
    noise = Lowpass()
    noise2 = Lowpass()
    for i in range(n):
        t = i / RATE
        p = t / CHANNEL_TIME
        base = 110.0 * (2.0 ** (7.0 / 12.0 * smoothstep(p)))
        swell = 0.25 + 0.75 * smoothstep(p * 1.1)
        fade_in = smoothstep(t / 0.25)
        fade_out = 1.0 - smoothstep((t - (CHANNEL_TIME - 0.06)) / 0.06)
        wobble = 1.0 + 0.25 * math.sin(2.0 * math.pi * (3.0 + 6.0 * p) * t)
        sl = sr = 0.0
        for k, (mul, pan, amp) in enumerate(partials):
            phases[k] += 2.0 * math.pi * base * mul / RATE
            # Верхние призвуки проступают ближе к концу — звук «светлеет».
            bright = 1.0 if mul <= 1.0 else 0.2 + 0.8 * smoothstep(p)
            s = math.sin(phases[k]) * amp * bright
            sl += s * (1.0 - pan) * 0.5
            sr += s * (1.0 + pan) * 0.5
        # Воздух: шум, фильтр открывается со временем.
        hiss = noise.step(rng.uniform(-1.0, 1.0), 400.0 + 3200.0 * p) * (0.25 + 0.6 * p)
        hiss2 = noise2.step(rng.uniform(-1.0, 1.0), 300.0 + 2800.0 * p) * (0.25 + 0.6 * p)
        g = 0.55 * swell * wobble * fade_in * fade_out
        left[i] = (sl + hiss) * g
        right[i] = (sr + hiss2) * g
    # Колокольчики: учащаются к концу, ноты пентатоники вверх.
    notes = (72, 74, 76, 79, 81, 84, 86, 88)
    t = 0.2
    while t < CHANNEL_TIME - 0.15:
        p = t / CHANNEL_TIME
        midi = notes[min(int(p * len(notes) + rng.random() * 2), len(notes) - 1)]
        freq = 440.0 * 2.0 ** ((midi - 69) / 12.0)
        pan = rng.uniform(-0.8, 0.8)
        amp = 0.05 + 0.12 * p
        start = int(t * RATE)
        length = int(0.6 * RATE)
        for j in range(length):
            k = start + j
            if k >= n:
                break
            tt = j / RATE
            env = math.exp(-tt * 7.0) * smoothstep(tt / 0.004)
            s = (math.sin(2.0 * math.pi * freq * tt) + 0.3 * math.sin(2.0 * math.pi * freq * 2.76 * tt)) * amp * env
            left[k] += s * (1.0 - pan) * 0.5
            right[k] += s * (1.0 + pan) * 0.5
        t += 0.32 - 0.24 * p + rng.uniform(-0.03, 0.03)
    return left, right


def arrive(rng):
    n = int(RATE * ARRIVE_TIME)
    left = [0.0] * n
    right = [0.0] * n
    noise = Lowpass()
    noise2 = Lowpass()
    thump_phase = 0.0
    for i in range(n):
        t = i / RATE
        # Мягкий низкий удар: частота падает.
        thump_phase += 2.0 * math.pi * (55.0 + 90.0 * math.exp(-t * 18.0)) / RATE
        thump = math.sin(thump_phase) * math.exp(-t * 7.0) * smoothstep(t / 0.003) * 0.8
        # Вдох воздуха: шум с быстро закрывающимся фильтром.
        cutoff = 300.0 + 5000.0 * math.exp(-t * 6.0)
        air_env = smoothstep(t / 0.01) * math.exp(-t * 4.5)
        air_l = noise.step(rng.uniform(-1.0, 1.0), cutoff) * air_env * 0.9
        air_r = noise2.step(rng.uniform(-1.0, 1.0), cutoff) * air_env * 0.9
        # Колокол-вспышка: аккорд с неровными призвуками.
        bell = 0.0
        for freq, amp, decay in ((659.3, 0.18, 3.0), (987.8, 0.12, 3.6), (1318.5, 0.09, 4.5),
                                 (1819.0, 0.05, 6.0), (2637.0, 0.035, 8.0)):
            bell += math.sin(2.0 * math.pi * freq * t) * amp * math.exp(-t * decay)
        bell *= smoothstep(t / 0.006)
        left[i] = thump + air_l + bell * 0.9
        right[i] = thump + air_r + bell * 1.1
    return left, right


def write(path, left, right, peak_db=-1.0):
    peak = max(max(abs(x) for x in left), max(abs(x) for x in right), 1e-9)
    gain = (10.0 ** (peak_db / 20.0)) / peak
    path.parent.mkdir(parents=True, exist_ok=True)
    with wave.open(str(path), "wb") as out:
        out.setnchannels(2)
        out.setsampwidth(2)
        out.setframerate(RATE)
        frames = bytearray()
        for a, b in zip(left, right):
            frames += struct.pack("<hh", int(a * gain * 32767), int(b * gain * 32767))
        out.writeframes(bytes(frames))
    print(path)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", type=Path, default=OUT)
    parser.add_argument("--seed", type=int, default=4417)
    args = parser.parse_args()
    rng = random.Random(args.seed)
    write(args.out / "teleport-channel.wav", *channel(rng))
    write(args.out / "teleport-arrive.wav", *arrive(rng))


if __name__ == "__main__":
    main()
