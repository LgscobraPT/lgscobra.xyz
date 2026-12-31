#!/usr/bin/env python3
"""Composes the sound of the app's opening, assets/opening/opening.wav.

  python3 scripts/codegen/compose_opening.py

Everything is made here from sines, saws and noise; no recording and no sample
is used, so the sound is the app's own. The moments are those of
lib/opening/opening_timeline.dart: change both together.

  0.00  a rattle in the dark, coming closer from the left
  1.20  the strike: lightning, a deep hit and an open chord on D
  1.52  second note, 1.76 third note, on which the chord turns bright
  2.70  air, while the logo opens onto the app

Needs numpy and scipy.
"""

from __future__ import annotations

import wave
from pathlib import Path

import numpy as np
from scipy import signal

RATE = 48000
LENGTH = 4.6
STRIKE = 1.20
SECOND = 1.52
THIRD = 1.76
REVEAL = 2.70
OUT = Path(__file__).resolve().parents[2] / "assets" / "opening" / "opening.wav"

rng = np.random.default_rng(20261231)
N = int(LENGTH * RATE)
t = np.arange(N) / RATE


def note(name: str) -> float:
    steps = {"C": -9, "D": -7, "E": -5, "F": -4, "F#": -3, "G": -2, "A": 0, "B": 2}
    return 440.0 * 2 ** ((steps[name[:-1]] + 12 * (int(name[-1]) - 4)) / 12)


def band(x: np.ndarray, low: float | None, high: float | None, order: int = 2) -> np.ndarray:
    if low and high:
        sos = signal.butter(order, [low, high], "bandpass", fs=RATE, output="sos")
    elif low:
        sos = signal.butter(order, low, "highpass", fs=RATE, output="sos")
    else:
        sos = signal.butter(order, high, "lowpass", fs=RATE, output="sos")
    return signal.sosfilt(sos, x)


def moving_filter(x: np.ndarray, cutoff: np.ndarray, resonance: float = 0.7, kind: str = "low") -> np.ndarray:
    """State variable filter whose cutoff moves with time."""
    g = np.tan(np.pi * np.clip(cutoff, 20, RATE * 0.45) / RATE)
    k = 1 / resonance
    low = band_ = 0.0
    out = np.empty_like(x)
    for i in range(len(x)):
        gi = g[i]
        a1 = 1 / (1 + gi * (gi + k))
        v3 = x[i] - low
        v1 = a1 * band_ + a1 * gi * v3
        v2 = low + gi * v1
        band_ = 2 * v1 - band_
        low = 2 * v2 - low
        out[i] = v2 if kind == "low" else v1
    return out


def pan(x: np.ndarray, where: np.ndarray | float) -> np.ndarray:
    """-1 is left, 1 is right; equal power."""
    angle = (np.clip(where, -1, 1) + 1) * np.pi / 4
    return np.stack([x * np.cos(angle), x * np.sin(angle)])


def after(moment: float) -> np.ndarray:
    return np.maximum(t - moment, 0)


def decay(moment: float, seconds: float, attack: float = 0.002) -> np.ndarray:
    since = after(moment)
    return (t >= moment) * np.exp(-since / seconds) * np.clip(since / attack, 0, 1)


def smooth(x: np.ndarray | float, start: float, end: float) -> np.ndarray:
    u = np.clip((x - start) / (end - start), 0, 1)
    return u * u * (3 - 2 * u)


def room() -> np.ndarray:
    """A large dark hall: noise that dies away, its high part sooner."""
    n = int(2.6 * RATE)
    s = np.arange(n) / RATE
    ear = []
    for _ in range(2):
        noise = rng.standard_normal(n)
        ir = (
            band(noise, 120, 900) * np.exp(-s / 0.48)
            + 0.8 * band(noise, 900, 4000) * np.exp(-s / 0.34)
            + 0.5 * band(noise, 4000, 11000) * np.exp(-s / 0.17)
        )
        ir *= np.clip(s / 0.012, 0, 1)
        ear.append(np.concatenate([np.zeros(int(0.016 * RATE)), ir]))
    ir = np.stack(ear)
    return ir / np.sqrt((ir**2).sum(axis=1, keepdims=True))


HALL = room()


def in_hall(x: np.ndarray) -> np.ndarray:
    return np.stack([signal.fftconvolve(x[c], HALL[c])[:N] for c in range(2)])


