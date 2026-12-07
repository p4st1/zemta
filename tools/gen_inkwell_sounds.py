"""Render Inkwell's positional WAV assets using only the Python standard library."""

import argparse
import math
from pathlib import Path
import random
import struct

RATE = 48_000
TAU = math.tau
DEATH_IMPACT = 0.300


def pole(hz):
    return math.exp(-TAU * hz / RATE)


class Sound:
    def __init__(self, seconds, seed):
        self.samples = [0.0] * round(seconds * RATE)
        self.rng = random.Random(seed)

    def layer(self, start, duration, gain, source):
        offset = round(start * RATE)
        count = round(duration * RATE)
        for i in range(count):
            if offset + i >= len(self.samples):
                break
            t = i / RATE
            # A short raised-cosine release avoids edges on individual layers.
            tail = min(1.0, (count - 1 - i) / min(720, count / 3))
            self.samples[offset + i] += gain * source(t) * (0.5 - 0.5 * math.cos(math.pi * tail))

    def impulse(self, start, gain, modes, stretch=1.0):
        """Modes are (frequency, amplitude, decay in seconds)."""
        duration = min(0.65, 6 * max(decay for _, _, decay in modes))

        def source(t):
            return sum(
                amplitude * math.sin(TAU * frequency * stretch * t)
                * math.exp(-t / decay)
                for frequency, amplitude, decay in modes
            )

        self.layer(start, duration, gain, source)

    def noise(self, start, duration, gain, low, high, shape="hit", sweep=1.0):
        slow = fast = 0.0

        def source(t):
            nonlocal slow, fast
            u = t / duration
            shift = 1 + (sweep - 1) * u
            p_low, p_high = pole(low * shift), pole(high * shift)
            white = self.rng.uniform(-1, 1)
            slow = p_low * slow + (1 - p_low) * white
            fast = p_high * fast + (1 - p_high) * white
            envelope = math.exp(-7 * u) if shape == "hit" else math.sin(math.pi * u) ** 1.5
            return (fast - slow) * envelope

        self.layer(start, duration, gain, source)

    def tone(self, start, duration, gain, pitch, end, color="brass"):
        def source(t):
            u = t / duration
            phase = TAU * (pitch * t + (end - pitch) * t * u / 2)
            if color == "brass":
                wah = math.sin(math.pi * u)
                partials = (1, 0.44 * wah, 0.21 * wah, 0.08)
            elif color == "water":
                partials = (1, 0.17, 0.06)
            else:
                partials = (1, 0.19, 0.31, 0.08)
            return math.sin(math.pi * u) ** 1.4 * sum(
                amplitude * math.sin(phase * harmonic)
                for harmonic, amplitude in enumerate(partials, 1)
            )

        self.layer(start, duration, gain, source)

    def cycle(self, gain, low, high, pulses):
        """Filter repeated noise to equilibrium and modulate it periodically."""
        count = len(self.samples)
        raw = [self.rng.uniform(-1, 1) for _ in self.samples]
        slow = fast = 0.0
        p_low, p_high = pole(low), pole(high)
        for pass_index in range(2):
            for i, white in enumerate(raw):
                slow = p_low * slow + (1 - p_low) * white
                fast = p_high * fast + (1 - p_high) * white
                if pass_index:
                    self.samples[i] += (
                        gain * (fast - slow)
                        * (0.4 + 0.6 * math.sin(math.pi * pulses * i / count) ** 2)
                    )

    def save(self, path, rms_db, peak_db=-1.05, loop=False):
        x = self.samples
        # Two high-pass poles remove rumble. Settle the filter across periodic input.
        p = pole(43)
        first = second = 0.0
        for _ in range(2 if loop else 1):
            filtered = []
            for value in x:
                first = p * first + (1 - p) * value
                high = value - first
                second = p * second + (1 - p) * high
                filtered.append(high - second)
        if loop:
            # Join both sides to a shared value with a short, smooth blend.
            edge = (filtered[0] + filtered[-1]) / 2
            first_delta, last_delta = edge - filtered[0], edge - filtered[-1]
            for i in range(96):
                blend = 0.5 + 0.5 * math.cos(math.pi * i / 96)
                filtered[i] += first_delta * blend
                filtered[-1 - i] += last_delta * blend
        else:
            for i in range(1440):
                filtered[-1 - i] *= 0.5 - 0.5 * math.cos(math.pi * i / 1440)
        # Match the loudest 100 ms of each variant. Keep transient peak headroom.
        width, hop = RATE // 10, RATE // 100
        power = max(
            sum(v * v for v in filtered[i:i + width]) / width
            for i in range(0, len(filtered), hop)
        )
        gain = 10 ** (rms_db / 20) / math.sqrt(power)
        ceiling = 10 ** (peak_db / 20)
        peak = max(map(abs, filtered)) * gain
        if peak > ceiling:
            # Soft limiting preserves more energy than scaling a whole one-shot.
            knee = ceiling * 0.77
            def limit(v):
                if abs(v) <= knee:
                    return v
                return math.copysign(knee + (ceiling - knee) * math.tanh(
                    (abs(v) - knee) / (ceiling - knee)
                ), v)
            data = [round(limit(v * gain) * 32767) for v in filtered]
        else:
            data = [round(v * gain * 32767) for v in filtered]

        def chunk(name, body):
            return name + struct.pack("<I", len(body)) + body + (b"\x00" if len(body) % 2 else b"")

        riff = b"WAVE" + chunk(b"fmt ", struct.pack("<HHIIHH", 1, 1, RATE, RATE * 2, 2, 16))
        if loop:
            # smpl stores the last sample as an inclusive index.
            riff += chunk(b"smpl", struct.pack(
                "<15I", 0, 0, round(1e9 / RATE), 60, 0, 0, 0, 1, 0,
                0, 0, 0, len(data) - 1, 0, 0,
            ))
        riff += chunk(b"data", struct.pack(f"<{len(data)}h", *data))
        path.write_bytes(b"RIFF" + struct.pack("<I", len(riff)) + riff)


