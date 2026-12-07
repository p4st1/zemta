#!/usr/bin/env python3
"""Синтезирует сигнал гибели игрока. Запуск: python3 tools/gen_player_death_choir.py.

Нужен NumPy. Без параметров WAV записывается в каталог звуков матча.
--out позволяет собрать пробный вариант в другом месте.
"""
import argparse
from pathlib import Path
from tempfile import TemporaryDirectory
import wave

import numpy as np


RATE = 48_000
DURATION = 3.68
ACCENT = 0.15
SWELL_PEAK = 0.50
PICKUP_GAIN = 1.23
RELEASE = 2.80
SILENCE = 0.05
PEAK_DBFS = -1.0
ROOM_RT60 = 2.30
ROOM_MIX = 0.35
VOICES_PER_NOTE = 5
SEED = 41623

MATCH_SOUNDS = Path(__file__).resolve().parents[1] / "assets" / "sounds" / "match"
FORMANTS = {
    # (Частота, ширина полосы, вес)
    "a": ((748, 118, 1.00), (1154, 161, 0.66), (2552, 231, 0.37), (3290, 330, 0.09)),
    "o": ((448, 98, 1.00), (816, 126, 0.76), (2800, 226, 0.28), (3310, 350, 0.08)),
}
# «Та» — на доминанте (ля мажор), «дам» — разрешение в ре минор.
PICKUP = ((45, 0.70), (49, 0.62), (52, 0.78), (57, 0.84))
D_MINOR = ((45, 0.52), (50, 0.91), (53, 0.83), (57, 0.65), (62, 0.89))
# Верхний голос сползает на полутон: D4 → C#4 (центы, начало, конец — от начала аккорда).
GLIDES = {62: (-100.0, 1.02, 1.33)}
# Общее «оседание» аккорда к концу, в центах.
FINAL_SAG = -40.0


def samples(seconds):
    return round(RATE * seconds)


def time_axis(duration):
    return np.arange(samples(duration)) / RATE


def smoothstep(start, end, value):
    fraction = np.clip((value - start) / (end - start), 0.0, 1.0)
    return fraction**2 * (3 - 2 * fraction)


def envelope(t, rise, release_start, release_end):
    return smoothstep(0, rise, t) * (1 - smoothstep(release_start, release_end, t))