# The rattle: dry clicks that come faster and nearer, over a breath of air.
def rattle() -> np.ndarray:
    clicks = np.zeros(N)
    at = 0.06
    while at < STRIKE - 0.07:
        progress = at / STRIKE
        # Two scales of the tail knock together, never quite evenly.
        for offset, weight in ((0, 1.0), (0.0062, 0.55)):
            i = int((at + offset) * RATE)
            if i < N:
                clicks[i] += weight * rng.uniform(0.65, 1.0) * (0.10 + 0.90 * progress**1.7)
        at += 1 / (21 + 37 * progress**1.3) * rng.uniform(0.9, 1.1)
    grain = rng.standard_normal(int(0.012 * RATE)) * np.exp(-np.arange(int(0.012 * RATE)) / RATE / 0.0019)
    body = signal.fftconvolve(clicks, grain)[:N]
    dry = 1.0 * band(body, 3200, 8200) + 0.45 * band(body, 900, 2200)

    breath = band(rng.standard_normal(N), 1500, 6500, 1)
    # It breathes in and out twice, then holds its breath.
    breath *= 0.055 * (0.55 + 0.45 * np.sin(2 * np.pi * (1.6 * t - 0.2))) * smooth(t, 0.0, 0.9)
    x = (dry + breath) * (1 - smooth(t, STRIKE - 0.075, STRIKE - 0.03))
    where = -0.75 * (1 - smooth(t, 0.0, 1.05)) + 0.35 * np.sin(2 * np.pi * 1.35 * t) * (1 - smooth(t, 0.7, 1.1))
    return pan(x, where)


def saws(freq: float, voices: int = 5, spread: float = 0.0045) -> np.ndarray:
    ears = np.zeros((2, N))
    for v in range(voices):
        d = (v / (voices - 1) - 0.5) * 2
        phase = freq * (1 + spread * d) * t + rng.random()
        # Harmonics only up to 9 kHz: nothing folds back.
        x = np.zeros(N)
        for h in range(1, max(2, min(28, int(9000 / freq)))):
            x += np.sin(2 * np.pi * h * phase) / h
        ears += pan(x, d * 0.8) / voices
    return ears


def chord() -> np.ndarray:
    held = (t >= STRIKE) * np.clip(after(STRIKE) / 0.012, 0, 1) * np.exp(-after(STRIKE) / 1.35)
    open_part = sum(saws(note(n)) * g for n, g in (("D2", 1.0), ("A2", 0.7), ("D3", 0.62), ("A3", 0.42), ("E4", 0.32)))
    bright = sum(saws(note(n)) * g for n, g in (("F#3", 0.40), ("F#4", 0.26), ("A4", 0.18)))
    x = open_part * held + bright * held * smooth(t, THIRD - 0.05, THIRD + 0.35) * 1.5
    cutoff = 260 + 3600 * np.exp(-after(STRIKE) / 0.16) + 1500 * smooth(t, SECOND, THIRD + 0.15) * np.exp(-after(THIRD) / 0.7)
    return np.stack([moving_filter(x[c], cutoff, 0.8) for c in range(2)])


def bell(freq: float, moment: float, ring: float, where: float) -> np.ndarray:
    s = after(moment)
    index = 2.6 * np.exp(-s / 0.11) + 0.35 * np.exp(-s / 0.7)
    tone = np.sin(2 * np.pi * freq * s + index * np.sin(2 * np.pi * freq * 3.003 * s))
    air = 0.32 * np.sin(2 * np.pi * freq * 2.001 * s) * np.exp(-s / (ring * 0.45))
    under = 0.40 * np.sin(2 * np.pi * freq * 0.5 * s) * np.exp(-s / (ring * 0.7))
    return pan((tone + air + under) * decay(moment, ring, 0.003), where)


def hit() -> np.ndarray:
    s = after(STRIKE)
    fall = 46 * s + 128 * 0.034 * (1 - np.exp(-s / 0.034))
    drum = np.tanh(2.1 * np.sin(2 * np.pi * fall)) * decay(STRIKE, 0.34, 0.0015)
    deep = np.sin(2 * np.pi * note("D1") * s) * decay(STRIKE, 0.95, 0.02)
    # A second, smaller knock right behind it: the bolt has two halves.
    s2 = after(STRIKE + 0.105)
    fall2 = 62 * s2 + 90 * 0.028 * (1 - np.exp(-s2 / 0.028))
    drum2 = np.tanh(1.7 * np.sin(2 * np.pi * fall2)) * decay(STRIKE + 0.105, 0.16, 0.0015)
    # Small speakers play nothing below 150 Hz: they get this part of the blow.
    fall3 = 118 * s + 240 * 0.022 * (1 - np.exp(-s / 0.022))
    knock = np.tanh(1.6 * np.sin(2 * np.pi * fall3)) * decay(STRIKE, 0.11, 0.0008)
    slap = band(rng.standard_normal(N), 220, 1100) * decay(STRIKE, 0.045, 0.0006)
    thunder = band(np.cumsum(rng.standard_normal(N)) * 0.02, 38, 210) * decay(STRIKE + 0.02, 0.62, 0.05)
    return pan(0.85 * drum + 0.45 * deep + 0.42 * drum2 + 0.62 * knock + 0.8 * slap + 0.55 * thunder / np.abs(thunder).max(), 0.0)


