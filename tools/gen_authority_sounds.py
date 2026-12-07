"""Render Authority's positional WAV assets using only the Python standard library."""

import argparse
import math
from pathlib import Path
import random
import struct

RATE = 48_000
TAU = math.tau
DEATH_IMPACT = 0.850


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


FIST = ((94, 1, .034), (149, .51, .025), (235, .31, .013), (540, .19, .006))
WOOD = ((174, .74, .051), (282, 1, .029), (458, .44, .020), (816, .31, .012), (1730, .30, .005))
IRON = ((331, .72, .085), (523, .35, .074), (943, 1, .052), (1531, .55, .038), (2873, .46, .027))
LINK = ((1074, .44, .027), (1883, .63, .024), (2769, 1, .021), (4017, .52, .015), (5863, .25, .011))
TIN = ((490, .45, .088), (1247, .78, .090), (2073, 1, .062), (3476, .35, .043))
GLASS = ((1657, .62, .041), (2711, .88, .055), (3991, .76, .039), (5731, 1, .030), (7807, .28, .018))


def chain(s, start, end, count, gain, weight=1.0):
    for i in range(count):
        u = i / max(count - 1, 1)
        time = start + (end - start) * u
        if i not in (0, count - 1):
            time += s.rng.uniform(-.005, .005)
        s.impulse(time, gain * s.rng.uniform(.48, 1) * (1 - .5 * u),
                  LINK, weight * s.rng.uniform(.86, 1.13))


def foot(s, start, gain, pitch):
    s.impulse(start, gain * .74, FIST, pitch)
    s.noise(start, .087, gain * 2, 170, 1250, sweep=.62)
    s.noise(start + .027, .11, gain * .7, 650, 3100, "air", .55)


def punch(s, start, span, gain, pitch):
    for offset, strength in ((0, 1), (span, .86)):
        s.impulse(start + offset, strength * gain, FIST, pitch)
        s.noise(start + offset, .09, 1.65 * strength * gain, 100, 2200)
    s.impulse(start + span + .008, gain * .47, IRON, pitch * 1.15)


def wood(s, start, gain, pitch=1):
    s.impulse(start, gain, WOOD, pitch)
    s.noise(start, .075, gain * 1.15, 620, 4200)


def spring(s, start, duration, gain, pitch):
    s.tone(start, duration, gain, pitch, pitch * .58, "metal")
    s.tone(start + .023, duration * .83, gain * .53, pitch * 1.31, pitch * .76, "metal")
    s.noise(start, duration, gain * .91, 350, 2400, "air", .7)


def shame(s, duration, gain):
    s.tone(.025, duration * .42, gain, 226, 179)
    s.tone(duration * .35, duration * .52, gain * .86, 169, 104)
    s.tone(0, duration * .89, gain * .45, 93, 61, "water")


