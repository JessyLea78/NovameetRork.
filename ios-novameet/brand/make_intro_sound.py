"""Synthesises NovaMeet's original launch sound (3.0 s), fully procedural, no samples.

Timeline (seconds) — mirrors NovaIntroView.Timing:
  0.00  soft space shimmer (tiny pentatonic sparkles + airy pad swell)
  0.95  the N appears        -> crystalline "ting" (E6 glass bell)
  1.48  the crown lands      -> two soft harmonious notes (G#5, B5)
  2.25  NOVAMEET appears     -> bright little notification arpeggio (B5 E6 G#6) + sparkle tail
Key of E major. Output: NovaMeet/Resources/novameet_intro.m4a

Run from ios-novameet/:  python3 brand/make_intro_sound.py   (needs numpy + ffmpeg)
"""
from pathlib import Path
import os
import subprocess
import tempfile
import wave
import numpy as np

SR = 44100
DUR = 3.0
T_N, T_CROWN, T_WORD = 0.95, 1.48, 2.25
rng = np.random.default_rng(2026)
n = int(SR * DUR)
t = np.arange(n) / SR
L = np.zeros(n)
R = np.zeros(n)


def place(sig, t0, pan=0.0, gain=1.0):
    i = int(t0 * SR)
    j = min(n, i + len(sig))
    if j <= i:
        return
    l = np.cos((pan + 1) * np.pi / 4) * gain
    r = np.sin((pan + 1) * np.pi / 4) * gain
    L[i:j] += sig[: j - i] * l
    R[i:j] += sig[: j - i] * r


def bell(f, dur, bright=1.0, attack=0.004):
    tt = np.arange(int(dur * SR)) / SR
    partials = [(1.0, 1.0, 1.0), (2.0, 0.32 * bright, 0.55), (2.76, 0.18 * bright, 0.38),
                (4.07, 0.08 * bright, 0.25), (5.4, 0.04 * bright, 0.18)]
    s = np.zeros_like(tt)
    for ratio, amp, life in partials:
        s += amp * np.sin(2 * np.pi * f * ratio * tt + rng.uniform(0, 1)) * np.exp(-tt / (dur * life * 0.45))
    env = np.minimum(1, tt / attack)
    return s * env


def sparkle(f, dur=0.16):
    tt = np.arange(int(dur * SR)) / SR
    return np.sin(2 * np.pi * f * tt) * np.exp(-tt / (dur * 0.25)) * np.minimum(1, tt / 0.002)


# 1. Space shimmer: airy pad (E5 + B5, slow tremolo) + filtered noise breath + pentatonic sparkles
pad_env = np.clip(t / 0.9, 0, 1) ** 1.5 * np.clip((2.9 - t) / 1.2, 0, 1)
pad = (np.sin(2 * np.pi * 659.25 * t) + 0.7 * np.sin(2 * np.pi * 987.77 * t + 1.3)
       + 0.35 * np.sin(2 * np.pi * 1318.5 * t + 0.4)) * (0.8 + 0.2 * np.sin(2 * np.pi * 5.2 * t))
noise = np.convolve(rng.standard_normal(n), np.hanning(64) / 32, mode="same")
breath = noise * np.clip(t / 0.6, 0, 1) * np.clip((1.6 - t) / 1.0, 0, 1)
L += 0.06 * pad * pad_env + 0.03 * breath
R += 0.06 * np.roll(pad, 90) * pad_env + 0.03 * np.roll(breath, 140)

penta = [2637.0, 2959.9, 3322.4, 3951.1, 4434.9, 5274.0]          # E7 major pentatonic
for k in range(16):
    t0 = 0.04 + k * 0.052 + rng.uniform(-0.012, 0.012)
    place(sparkle(rng.choice(penta)), t0, pan=rng.uniform(-0.8, 0.8), gain=0.10 + 0.10 * (k / 15))

# 2. The N: crystalline ting
place(bell(1318.51, 1.6, bright=1.1), T_N, pan=0.0, gain=0.42)
place(bell(2637.02, 0.6, bright=0.4), T_N + 0.004, pan=0.15, gain=0.08)

# 3. Crown lands: two soft notes, warmer timbre
place(bell(830.61, 1.3, bright=0.45, attack=0.012), T_CROWN, pan=-0.25, gain=0.30)
place(bell(987.77, 1.3, bright=0.45, attack=0.012), T_CROWN + 0.15, pan=0.25, gain=0.30)

# 4. NOVAMEET: luminous notification arpeggio + sparkle tail
for i, f in enumerate([987.77, 1318.51, 1661.22]):
    place(bell(f, 0.9 - i * 0.1, bright=0.8), T_WORD + i * 0.065, pan=-0.3 + i * 0.3, gain=0.36 - i * 0.03)
for k in range(7):
    place(sparkle(penta[(k * 2) % len(penta)], 0.12), T_WORD + 0.22 + k * 0.045, pan=0.6 - k * 0.2, gain=0.07)

# Small stereo room (feedback-free multi-tap), then gentle high cut
def room(x, taps):
    y = x.copy()
    for d, g in taps:
        k = int(d * SR)
        y[k:] += x[:-k] * g
    return y

L = room(L, [(0.031, 0.28), (0.047, 0.22), (0.071, 0.17), (0.109, 0.12), (0.163, 0.08)])
R = room(R, [(0.037, 0.28), (0.053, 0.22), (0.079, 0.17), (0.117, 0.12), (0.171, 0.08)])
lp = np.hanning(9); lp /= lp.sum()
L = np.convolve(L, lp, mode="same"); R = np.convolve(R, lp, mode="same")

fade = np.clip((DUR - t) / 0.35, 0, 1)
L *= fade; R *= fade
peak = max(np.abs(L).max(), np.abs(R).max())
L, R = L / peak * 0.7, R / peak * 0.7                           # ~ -3 dBFS, never harsh

root = Path(__file__).resolve().parent.parent
out = root / "NovaMeet" / "Resources" / "novameet_intro.m4a"
out.parent.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(dir=os.environ.get("TMPDIR")) as d:
    wav = Path(d) / "intro.wav"
    with wave.open(str(wav), "wb") as w:
        w.setnchannels(2); w.setsampwidth(2); w.setframerate(SR)
        w.writeframes((np.stack([L, R], 1) * 32767).astype("<i2").tobytes())
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-i", str(wav), "-c:a", "aac", "-b:a", "128k", str(out)], check=True)
print("written", out)
