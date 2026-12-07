"""Render Arya's positional WAV assets using only the Python standard library."""

import argparse
import math
from pathlib import Path
import random
import struct

RATE = 48_000
TAU = math.tau
DEATH_IMPACT = 0.900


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


BOOT = ((137, .82, .027), (224, .71, .02), (399, .30, .013), (862, .21, .006))
GROUND = ((104, 1, .045), (158, .57, .034), (287, .49, .019), (642, .20, .007))
STEEL = ((1718, .68, .047), (2861, .78, .039), (4387, 1, .030), (6247, .31, .019))
MASK = ((593, 1, .12), (1043, .39, .13), (1867, .46, .10), (3379, .18, .056))


def cloth(sound, start, duration, gain, sweep=1):
    sound.noise(start, duration, gain, 620, 3400, "air", sweep)
    sound.noise(start, duration * .76, .52 * gain, 220, 970, "air", sweep)


def blade_air(sound, duration, pitch, gain):
    """The blade's rotating edge modulates the air once per quarter second."""
    slow = fast = 0.0
    p_low, p_high = pole(670), pole(5350)

    def source(t):
        nonlocal slow, fast
        white = sound.rng.uniform(-1, 1)
        slow = p_low * slow + (1 - p_low) * white
        fast = p_high * fast + (1 - p_high) * white
        u = t / duration
        turn = .22 + .78 * (.5 + .5 * math.cos(TAU * 4 * (t - .023))) ** 2
        whistle = math.sin(TAU * pitch * t * (1 - .25 * u)
                           + 1.8 * math.sin(TAU * 4 * t))
        return (fast - slow + .19 * whistle) * turn * math.exp(-3.3 * u) * min(1, t / .006)

    sound.layer(.009, duration, gain, source)


def dog(sound, start, duration, gain, pitch, end, resonance):
    """A pulsed source through a damped vocal-tract resonator and breath filter."""
    p = pole(5300)
    angle = TAU * resonance / RATE
    radius = pole(190)
    a, b = 2 * radius * math.cos(angle), -radius * radius
    previous = older = flow = 0.0

    def source(t):
        nonlocal previous, older, flow
        u = t / duration
        phase = (pitch + .5 * (end - pitch) * u) * t + .037 * math.sin(TAU * 24 * t)
        pulse = max(0, math.cos(TAU * phase)) ** 5
        white = sound.rng.uniform(-1, 1)
        flow = p * flow + (1 - p) * white
        voiced = (1 - radius) * (pulse + .55 * flow) + a * previous + b * older
        older, previous = previous, voiced
        return math.sin(math.pi * u) ** 1.25 * (
            .9 * voiced + .11 * flow + .10 * math.sin(TAU * phase)
        )

    sound.layer(start, duration, gain, source)


def breath(sound, start, duration, gain, sweep):
    sound.noise(start, duration, .78 * gain, 280, 1290, "air", sweep)
    sound.noise(start, duration * .96, gain, 1140, 5960, "air", sweep)