def render(out):
    out.mkdir(parents=True, exist_ok=True)

    def make(name, duration, db, peak=-1.05, loop=False):
        sound = Sound(duration, sum((i + 1) * ord(c) for i, c in enumerate(name)))
        renders.append((sound, out / (name + ".wav"), db, peak, loop))
        return sound

    renders = []
    for i, (duration, pitch, scuff) in enumerate((
        (.258, .91, .043), (.291, 1.09, .069), (.236, 1.18, .035), (.310, .82, .081),
    ), 1):
        s = make(f"walk_step_{i}", duration, -25.5, -11.0)
        foot(s, 0, .65, pitch)
        s.noise(.027, scuff, .70, 800, 3600, "air", pitch)
        chain(s, .028 + i * .007, .111 + i * .009, 2 + i % 2, .108, pitch)

    for i, (duration, low, high, rattle) in enumerate((
        (.421, 125, 2460, .094), (.434, 185, 3370, .124),
    ), 1):
        s = make(f"attack_swing_{i}", duration, -22.8)
        s.noise(0, .33, 1.7, low, high, "air", .47)
        s.noise(.045, .28, 1.1, low * 1.5, high * .7, "air", .68)
        chain(s, rattle, .238, 6 + i, .29, .89 + i * .07)

    for i, (duration, separation, pitch) in enumerate((
        (.303, .029, .93), (.336, .043, 1.10), (.281, .017, .85),
    ), 1):
        s = make(f"attack_hit_{i}", duration, -22.0, -6.5)
        punch(s, 0, separation, .73, pitch)
        chain(s, separation + .012, .13, 4 + i, .16, pitch)

    s = make("q_chairs_appear", .81, -23.2)
    s.noise(0, .13, 1.0, 200, 3200, "air", 1.35)
    wood(s, .062, .60)
    wood(s, .174, .48, 1.30)
    s.tone(.245, .18, .29, 318, 321, "metal")
    s.tone(.418, .31, .25, 427, 434, "metal")

    s = make("q_think_loop", 1.0, -34.5, -16, True)
    s.cycle(.18, 360, 1400, 2)
    for t, pitch in ((.08, 330), (.56, 253)):
        spring(s, t, .2, .065, pitch)
        s.impulse(t + .213, .047, ((1450, 1, .011), (2990, .47, .008)))

    for curse in (False, True):
        s = make("q_chair_no_heal" if curse else "q_chair_damage",
                 .90 if curse else .80, -22.8 if curse else -21.7)
        s.noise(0, .18, 1.15, 360, 4410, "air", .43)
        wood(s, .18, .77, .77 if curse else 1)
        s.impulse(.18, .70, FIST)
        if curse:
            s.tone(.214, .61, .26, 251, 91)
            s.tone(.245, .53, .14, 267, 101)
        else:
            for t, pitch in ((.208, 1.52), (.234, 1.85), (.271, 1.27)):
                wood(s, t, .24, pitch)
            s.impulse(.185, .29, GLASS, .77)
            s.noise(.191, .38, 1.2, 980, 5300, "hit", .72)

    s = make("q_cancel", .245, -25.0)
    wood(s, 0, .57, .81)
    s.noise(.008, .16, .78, 340, 1700, "air", .55)

    s = make("w_bunk_drop", .91, -19.8)
    s.noise(0, .2, 1.15, 190, 3020, "air", .49)
    spring(s, .025, .24, .25, 183)
    s.impulse(.20, .92, IRON, .79)
    s.impulse(.20, .99, FIST, .75)
    s.noise(.20, .22, 1.7, 115, 6100)
    s.impulse(.28, .47, IRON, 1.02)
    s.impulse(.338, .19, IRON, 1.2)
    spring(s, .206, .56, .28, 220)
    s.noise(.236, .54, .38, 480, 2350, "air", .55)

    s = make("w_lock_enemy", .39, -23.6)
    s.noise(0, .085, 1.65, 800, 4400, "air", .67)
    s.impulse(.069, .70, IRON, 1.26)
    chain(s, .094, .156, 4, .22)

    s = make("w_bunk_exit", .49, -24.0)
    spring(s, 0, .28, .38, 250)
    s.noise(0, .15, .95, 360, 2700, "air", 1.35)
    s.impulse(.144, .20, IRON, 1.33)
    chain(s, .095, .163, 3, .17)

    s = make("w_escape", .40, -24.7)
    s.noise(0, .31, 1.3, 345, 3100, "air", 1.65)
    foot(s, .029, .64, .90)
    foot(s, .156, .54, 1.23)
    foot(s, .261, .30, 1.10)

    s = make("e_cast", .71, -23.2)
    s.impulse(0, .54, FIST, 1.39)
    s.impulse(.006, .70, TIN, .59)
    s.impulse(.133, .49, TIN, 1.08)
    s.impulse(.219, .41, TIN, 1.29)
    s.noise(.095, .52, .39, 1700, 6440, "air")

    s = make("e_brew", 2.23, -24.8)
    s.noise(0, .13, .22, 800, 4700)
    s.noise(0, 2.22, .49, 1570, 6350, "air", .79)
    s.noise(0, 2.07, .66, 135, 625, "air", 1.27)
    for i in range(42):
        t = i * .047 + s.rng.uniform(0, .031)
        pitch = s.rng.uniform(170, 595)
        s.tone(t, s.rng.uniform(.022, .082), s.rng.uniform(.021, .098),
               pitch, pitch * s.rng.uniform(1.22, 1.59), "water")
    for t, pitch in ((.45, 430), (1.09, 320), (1.65, 475)):
        s.noise(t, .21, .94, 550, 2650, "air", .46)
        s.tone(t + .04, .125, .134, pitch, pitch * .47, "water")
        s.impulse(t + .198, .082, TIN, pitch / 500 + .36)

    s = make("e_end", .405, -24.1)
    for t, pitch in ((0, 1.03), (.091, 1.28)):
        s.impulse(t, .54, TIN, pitch)
        s.impulse(t, .29, WOOD, .72)
    s.noise(.045, .31, .71, 1550, 5700, "air", .68)

    s = make("r_chain_throw", .50, -19.0)
    s.impulse(0, .84, IRON, 1.08)
    s.noise(0, .30, 1.88, 350, 4900, "air", .66)
    chain(s, .009, .291, 19, .55, 1.02)
    s.impulse(.049, .38, IRON, 1.32)

    s = make("r_chain_wrap", .403, -20.9)
    s.noise(0, .19, 1.3, 520, 3900, "air", .55)
    chain(s, 0, .122, 12, .62, .96)
    s.impulse(.142, .81, IRON, .93)
    spring(s, .135, .166, .16, 344)

    s = make("r_pull_loop", .600, -28.5, -9, True)
    s.cycle(.81, 185, 2070, 2)
    s.cycle(.26, 1170, 4330, 3)
    spring(s, .025, .22, .23, 292)
    spring(s, .316, .19, .14, 387)
    chain(s, .10, .212, 4, .115)
    chain(s, .354, .449, 4, .101, 1.16)

    s = make("r_slam", 1.01, -12.9)
    punch(s, 0, .041, 1.17, .81)
    s.impulse(0, .81, IRON, .83)
    chain(s, .026, .275, 13, .52, .89)
    s.noise(.096, .34, 1.52, 1640, 9400, "hit", 1.16)
    for i in range(23):
        u = i / 22
        t = .112 + .60 * u ** 1.52
        s.impulse(t, .24 * (1 - u) ** 1.2, GLASS, s.rng.uniform(.75, 1.49))
    s.tone(.27, .61, .065, 590, 1100, "metal")

    s = make("r_humiliated", .805, -20.4)
    shame(s, .80, .62)
    s.noise(0, .24, .33, 320, 1610, "air", .71)

    s = make("r_shame_spread", .505, -20.9)
    s.noise(0, .092, 2.7, 850, 7100, "hit", .72)
    chain(s, 0, .101, 6, .50, 1.15)
    s.impulse(.025, .39, IRON, 1.25)
    shame(s, .505, .46)

    s = make("r_chain_break", .503, -20.6)
    s.impulse(0, .82, IRON, 1.43)
    s.noise(0, .09, 2.25, 520, 6870)
    chain(s, .033, .375, 18, .51, .94)
    s.impulse(.143, .25, IRON, .85)

    s = make("death", 1.59, -18.7)
    chain(s, 0, .288, 9, .29)
    s.noise(0, .85, .68, 160, 3100, "air", .49)
    s.impulse(.40, .32, IRON, .74)
    chain(s, .495, .774, 8, .36, .86)
    s.impulse(DEATH_IMPACT, 1.37, FIST, .76)
    s.noise(DEATH_IMPACT, .24, 2.4, 97, 3180)
    s.impulse(.864, .53, IRON, .85)
    chain(s, .88, 1.14, 10, .29)
    for time, gain in ((1.091, .40), (1.28, .22)):
        s.impulse(time, gain, FIST, 1.14)
        s.noise(time, .14, gain * 2.1, 230, 2700, "hit", .57)

    for sound, path, db, peak, loop in renders:
        sound.save(path, db, peak, loop)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    default = Path(__file__).resolve().parents[1] / "assets/heroes/authority/sounds"
    parser.add_argument("--out", type=Path, default=default)
    render(parser.parse_args().out)
