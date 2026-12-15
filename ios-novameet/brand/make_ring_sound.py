"""Generates NovaMeet's incoming-call ringtone (nova_ring.caf).

A modern, upbeat "social app" groove at 124 BPM: a bright syncopated pluck hook over
F#m -> D -> E, a soft sub bass that pumps with the kick, a snappy clap on 2 and 4 and
light off-beat hats. Two bars = 3.87 s; the file loops seamlessly (note tails that cross
the loop point are wrapped to the start), so CallKit and the in-app player can repeat it
without a gap. Peak about -3 dBFS, mids emphasised so it carries on a phone speaker.
Used for both voice and video calls.

Usage: python3 make_ring_sound.py <out.wav>   then
       ffmpeg -y -i out.wav -c:a pcm_s16le -f caf ../NovaMeet/Resources/nova_ring.caf
"""
import sys
import wave

import numpy as np

SR = 44100
BPM = 124
STEP = 60 / BPM / 4  # one 16th note
STEPS = 32  # two bars
LOOP = STEP * STEPS
N = int(round(SR * LOOP))
rng = np.random.default_rng(7)


def hz(midi: float) -> float:
    return 440.0 * 2 ** ((midi - 69) / 12)


def one_pole(x: np.ndarray, a: float) -> np.ndarray:
    y = np.empty_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc += a * (v - acc)
        y[i] = acc
    return y


def pluck(freq: float, dur: float = 0.42) -> np.ndarray:
    t = np.arange(int(SR * dur)) / SR
    out = np.zeros_like(t)
    for detune in (0.997, 1.0, 1.004):  # slightly detuned layers for a wide, modern sound
        f = freq * detune
        for k in range(1, 10):
            if f * k > 12000:
                break
            # Saw-like spectrum whose brightness closes fast: the "pluck".
            out += (1 / k) * np.sin(2 * np.pi * f * k * t + k) * np.exp(-t * (4 + 3.2 * k))
    attack = np.minimum(1, t / 0.003)
    return out * attack * np.exp(-t * 5.5) / 3


def kick() -> np.ndarray:
    t = np.arange(int(SR * 0.28)) / SR
    f = 52 + 110 * np.exp(-t * 32)
    phase = 2 * np.pi * np.cumsum(f) / SR
    click = np.exp(-t * 400) * 0.4
    return (np.sin(phase) * np.exp(-t * 11) + click) * 0.8


def clap() -> np.ndarray:
    t = np.arange(int(SR * 0.22)) / SR
    noise = rng.uniform(-1, 1, len(t))
    band = noise - one_pole(noise, 0.18)  # high-pass
    band = one_pole(band, 0.55)  # take the harsh top off
    env = np.zeros_like(t)
    for d in (0.0, 0.011, 0.022):  # three quick hits = clap
        env += (t >= d) * np.exp(-np.clip(t - d, 0, None) * 140)
    env += (t >= 0.03) * np.exp(-np.clip(t - 0.03, 0, None) * 22) * 0.7
    return band * env * 0.55


def hat() -> np.ndarray:
    t = np.arange(int(SR * 0.06)) / SR
    noise = rng.uniform(-1, 1, len(t))
    return (noise - one_pole(noise, 0.5)) * np.exp(-t * 90) * 0.22


def sub(freq: float, dur: float) -> np.ndarray:
    t = np.arange(int(SR * dur)) / SR
    body = np.sin(2 * np.pi * freq * t) + 0.35 * np.sin(2 * np.pi * freq * 2 * t)
    return body * np.minimum(1, t / 0.01) * np.minimum(1, (dur - t) / 0.03) * 0.32


def place(buf: np.ndarray, sound: np.ndarray, step: float, gain: float = 1.0) -> None:
    """Adds a sound at a 16th-note step, wrapping tails over the loop point."""
    start = int(round(step * STEP * SR)) % N
    idx = (start + np.arange(len(sound))) % N
    np.add.at(buf, idx, sound * gain)


def build() -> np.ndarray:
    lead = np.zeros(N)
    drums = np.zeros(N)
    bass = np.zeros(N)

    # Hook (16th step, midi note, velocity): syncopated, bar 2 answers bar 1.
    FS5, A5, B5, CS6, D6, E6, FS6 = 78, 81, 83, 85, 86, 88, 90
    hook = [(0, FS5, 0.9), (3, A5, 0.8), (6, CS6, 0.9), (8, E6, 1.0), (10, CS6, 0.7),
            (11, E6, 0.75), (14, FS6, 0.95),
            (16, D6, 0.9), (19, A5, 0.75), (22, FS6, 0.95), (24, E6, 1.0), (26, CS6, 0.7),
            (27, B5, 0.75), (29, CS6, 0.8), (30, E6, 0.9)]
    for step, midi, vel in hook:
        p = pluck(hz(midi))
        place(lead, p, step, vel)
        place(lead, pluck(hz(midi - 12)) * 0.35, step, vel)  # octave below for body

    # Pluck echo on the dotted 8th (3 steps) gives the bouncy, modern feel.
    echo = np.zeros(N)
    for delay, g in ((3, 0.32), (6, 0.14)):
        echo += np.roll(lead, int(round(delay * STEP * SR))) * g
    lead = one_pole(lead + echo, 0.42)

    for s in (0, 8, 16, 24, 26):
        place(drums, kick(), s, 0.9 if s % 8 == 0 else 0.5)
    for s in (4, 12, 20, 28):
        place(drums, clap(), s)
    for s in range(2, STEPS, 4):
        place(drums, hat(), s)
    for s in (7, 15, 23, 31):
        place(drums, hat(), s, 0.5)

    # Bass: F#m for bar 1, D then E for bar 2, on the off-beat 8ths.
    roots = [42] * 8 + [38] * 4 + [40] * 4
    for i, root in enumerate(roots):
        place(bass, sub(hz(root), STEP * 1.6), i * 2 + 1)

    # Sidechain pump: duck lead and bass right after each kick.
    t = (np.arange(N) / SR) % (STEP * 4)
    pump = 1 - 0.45 * np.exp(-t * 14)
    mix = drums + (lead * 0.9 + bass) * pump

    # Soft saturation, then normalise to about -3 dBFS.
    mix = np.tanh(mix * 1.4)
    peak = np.max(np.abs(mix))
    return mix / peak * 10 ** (-3 / 20)


def main() -> None:
    path = sys.argv[1] if len(sys.argv) > 1 else "nova_ring.wav"
    data = (build() * 32767).astype(np.int16)
    with wave.open(path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data.tobytes())


if __name__ == "__main__":
    main()