def render(out):
    out.mkdir(parents=True, exist_ok=True)

    def make(name, duration, db, peak=-1.05, loop=False):
        sound = Sound(duration, sum((i + 1) * ord(c) for i, c in enumerate(name)))
        renders.append((sound, out / (name + ".wav"), db, peak, loop))
        return sound

    renders = []
    for i, (duration, pitch, scrape) in enumerate((
        (.198, 1.08, .066), (.230, .91, .095), (.179, 1.22, .051), (.254, .82, .111),
    ), 1):
        s = make(f"walk_step_{i}", duration, -34.0, -16.0)
        s.impulse(0, .51, BOOT, pitch)
        s.noise(0, .063, 1.1, 220, 2650 * pitch, sweep=.69)
        cloth(s, .014, scrape, .98, pitch)
        s.noise(.031, .047, .37, 760, 1890, "hit", pitch)

    for i, (duration, pitch, strength) in enumerate((
        (.416, 1250, .87), (.428, 1575, .99), (.405, 1020, .73),
    ), 1):
        s = make(f"attack_throw_{i}", duration, -26.6)
        s.noise(0, .052, .97, 560, 4500)
        s.impulse(0, .26, BOOT, 1.73 - i * .12)
        cloth(s, 0, .093, .52)
        blade_air(s, duration - .033, pitch, 1.48)
        s.impulse(.02, .10 * strength, STEEL, 1.08 + i * .05)

    for i, (duration, pitch, offset) in enumerate((
        (.193, .91, .007), (.237, 1.16, .011), (.173, 1.02, .003),
    ), 1):
        s = make(f"attack_hit_{i}", duration, -28.15, -8.7)
        s.noise(0, .039 + i * .004, 1.57, 580, 5650 + 380 * i)
        s.impulse(0, .36, BOOT, 1.52)
        s.impulse(offset, .34, STEEL, pitch)
        s.noise(.018, .075, .43, 320, 1760, "hit", .72)

    s = make("e_needle_throw", .420, -28.6)
    s.impulse(0, .19, STEEL, 1.46)
    s.tone(0, .345, .44, 2190, 1550, "water")
    s.tone(.02, .30, .20, 3020, 2430, "water")
    s.noise(0, .18, .48, 1770, 7520, "air", .82)

    s = make("e_needle_hit", .395, -23.8, -5.0)
    s.noise(0, .086, 1.50, 1240, 8310, sweep=.57)
    s.impulse(0, .68, STEEL, 1.18)
    s.impulse(.021, .24, MASK, 2.67)
    s.tone(.028, .23, .18, 1940, 1610, "water")

    s = make("q_summon", .895, -29.5)
    breath(s, 0, .099, .57, 1.44)
    s.tone(0, .145, .48, 1190, 1340, "water")
    s.tone(.137, .173, .49, 1740, 1620, "water")
    for start, gain in ((.333, .59), (.376, .44)):
        s.impulse(start, gain, BOOT, .81)
        s.noise(start, .079, gain * 1.3, 150, 2550)
    dog(s, .444, .264, .59, 104, 69, 552)
    breath(s, .518, .25, .48, .77)

    s = make("q_wolf_heal_1", .259, -39.6)
    s.noise(0, .026, .18, 380, 2400)
    breath(s, 0, .13, 1.0, .77)
    breath(s, .102, .123, .68, .61)
    dog(s, .014, .12, .21, 94, 72, 783)

    s = make("q_wolf_heal_2", .337, -39.6)
    breath(s, 0, .20, .50, .98)
    dog(s, .01, .247, .54, 374, 284, 958)
    s.tone(.045, .184, .084, 365, 270, "water")

    s = make("q_wolf_heal_3", .292, -39.6)
    for start, pitch in ((0, 501), (.088, 658)):
        s.noise(start, .069, .81, 650, 4350, sweep=.38)
        s.tone(start, .071, .21, pitch, pitch * .43, "water")
    breath(s, .13, .141, .43, .69)

    s = make("q_wolf_death", .702, -24.9)
    breath(s, 0, .13, .77, 1.42)
    dog(s, 0, .228, .95, 587, 259, 1330)
    s.tone(.018, .177, .18, 750, 360, "water")
    cloth(s, .145, .251, .57, .76)
    s.impulse(.350, 1.0, GROUND, .89)
    s.noise(.350, .19, 1.69, 142, 2370, sweep=.65)

    s = make("q_wolf_leave", .606, -33.2)
    s.noise(0, .072, .22, 440, 2900)
    breath(s, 0, .52, .94, .63)
    dog(s, .038, .253, .25, 117, 77, 548)
    cloth(s, .20, .38, .43, .71)

    s = make("r_cast", .712, -25.7)
    s.noise(0, .09, .26, 420, 2110)
    breath(s, 0, .25, 1.56, 1.59)
    s.tone(0, .278, .23, 137, 222, "water")
    s.impulse(.25, .71, MASK)
    s.impulse(.263, .17, STEEL, .91)
    breath(s, .27, .418, .35, .63)

    s = make("r_mark_loop", 2.0, -35.6, -18, True)
    s.cycle(.85, 370, 2270, 2)
    s.cycle(.40, 1380, 5990, 3)
    for time, duration, sweep in ((.15, .55, 1.76), (.81, .39, .48), (1.43, .43, .75)):
        breath(s, time, duration, .54, sweep)
    for i in range(len(s.samples)):
        t = i / RATE
        s.samples[i] += .046 * math.sin(TAU * 76 * t + .53 * math.sin(math.pi * t))
        s.samples[i] += .021 * math.sin(TAU * 115.5 * t + .2)

    s = make("r_steal", 1.205, -13.1)
    s.noise(0, .095, .80, 310, 4210)
    breath(s, 0, .231, 2.50, 1.68)
    s.tone(0, .244, .45, 80, 236, "water")
    s.impulse(.217, .95, MASK, 1.33)
    s.impulse(.218, .69, GROUND, 1.1)
    s.noise(.217, .067, 1.32, 800, 6400, sweep=.63)
    for start, note, end, gain in (
        (.225, 144, 122, .42), (.245, 204, 181, .33), (.277, 261, 237, .23),
    ):
        s.tone(start, .68, gain, note, end, "metal")
    for start, duration, gain in ((.32, .39, .77), (.61, .32, .42), (.85, .32, .24)):
        breath(s, start, duration, gain, .61)

    s = make("r_mark_expire", .405, -32.1)
    s.impulse(0, .23, MASK, 1.20)
    breath(s, 0, .321, .75, .59)
    s.tone(.018, .24, .12, 652, 433, "water")

    s = make("r_restore", .607, -29.4)
    s.noise(0, .066, .24, 420, 2340)
    breath(s, 0, .44, 1.20, .53)
    s.tone(.015, .40, .28, 380, 116, "water")
    s.impulse(.282, .32, MASK, .82)
    cloth(s, .24, .31, .56, .60)

    s = make("death", 1.476, -24.9)
    s.noise(0, .068, .67, 270, 4600, sweep=.71)
    breath(s, .025, .24, 1.17, .68)
    cloth(s, .18, .47, .76, .81)
    cloth(s, .526, .54, .62, .68)
    s.impulse(DEATH_IMPACT, 1.08, GROUND)
    s.noise(DEATH_IMPACT, .18, 1.58, 140, 2760)
    for start, gain, pitch in ((.994, .47, .87), (1.117, .26, 1.24), (1.202, .10, 1.08)):
        s.impulse(start, gain, STEEL, pitch)

    for sound, path, db, peak, loop in renders:
        sound.save(path, db, peak, loop)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    default = Path(__file__).resolve().parents[1] / "assets/heroes/arya/sounds"
    parser.add_argument("--out", type=Path, default=default)
    render(parser.parse_args().out)