RUBBER = ((109, .9, .034), (174, 1, .027), (267, .52, .022), (418, .35, .012))
GLASS = ((908, .32, .09), (1757, .82, .106), (2907, 1, .082), (4103, .46, .053))
SNIP = ((1392, .53, .011), (2759, 1, .008), (5021, .47, .006))


def bubble(s, start, duration, gain, pitch, ratio):
    # A wobbling cavity with a short, noisy opening.
    s.tone(start, duration, gain, pitch, pitch * ratio, "water")
    s.noise(start, duration * .61, .71 * gain, pitch * 1.4, pitch * 5, "hit", ratio)


def suction(s, start, gain, pitch, duration=.085):
    s.noise(start, duration * .50, gain * 1.07, 270, 2930, "hit", .47)
    bubble(s, start, duration, gain * .78, pitch, .55)
    s.tone(start + duration * .33, duration * .67, gain * .32, pitch * .61, pitch * .91, "water")


def droplets(s, start, duration, count, gain, pitch):
    for i in range(count):
        u = (i + s.rng.uniform(0, .66)) / count
        p = pitch * s.rng.uniform(.65, 1.75)
        bubble(s, start + duration * u, s.rng.uniform(.017, .069),
               gain * (1 - u) ** 1.22 * s.rng.uniform(.64, 1.2), p, s.rng.uniform(.63, 1.68))


def wet_hit(s, start, gain, pitch, size=.14):
    s.impulse(start, gain * .66, RUBBER, pitch)
    s.noise(start, size, gain * 2.45, 193, 3700 * pitch, "hit", .56)
    s.noise(start + .009, size * .82, gain * 1.1, 980, 4260 * pitch, "air", .64)
    bubble(s, start + .012, size * .57, gain * .31, 370 * pitch, .57)


def elastic(s, start, duration, gain, pitch, ratio):
    s.tone(start, duration, gain * .83, pitch, pitch * ratio, "metal")
    s.tone(start + .012, duration * .87, gain * .38, pitch * 1.43, pitch * ratio * 1.51, "water")
    s.noise(start, duration, gain * .92, 274, 1800, "air", ratio)


def siphon(s, gain, pitch, span):
    s.noise(0, span, gain * 1.78, 290, 4200, "hit", .61)
    bubble(s, 0, span * .58, gain * .71, pitch, .59)
    bubble(s, span * .22, span * .69, gain * .28, pitch * .63, 1.41)
    droplets(s, span * .37, span * .69, 5, gain * .20, pitch * 1.44)


