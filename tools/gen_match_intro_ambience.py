#!/usr/bin/env python3
"""Собирает вступление к матчу из синтезированных слоёв. Нужен NumPy.

Запуск: python3 tools/gen_match_intro_ambience.py [--out путь.wav] [--seed число]
"""
import argparse
from pathlib import Path
from tempfile import TemporaryDirectory
import wave

import numpy as np

from gen_player_death_choir import (
    RATE,
    add_stereo,
    bandpass,
    dbfs,
    envelope,
    fft_size,
    filtered,
    frequency,
    glottal_pulse,
    normalized,
    rms,
    samples,
    smoothstep,
    time_axis,
)


DURATION = 29.0
SILENCE = 0.10
PEAK_DBFS = -1.0
RT60 = 3.60
ROOM_MIX = 0.45
SEED = 71403

MATCH_SOUNDS = Path(__file__).resolve().parents[1] / "assets" / "sounds" / "match"
# Старт, ноты MIDI для отдельных партий.
CHORDS = (
    (3.0, (45, 50, 53)),            # Dm
    (8.0, (46, 50, 53, 57)),        # B♭maj7
    (13.0, (43, 46, 50, 53)),       # Gm7
    (18.0, (38, 45, 48, 53, 57)),   # Dm7
    (23.0, (45, 50, 52, 55, 57)),   # A7sus4
)
# Время, сила, MIDI-нота основного резонанса и относительная длина удара.
DRUMS = (
    (1.55, 0.16, 38, 1.05),
    (15.40, 0.20, 38, 1.00),
    (19.42, 0.25, 36, 0.91),
    (22.06, 0.32, 38, 0.86),
    (23.92, 1.71, 38, 0.34),
    (25.43, 0.165, 33, 0.75),
)


def lowpass(s, cutoff):
    pole = 2 * np.pi * cutoff
    return pole / (s + pole)


def add_drone(dry, rng, t):
    low = 2 * np.pi * frequency(26) * t
    wavering = 0.26 * np.sin(2 * np.pi * 0.088 * t)
    # Две октавы ре. С пятнадцатой секунды к ним медленно добавляется ля.
    drone = 0.098 * np.sin(low + wavering)
    drone += 0.075 * np.sin(2 * low - 0.45 * wavering + 0.74)
    fifth = np.sin(2 * np.pi * frequency(33) * t + 0.12 * np.sin(2 * np.pi * 0.17 * t))
    drone += 0.057 * fifth * smoothstep(15.0, 23.0, t)
    rumble = normalized(filtered(rng.standard_normal(len(t)),
                                 lambda s: bandpass(s, 93, 134) * lowpass(s, 200)**2))
    drone += 0.033 * rumble * (0.8 + 0.2 * np.sin(2 * np.pi * 0.105 * t + 0.2))
    add_stereo(dry, drone, 0.0)


def add_wind(dry, rng, t):
    noise = rng.standard_normal(len(t))

    def band(center, width):
        return normalized(filtered(noise, lambda s: bandpass(s, center, width) * lowpass(s, 1500)**2))

    low = band(360, 215)
    middle = band(670, 370)
    high = band(1070, 450)
    motion = 0.5 + 0.5 * np.sin(2 * np.pi * (0.078 * t - 0.09))
    glow = 0.5 + 0.5 * np.sin(2 * np.pi * 0.10 * t + 1.40)
    air = low * (1 - motion) + middle * motion * (1 - glow) + high * motion * glow
    air *= 0.031 * envelope(t, 3.65, 24.9, 26.0)
    air *= 0.75 + 0.25 * np.sin(2 * np.pi * 0.126 * t - 0.46)
    pan = 0.67 * np.sin(2 * np.pi * 0.058 * t + 0.57)
    dry[:, 0] += air * np.sqrt((1 - pan) / 2)
    dry[:, 1] += air * np.sqrt((1 + pan) / 2)


def breath_voice(t, midi, rng, rounded_u):
    base = frequency(midi)
    detune = rng.uniform(-9.0, 9.0)
    vibrato = rng.uniform(5.5, 10.5) * np.sin(2 * np.pi * rng.uniform(4.5, 5.7) * t + rng.uniform(0, 2 * np.pi))
    drift = 5.0 * np.sin(2 * np.pi * rng.uniform(0.13, 0.29) * t + rng.uniform(0, 2 * np.pi))
    pitch = base * 2 ** ((detune + vibrato + drift) / 1200)
    phase = rng.random() + np.cumsum(pitch) / RATE
    glottis = normalized(glottal_pulse(phase, rng.uniform(0.54, 0.67)))
    source = glottis + 0.052 * rng.standard_normal(len(t))
    first, second = (325, 748) if rounded_u else (419, 800)

    def formants(s):
        vowel = (bandpass(s, first, 112) + 0.45 * bandpass(s, second, 185)
                 + 0.07 * bandpass(s, 1410, 270))
        return vowel * lowpass(s, 1430)

    return normalized(filtered(source, formants))


def add_choir(dry, rng):
    for index, (start, notes) in enumerate(CHORDS):
        change = CHORDS[index + 1][0] if index + 1 < len(CHORDS) else 25.65
        end = change + 1.40 if index + 1 < len(CHORDS) else 26.0
        t = time_axis(end - start)
        # Соседние аккорды перекрываются только на пологих участках огибающих.
        shape = envelope(t, 1.42, change - start - 0.13, t[-1])
        transition = 0.021 + 0.033 * smoothstep(13.5, 24.0, start + t)
        width = 0.28 + 0.34 * smoothstep(12.0, 24.0, start)
        pans = np.linspace(-width, width, len(notes))
        for voice_index, (note, pan) in enumerate(zip(notes, pans)):
            voice = breath_voice(t, note, rng, rounded_u=voice_index % 2 == 0)
            breath = 0.88 + 0.12 * np.sin(2 * np.pi * 0.22 * t + rng.uniform(0, 2 * np.pi))
            add_stereo(dry, voice * shape * transition * breath, start, pan + rng.uniform(-0.06, 0.06),
                       1.0 / np.sqrt(len(notes)))