def frequency(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def rms(signal):
    return np.sqrt(np.mean(signal**2))


def dbfs(level):
    return float(20 * np.log10(max(1e-12, level)))


def normalized(signal):
    return signal / rms(signal)


def fft_size(count):
    return 1 << (count - 1).bit_length()


def filtered(signal, response):
    count = fft_size(len(signal) + samples(0.055))
    s = 2j * np.pi * np.fft.rfftfreq(count, 1 / RATE)
    return np.fft.irfft(np.fft.rfft(signal, count) * response(s), count)[: len(signal)]


def bandpass(s, center, width):
    omega = 2 * np.pi * center
    damping = 2 * np.pi * width
    return damping * s / (s**2 + damping * s + omega**2)


def air_band(signal, low, high):
    low_edge, high_edge = 2 * np.pi * low, 2 * np.pi * high
    return filtered(signal, lambda s: s / (s + low_edge) * high_edge / (s + high_edge))


def glottal_pulse(phase, closure):
    # Производная плавного импульса голосовой щели даёт богатый, но не резкий спектр.
    position = phase % 1.0
    opened = closure - 0.14
    volume = np.where(position < opened, 0.5 - 0.5 * np.cos(np.pi * position / opened), 1.0)
    closing = np.clip((position - opened) / (closure - opened), 0.0, 1.0)
    volume *= 0.5 + 0.5 * np.cos(np.pi * closing)
    return np.diff(volume, prepend=volume[0])


def singer(t, midi, detune, vowel, rng, short, glide=None):
    vibrato_rate = rng.uniform(4.5, 6.0)
    vibrato_depth = rng.uniform(10.0, 20.0)
    vibrato = vibrato_depth * np.sin(2 * np.pi * vibrato_rate * t + rng.uniform(0, 2 * np.pi))
    vibrato *= smoothstep(0.08, 0.42, t)
    drift = 2.4 * np.sin(2 * np.pi * rng.uniform(0.37, 1.15) * t + rng.uniform(0, 2 * np.pi))
    cents = detune + vibrato + drift
    if not short:
        cents += FINAL_SAG * smoothstep(1.95, 2.62, t)
    if glide is not None:
        depth, glide_start, glide_end = glide
        cents += depth * smoothstep(glide_start, glide_end, t)
    instantaneous = frequency(midi) * 2 ** (cents / 1200)
    phase = rng.random() + np.cumsum(instantaneous) / RATE
    glottis = normalized(glottal_pulse(phase, rng.uniform(0.56, 0.68)))
    breath = rng.standard_normal(len(t))
    source = glottis + 0.041 * breath

    formants = [(center * rng.uniform(0.94, 1.06), width * rng.uniform(0.9, 1.12), gain)
                for center, width, gain in FORMANTS[vowel]]

    def vocal_tract(s):
        warmth = 0.17 * bandpass(s, 230 if vowel == "o" else 330, 295)
        tract = warmth + sum(gain * bandpass(s, center, width) for center, width, gain in formants)
        # Низ оставляем басу: у хоровых партий два полюса среза на 120 Гц.
        return tract * (s / (s + 2 * np.pi * 120))**2

    vocal = normalized(filtered(source, vocal_tract))
    if short:
        shape = envelope(t, rng.uniform(0.016, 0.024), 0.041, t[-1])
    else:
        shape = envelope(t, rng.uniform(0.030, 0.042), 2.22, t[-1])
    return vocal * shape


def add_stereo(track, mono, start, pan=0.0, level=1.0):
    offset = samples(start)
    stereo_pan = np.array([np.sqrt((1 - pan) / 2), np.sqrt((1 + pan) / 2)])
    available = min(len(mono), len(track) - offset)
    track[offset:offset + available] += mono[:available, None] * stereo_pan * level


def add_chord(track, chord, start, end, level, rng, short=False):
    detunings = np.linspace(-10.5, 10.5, VOICES_PER_NOTE)
    positions = np.linspace(-0.49, 0.49, VOICES_PER_NOTE)
    for midi, note_level in chord:
        for index, (detune, pan) in enumerate(zip(detunings, positions)):
            stagger = rng.uniform(0, 0.008 if short else 0.016)
            t = time_axis(end - start - stagger)
            vowel = "o" if midi < 48 or (midi <= 55 and index % 2 == 0) else "a"
            singer_pan = pan + rng.uniform(-0.12, 0.12)
            glide = None if short else GLIDES.get(midi)
            voice = singer(t, midi, detune + rng.uniform(-1.5, 1.5), vowel, rng, short, glide)
            add_stereo(track, voice, start + stagger, singer_pan, level * note_level / np.sqrt(VOICES_PER_NOTE))


def timpani(rng, pitch=52.0, length=0.23, ring=1.0):
    t = time_axis(length)
    sweep = pitch + 16 * np.exp(-t / 0.050)
    phase = 2 * np.pi * np.cumsum(sweep) / RATE
    skin = (0.77 * np.sin(phase) * np.exp(-t / (0.078 * ring))
            + 0.44 * np.sin(phase * 1.53 + 0.42) * np.exp(-t / (0.053 * ring))
            + 0.29 * np.sin(phase * 2.11 + 0.75) * np.exp(-t / (0.031 * ring)))
    strike = normalized(air_band(rng.standard_normal(len(t)), 150, 2600))
    return (skin + 0.28 * strike * np.exp(-t / 0.015)) * envelope(t, 0.006, length * 0.66, length)


def gong(rng):
    # Негармонические парциалы с разным затуханием — тёмный удар «в зале».
    t = time_axis(1.10)
    partials = ((1.00, 1.00, 0.45), (1.52, 0.62, 0.34), (2.03, 0.48, 0.31), (2.61, 0.36, 0.23),
                (3.17, 0.27, 0.19), (4.08, 0.19, 0.15), (5.30, 0.12, 0.11), (6.93, 0.07, 0.08))
    base = 64.0
    tone = np.zeros(len(t))
    for ratio, gain, decay in partials:
        wobble = 1 + 0.0025 * np.sin(2 * np.pi * rng.uniform(0.3, 0.9) * t + rng.uniform(0, 2 * np.pi))
        phase = 2 * np.pi * np.cumsum(base * ratio * wobble) / RATE + rng.uniform(0, 2 * np.pi)
        tone += gain * np.sin(phase) * np.exp(-t / decay)
    crash = normalized(air_band(rng.standard_normal(len(t)), 240, 1680)) * np.exp(-t / 0.18)
    return (tone + 0.19 * crash) * envelope(t, 0.024, 0.64, t[-1])


def add_bass(track):
    t = time_axis(RELEASE - ACCENT)
    falling_pitch = 2 ** (FINAL_SAG * smoothstep(1.95, 2.62, t) / 1200)
    bass_phase = 2 * np.pi * np.cumsum(frequency(26) * falling_pitch) / RATE
    bass = np.sin(bass_phase) + 0.52 * np.sin(2 * bass_phase + 0.29)
    add_stereo(track, bass * envelope(t, 0.064, 2.18, t[-1]), ACCENT, level=0.53)


def main_dynamics(t):
    rise = 0.62 + 0.38 * smoothstep(ACCENT, SWELL_PEAK, t)
    after_peak = np.maximum(0., t - SWELL_PEAK)
    return rise * np.exp(-0.49 * after_peak - 0.075 * after_peak**2)


def room_impulse(rng, shared_noise, channel):
    t = time_axis(ROOM_RT60 + 0.16)
    noise = 0.73 * shared_noise + 0.68 * rng.standard_normal(len(t))
    diffusion = air_band(noise, 142, 4400 if channel == 0 else 3930)
    decay = np.exp(-np.log(1000) * t / ROOM_RT60)
    impulse = diffusion * decay * smoothstep(0.019, 0.066, t)
    for delay, weight in ((0.024, 0.51), (0.047, 0.36), (0.089, 0.23), (0.127, 0.17)):
        index = samples(delay + channel * 0.007)
        impulse[index:index + 5] += weight * np.array([0.25, 0.73, 1., 0.65, 0.18])
    return impulse / np.sqrt(np.sum(impulse**2))


def reverberate(dry, rng):
    shared = rng.standard_normal(samples(ROOM_RT60 + 0.16))
    wet = np.empty_like(dry)
    for channel in range(2):
        impulse = room_impulse(rng, shared, channel)
        count = fft_size(len(dry) + len(impulse) - 1)
        source = 0.82 * dry[:, channel] + 0.18 * dry[:, 1 - channel]
        wet[:, channel] = np.fft.irfft(np.fft.rfft(source, count) * np.fft.rfft(impulse, count),
                                       count)[: len(dry)]
    return (1 - ROOM_MIX) * dry + ROOM_MIX * wet


def generate(seed):
    rng = np.random.default_rng(seed)
    intro = np.zeros((samples(DURATION), 2))
    add_stereo(intro, timpani(rng, pitch=55.0), 0., level=1.42)
    add_chord(intro, PICKUP, 0.010, ACCENT, 1.12, rng, short=True)

    body = np.zeros_like(intro)
    add_chord(body, D_MINOR, ACCENT, RELEASE, 0.98, rng)
    add_bass(body)
    t = time_axis(DURATION)
    body *= main_dynamics(t)[:, None]
    add_stereo(body, timpani(rng, pitch=36.7, length=0.42, ring=1.54), ACCENT, level=1.15)
    add_stereo(body, gong(rng), ACCENT, level=0.61)
    mixed = reverberate(PICKUP_GAIN * intro + body, rng)
    fades = envelope(t, 0.004, 3.07, DURATION - SILENCE)
    mixed *= fades[:, None]
    mixed[-samples(SILENCE):] = 0
    mixed *= 10**(PEAK_DBFS / 20) / np.max(np.abs(mixed))
    return np.rint(mixed * 32767).astype("<i2")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=MATCH_SOUNDS / "player-death-choir.wav")
    parser.add_argument("--seed", type=int, default=SEED)
    args = parser.parse_args()
    track = generate(args.seed)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=args.out.parent) as staging:
        staged = Path(staging) / args.out.name
        with wave.open(str(staged), "wb") as file:
            file.setparams((2, 2, RATE, 0, "NONE", "not compressed"))
            file.writeframes(track.tobytes())
        staged.replace(args.out)
    float_track = track.astype(np.float64) / 32768
    print(f"{args.out} — {len(track)/RATE:.2f} с, "
          f"пик {dbfs(np.max(np.abs(float_track))):.2f} dBFS, RMS {dbfs(rms(float_track)):.2f} dBFS")
    print("RMS стерео по окнам 100 мс")
    window = samples(0.100)
    for start in range(0, len(float_track), window):
        end = min(start + window, len(float_track))
        level = rms(float_track[start:end])
        label = f"{dbfs(level):6.2f}" if level else "  −∞  "
        print(f"{start / RATE:4.2f}–{end / RATE:4.2f} с   {label} dBFS")


if __name__ == "__main__":
    main()