def render(out):
    out.mkdir(parents=True, exist_ok=True)

    def make(name, duration, db, peak=-1.05, loop=False):
        sound = Sound(duration, sum((i + 1) * ord(c) for i, c in enumerate(name)))
        renders.append((sound, out / (name + ".wav"), db, peak, loop))
        return sound

    renders = []
    for i, (duration, pitch, lift) in enumerate((
        (.242, 1.07, .069), (.290, .91, .095), (.225, 1.19, .053), (.327, .79, .121),
    ), 1):
        s = make(f"crawl_{i}", duration, -34.2)
        wet_hit(s, 0, .47, pitch, .115)
        suction(s, lift, .26, 480 * pitch)
        s.noise(.035, duration - .06, .48, 390, 1680, "air", pitch)

    for i, (duration, pitch, span) in enumerate((
        (.278, 414, .165), (.325, 293, .211), (.252, 514, .142),
    ), 1):
        s = make(f"attack_spit_{i}", duration, -28.0)
        siphon(s, .88, pitch, span)

    for i, (duration, pitch, span) in enumerate((
        (.261, 1.00, .134), (.314, .84, .172), (.225, 1.26, .109),
    ), 1):
        s = make(f"attack_splat_{i}", duration, -28.2, -8.7)
        wet_hit(s, 0, .84, pitch, span)
        droplets(s, .018, span, 8, .38, 560 * pitch)

    s = make("q_lash", .353, -26.4)
    s.noise(0, .101, 1.15, 320, 3740, "hit", .9)
    s.noise(.014, .142, 1.55, 460, 5640, "air", 1.35)
    elastic(s, .007, .184, .49, 141, 2.31)
    suction(s, .131, .34, 533, .102)

    s = make("q_grab", .508, -26.7)
    s.noise(0, .169, 1.02, 250, 2090, "hit", .72)
    for t, pitch in ((.01, 502), (.065, 604), (.131, 419), (.181, 348), (.231, 426)):
        suction(s, t, .45, pitch)
    elastic(s, .15, .31, .40, 214, .51)

    s = make("q_pull_loop", 1, -36.1, loop=True)
    s.cycle(.46, 270, 1490, 3)
    for t, pitch, ratio in ((.08, 243, .61), (.56, 184, 1.47)):
        elastic(s, t, .29, .22, pitch, ratio)
        suction(s, t + .137, .13, 1.72 * pitch)

    for i, (duration, pitch, delay) in enumerate(((.215, .88, .024), (.240, 1.18, .043)), 1):
        s = make(f"q_struck_{i}", duration, -31.1)
        s.impulse(0, .88, RUBBER, pitch)
        wet_hit(s, delay, .46, pitch, .124)
        suction(s, .086, .18, 455 * pitch, .067)

    s = make("q_break", .607, -24.4)
    s.noise(0, .135, 1.87, 510, 4910, "hit", .67)
    elastic(s, 0, .191, .65, 255, .43)
    wet_hit(s, .087, .89, 1.01, .22)
    droplets(s, .105, .365, 13, .31, 480)

    s = make("q_release", .407, -28.8)
    s.noise(0, .18, 1.47, 352, 2780, "hit", .63)
    elastic(s, 0, .218, .56, 128, 2.22)
    for t, pitch in ((.024, 322), (.091, 436), (.159, 571)):
        suction(s, t, .39, pitch, .071)

    s = make("w_throw", .397, -24.0)
    siphon(s, 1.05, 247, .270)
    s.impulse(0, .49, RUBBER, .89)
    bubble(s, .084, .193, .38, 149, 1.52)

    s = make("w_land", 1.02, -19.9)
    wet_hit(s, 0, 1.05, .86, .24)
    droplets(s, .024, .79, 24, .38, 378)
    s.noise(.025, .94, 1.17, 290, 2350, "air", .61)
    s.noise(.13, .71, .54, 885, 3310, "air", .57)

    s = make("w_cloud_loop", 2, -37.5, loop=True)
    s.cycle(.65, 183, 1620, 3)
    s.cycle(.31, 540, 2990, 2)
    for t, pitch, gain in ((.18, 223, .12), (.42, 311, .07), (.94, 172, .13), (1.57, 259, .09)):
        bubble(s, t, .16, gain, pitch, .67)
    for i in range(len(s.samples)):
        t = i / RATE
        s.samples[i] += .027 * math.sin(TAU * 82.5 * t + .81 * math.sin(math.pi * t))

    s = make("w_miss", .254, -33.2)
    s.noise(0, .16, 1.03, 233, 1420, "hit", .54)
    wet_hit(s, .039, .32, .88, .094)

    s = make("e_cut", .602, -26.3)
    s.impulse(0, .57, SNIP)
    s.noise(0, .06, 1.04, 850, 4740)
    for start, gain, pitch in ((.074, .82, .91), (.229, .32, 1.12), (.361, .19, 1.37)):
        wet_hit(s, start, gain, pitch, .126)
    droplets(s, .315, .20, 6, .20, 450)

    s = make("e_heal", .597, -27.6)
    bubble(s, 0, .10, .34, 374, 1.32)
    for t, pitch, gain in ((.026, 311, .42), (.126, 416, .40), (.217, 527, .35), (.314, 664, .29)):
        s.tone(t, .245, gain, pitch, pitch * 1.06, "water")
        bubble(s, t + .022, .103, gain * .48, pitch * 1.32, 1.19)

    s = make("e_regrow", .323, -32.9)
    suction(s, 0, .40, 319, .104)
    elastic(s, .021, .251, .51, 166, 2.30)
    bubble(s, .142, .145, .29, 363, 1.62)

    s = make("r_wrap", .898, -23.2)
    s.noise(0, .195, 1.0, 239, 2650, "hit", .7)
    for t, pitch, gain in ((.016, 418, .54), (.086, 367, .51), (.157, 559, .49),
                           (.239, 472, .44), (.331, 309, .47), (.414, 391, .28)):
        suction(s, t, gain, pitch, .104)
    s.tone(.149, .665, .57, 128, 146, "water")
    s.tone(.28, .53, .19, 195, 219, "water")
    s.impulse(.385, .18, GLASS, .89)
    # Tiny dry strokes from the quill as the inkwell shifts.
    for t, gain in ((.393, .086), (.421, .058), (.439, .045)):
        s.noise(t, .023, gain, 1870, 6160, "hit", .83)

    s = make("r_wrap_loop", 2, -40.0, loop=True)
    s.cycle(.45, 215, 1430, 1)
    s.cycle(.29, 650, 3100, 1)
    bubble(s, .46, .17, .11, 243, 1.39)
    bubble(s, 1.53, .20, .09, 297, .75)
    s.impulse(1.63, .027, GLASS, 1.02)

    for i, (duration, pitch, delay) in enumerate((
        (.189, 1.02, .014), (.229, .82, .023), (.204, 1.19, .031),
    ), 1):
        s = make(f"r_absorb_{i}", duration, -34.6)
        s.impulse(0, .78, RUBBER, pitch)
        s.noise(0, .105, 1.0, 125, 1600, "hit", .59)
        s.tone(.008, .124, .41, 136 * pitch, 91 * pitch, "water")
        bubble(s, delay, .098, .29, 347 * pitch, .71)

    s = make("r_unwrap", .607, -27.1)
    s.noise(0, .147, 1.07, 430, 2160, "hit", .85)
    for t, pitch in ((.016, 419), (.07, 375), (.123, 487), (.186, 574)):
        suction(s, t, .44, pitch, .071)
    wet_hit(s, .261, .80, .91, .174)
    droplets(s, .279, .235, 8, .24, 431)

    s = make("death", 1.461, -20.6)
    s.noise(0, .86, .80, 320, 2640, "air", .58)
    bubble(s, 0, .28, .44, 223, .58)
    droplets(s, .059, .245, 7, .24, 327)
    wet_hit(s, DEATH_IMPACT, 1.14, .78, .23)
    for t, pitch, gain in ((.409, 1.15, .30), (.53, .93, .26), (.642, 1.28, .19)):
        wet_hit(s, t, gain, pitch, .108)
    s.impulse(.351, .40, GLASS)
    s.impulse(.487, .19, GLASS, 1.11)
    s.noise(.445, .29, .28, 1550, 5610, "air", .53)
    droplets(s, .385, .94, 26, .29, 422)
    s.noise(.405, 1.00, .51, 288, 2200, "air", .61)

    for sound, path, db, peak, loop in renders:
        sound.save(path, db, peak, loop)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    default = Path(__file__).resolve().parents[1] / "assets/heroes/inkwell/sounds"
    parser.add_argument("--out", type=Path, default=default)
    render(parser.parse_args().out)
