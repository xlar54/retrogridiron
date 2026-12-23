"""Synthesise the crowd loops and the whistle in src/assets/ (run by hand, not by the build):

  crowd_murmur.wav   a stadium crowd talking: many babbling voices and a soft roar
  crowd_roar.wav     the same crowd on its feet: louder, higher, sustained shouts,
                     whistles
  whistle.wav        a referee's pea whistle, a 0.25 s loop at 16000 Hz

Both are 10000 Hz, 8-bit mono, CROWD_SAMPLES long, and loop without a seam (the tail
is crossfaded into the head). The game plays them together on two audio DMA channels and
mixes their volumes by excitement. Running this overwrites both files: replace them with
real recordings (same rate and length limit) if you prefer.
"""
import math
import os
import random
import struct
import wave

RATE = 10000
CROWD_SAMPLES = 24576                   # at most $6000 (chip RAM space per loop)
FADE = 2000
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, '..', 'src', 'assets')


def resonator(freq, q):
    """2-pole band-pass coefficients."""
    w = 2 * math.pi * freq / RATE
    r = math.exp(-w / (2 * q))
    return 2 * r * math.cos(w), -r * r, (1 - r)


def voice(n, rnd, lo, hi, on_min, on_max, off_min, off_max, f1lo, f1hi):
    out = [0.0] * n
    f0 = rnd.uniform(lo, hi)
    amp = rnd.uniform(0.4, 1.0)
    phase = rnd.random()
    vib = rnd.uniform(3, 7)
    vibph = rnd.random() * 6.28
    a1, a2, g = resonator(rnd.uniform(f1lo, f1hi), rnd.uniform(3, 6))
    b1, b2, gb = resonator(rnd.uniform(1100, 2200), rnd.uniform(4, 8))
    y1 = y2 = z1 = z2 = 0.0
    i = int(rnd.uniform(0, off_max) * RATE)
    while i < n:
        seg = int(rnd.uniform(on_min, on_max) * RATE)
        bend = rnd.uniform(-0.25, 0.25)          # syllable pitch contour
        for k in range(seg):
            if i + k >= n:
                break
            t = k / seg
            env = math.sin(math.pi * t) ** 0.6
            f = f0 * (1 + bend * t) * (1 + 0.02 * math.sin(vibph + vib * (i + k) / RATE))
            phase += f / RATE
            if phase >= 1:
                phase -= 1
            src = (2 * phase - 1) + 0.3 * (rnd.random() - 0.5)
            y = g * src + a1 * y1 + a2 * y2
            y2, y1 = y1, y
            z = gb * src + b1 * z1 + b2 * z2
            z2, z1 = z1, z
            out[i + k] += amp * env * (y + 0.5 * z)
        i += seg + int(rnd.uniform(off_min, off_max) * RATE)
        if rnd.random() < 0.3:                    # a new breath: pitch moves
            f0 = min(hi, max(lo, f0 * rnd.uniform(0.85, 1.18)))
    return out


def noise(n, rnd, cutoff, level):
    out = []
    a = math.exp(-2 * math.pi * cutoff / RATE)
    y = 0.0
    for _ in range(n):
        y = a * y + (1 - a) * (rnd.random() * 2 - 1)
        out.append(y * level)
    return out


def whistles(n, rnd, count):
    out = [0.0] * n
    for _ in range(count):
        start = rnd.randrange(n)
        ln = int(rnd.uniform(0.25, 0.7) * RATE)
        f = rnd.uniform(1600, 2800)
        sweep = rnd.uniform(-0.3, 0.4)
        ph = 0.0
        for k in range(ln):
            t = k / ln
            ph += f * (1 + sweep * t) / RATE
            env = math.sin(math.pi * t) ** 0.5
            out[(start + k) % n] += 0.5 * env * math.sin(2 * math.pi * ph)
    return out