def distant_drum(rng, midi, ring):
    t = time_axis(1.0)
    fundamental = frequency(midi)
    sweep = fundamental * (1 + 0.23 * np.exp(-t / 0.086))
    phase = 2 * np.pi * np.cumsum(sweep) / RATE
    skin = (0.89 * np.sin(phase + 0.11) * np.exp(-t / (0.180 * ring))
            + 0.51 * np.sin(phase * 1.36 - 0.28) * np.exp(-t / (0.130 * ring))
            + 0.32 * np.sin(phase * 1.92 + 0.57) * np.exp(-t / (0.096 * ring)))
    mallet = normalized(filtered(rng.standard_normal(len(t)),
                                 lambda s: bandpass(s, 380, 440) * lowpass(s, 1040)))
    # Удар сначала раздувается, затем уходит в отражения. Без резкого щелчка колотушки.
    return (skin + 0.15 * mallet * np.exp(-t / 0.081)) * envelope(t, 0.041, 0.49, t[-1])


def add_glints(dry, rng):
    for start, pitch, pan in ((6.75, 918, -0.49), (12.36, 738, 0.46)):
        t = time_axis(2.40)
        layers = ((1.0, 0.56, 1.0), (1.56, 0.39, 0.21), (2.18, 0.31, 0.11), (3.09, 0.18, 0.046))
        glass = sum(gain * np.sin(2 * np.pi * pitch * ratio * t + rng.uniform(0, 2 * np.pi))
                    * np.exp(-t / decay) for ratio, decay, gain in layers)
        add_stereo(dry, glass * envelope(t, 0.024, 1.66, t[-1]), start, pan, 0.038)


def convolve_hall(dry, rng):
    t = time_axis(RT60 + 0.25)
    shared = rng.standard_normal(len(t))
    decay = np.exp(-np.log(1000) * t / RT60) * smoothstep(0.028, 0.089, t)
    count = fft_size(len(dry) + len(t) - 1)
    result = (1 - ROOM_MIX) * dry
    for channel in range(2):
        noise = 0.70 * shared + 0.71 * rng.standard_normal(len(t))
        diffusion = filtered(noise, lambda s: bandpass(s, 420, 765) * lowpass(s, 1610 - 165 * channel))
        impulse = diffusion * decay
        impulse /= np.linalg.norm(impulse)
        for delay, gain in ((0.031, 0.13), (0.065, 0.09), (0.114, 0.07), (0.181, 0.045)):
            offset = samples(delay + 0.010 * channel)
            impulse[offset:offset + 7] += gain * np.hanning(7)
        source = 0.86 * dry[:, channel] + 0.14 * dry[:, 1 - channel]
        delayed = np.fft.irfft(np.fft.rfft(source, count) * np.fft.rfft(impulse, count), count)
        result[:, channel] += ROOM_MIX * delayed[: len(dry)]
    return result


def generate(seed):
    rng = np.random.default_rng(seed)
    t = time_axis(DURATION)
    dry = np.zeros((len(t), 2))
    add_drone(dry, rng, t)
    add_wind(dry, rng, t)
    add_choir(dry, rng)
    add_glints(dry, rng)

    opening = smoothstep(0.0, 2.85, t)
    expectation = 0.26 + 0.235 * smoothstep(13.6, 23.9, t)
    leave_space = 1 - smoothstep(24.75, 26.0, t)
    dry *= (opening * expectation * leave_space)[:, None]
    for index, (start, strength, pitch, ring) in enumerate(DRUMS):
        add_stereo(dry, distant_drum(rng, pitch, ring), start, 0.14 * (-1)**index, strength)

    track = convolve_hall(dry, rng)
    track *= envelope(t, 0.015, 27.1, DURATION - SILENCE)[:, None]
    track[-samples(SILENCE):] = 0
    track *= 10**(PEAK_DBFS / 20) / np.max(np.abs(track))
    return np.rint(track * 32767).astype("<i2")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--out", type=Path, default=MATCH_SOUNDS / "match-intro-ambience.wav")
    parser.add_argument("--seed", type=int, default=SEED)
    args = parser.parse_args()
    track = generate(args.seed)
    args.out.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=args.out.parent) as temp:
        staged = Path(temp) / args.out.name
        with wave.open(str(staged), "wb") as file:
            file.setparams((2, 2, RATE, 0, "NONE", "not compressed"))
            file.writeframes(track.tobytes())
        staged.replace(args.out)
    scaled = track.astype(np.float64) / 32768
    print(f"{args.out} — {len(track)/RATE:.2f} с, "
          f"пик {dbfs(np.max(np.abs(scaled))):.2f} dBFS, RMS {dbfs(rms(scaled)):.2f} dBFS")
    print("RMS стерео по окнам 1 с")
    for start in range(0, len(track), RATE):
        end = min(start + RATE, len(track))
        level = rms(scaled[start:end])
        label = f"{dbfs(level):6.2f}" if level else "  −∞  "
        print(f"{start / RATE:4.1f}–{end / RATE:4.1f} с   {label} dBFS")


if __name__ == "__main__":
    main()