def lightning() -> np.ndarray:
    crack = band(rng.standard_normal(N), 1700, None) * (
        decay(STRIKE, 0.016, 0.0004) + 0.42 * decay(STRIKE + 0.028, 0.03, 0.0006)
    )
    ears = pan(crack * 0.62, 0.0)
    # Sparks that go on crackling for a moment, all around.
    for _ in range(46):
        moment = STRIKE + 0.03 + rng.exponential(0.17)
        i = int(moment * RATE)
        n = int(rng.uniform(0.002, 0.009) * RATE)
        if i + n >= N:
            continue
        x = np.zeros(N)
        x[i : i + n] = rng.standard_normal(n) * np.exp(-np.arange(n) / (n * 0.25))
        ears += pan(x * 0.30 * np.exp(-(moment - STRIKE) / 0.33), rng.uniform(-0.95, 0.95))
    ears = np.stack([band(ears[c], 1300, 12500) for c in range(2)])
    # The hum of the current.
    s = after(STRIKE)
    hum = signal.sawtooth(2 * np.pi * note("D3") * s) * (0.5 + 0.5 * signal.square(2 * np.pi * 31 * s))
    return ears + pan(band(hum, 1200, 5200) * decay(STRIKE, 0.12) * 0.22, 0.0)


def drawn_in(chord_wet: np.ndarray) -> np.ndarray:
    """The hall answers before the strike: its own echo, backwards."""
    n = int(1.05 * RATE)
    i = int((STRIKE + 0.06) * RATE)
    tail = chord_wet[:, i : i + n][:, ::-1] * np.linspace(0, 1, n) ** 2.4
    x = np.zeros((2, N))
    end = int((STRIKE - 0.035) * RATE)
    tail[:, -int(0.012 * RATE) :] *= np.linspace(1, 0, int(0.012 * RATE))
    x[:, end - n : end] = tail
    return x


def swell() -> np.ndarray:
    noise = rng.standard_normal(N)
    cutoff = 160 * (2600 / 160) ** np.clip(t / STRIKE, 0, 1)
    x = moving_filter(noise, cutoff, 1.6, "band") * np.clip(t / STRIKE, 0, 1) ** 2.6
    x *= 1 - smooth(t, STRIKE - 0.05, STRIKE - 0.02)
    f = 36.7 * (1 + 0.5 * np.clip(t / STRIKE, 0, 1) ** 2)
    low = np.sin(2 * np.pi * np.cumsum(f) / RATE) * np.clip(t / STRIKE, 0, 1) ** 2 * (1 - smooth(t, STRIKE - 0.06, STRIKE - 0.02))
    return pan(0.26 * x + 0.13 * np.tanh(1.8 * low), 0.0)


def air() -> np.ndarray:
    ears = []
    for side in (-1, 1):
        noise = rng.standard_normal(N)
        cutoff = 500 * (7000 / 500) ** np.clip((t - REVEAL) / 0.75, 0, 1)
        shape = smooth(t, REVEAL, REVEAL + 0.42) * (1 - smooth(t, REVEAL + 0.42, REVEAL + 1.15))
        ears.append(moving_filter(noise, cutoff, 1.1, "band") * shape * (1 + 0.1 * side))
    return np.stack(ears) * 0.075


def main() -> None:
    pad = chord()
    pad /= np.abs(pad).max()
    bells = (
        0.30 * bell(note("D5"), STRIKE + 0.005, 0.55, 0.0)
        + 0.50 * bell(note("E5"), SECOND, 0.60, -0.28)
        + 0.62 * bell(note("A5"), THIRD, 1.15, 0.24)
    )
    snake = rattle()
    snake /= np.abs(snake).max()
    strike = lightning()
    drum = hit()
    pad_wet = in_hall(pad + 0.5 * drum)
    backwards = drawn_in(pad_wet)
    backwards /= np.abs(backwards).max()

    dry = 0.72 * snake + swell() + 0.26 * backwards + 0.92 * drum + 1.9 * strike + 0.36 * pad + 0.40 * bells + 1.3 * air()
    sent = 0.20 * snake + 0.26 * drum + 0.50 * strike + 0.22 * pad + 0.42 * bells
    mix = dry + 0.85 * in_hall(sent)

    mix = np.stack([band(mix[c], 27, None) for c in range(2)])
    mix = np.tanh(1.15 * mix / np.abs(mix).max() * 1.35)
    mix *= 1 - smooth(t, LENGTH - 1.1, LENGTH - 0.02)
    mix *= np.clip(t / 0.01, 0, 1)
    mix *= 10 ** (-4.0 / 20) / np.abs(mix).max()

    OUT.parent.mkdir(parents=True, exist_ok=True)
    # The rest is noise below what 16 bits can hold; dither hides the steps.
    pcm = mix.T * 32767 + rng.random((N, 2)) - rng.random((N, 2))
    with wave.open(str(OUT), "wb") as f:
        f.setnchannels(2)
        f.setsampwidth(2)
        f.setframerate(RATE)
        f.writeframes(np.clip(np.round(pcm), -32768, 32767).astype("<i2").tobytes())
    print(f"{OUT} {OUT.stat().st_size / 1024:.0f} KB")


if __name__ == "__main__":
    main()