def make(seed, voices, lo, hi, on, off, f1, noise_level, whistle_count, bright):
    rnd = random.Random(seed)
    n = CROWD_SAMPLES + FADE
    mix = noise(n, rnd, 900 * bright, noise_level)
    for _ in range(voices):
        v = voice(n, rnd, lo, hi, on[0], on[1], off[0], off[1], f1[0], f1[1])
        for i in range(n):
            mix[i] += v[i]
    if whistle_count:
        w = whistles(n, rnd, whistle_count)
        for i in range(n):
            mix[i] += w[i]
    # distance: a gentle low-pass, and no DC
    a = math.exp(-2 * math.pi * 2600 * bright / RATE)
    y = 0.0
    dc = 0.0
    for i in range(n):
        y = a * y + (1 - a) * mix[i]
        dc = 0.999 * dc + 0.001 * y
        mix[i] = y - dc
    # loop: crossfade the extra tail over the head
    out = mix[:CROWD_SAMPLES]
    for k in range(FADE):
        t = k / FADE
        out[k] = out[k] * t + mix[CROWD_SAMPLES + k] * (1 - t)
    peak = max(abs(s) for s in out) or 1
    return [s / peak * 0.95 for s in out]


WHISTLE_RATE = 16000
WHISTLE_SAMPLES = 4000                  # 0.25 s: a whole number of every cycle below


def whistle():
    """A referee's pea whistle, as a loop: a 2.9 kHz tone that the rolling pea warbles
    (frequency and loudness wobble together about 40 times a second, not quite evenly),
    a little second harmonic and breath noise. The game shapes each blast's loudness and
    pitch frame by frame, so one loop makes short tweets and long blasts."""
    n, r = WHISTLE_SAMPLES, WHISTLE_RATE
    T = n / r
    f0 = 725 / T                                # 2900 Hz: 725 whole cycles in the loop
    rnd = random.Random(7)
    out, ph = [], 0.0
    w = 2 * math.pi * f0 / r                    # breath noise band-passed at the tone
    rr = math.exp(-w / 12)
    c1, c2, cg = 2 * rr * math.cos(w), -rr * rr, (1 - rr)
    y1 = y2 = 0.0
    for i in range(n):
        t = i / r
        # the pea: 10 and 13 cycles a loop (40 / 52 Hz) plus a slow 3 (12 Hz) drift
        m = (0.7 * math.sin(2 * math.pi * 10 * t / T) + 0.3 * math.sin(2 * math.pi * 13 * t / T + 1.1)
             + 0.15 * math.sin(2 * math.pi * 3 * t / T + 0.4))
        f = f0 * (1 + 0.055 * m)
        ph += f / r
        amp = 0.62 + 0.38 * m
        tone = math.sin(2 * math.pi * ph) + 0.18 * math.sin(4 * math.pi * ph + 0.5)
        y = cg * (rnd.random() * 2 - 1) + c1 * y1 + c2 * y2
        y2, y1 = y1, y
        out.append(amp * tone + 2.2 * y * (0.6 + 0.4 * amp))
    # (the tone repeats exactly; the breath noise needs no seam)
    peak = max(abs(s) for s in out)
    return [s / peak * 0.95 for s in out]


def save(name, samples, rate=RATE):
    with wave.open(os.path.join(OUT, name), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(1)
        w.setframerate(rate)
        w.writeframes(bytes(max(0, min(255, int(128 + s * 127))) for s in samples))


def main():
    save('crowd_murmur.wav', make(65, 30, 100, 240, (0.12, 0.35), (0.05, 0.4),
                                  (350, 800), 0.6, 0, 0.8))
    save('crowd_roar.wav', make(1965, 44, 180, 420, (0.4, 1.2), (0.02, 0.12),
                                (500, 1000), 1.2, 9, 1.2))
    print('crowd: wrote crowd_murmur.wav and crowd_roar.wav (%d samples at %d Hz)'
          % (CROWD_SAMPLES, RATE))
    save('whistle.wav', whistle(), WHISTLE_RATE)
    print('crowd: wrote whistle.wav (%d samples at %d Hz)' % (WHISTLE_SAMPLES, WHISTLE_RATE))


if __name__ == '__main__':
    main()
