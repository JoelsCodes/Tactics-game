#!/usr/bin/env python3
"""Designs every sound effect in the game and writes godot/assets/audio/sfx/*.ogg and godot/data/sound_map.json.

    python godot/tools/audio/forge_sfx.py                 # everything
    python godot/tools/audio/forge_sfx.py swing hit_fire  # only events whose name starts with one of these

Each sound is built in layers (the first transient, the body, the weight under it, the room), from shaped noise and tones
plus recorded instruments (GeneralUser GS through FluidSynth). Tonal parts are in A minor, the key of the battle theme
"Winners Losers". Frequent sounds get variants (name, name__2, name__3) which CombatAudio rotates through.
Needs numpy, ffmpeg, FluidSynth and the SoundFont (see sfx_dsp.py). Output is deterministic.
"""
from __future__ import annotations

import json
import re
import shutil
import sys
from pathlib import Path

import numpy as np

import sfx_dsp as D
from sfx_dsp import Mix, bp, drum, glide, hp, inst, lp, modal, moving_band, noise, osc, perc, pink, reso, room, sat, shape, unit, wander, wide

GODOT = Path(__file__).resolve().parents[2]
OUT = GODOT / "assets" / "audio" / "sfx"

# how loud each family sits (loudest 100 ms, dB): quiet for what repeats, loud for what matters
LEVEL = {"hover": -33, "ui": -25, "tick": -27, "step": -30, "swing": -22, "impact": -15.5, "impact_big": -13, "cast": -20,
         "cast_big": -16.5, "fly": -23, "hit": -15.5, "hit_big": -12.5, "status": -21, "sig": -19, "sig_big": -15.5,
         "event": -18, "alert": -17}

EVENTS: dict = {}  # name -> (builder, family, variants, max seconds)


def event(name: str, family: str, variants: int = 1, secs: float = 6.0):
    def wrap(fn):
        EVENTS[name] = (fn, family, variants, secs)
        return fn
    return wrap


def add(name: str, family: str, fn, variants: int = 1, secs: float = 6.0):
    EVENTS[name] = (fn, family, variants, secs)


def rnd(a: float, b: float) -> float:
    return float(D.RNG.uniform(a, b))


def hz(midi: float) -> float:
    return 440.0 * 2 ** ((midi - 69) / 12)


A_MINOR = [57, 59, 60, 62, 64, 65, 67, 69, 71, 72, 74, 76, 77, 79, 81, 83, 84]
PENTA = [57, 60, 62, 64, 67, 69, 72, 74, 76, 79, 81, 84]

# ================================================================================================ shared pieces


def whoosh(secs, lo, peak, end, width=1.1, bite=0.55, air=0.25):
    """Something moving fast past the ear: a band of noise whose pitch and loudness rise and fall together."""
    n = D.n_of(secs)
    k = np.linspace(0, 1, n)
    centre = np.where(k < bite, lo * (peak / lo) ** (k / bite), peak * (end / peak) ** ((k - bite) / (1 - bite)))
    body = moving_band(noise(secs), centre, width)
    env = shape(secs, [(0, 0), (bite * 0.6, 0.25), (bite, 1), (min(0.98, bite + 0.18), 0.35), (1, 0)])
    out = unit(body * env)
    if air:
        out = out + unit(hp(noise(secs), 5200) * env ** 2) * air
    return out


def thud(f0=150, f1=48, secs=0.28, tau=0.07, click=0.35):
    """Weight: a sine that drops, with a soft knock at the front."""
    body = osc(glide(secs, f0, f1, 0.35)) * perc(secs, tau)
    knock = lp(noise(0.03), 1400) * perc(0.03, 0.006)
    return sat(unit(body) + D.fit(unit(knock) * click, len(body)), 1.6)


def sub_boom(secs=0.9, f0=90, f1=31, tau=0.3):
    return sat(osc(glide(secs, f0, f1, 0.4)) * perc(secs, tau, 0.006), 2.2)


def crack(secs=0.09, lo=1200, hi=9000, tau=0.014):
    return bp(noise(secs), lo, hi) * perc(secs, tau, 0.0004)


def meat(lo=180, hi=900, secs=0.12, tau=0.03):
    """The body of a hit landing on a body: a short dense mid slap."""
    return sat(unit(bp(noise(secs), lo, hi, 2) * perc(secs, tau, 0.001)), 2.5)


def metal(base, secs=0.5, tau=0.12, bright=1.0):
    ratios = [1, 1.47, 2.09, 2.56, 3.39, 4.08, 5.43, 6.8]
    return modal(secs, [(base * r * rnd(0.985, 1.015), bright ** i / (1 + i * 0.5), tau / (1 + i * 0.28)) for i, r in enumerate(ratios)])


def wood(base=190, secs=0.18, tau=0.035):
    return modal(secs, [(base, 1, tau), (base * 2.31, 0.55, tau * 0.7), (base * 3.9, 0.3, tau * 0.45), (base * 5.7, 0.18, tau * 0.3)])


def grains(secs, count, make, spread=lambda r: r, gain=(0.3, 1.0)):
    """Many tiny sounds scattered over `secs`; spread bends where they fall (r in 0..1)."""
    out = np.zeros(D.n_of(secs + 0.3))
    for _ in range(count):
        g = unit(make()) * rnd(*gain)
        i = int(spread(D.RNG.uniform()) * D.n_of(secs))
        j = min(len(out), i + len(g))
        out[i:j] += g[:j - i]
    return out


def chip(lo=1500, hi=7000, dur=(0.004, 0.02)):
    def make():
        d = rnd(*dur)
        f = rnd(lo, hi)
        return reso(noise(d), f, rnd(2, 8)) * perc(d, d / 4, 0.0003)
    return make


def ping(lo, hi, tau=(0.02, 0.09)):
    def make():
        t = rnd(*tau)
        f = rnd(lo, hi)
        return modal(t * 5, [(f, 1, t), (f * 2.76, 0.4, t * 0.6)])
    return make


def droplet(lo=500, hi=1400):
    def make():
        d = rnd(0.025, 0.07)
        f = rnd(lo, hi)
        return osc(glide(d, f, f * rnd(1.8, 2.8), 1.6)) * shape(d, [(0, 0), (0.15, 1), (1, 0)])
    return make


def bubble(lo=130, hi=420):
    def make():
        d = rnd(0.04, 0.13)
        f = rnd(lo, hi)
        return osc(glide(d, f, f * rnd(1.5, 2.4), 2.0)) * shape(d, [(0, 0), (0.3, 0.8), (0.85, 1), (1, 0)])
    return make


def reverse(x):
    return x[::-1].copy()


def swell(x, secs=None):
    """A reverse swell: the sound's own tail played backwards into a hard stop."""
    r = reverse(D.stereo(x))
    if secs:
        r = r[-D.n_of(secs):]
    r[:len(r) // 6] *= np.linspace(0, 1, len(r) // 6)[:, None]
    return r


def formant(secs, pitch, vowels, jitter=0.01):
    """A rough voice: a buzz through two resonances (for squawks, hiccups and grunts)."""
    f = pitch * (1 + jitter * (wander(secs, 30) - 0.5))
    src = osc(f, kind="saw") + noise(secs) * 0.06
    out = reso(src, vowels[0], 7) + reso(src, vowels[1], 9) * 0.7 + reso(src, 2900, 6) * 0.2
    return out


def notes(program, seq, step=0.09, length=0.5, vel=90, tail=1.2):
    """A quick figure on a recorded instrument: seq of midi numbers, one every `step` seconds."""
    return inst(program, [(m, i * step, length, vel) for i, m in enumerate(seq)], tail)


def chord(program, keys, length=0.8, vel=85, tail=1.4):
    return inst(program, [(k, 0.0, length, vel) for k in keys], tail)


def gliss(program, lo, hi, secs=0.5, vel=70, tail=1.0):
    run = [m for m in range(lo, hi + 1) if m in A_MINOR or m - 12 in A_MINOR or m + 12 in A_MINOR]
    return inst(program, [(m, i * secs / len(run), 0.35, vel) for i, m in enumerate(run)], tail)


def space(x, size="small"):
    decay, wet = {"dry": (0.25, 0.05), "small": (0.45, 0.13), "mid": (0.9, 0.2), "big": (1.8, 0.27), "huge": (2.8, 0.32)}[size]
    return room(x, decay, wet, 0.008 if size in ("dry", "small") else 0.02, 6500 if size != "huge" else 4800)


# ================================================================================================ weapons


@event("swing_sword", "swing", 3, 0.7)
def _():
    m = Mix()
    m.add(wide(whoosh(0.24 * rnd(0.9, 1.1), 500, rnd(2600, 3400), 900, 1.2), 0.5), 0, 0.9)
    m.add(metal(rnd(2300, 2900), 0.28, 0.06, 0.8), 0.1, 0.12, 0.2)
    m.add(hp(noise(0.12), 6000) * shape(0.12, [(0, 0), (0.5, 1), (1, 0)]), 0.08, 0.14)
    return space(m.out(), "dry")


@event("swing_dagger", "swing", 3, 0.5)
def _():
    m = Mix()
    for i, at in enumerate([0, rnd(0.07, 0.09)]):
        m.add(whoosh(0.13, 1200, rnd(4200, 5600), 2000, 0.9, 0.5, 0.4), at, 0.8 - 0.2 * i, -0.3 + 0.6 * i)
    m.add(metal(rnd(3800, 4600), 0.18, 0.035, 0.8), 0.05, 0.14)
    return space(m.out(), "dry")


@event("swing_heavy", "swing", 3, 1.0)
def _():
    m = Mix()
    m.add(wide(whoosh(0.42, 140, rnd(900, 1200), 260, 1.4, 0.65, 0.12), 0.6), 0, 1.0)
    m.add(lp(pink(0.42, 1.0), 300) * shape(0.42, [(0, 0), (0.65, 1), (1, 0)]), 0, 0.5)
    m.add(formant(0.16, glide(0.16, 130, 105), (560, 900)) * shape(0.16, [(0, 0), (0.2, 1), (1, 0)]), 0.02, 0.07)
    return space(m.out(), "small")


@event("projectile_loose", "swing", 3, 0.8)
def _():
    m = Mix()
    twang = modal(0.35, [(rnd(115, 140), 1, 0.07), (262, 0.6, 0.05), (415, 0.4, 0.035), (640, 0.25, 0.02)])
    m.add(twang, 0, 0.75)
    m.add(crack(0.04, 1800, 7000, 0.006), 0, 0.55)
    m.add(wood(rnd(320, 380), 0.1, 0.016), 0.004, 0.4)
    m.add(wide(whoosh(0.3, 5200, 3600, 1300, 0.8, 0.2, 0.2), 0.4), 0.035, 0.55)
    return space(m.out(), "dry")


def blade_hit(sharp=False):
    m = Mix()
    base = rnd(2900, 3600) if sharp else rnd(1500, 2100)
    m.add(crack(0.08, 2500, 11000, 0.012), 0, 0.85)
    m.add(moving_band(noise(0.16), glide(0.16, 7000, 1800), 1.0) * perc(0.16, 0.045, 0.002), 0.004, 0.8)  # the cut itself
    m.add(meat(220, 1500, 0.1, 0.022), 0.006, 0.75)
    m.add(thud(190, 70, 0.18, 0.045, 0.2), 0.008, 0.6 if not sharp else 0.35)
    m.add(wide(metal(base, 0.45, 0.1, 0.75), 0.6), 0.002, 0.28)
    return space(m.out(), "small")


add("impact_blade", "impact", lambda: blade_hit(False), 4, 1.1)
add("impact_sharp", "impact", lambda: blade_hit(True), 4, 0.9)


@event("impact_heavy", "impact_big", 3, 1.4)
def _():
    m = Mix()
    m.add(thud(rnd(135, 160), 38, 0.5, 0.13, 0.6), 0, 1.0)
    m.add(meat(90, 700, 0.18, 0.045), 0, 0.85)
    m.add(crack(0.07, 900, 5000, 0.012), 0, 0.55)
    m.add(sub_boom(0.6, 74, 33, 0.17), 0.004, 0.7)
    m.add(grains(0.3, 26, chip(600, 4000), lambda r: r ** 2.2), 0.02, 0.28, 0.1)  # grit thrown up
    m.add(wood(rnd(140, 170), 0.2, 0.045), 0.003, 0.4)
    return space(m.out(), "small")


@event("impact_arrow", "impact", 3, 0.9)
def _():
    m = Mix()
    m.add(crack(0.05, 2000, 9000, 0.007), 0, 0.8)
    m.add(wood(rnd(260, 330), 0.16, 0.028), 0.002, 0.8)
    m.add(thud(170, 80, 0.14, 0.035, 0.15), 0.003, 0.55)
    shaft = modal(0.35, [(rnd(190, 240), 1, 0.09), (505, 0.35, 0.05)]) * (0.65 + 0.35 * np.sin(2 * np.pi * 34 * D.times(D.n_of(0.35))))
    m.add(shaft, 0.02, 0.28)
    return space(m.out(), "small")


@event("impact_crit", "impact_big", 3, 2.0)
def _():
    m = Mix()
    m.add(crack(0.12, 1500, 12000, 0.02), 0, 1.0)
    m.add(thud(175, 36, 0.55, 0.14, 0.7), 0, 1.0)
    m.add(meat(150, 1600, 0.2, 0.05), 0.003, 0.8)
    m.add(sub_boom(0.8, 95, 29, 0.24), 0.006, 0.75)
    m.add(wide(metal(rnd(1150, 1350), 0.9, 0.28, 0.8), 0.8), 0.004, 0.4)
    m.add(drum(49, 96, 1.2, 48), 0.004, 0.16)
    m.add(inst(47, [(45, 0, 0.3, 105)], 0.9), 0.004, 0.3)
    return space(m.out(), "mid")


@event("block", "impact", 3, 1.1)
def _():
    m = Mix()
    m.add(crack(0.05, 2500, 10000, 0.007), 0, 0.75)
    m.add(wide(metal(rnd(620, 760), 0.7, 0.17, 0.85), 0.5), 0, 0.85)
    m.add(wood(rnd(160, 200), 0.2, 0.04), 0.002, 0.55)
    m.add(thud(140, 70, 0.15, 0.04, 0.2), 0.002, 0.5)
    return space(m.out(), "small")


@event("miss", "swing", 3, 0.6)
def _():
    m = Mix()
    m.add(D.pan_sweep(whoosh(0.3, 700, rnd(2400, 3000), 600, 0.8, 0.45, 0.2), -0.7, 0.7), 0, 0.85, level=True)
    return space(m.out(), "small")


@event("ko", "impact_big", 2, 2.4)
def _():
    m = Mix()
    m.add(formant(0.34, glide(0.34, 150, 82, 0.8), (520, 850)) * shape(0.34, [(0, 0), (0.12, 1), (1, 0)]), 0, 0.14)
    m.add(meat(120, 700, 0.14, 0.035), 0.24, 0.55)
    m.add(thud(120, 40, 0.4, 0.11, 0.4), 0.25, 1.0)
    m.add(grains(0.28, 20, chip(300, 2600), lambda r: r ** 1.6), 0.26, 0.3)
    m.add(metal(900, 0.4, 0.07), 0.31, 0.12, 0.3)
    m.add(inst(43, [(33, 0, 1.1, 74), (40, 0, 1.1, 60)], 0.8), 0.2, 0.34)
    m.add(inst(14, [(45, 0, 0.9, 62)], 1.2), 0.25, 0.2)
    return space(m.out(), "mid")


@event("magic_cast", "cast", 1, 1.8)
def _():
    m = Mix()
    m.add(wide(whoosh(0.7, 300, 3200, 2400, 1.2, 0.82), 0.8), 0, 0.6)
    m.add(gliss(46, 57, 81, 0.5, 62), 0.05, 0.4)
    m.add(grains(0.6, 30, ping(2600, 7000), lambda r: r ** 0.6), 0.05, 0.22)
    return space(m.out(), "mid")


@event("magic_hit", "hit", 3, 1.6)
def _():
    m = Mix()
    m.add(thud(200, 55, 0.3, 0.08, 0.3), 0, 0.8)
    m.add(crack(0.1, 900, 8000, 0.025), 0, 0.7)
    m.add(wide(moving_band(noise(0.5), glide(0.5, 4200, 700), 1.3) * perc(0.5, 0.13), 0.8), 0, 0.65)
    m.add(grains(0.4, 24, ping(1800, 6000), lambda r: r ** 2), 0.02, 0.28)
    return space(m.out(), "mid")


# ================================================================================================ footsteps

def footstep(ground: str):
    m = Mix()
    heel, toe = 0.0, rnd(0.045, 0.065)
    if ground == "stone":
        for at, g in ((heel, 1.0), (toe, 0.55)):
            m.add(crack(0.04, rnd(900, 1300), rnd(4200, 6000), 0.006), at, 0.55 * g)
            m.add(wood(rnd(170, 230), 0.08, 0.012), at, 0.6 * g)
            m.add(lp(noise(0.05), 500) * perc(0.05, 0.012), at, 0.5 * g)
        m.add(grains(0.06, 6, chip(2500, 8000, (0.002, 0.006))), 0.01, 0.1)
    elif ground == "grass":
        for at, g in ((heel, 1.0), (toe, 0.65)):
            m.add(lp(noise(0.08), 380) * perc(0.08, 0.02, 0.006), at, 0.75 * g)
            m.add(bp(noise(0.11), 1800, 7500) * shape(0.11, [(0, 0), (0.25, 1), (1, 0)]) * (0.4 + wander(0.11, 120)), at, 0.4 * g)
    elif ground == "dirt":
        for at, g in ((heel, 1.0), (toe, 0.6)):
            m.add(lp(noise(0.07), 620) * perc(0.07, 0.018, 0.003), at, 0.85 * g)
            m.add(grains(0.07, 12, chip(700, 3200, (0.002, 0.01))), at, 0.22 * g)
    elif ground == "sand":
        m.add(bp(noise(0.2), 900, 5200) * shape(0.2, [(0, 0), (0.2, 1), (0.55, 0.35), (1, 0)]) * (0.5 + wander(0.2, 200)), 0, 0.6)
        m.add(lp(noise(0.1), 320) * perc(0.1, 0.03, 0.01), 0, 0.7)
    elif ground == "snow":
        for at in (heel, toe + 0.02):
            m.add(grains(0.09, 42, chip(800, 4200, (0.002, 0.008))), at, 0.45)
            m.add(lp(noise(0.09), 450) * perc(0.09, 0.025, 0.008), at, 0.7)
    elif ground == "water":
        m.add(bp(noise(0.24), 500, 5200) * perc(0.24, 0.055, 0.004), 0, 0.65)
        m.add(lp(noise(0.1), 500) * perc(0.1, 0.028), 0, 0.7)
        m.add(grains(0.22, 11, droplet(600, 1700), lambda r: r ** 1.4), 0.015, 0.38)
    elif ground == "wood":
        for at, g in ((heel, 1.0), (toe, 0.6)):
            m.add(wood(rnd(105, 135), 0.2, 0.038), at, 0.95 * g)
            m.add(crack(0.025, 1200, 4500, 0.004), at, 0.28 * g)
        if rnd(0, 1) > 0.6:
            m.add(osc(glide(0.09, 420, 520) * (1 + 0.03 * wander(0.09, 90)), kind="saw") * shape(0.09, [(0, 0), (0.4, 1), (1, 0)]), toe, 0.04)
    elif ground == "cinder":
        m.add(lp(noise(0.1), 420) * perc(0.1, 0.026, 0.004), 0, 0.75)
        m.add(grains(0.16, 30, chip(1400, 7000, (0.002, 0.009)), lambda r: r ** 1.5), 0.005, 0.42)
    return space(m.out(), "dry")


add("step", "step", lambda: footstep("stone"), 4, 0.4)
for _g in ["grass", "dirt", "sand", "snow", "water", "wood", "cinder"]:
    add(f"step_{_g}", "step", (lambda g: lambda: footstep(g))(_g), 4, 0.5)


@event("vault", "step", 2, 0.6)
def _():
    m = Mix()
    m.add(whoosh(0.22, 300, 1300, 600, 1.2, 0.5, 0.1), 0, 0.55)
    m.add(bp(noise(0.14), 700, 3000) * shape(0.14, [(0, 0), (0.3, 1), (1, 0)]), 0.0, 0.3)
    m.add(thud(120, 65, 0.14, 0.035, 0.25), 0.2, 0.8)
    m.add(metal(1700, 0.2, 0.03), 0.21, 0.08)
    return space(m.out(), "dry")


# ================================================================================================ the elements

def fire_roar(secs, lo=300, hi=1700):
    body = lp(pink(secs, 0.6), hi) * (0.55 + 0.9 * wander(secs, 17))
    return hp(body, lo * 0.35) + lp(pink(secs, 1.0), lo) * wander(secs, 9) * 0.9


def thunder(secs=1.6):
    return lp(pink(secs, 0.9), 520) * (0.25 + wander(secs, 11) ** 2) * shape(secs, [(0, 0), (0.04, 1), (0.25, 0.55), (0.6, 0.32), (1, 0)])


def zap(secs, f=150, density=60):
    gate = (wander(secs, density) > 0.52).astype(float)
    buzz = osc(f * (1 + 0.9 * (wander(secs, 140) - 0.5)), kind="saw")
    return bp(buzz * gate + noise(secs) * gate * 0.7, 700, 9500)


def element_cast(el: str, big: bool):
    secs = 1.15 if big else 0.7
    m = Mix()
    if el == "fire":
        m.add(wide(fire_roar(secs) * shape(secs, [(0, 0), (0.75, 1), (1, 0.1)]), 0.8), 0, 0.85)
        m.add(whoosh(secs, 220, 2200, 900, 1.5, 0.8), 0, 0.45)
        m.add(grains(secs, int(55 * secs), chip(1800, 7000), lambda r: r ** 0.7), 0, 0.3)
    elif el == "ice":
        m.add(grains(secs, int(60 * secs), ping(2200, 8200, (0.015, 0.07)), lambda r: r ** 0.55), 0, 0.55)
        m.add(wide(moving_band(noise(secs), glide(secs, 1400, 7600), 0.5) * shape(secs, [(0, 0), (0.85, 1), (1, 0)]), 0.9), 0, 0.5)
        m.add(notes(98, [76, 81, 83, 88], 0.12, 0.5, 70), 0.05, 0.28)
    elif el == "spark":
        m.add(wide(zap(secs, 95, 45) * shape(secs, [(0, 0), (0.85, 1), (1, 0)]), 0.8), 0, 0.6)
        m.add(osc(glide(secs, 180, 1250, 1.6), kind="saw") * shape(secs, [(0, 0), (0.9, 1), (1, 0)]), 0, 0.14)
        m.add(grains(secs, int(34 * secs), chip(3000, 10000, (0.001, 0.008)), lambda r: r ** 0.5), 0, 0.35)
    elif el == "wind":
        for pan, base in ((-0.7, 520), (0.7, 760)):
            m.add(moving_band(noise(secs), base * (1 + 2.4 * wander(secs, 4)), 0.8) * shape(secs, [(0, 0), (0.8, 1), (1, 0)]), 0, 0.55, pan)
        m.add(whoosh(secs, 200, 1800, 800, 1.2, 0.75), 0, 0.45)
    elif el == "water":
        m.add(grains(secs, int(34 * secs), droplet(380, 1500), lambda r: r ** 0.6), 0, 0.45)
        m.add(wide(moving_band(noise(secs), 420 * (1 + 3.5 * np.linspace(0, 1, D.n_of(secs)) ** 2), 1.4) * shape(secs, [(0, 0), (0.85, 1), (1, 0)]), 0.8), 0, 0.7)
        m.add(grains(secs, int(14 * secs), bubble(180, 520)), 0, 0.3)
    elif el == "earth":
        m.add(wide(lp(pink(secs, 1.0), 230) * (0.4 + wander(secs, 14)) * shape(secs, [(0, 0), (0.8, 1), (1, 0.1)]), 0.5), 0, 1.0)
        m.add(grains(secs, int(26 * secs), lambda: wood(rnd(110, 340), 0.1, 0.016), lambda r: r ** 0.6), 0, 0.4)
        m.add(grains(secs, int(30 * secs), chip(500, 2600), lambda r: r ** 0.6), 0, 0.22)
    elif el == "holy":
        keys = [57, 64, 69, 72] + ([76] if big else [])
        m.add(chord(52, keys, secs, 78), 0, 0.5)
        m.add(gliss(46, 57, 88 if big else 81, secs * 0.65, 60), 0.02, 0.42)
        m.add(notes(9, [81, 88, 84], 0.16, 0.6, 62), secs * 0.35, 0.22)
        m.add(grains(secs, int(24 * secs), ping(4200, 9000, (0.03, 0.1)), lambda r: r ** 0.7), 0, 0.12)
    elif el == "poison":
        m.add(grains(secs, int(38 * secs), bubble(120, 430), lambda r: r ** 0.65), 0, 0.65)
        m.add(wide(hp(noise(secs), 3600) * (0.2 + wander(secs, 22)) * shape(secs, [(0, 0), (0.7, 1), (1, 0)]), 0.8), 0, 0.25)
        m.add(moving_band(pink(secs, 0.5), 300 + 700 * wander(secs, 8), 0.7) * shape(secs, [(0, 0), (0.75, 1), (1, 0)]), 0, 0.4)
    elif el == "void":
        tail = space(Mix().add(thud(110, 40, 0.5, 0.16), 0, 1).add(chord(99, [45, 51, 57], 0.7, 80), 0, 0.7).out(), "big")
        m.add(swell(tail, secs), 0, 0.8)
        ring = osc(glide(secs, 420, 95, 0.7)) * osc(61.0, secs) * shape(secs, [(0, 0), (0.7, 1), (1, 0.15)])
        m.add(wide(ring, 0.9), 0, 0.4)
        m.add(moving_band(noise(secs), glide(secs, 4600, 240), 0.6) * shape(secs, [(0, 0), (0.85, 1), (1, 0)]), 0, 0.35)
    elif el == "hex":
        for pan in (-0.8, 0.8):
            whisper = moving_band(noise(secs), 900 + 2600 * wander(secs, 9), 0.45) * (0.15 + wander(secs, 13) ** 2) * shape(secs, [(0, 0), (0.6, 1), (1, 0)])
            m.add(whisper, 0, 0.5, pan)
        m.add(chord(44, [57, 58, 63], secs, 72), 0, 0.42)
        m.add(notes(11, [75, 69, 70], 0.17, 0.7, 62), 0.1, 0.28)
    elif el == "tactic":
        m.add(notes(60, [57, 64] if not big else [57, 64, 69], 0.16, 0.42, 96, 0.8), 0, 0.6)
        m.add(inst(8, [(38, i * 0.055, 0.04, 50 + i * 9) for i in range(7)], 0.5, drum=True), 0, 0.28)
        m.add(whoosh(0.4, 250, 1100, 500, 1.3, 0.5, 0.15), 0.1, 0.3)
        if big:
            m.add(inst(47, [(45, 0.45, 0.4, 100)], 1.0), 0, 0.4)
    elif el == "time":
        at = 0.0
        gap = 0.17
        while at < secs:
            m.add(wood(rnd(1500, 1700), 0.04, 0.007), at, 0.5, rnd(-0.5, 0.5))
            at += gap
            gap = max(gap * 0.84, 0.035)
        m.add(wide(osc(glide(secs, 190, 760, 2.2)) * shape(secs, [(0, 0), (0.9, 1), (1, 0)]), 0.7), 0, 0.16)
        m.add(swell(space(chord(8, [69, 76, 83], 0.5, 80), "big"), secs), 0, 0.5)
    elif el == "dread":
        m.add(inst(14, [(45, 0, 1.0, 84)], 1.6), 0, 0.55)
        m.add(chord(44, [33, 40, 46], secs, 78), 0, 0.5)
        for at in (0.0, 0.22, secs * 0.75, secs * 0.75 + 0.22):
            m.add(thud(78, 42, 0.2, 0.05, 0.1), at, 0.7)
        m.add(chord(52, [45, 51], secs, 66), 0.1, 0.26)
    if big:
        m.add(swell(space(drum(49, 90, 1.4, 48), "mid"), secs * 0.8), secs * 0.2, 0.26)
        m.add(lp(pink(secs, 1.0), 110) * shape(secs, [(0, 0), (0.92, 1), (1, 0)]), 0, 0.55)
    return space(m.out(), "big" if big else "mid")


def element_fly(el: str):
    secs = 0.5
    m = Mix()
    base = {"fire": (300, 1500, 700), "ice": (2200, 5200, 2600), "spark": (1800, 6800, 2400), "wind": (420, 1900, 600),
            "water": (350, 1500, 500), "earth": (180, 700, 240), "holy": (900, 3800, 2200), "poison": (260, 1100, 380),
            "void": (900, 320, 130), "hex": (700, 2300, 500)}[el]
    m.add(D.pan_sweep(whoosh(secs, base[0], base[1], base[2], 1.0, 0.6, 0.12), -0.6, 0.6), 0, 0.75)
    if el == "fire":
        m.add(fire_roar(secs) * shape(secs, [(0, 0), (0.6, 1), (1, 0)]), 0, 0.5)
    elif el == "ice":
        m.add(grains(secs, 22, ping(3000, 8000, (0.01, 0.05))), 0, 0.3)
    elif el == "spark":
        m.add(zap(secs, 130, 70) * shape(secs, [(0, 0), (0.6, 1), (1, 0)]), 0, 0.4)
    elif el == "water":
        m.add(grains(secs, 16, droplet(500, 1600)), 0, 0.3)
    elif el == "earth":
        m.add(grains(secs, 10, lambda: wood(rnd(100, 260), 0.1, 0.02)), 0, 0.3)
    elif el == "holy":
        m.add(chord(98, [81, 88], 0.3, 70, 0.6), 0, 0.3)
    elif el == "poison":
        m.add(grains(secs, 14, bubble(180, 500)), 0, 0.35)
    elif el == "void":
        m.add(osc(glide(secs, 260, 70)) * osc(47.0, secs) * shape(secs, [(0, 0), (0.6, 1), (1, 0)]), 0, 0.45)
    elif el == "hex":
        m.add(chord(44, [69, 70], 0.35, 62, 0.4), 0, 0.3)
    return space(m.out(), "small")


def element_hit(el: str, big: bool):
    m = Mix()
    w = 1.0 if big else 0.55
    if el == "fire":
        m.add(thud(150, 40, 0.5, 0.13, 0.5), 0, 0.9)
        m.add(wide(fire_roar(1.3 if big else 0.8, 380, 3400) * perc(1.3 if big else 0.8, 0.34 if big else 0.2, 0.006), 0.8), 0, 1.0)
        m.add(crack(0.14, 700, 6000, 0.035), 0, 0.65)
        m.add(grains(0.9, 70 if big else 36, chip(1600, 7500), lambda r: r ** 1.7), 0.03, 0.34)
    elif el == "ice":
        m.add(crack(0.1, 2000, 12000, 0.018), 0, 0.9)
        m.add(wide(grains(0.55, 90 if big else 48, ping(1800, 9000, (0.015, 0.11)), lambda r: r ** 2.6), 0.9), 0, 0.85)
        m.add(thud(220, 70, 0.25, 0.065, 0.3), 0, 0.6)
        m.add(hp(noise(0.4), 5000) * perc(0.4, 0.09), 0.005, 0.4)
    elif el == "spark":
        m.add(crack(0.16, 800, 13000, 0.022), 0, 1.0)
        m.add(wide(zap(0.42, 110, 95) * perc(0.42, 0.13), 0.9), 0.01, 0.75)
        m.add(thunder(1.7 if big else 0.9), 0.03, 0.8 if big else 0.5)
        m.add(thud(170, 45, 0.35, 0.09, 0.4), 0, 0.65)
    elif el == "wind":
        for i in range(5 if big else 3):
            m.add(whoosh(0.28, 600, rnd(2600, 5000), 900, 0.8, 0.4, 0.3), i * 0.085, 0.8, (-1) ** i * 0.65)
        m.add(wide(moving_band(noise(0.8), 500 + 1700 * wander(0.8, 7), 1.0) * perc(0.8, 0.22, 0.02), 0.8), 0, 0.55)
        m.add(thud(130, 60, 0.2, 0.05, 0.2), 0, 0.45)
    elif el == "water":
        m.add(wide(bp(noise(0.75), 350, 6500) * perc(0.75, 0.14, 0.004), 0.8), 0, 0.95)
        m.add(thud(130, 45, 0.35, 0.09, 0.3), 0, 0.75)
        m.add(grains(0.75, 44 if big else 22, droplet(450, 2200), lambda r: r ** 1.5), 0.06, 0.4)
        m.add(lp(noise(0.5), 480) * perc(0.5, 0.13), 0, 0.6)
    elif el == "earth":
        m.add(thud(115, 32, 0.65, 0.17, 0.7), 0, 1.0)
        m.add(crack(0.11, 400, 3600, 0.025), 0, 0.75)
        m.add(grains(0.8, 60 if big else 30, lambda: wood(rnd(85, 420), 0.12, rnd(0.012, 0.035)), lambda r: r ** 2), 0.02, 0.55)
        m.add(lp(pink(1.1, 1.0), 190) * perc(1.1, 0.3, 0.01), 0.01, 0.8)
        m.add(grains(0.7, 40, chip(500, 3500), lambda r: r ** 1.4), 0.05, 0.24)
    elif el == "holy":
        m.add(chord(14, [69, 76], 0.8, 88, 1.8), 0, 0.5)
        m.add(chord(52, [57, 64, 69, 72, 76], 0.9 if big else 0.5, 88), 0, 0.46)
        m.add(thud(160, 55, 0.35, 0.09, 0.25), 0, 0.55)
        m.add(wide(grains(0.7, 36, ping(3200, 9500, (0.04, 0.16)), lambda r: r ** 1.6), 0.9), 0.01, 0.32)
        m.add(moving_band(noise(0.5), glide(0.5, 6800, 2400), 1.0) * perc(0.5, 0.14), 0, 0.3)
    elif el == "poison":
        m.add(meat(150, 1100, 0.2, 0.055), 0, 0.85)
        m.add(thud(125, 55, 0.25, 0.065, 0.2), 0, 0.65)
        m.add(grains(0.7, 40 if big else 22, bubble(100, 520), lambda r: r ** 1.5), 0.03, 0.62)
        m.add(wide(hp(noise(0.9), 3200) * (0.3 + wander(0.9, 26)) * perc(0.9, 0.24, 0.02), 0.8), 0.02, 0.36)
    elif el == "void":
        m.add(swell(space(thud(180, 70, 0.3, 0.1), "mid"), 0.22), 0, 0.5)
        m.add(sub_boom(1.4 if big else 0.8, 118, 25, 0.42 if big else 0.22), 0.2, 1.0)
        m.add(wide(osc(glide(0.9, 520, 55, 0.4)) * osc(73.0, 0.9) * perc(0.9, 0.26), 0.9), 0.2, 0.55)
        m.add(moving_band(noise(0.8), glide(0.8, 3600, 160), 0.9) * perc(0.8, 0.2), 0.2, 0.55)
        m.add(chord(44, [45, 46, 52], 0.6, 80), 0.2, 0.32)
    elif el == "hex":
        m.add(thud(135, 58, 0.25, 0.065, 0.2), 0, 0.6)
        m.add(chord(11, [69, 70, 75], 0.5, 84), 0, 0.46)
        m.add(wide(moving_band(noise(0.7), glide(0.7, 3400, 600), 0.5) * perc(0.7, 0.18, 0.01), 0.9), 0, 0.6)
        m.add(chord(44, [45, 51], 0.5, 70), 0.02, 0.3)
    elif el == "tactic":
        m.add(drum(41, 108, 0.9, 48), 0, 0.6)
        m.add(chord(61, [57, 64, 69], 0.22, 96, 0.8), 0, 0.5)
        m.add(whoosh(0.3, 500, 2200, 900, 1.2, 0.3, 0.2), 0, 0.3)
    elif el == "time":
        m.add(chord(14, [76], 0.5, 92, 1.4), 0, 0.5)
        m.add(osc(glide(0.7, 900, 110, 0.5)) * perc(0.7, 0.2), 0, 0.4)
        for i, g in enumerate([0.07, 0.09, 0.13, 0.19, 0.28]):
            m.add(wood(1550 - i * 120, 0.04, 0.007), sum([0.07, 0.09, 0.13, 0.19, 0.28][:i]), 0.55)
        m.add(thud(120, 45, 0.3, 0.08, 0.2), 0, 0.5)
    elif el == "dread":
        m.add(inst(14, [(33, 0, 1.2, 100), (45, 0, 1.2, 80)], 2.0), 0, 0.65)
        m.add(thud(105, 34, 0.6, 0.18, 0.4), 0, 0.85)
        m.add(chord(52, [45, 48, 51], 0.9, 80), 0.03, 0.34)
        m.add(moving_band(noise(0.9), glide(0.9, 1500, 120), 0.8) * perc(0.9, 0.3, 0.02), 0, 0.4)
    if big:
        m.add(sub_boom(1.1, 82, 28, 0.34), 0.012, 0.6 * w)
        m.add(drum(36, 118, 1.2, 48), 0.004, 0.4)
        m.add(drum(49, 84, 1.8, 48), 0.01, 0.15)
        m.add(grains(0.9, 30, chip(400, 3000), lambda r: r ** 1.8), 0.08, 0.14)
    return space(m.out(), "big" if big else "mid")


FLY_ELEMENTS = ["fire", "ice", "spark", "wind", "water", "earth", "holy", "poison", "void", "hex"]
ELEMENTS = FLY_ELEMENTS + ["tactic", "time", "dread"]
for _el in ELEMENTS:
    add(f"cast_{_el}", "cast", (lambda e: lambda: element_cast(e, False))(_el), 1, 2.2)
    add(f"cast_{_el}_big", "cast_big", (lambda e: lambda: element_cast(e, True))(_el), 1, 3.0)
    add(f"hit_{_el}", "hit", (lambda e: lambda: element_hit(e, False))(_el), 2, 2.2)
    add(f"hit_{_el}_big", "hit_big", (lambda e: lambda: element_hit(e, True))(_el), 2, 3.4)
for _el in FLY_ELEMENTS:
    add(f"fly_{_el}", "fly", (lambda e: lambda: element_fly(e))(_el), 1, 1.0)


# ================================================================================================ healing, statuses, changes

def sparkle_up(seq, program=8, step=0.07, shimmer=0.2):
    m = Mix()
    m.add(notes(program, seq, step, 0.45, 80), 0, 0.6)
    m.add(grains(step * len(seq) + 0.25, 22, ping(3800, 9000, (0.02, 0.09))), 0, shimmer)
    return m


@event("heal", "status", 2, 2.2)
def _():
    m = sparkle_up([69, 72, 76, 81], 46, 0.075, 0.18)
    m.add(chord(52, [57, 64, 72], 0.6, 62), 0, 0.34)
    m.add(notes(8, [81, 84, 88], 0.1, 0.5, 60), 0.18, 0.26)
    return space(m.out(), "mid")


@event("heal_big", "event", 1, 3.2)
def _():
    m = sparkle_up([57, 64, 69, 72, 76, 81, 84, 88], 46, 0.065, 0.2)
    m.add(chord(52, [57, 64, 69, 72, 76], 1.2, 76), 0.05, 0.46)
    m.add(chord(48, [45, 57, 64], 1.2, 66), 0.05, 0.3)
    m.add(chord(14, [81], 0.8, 70, 1.8), 0.48, 0.28)
    return space(m.out(), "big")


@event("revive", "event", 1, 3.4)
def _():
    m = Mix()
    for at in (0.0, 0.2, 0.62, 0.82):
        m.add(thud(80, 44, 0.2, 0.05, 0.1), at, 0.6)
    m.add(swell(space(chord(52, [57, 64, 69, 76], 0.8, 80), "big"), 1.0), 0.1, 0.5)
    m.add(gliss(46, 57, 88, 0.6, 66), 0.75, 0.42)
    m.add(chord(14, [76, 81], 0.9, 76, 1.8), 1.2, 0.34)
    return space(m.out(), "big")


def status_sound(kind: str):
    m = Mix()
    if kind == "burn":
        m.add(fire_roar(0.6, 500, 3600) * perc(0.6, 0.18, 0.02), 0, 0.75)
        m.add(grains(0.55, 34, chip(2000, 8000)), 0, 0.42)
    elif kind == "poison":
        m.add(grains(0.55, 24, bubble(140, 480), lambda r: r ** 1.2), 0, 0.75)
        m.add(notes(11, [64, 63, 58], 0.09, 0.35, 66), 0, 0.3)
        m.add(hp(noise(0.5), 4200) * perc(0.5, 0.14, 0.03), 0, 0.16)
    elif kind == "root":
        m.add(osc(glide(0.35, 95, 175) * (1 + 0.14 * wander(0.35, 46)), kind="saw") * shape(0.35, [(0, 0), (0.7, 1), (1, 0)]), 0, 0.2)
        m.add(grains(0.35, 22, lambda: wood(rnd(150, 520), 0.07, 0.012)), 0, 0.5)
        m.add(thud(120, 55, 0.2, 0.05), 0.3, 0.7)
    elif kind == "stun":
        m.add(thud(220, 90, 0.16, 0.04, 0.4), 0, 0.8)
        bird = osc(1750 + 230 * np.sin(2 * np.pi * 11 * D.times(D.n_of(0.75)))) * perc(0.75, 0.3, 0.05)
        m.add(wide(bird, 0.8), 0.06, 0.2)
        m.add(notes(9, [88, 84, 88, 83], 0.12, 0.3, 66), 0.07, 0.34)
    elif kind == "sleep":
        m.add(notes(10, [81, 76, 72, 69], 0.2, 0.6, 62, 1.0), 0, 0.65)
        m.add(bp(noise(0.9), 300, 1400) * shape(0.9, [(0, 0), (0.3, 1), (0.55, 0.15), (0.8, 0.7), (1, 0)]), 0.1, 0.1)
    elif kind == "silence":
        m.add(swell(space(chord(52, [64, 69], 0.4, 86), "mid"), 0.55), 0, 0.6)
        m.add(thud(150, 60, 0.12, 0.028, 0.2), 0.56, 0.75)
        m.add(lp(noise(0.12), 900) * perc(0.12, 0.03), 0.56, 0.3)
    elif kind in ("mild_blind", "blind"):
        m.add(moving_band(noise(0.55), glide(0.55, 7600, 500), 0.8) * perc(0.55, 0.19, 0.01), 0, 0.75)
        m.add(notes(11, [83, 76, 70] if kind == "blind" else [81, 75], 0.08, 0.35, 70), 0, 0.34)
        if kind == "blind":
            m.add(thud(110, 48, 0.25, 0.07), 0.05, 0.55)
    elif kind == "exposed":
        m.add(crack(0.07, 1500, 9000, 0.012), 0, 0.7)
        m.add(grains(0.35, 22, ping(900, 3800, (0.01, 0.06)), lambda r: r ** 2), 0.01, 0.55)
        m.add(osc(glide(0.45, 640, 260)) * perc(0.45, 0.14), 0.02, 0.24)
    elif kind == "marked":
        m.add(notes(115, [76, 76], 0.11, 0.08, 96, 0.4), 0, 0.55)
        m.add(notes(9, [88], 0.1, 0.4, 76), 0.22, 0.45)
    elif kind == "atk_down":
        m.add(notes(57, [57, 56, 52], 0.13, 0.22, 76, 0.6), 0, 0.5)
        m.add(osc(glide(0.5, 420, 130)) * perc(0.5, 0.17, 0.01), 0, 0.3)
        m.add(metal(520, 0.25, 0.05, 0.6), 0, 0.2)
    elif kind == "slowed":
        gaps = [0.07, 0.11, 0.17, 0.26]
        for i in range(5):
            m.add(wood(1500 - i * 160, 0.05, 0.009), sum(gaps[:i]), 0.7)
        m.add(osc(glide(0.75, 520, 140, 0.7)) * perc(0.75, 0.3, 0.02), 0, 0.28)
    elif kind == "haste":
        gaps = [0.15, 0.11, 0.08, 0.055, 0.04, 0.03]
        for i in range(7):
            m.add(wood(1100 + i * 140, 0.04, 0.007), sum(gaps[:i]), 0.6)
        m.add(whoosh(0.5, 500, 4200, 2600, 1.0, 0.75, 0.3), 0, 0.45)
        m.add(notes(8, [76, 81, 88], 0.06, 0.3, 70), 0.32, 0.3)
    elif kind == "ward":
        m.add(wide(metal(430, 0.9, 0.34, 0.65), 0.8), 0.06, 0.38)
        m.add(chord(98, [69, 76, 81], 0.5, 76), 0.03, 0.38)
        m.add(moving_band(noise(0.5), glide(0.5, 500, 3200), 0.7) * shape(0.5, [(0, 0), (0.35, 1), (1, 0)]), 0, 0.35)
    elif kind == "regen":
        m.add(notes(108, [69, 76, 81, 76, 84], 0.1, 0.35, 72), 0, 0.55)
        m.add(chord(89, [57, 64], 0.7, 60), 0, 0.32)
    elif kind == "confuse":
        wob = osc(520 + 260 * np.sin(2 * np.pi * 5.2 * D.times(D.n_of(0.85))) + 180 * (wander(0.85, 9) - 0.5)) * perc(0.85, 0.36, 0.03)
        m.add(wide(wob, 0.9), 0, 0.28)
        m.add(notes(12, [76, 70, 79, 65, 73], 0.09, 0.25, 70), 0, 0.5)
    elif kind == "berserk":
        m.add(formant(0.55, glide(0.55, 105, 150, 0.6), (650, 1050), 0.06) * shape(0.55, [(0, 0), (0.25, 1), (0.75, 0.8), (1, 0)]), 0, 0.32)
        for at in (0, 0.16, 0.3, 0.42):
            m.add(drum(41, 112, 0.5, 48), at, 0.42)
        m.add(chord(57, [45, 46], 0.35, 92, 0.5), 0.05, 0.3)
    elif kind == "doom":
        m.add(inst(14, [(33, 0, 1.2, 96)], 1.8), 0, 0.65)
        for at in (0.0, 0.24):
            m.add(thud(75, 40, 0.22, 0.055, 0.1), at, 0.75)
        m.add(chord(44, [45, 51], 0.8, 66), 0.05, 0.28)
    elif kind == "curse":
        m.add(chord(52, [51, 57, 58], 0.65, 74), 0, 0.46)
        m.add(moving_band(noise(0.7), 700 + 2200 * wander(0.7, 12), 0.4) * perc(0.7, 0.24, 0.06), 0, 0.4)
        m.add(chord(11, [63, 69], 0.5, 60), 0.05, 0.26)
    elif kind == "guard":
        m.add(metal(380, 0.5, 0.11, 0.7), 0, 0.5)
        m.add(wood(130, 0.22, 0.05), 0, 0.7)
        m.add(bp(noise(0.12), 600, 3000) * shape(0.12, [(0, 0), (0.4, 1), (1, 0)]), 0, 0.2)
        m.add(thud(110, 62, 0.16, 0.04), 0.02, 0.55)
    elif kind == "cleanse":
        m = sparkle_up([69, 76, 81, 84, 88, 93], 9, 0.055, 0.3)
        m.add(moving_band(noise(0.55), glide(0.55, 1100, 8200), 0.8) * shape(0.55, [(0, 0), (0.55, 1), (1, 0)]), 0, 0.34)
    elif kind == "resist":
        m.add(metal(950, 0.3, 0.06, 0.7), 0, 0.42)
        m.add(wood(280, 0.1, 0.018), 0, 0.5)
        m.add(whoosh(0.2, 1800, 3600, 900, 0.9, 0.3, 0.2), 0.02, 0.35)
    elif kind == "delay":
        m.add(notes(115, [64, 60, 55], 0.14, 0.1, 92, 0.4), 0, 0.6)
        m.add(osc(glide(0.5, 330, 110)) * perc(0.5, 0.18, 0.01), 0.1, 0.25)
    elif kind == "rush":
        m.add(whoosh(0.34, 400, 3400, 2200, 1.1, 0.7, 0.3), 0, 0.65)
        m.add(notes(115, [64, 71, 76], 0.07, 0.08, 90, 0.4), 0, 0.45)
    elif kind == "buff_up":
        m.add(notes(60, [57, 64, 69], 0.075, 0.2, 80, 0.6), 0, 0.48)
        m.add(moving_band(noise(0.45), glide(0.45, 600, 4600), 0.7) * shape(0.45, [(0, 0), (0.7, 1), (1, 0)]), 0, 0.34)
        m.add(notes(9, [81, 88], 0.08, 0.35, 62), 0.16, 0.24)
    elif kind == "buff_down":
        m.add(notes(42, [57, 53, 50, 45], 0.085, 0.24, 78, 0.6), 0, 0.55)
        m.add(moving_band(noise(0.45), glide(0.45, 3600, 400), 0.7) * perc(0.45, 0.17, 0.02), 0, 0.34)
    elif kind == "sp_drain":
        m.add(swell(space(notes(98, [84, 76, 69], 0.06, 0.3, 82), "mid"), 0.5), 0, 0.55)
        m.add(moving_band(noise(0.55), glide(0.55, 5200, 600), 0.35) * shape(0.55, [(0, 0), (0.75, 1), (1, 0)]), 0, 0.42)
    elif kind == "sp_give":
        m = sparkle_up([76, 81, 88], 98, 0.085, 0.24)
        m.add(osc(glide(0.45, 380, 900, 0.7)) * shape(0.45, [(0, 0), (0.55, 1), (1, 0)]), 0, 0.14)
    elif kind == "drain_life":
        m.add(swell(space(chord(52, [57, 60, 64], 0.4, 82), "mid"), 0.65), 0, 0.5)
        m.add(moving_band(noise(0.65), glide(0.65, 300, 2200), 0.6) * shape(0.65, [(0, 0), (0.8, 1), (1, 0)]), 0, 0.5)
        m.add(thud(88, 52, 0.18, 0.045), 0.42, 0.55)
        m.add(thud(88, 52, 0.18, 0.045), 0.62, 0.65)
    elif kind == "pull":
        m.add(grains(0.3, 22, ping(1400, 3600, (0.006, 0.02))), 0, 0.4)
        m.add(whoosh(0.38, 2600, 900, 350, 1.0, 0.35, 0.15), 0, 0.7)
        m.add(thud(150, 70, 0.18, 0.045), 0.33, 0.65)
    elif kind == "push":
        m.add(meat(160, 900, 0.12, 0.03), 0, 0.75)
        m.add(thud(170, 65, 0.22, 0.055, 0.4), 0, 0.8)
        m.add(bp(noise(0.4), 500, 3400) * shape(0.4, [(0, 0), (0.12, 1), (1, 0)]) * (0.4 + wander(0.4, 60)), 0.05, 0.42)  # the scrape back
    elif kind == "swap":
        m.add(D.pan_sweep(whoosh(0.32, 500, 3200, 900), -0.9, 0.9), 0, 0.65)
        m.add(D.pan_sweep(whoosh(0.32, 700, 4200, 1200), 0.9, -0.9), 0.06, 0.65)
        m.add(notes(98, [69, 81], 0.17, 0.3, 72), 0.05, 0.34)
    elif kind == "recoil":
        m.add(meat(200, 1200, 0.1, 0.024), 0, 0.7)
        m.add(formant(0.14, glide(0.14, 165, 120), (600, 1000)) * perc(0.14, 0.05, 0.008), 0.01, 0.2)
        m.add(thud(160, 80, 0.14, 0.035), 0, 0.5)
    elif kind == "tick_poison":
        m.add(grains(0.28, 10, bubble(150, 430)), 0, 0.75)
        m.add(notes(11, [58], 0.1, 0.3, 60), 0, 0.3)
    elif kind == "tick_burn":
        m.add(fire_roar(0.35, 600, 3400) * perc(0.35, 0.1, 0.01), 0, 0.7)
        m.add(grains(0.3, 18, chip(2200, 8200)), 0, 0.45)
    elif kind == "tick_regen":
        m.add(notes(108, [76, 84], 0.09, 0.3, 66), 0, 0.65)
    elif kind == "wake":
        m.add(notes(9, [76, 84, 88], 0.05, 0.25, 84), 0, 0.55)
        m.add(whoosh(0.2, 600, 2600, 1500, 1.0, 0.6, 0.2), 0, 0.3)
    return space(m.out(), "dry" if kind.startswith("tick") else "mid")


STATUSES = ["burn", "poison", "root", "stun", "sleep", "silence", "mild_blind", "blind", "exposed", "marked", "atk_down", "slowed",
            "haste", "ward", "regen", "confuse", "berserk", "doom", "curse"]
CHANGES = ["guard", "cleanse", "resist", "delay", "rush", "buff_up", "buff_down", "sp_drain", "sp_give", "drain_life", "pull",
           "push", "swap", "recoil", "wake"]
for _k in STATUSES + CHANGES:
    add(f"st_{_k}", "status", (lambda k: lambda: status_sound(k))(_k), 1, 2.4)
for _k in ["tick_poison", "tick_burn", "tick_regen"]:
    add(_k, "tick", (lambda k: lambda: status_sound(k))(_k), 1, 0.9)


# ================================================================================================ items

def potion(sparkle_notes, program):
    m = Mix()
    m.add(wood(900, 0.06, 0.01), 0, 0.35)  # the cork
    m.add(crack(0.03, 900, 3800, 0.006), 0, 0.25)
    m.add(grains(0.34, 9, bubble(260, 620), lambda r: r), 0.08, 0.5)  # the swallow
    m.add(notes(program, sparkle_notes, 0.08, 0.45, 76), 0.4, 0.52)
    m.add(grains(0.5, 18, ping(3800, 8800, (0.02, 0.08))), 0.4, 0.18)
    return space(m.out(), "mid")


add("item_heal", "status", lambda: potion([69, 76, 81, 84], 46), 1, 2.4)
add("item_sp", "status", lambda: potion([76, 83, 88], 98), 1, 2.4)
add("item_cure", "status", lambda: potion([72, 76, 84, 88], 9), 1, 2.4)


@event("item_revive", "event", 1, 3.4)
def _():
    m = Mix()
    m.add(whoosh(0.5, 300, 3600, 1800, 1.3, 0.7, 0.2), 0, 0.5)
    for i in range(5):
        m.add(whoosh(0.12, 500, 1500, 600, 0.9, 0.5, 0.1), 0.05 + i * 0.09, 0.35, (-1) ** i * 0.5)  # wing beats
    m.add(gliss(46, 57, 88, 0.55, 70), 0.25, 0.45)
    m.add(chord(52, [57, 64, 72, 76], 0.9, 82), 0.5, 0.45)
    m.add(chord(14, [81], 0.8, 76, 1.8), 0.75, 0.3)
    return space(m.out(), "big")


@event("item_elixir", "event", 1, 3.0)
def _():
    m = Mix()
    m.add(potion([57, 64, 69, 72, 76, 81], 46), 0, 0.9)
    m.add(chord(52, [64, 69, 76], 0.8, 70), 0.45, 0.34)
    return space(m.out(), "mid")


@event("item_bomb", "swing", 1, 1.2)
def _():
    m = Mix()
    m.add(wood(600, 0.05, 0.008), 0, 0.3)
    m.add(hp(noise(0.5), 3000) * (0.3 + wander(0.5, 70)) * shape(0.5, [(0, 0), (0.2, 0.6), (1, 1)]), 0, 0.3)  # the fuse
    m.add(whoosh(0.45, 300, 1500, 700, 1.1, 0.5, 0.2), 0.12, 0.65)
    return space(m.out(), "dry")


# ================================================================================================ the real-time battle


@event("clash_start", "alert", 1, 2.0)
def _():
    m = Mix()
    for p, b in ((-0.5, 1450), (0.5, 1720)):
        m.add(metal(b, 1.0, 0.34, 0.85), 0, 0.5, p)
    m.add(crack(0.06, 2000, 11000, 0.01), 0, 0.8)
    m.add(moving_band(noise(0.45), glide(0.45, 8200, 3200), 0.3) * perc(0.45, 0.15, 0.005), 0.01, 0.3)  # the edges grinding
    m.add(thud(120, 55, 0.3, 0.08), 0, 0.5)
    m.add(inst(47, [(45, 0.0, 0.2, 92)], 0.8), 0, 0.28)
    return space(m.out(), "mid")


@event("clash_dodge", "swing", 2, 0.8)
def _():
    m = Mix()
    m.add(D.pan_sweep(whoosh(0.26, 600, 3800, 900, 0.9, 0.45, 0.35), 0.7, -0.7), 0, 0.85)
    m.add(bp(noise(0.14), 700, 2800) * shape(0.14, [(0, 0), (0.3, 1), (1, 0)]), 0.07, 0.25)  # cloth and boot
    return space(m.out(), "small")


@event("clash_counter", "alert", 1, 1.4)
def _():
    m = Mix()
    m.add(metal(2100, 0.55, 0.17, 0.85), 0, 0.5)
    m.add(whoosh(0.26, 800, 4600, 1600, 0.9, 0.7, 0.3), 0, 0.6)
    m.add(notes(60, [64, 69], 0.09, 0.2, 100, 0.6), 0.06, 0.34)
    return space(m.out(), "small")


@event("charge_start", "cast", 1, 2.6)
def _():
    m = Mix()
    m.add(wide(osc(glide(1.3, 62, 150, 1.4), kind="saw") * shape(1.3, [(0, 0), (0.85, 1), (1, 0)]), 0.7), 0, 0.12)
    m.add(wide(moving_band(noise(1.3), glide(1.3, 220, 2400, 1.8), 0.7) * shape(1.3, [(0, 0), (0.9, 1), (1, 0)]), 0.9), 0, 0.55)
    m.add(chord(44, [45, 52, 57], 1.1, 70), 0, 0.42)
    m.add(grains(1.2, 40, ping(2000, 6000), lambda r: r ** 0.5), 0, 0.18)
    return space(m.out(), "big")


@event("charge_release", "alert", 1, 2.2)
def _():
    m = Mix()
    m.add(swell(space(drum(49, 100, 1.0, 48), "mid"), 0.28), 0, 0.5)
    m.add(thud(190, 42, 0.5, 0.13, 0.6), 0.27, 0.9)
    m.add(wide(whoosh(0.55, 3800, 1800, 220, 1.4, 0.12, 0.2), 0.8), 0.27, 0.8)
    m.add(sub_boom(0.8, 90, 30, 0.25), 0.28, 0.6)
    return space(m.out(), "mid")


@event("warning", "alert", 1, 1.8)
def _():
    m = Mix()
    for at in (0.0, 0.26):
        m.add(chord(61, [52, 53], 0.18, 100, 0.4), at, 0.55)
        m.add(inst(47, [(40, 0, 0.15, 100)], 0.5), at, 0.4)
    m.add(chord(44, [76, 77], 0.55, 70, 0.6), 0, 0.2)
    return space(m.out(), "mid")


@event("fire_ignite", "fly", 3, 0.9)
def _():
    m = Mix()
    m.add(fire_roar(0.55, 380, 3000) * perc(0.55, 0.15, 0.025), 0, 0.85)
    m.add(whoosh(0.3, 300, 1600, 700, 1.2, 0.3, 0.15), 0, 0.5)
    m.add(grains(0.45, 20, chip(2000, 8000), lambda r: r ** 1.4), 0.02, 0.3)
    return space(m.out(), "small")


@event("fire_burn_step", "status", 2, 0.9)
def _():
    m = Mix()
    m.add(hp(noise(0.5), 2600) * perc(0.5, 0.13, 0.008), 0, 0.5)  # the sizzle
    m.add(fire_roar(0.45, 500, 2800) * perc(0.45, 0.14, 0.01), 0, 0.6)
    m.add(grains(0.4, 22, chip(2200, 8000)), 0, 0.35)
    return space(m.out(), "small")


@event("clock_tick", "tick", 2, 0.4)
def _():
    m = Mix()
    m.add(wood(rnd(1180, 1240), 0.07, 0.012), 0, 0.7)
    m.add(thud(130, 75, 0.1, 0.025, 0.1), 0, 0.45)
    return space(m.out(), "dry")


@event("turn_face", "tick", 1, 0.4)
def _():
    m = Mix()
    m.add(bp(noise(0.09), 600, 2400) * shape(0.09, [(0, 0), (0.35, 1), (1, 0)]), 0, 0.4)
    m.add(wood(620, 0.06, 0.01), 0.04, 0.4)
    return space(m.out(), "dry")


# ================================================================================================ interface and events


def ui_wood(f, g=0.7):
    return Mix().add(wood(f, 0.07, 0.011), 0, g).add(crack(0.012, 2500, 8000, 0.002), 0, g * 0.25)


# Menu sounds (owner, Dec 2026: "the same vibe as Final Fantasy cursor sounds"): an original set in that spirit, not a copy. Short
# clean synth blips: a soft-cornered pulse (square, low-passed) with a sine an octave up for the glassy top, a quick drop in pitch at
# the start and a fast fall, so a held arrow key ticks crisply. Confirm is a small rising chirp, cancel the same falling, error a low
# double buzz. Notes stay in A minor like the rest.
def blip(f, secs=0.05, tau=0.018, drop=1.06, bright=5200, top=0.35):
    n = D.n_of(secs)
    fr = glide(secs, f * drop, f, 0.35)
    body = lp(osc(fr, kind="square"), bright, 2)
    ring = osc(fr * 2, kind="sine") * top
    env = perc(secs, tau, 0.0006)
    return (body + ring)[:n] * env


def chirp(keys, step=0.045, secs=0.07, tau=0.026, bright=5600):
    m = Mix()
    for i, k in enumerate(keys):
        m.add(blip(hz(k), secs, tau, 1.04, bright), i * step, 1.0 if i == len(keys) - 1 else 0.8)
    return m


@event("ui_hover", "hover", 2, 0.25)
def _():
    return space(Mix().add(blip(hz(rnd(94.85, 95.15)), 0.045, 0.014)).out(), "dry")  # B6, a hair apart per take


@event("menu_tick", "hover", 1, 0.25)
def _():
    return space(Mix().add(blip(hz(95), 0.045, 0.014)).out(), "dry")


@event("ui_click", "ui", 1, 0.5)
def _():
    m = Mix().add(blip(hz(93), 0.06, 0.02, 1.05), 0, 1.0)  # A6, a touch fuller than the cursor
    m.add(blip(hz(105), 0.04, 0.01, 1.0, 7000, 0.6), 0.0, 0.18)
    return space(m.out(), "dry")


@event("ui_confirm", "ui", 1, 1.0)
def _():
    m = chirp([88, 93, 100])  # E6 A6 E7: up and bright
    m.add(osc(hz(100) * 2, 0.35, "sine") * perc(0.35, 0.09, 0.003), 0.09, 0.16)  # a little shine after
    return space(m.out(), "small")


@event("menu_confirm", "ui", 1, 0.8)
def _():
    return space(chirp([88, 93]).out(), "small")


@event("ui_back", "ui", 1, 0.7)
def _():
    return space(chirp([91, 84], 0.04, 0.06, 0.022, 4200).out(), "dry")  # G6 down to C6: soft and falling


@event("ui_error", "ui", 1, 0.6)
def _():
    m = Mix()
    for at in (0.0, 0.085):
        m.add(blip(hz(45), 0.07, 0.035, 1.0, 2400, 0.0) + 0.6 * blip(hz(45.6), 0.07, 0.035, 1.0, 2400, 0.0), at, 0.9)
    return space(m.out(), "dry")


@event("menu_confirm", "ui", 1, 0.7)
def _():
    m = ui_wood(980, 0.7)
    m.add(metal(2400, 0.25, 0.05, 0.6), 0.004, 0.14)
    m.add(inst(108, [(81, 0.0, 0.1, 80)], 0.3), 0.004, 0.45)
    return space(m.out(), "small")


@event("turn_player", "event", 1, 2.2)
def _():
    m = Mix()
    m.add(notes(46, [57, 64, 69, 76], 0.055, 0.6, 76), 0, 0.55)
    m.add(notes(60, [64, 69], 0.14, 0.4, 62), 0.05, 0.34)
    return space(m.out(), "mid")


@event("turn_enemy", "event", 1, 2.2)
def _():
    m = Mix()
    m.add(inst(47, [(40, 0, 0.3, 84), (40, 0.18, 0.4, 62)], 0.8), 0, 0.55)
    m.add(chord(57, [45, 46], 0.4, 70, 0.6), 0, 0.34)
    return space(m.out(), "mid")


@event("battle_start", "alert", 1, 3.2)
def _():
    m = Mix()
    m.add(swell(space(drum(49, 96, 1.4, 48), "big"), 0.8), 0, 0.4)
    for at, v in ((0.8, 118), (1.08, 90), (1.22, 104)):
        m.add(drum(41, v, 1.2, 48), at, 0.6)
    m.add(wide(metal(520, 1.2, 0.4, 0.8), 0.7), 0.8, 0.3)  # a blade drawn and set
    m.add(moving_band(noise(0.5), glide(0.5, 1600, 7200), 0.3) * shape(0.5, [(0, 0), (0.75, 1), (1, 0)]), 0.35, 0.24)
    m.add(chord(57, [33, 45, 52], 1.0, 104, 1.2), 0.8, 0.5)
    m.add(sub_boom(0.9, 80, 33, 0.3), 0.8, 0.5)
    return space(m.out(), "big")


@event("callout", "ui", 1, 1.2)
def _():
    m = Mix()
    m.add(whoosh(0.25, 700, 3600, 1800, 1.1, 0.65, 0.3), 0, 0.55)
    m.add(inst(47, [(45, 0.15, 0.2, 80)], 0.6), 0, 0.34)
    m.add(metal(1500, 0.35, 0.09, 0.6), 0.15, 0.18)
    return space(m.out(), "small")


@event("momentum_tick", "tick", 1, 0.8)
def _():
    m = Mix().add(notes(98, [81], 0.1, 0.25, 74, 0.4), 0, 0.7).add(wood(900, 0.05, 0.008), 0, 0.25)
    return space(m.out(), "small")


@event("surge_ready", "event", 1, 2.4)
def _():
    m = sparkle_up([69, 76, 81, 88], 98, 0.08, 0.2)
    m.add(chord(61, [57, 64], 0.5, 66), 0.2, 0.34)
    return space(m.out(), "mid")


@event("surge", "alert", 1, 2.6)
def _():
    m = Mix()
    m.add(swell(space(chord(61, [45, 52, 57], 0.5, 104), "big"), 0.6), 0, 0.55)
    m.add(thud(160, 40, 0.5, 0.14, 0.4), 0.6, 0.9)
    m.add(chord(61, [57, 64, 69, 72], 0.7, 108, 1.0), 0.6, 0.55)
    m.add(wide(whoosh(0.5, 4200, 2000, 300, 1.3, 0.15), 0.8), 0.6, 0.5)
    return space(m.out(), "big")


@event("summon", "event", 1, 3.0)
def _():
    m = Mix()
    m.add(swell(space(chord(52, [57, 60, 64], 0.7, 82), "huge"), 1.1), 0, 0.55)
    m.add(thud(130, 45, 0.45, 0.12, 0.3), 1.1, 0.75)
    m.add(chord(14, [57, 69], 0.9, 76, 1.8), 1.1, 0.34)
    return space(m.out(), "big")


@event("sword_get", "event", 1, 3.2)
def _():
    m = Mix()
    m.add(moving_band(noise(0.5), glide(0.5, 2200, 8600), 0.28) * shape(0.5, [(0, 0), (0.8, 1), (1, 0)]), 0, 0.45)
    m.add(wide(metal(1650, 1.6, 0.6, 0.8), 0.8), 0.42, 0.4)
    m.add(notes(60, [57, 64, 69, 76], 0.13, 0.5, 84), 0.45, 0.55)
    m.add(chord(48, [45, 57, 64, 69], 1.1, 70), 0.84, 0.32)
    return space(m.out(), "big")


@event("treasure", "event", 1, 2.6)
def _():
    m = Mix()
    m.add(wood(150, 0.3, 0.06), 0, 0.55)
    m.add(osc(glide(0.3, 190, 330) * (1 + 0.1 * wander(0.3, 40)), kind="saw") * shape(0.3, [(0, 0), (0.6, 1), (1, 0)]), 0.06, 0.08)
    m.add(notes(8, [69, 76, 81, 88], 0.09, 0.5, 82), 0.3, 0.55)
    m.add(grains(0.5, 20, ping(2600, 7400)), 0.3, 0.2)
    return space(m.out(), "mid")


@event("xp_tick", "tick", 1, 0.3)
def _():
    return space(Mix().add(inst(108, [(93, 0, 0.05, 62)], 0.15), 0, 0.7).out(), "dry")


# ================================================================================================ enemy voices
# Owner, Dec 2026 (polish idea 6): enemies call out when they strike, when they are hurt and when they fall (EnemyVoice picks the voice by the
# enemy's kind). No recorded voices: a wordless effort, grunt or cry built from a breathy glottal buzz through three vowel formants, with
# jitter and breath so it reads as a throat rather than a synth; beasts snarl, constructs grind and clank, spirits sigh in two detuned voices.
# The words, when there are words, are shown as a speech bubble (EnemyVoice.LINES).

VOWELS = {"a": (760, 1250, 2550), "ah": (700, 1100, 2450), "u": (380, 820, 2350), "e": (520, 1700, 2500), "o": (520, 900, 2400),
          "uh": (600, 1150, 2450), "i": (330, 2100, 2800)}


def throat(secs, f0, f1, vowel, breath=0.35, rough=0.0, curve=1.0, vowel_to=None):
    """One vocal sound: a glottal buzz gliding f0 -> f1 through a vowel's three formants (moving to `vowel_to`), plus breath."""
    n = D.n_of(secs)
    pitch = glide(secs, f0, f1, curve) * (1 + 0.018 * (wander(secs, 24) - 0.5))  # jitter: a held note is never perfectly steady
    src = lp(osc(pitch, kind="saw"), 3600, 2) * (1 + 0.12 * (wander(secs, 40) - 0.5))  # shimmer
    if rough > 0:
        src = sat(src * (1 + rough * 2), 1 + rough * 3) * (1 + rough * 0.6 * np.sin(2 * np.pi * np.cumsum(pitch * 0.5) / D.SR))  # a rasp
    a = VOWELS[vowel]
    b = VOWELS[vowel_to] if vowel_to else a
    out = np.zeros(n)
    k = np.linspace(0, 1, n)
    for i, (fa, fb) in enumerate(zip(a, b)):
        f = fa + (fb - fa) * k
        band = moving_band(src, f, 0.22 + 0.08 * i)
        out += band * (1.0, 0.65, 0.3)[i]
    air = bp(noise(secs), 900, 5200)
    return unit(out) + unit(air) * breath * 0.45  # the voice leads; the breath only colours it


def effort(f, vowel, secs=0.2, rough=0.0, breath=0.3):
    """A strike's grunt ("hah!"): breath in front, a quick bright push that drops."""
    m = Mix()
    m.add(bp(noise(0.06), 1200, 4500) * shape(0.06, [(0, 0), (0.5, 1), (1, 0.3)]), 0, 0.12)
    m.add(throat(secs, f * 1.25, f * 0.92, vowel, breath, rough, 0.6) * shape(secs, [(0, 0), (0.08, 1), (0.45, 0.85), (1, 0)]), 0.035, 1.0)
    return m


def hurt(f, vowel, secs=0.26, rough=0.0):
    """Taking a blow ("ugh"): a choked start, a short pained fall."""
    m = Mix()
    m.add(throat(secs, f * 1.1, f * 0.78, vowel, 0.5, rough, 1.4, "u") * shape(secs, [(0, 0), (0.05, 1), (0.3, 0.7), (1, 0)]), 0, 1.0)
    return m


def fall(f, vowel, secs=0.7, rough=0.0):
    """Falling ("aaahh..."): a cry that sags and runs out of breath."""
    m = Mix()
    m.add(throat(secs, f * 1.3, f * 0.62, vowel, 0.45, rough, 0.8, "uh") * shape(secs, [(0, 0), (0.06, 1), (0.5, 0.75), (1, 0)]), 0, 1.0)
    m.add(bp(noise(0.35), 500, 2600) * shape(0.35, [(0, 0), (0.3, 1), (1, 0)]), secs * 0.75, 0.22)  # the last breath out
    return m


# kind -> (base pitch Hz, vowel for the strike, vowel for the hurt, roughness)
HUMAN = {"soldier": (118, "ah", "uh", 0.05), "thug": (98, "a", "uh", 0.35), "caster": (165, "e", "o", 0.0)}

for kind, (f0, va, vh, rough) in HUMAN.items():
    add(f"voice_{kind}_attack", "status", lambda f0=f0, va=va, rough=rough: space(effort(f0 * rnd(0.94, 1.08), va, rnd(0.17, 0.24), rough).out(), "small"), 3, 0.7)
    add(f"voice_{kind}_hurt", "status", lambda f0=f0, vh=vh, rough=rough: space(hurt(f0 * rnd(0.95, 1.08), vh, rnd(0.22, 0.3), rough).out(), "small"), 3, 0.8)
    add(f"voice_{kind}_ko", "sig", lambda f0=f0, va=va, rough=rough: space(fall(f0 * rnd(0.97, 1.05), va, rnd(0.65, 0.8), rough).out(), "mid"), 2, 1.6)


def growl(secs, f, snap=False):
    """A beast: a low rattling throat (fast amplitude flutter), a snarl's noise on top."""
    n = D.n_of(secs)
    flutter = 0.55 + 0.45 * np.sin(2 * np.pi * np.cumsum(np.full(n, rnd(24, 34))) / D.SR)
    body = throat(secs, f * (1.4 if snap else 1.0), f * 0.85, "o", 0.2, 0.6, 1.0, "u") * flutter
    snarl = bp(noise(secs), 700, 3000) * flutter * 0.5
    return body + snarl


add("voice_beast_attack", "status", lambda: space(Mix().add(growl(0.26, rnd(85, 105), True) * shape(0.26, [(0, 0), (0.1, 1), (0.6, 0.8), (1, 0)])).out(),
    "small"), 3, 0.7)
add("voice_beast_hurt", "status", lambda: space(Mix().add(throat(0.22, rnd(300, 360), 190, "i", 0.4, 0.3, 1.5, "u") * shape(0.22, [(0, 0), (0.06, 1), (1, 0)]), 0, 1.0)
    .add(growl(0.2, 90) * shape(0.2, [(0, 0), (0.2, 1), (1, 0)]), 0.08, 0.5).out(), "small"), 3, 0.7)  # a yelp, then a growl
add("voice_beast_ko", "sig", lambda: space(Mix().add(throat(0.75, rnd(260, 300), 120, "i", 0.4, 0.25, 0.7, "u") * shape(0.75, [(0, 0), (0.05, 1), (0.6, 0.6), (1, 0)]), 0, 1.0)
    .out(), "mid"), 2, 1.6)  # a long whine that dies away


def grind(secs, f):
    """A construct: plates grinding on each other, a low hum under it."""
    hum = osc(glide(secs, f, f * 0.9), kind="saw") * 0.3
    scrape = moving_band(noise(secs), glide(secs, 900, 2200), 0.3)
    return lp(hum, 900) + scrape * 0.8


add("voice_construct_attack", "status", lambda: space(Mix().add(grind(0.3, rnd(55, 70)) * shape(0.3, [(0, 0), (0.15, 1), (1, 0)]), 0, 0.8)
    .add(metal(rnd(380, 460), 0.3, 0.08, 0.7), 0.18, 0.5).out(), "small"), 3, 0.8)
add("voice_construct_hurt", "status", lambda: space(Mix().add(metal(rnd(600, 800), 0.4, 0.1, 1.0), 0, 0.8).add(crack(0.05, 1500, 7000, 0.01), 0, 0.4).out(), "small"), 3, 0.8)
add("voice_construct_ko", "sig", lambda: space(Mix().add(grind(0.9, 60) * shape(0.9, [(0, 1), (1, 0)]), 0, 0.7).add(metal(300, 0.9, 0.3, 0.6), 0.1, 0.6)
    .add(thud(120, 40, 0.4, 0.1, 0.6), 0.55, 0.9).out(), "mid"), 2, 1.8)


def wraith(secs, f0, f1, vowel):
    """A spirit: two voices a little apart, breathy, gliding, swimming in the room."""
    a = throat(secs, f0, f1, vowel, 0.9, 0.0, 1.0, "u")
    b = throat(secs, f0 * 1.013, f1 * 0.99, vowel, 0.9, 0.0, 1.0, "o")
    return a + b * 0.8


add("voice_spectral_attack", "status", lambda: space(Mix().add(wraith(0.4, rnd(150, 175), 120, "ah") * shape(0.4, [(0, 0), (0.3, 1), (1, 0)]), 0, 1.0).out(), "big"), 3, 1.4)
add("voice_spectral_hurt", "status", lambda: space(Mix().add(wraith(0.3, rnd(200, 230), 140, "i") * shape(0.3, [(0, 0), (0.1, 1), (1, 0)]), 0, 1.0).out(), "big"), 3, 1.4)
add("voice_spectral_ko", "sig", lambda: space(Mix().add(wraith(1.1, 190, 80, "o") * shape(1.1, [(0, 0), (0.1, 1), (0.6, 0.6), (1, 0)]), 0, 1.0).out(), "huge"), 2, 2.6)


@event("level_up", "event", 1, 3.4)
def _():
    m = Mix()
    m.add(notes(46, [57, 60, 64, 69, 72, 76, 81], 0.065, 0.7, 82), 0, 0.5)
    m.add(chord(60, [57, 64, 69], 1.0, 88), 0.46, 0.46)
    m.add(chord(52, [64, 69, 76], 1.0, 70), 0.46, 0.34)
    m.add(chord(14, [81], 0.8, 70, 1.6), 0.46, 0.26)
    return space(m.out(), "big")


@event("grade_stamp", "alert", 1, 1.6)
def _():
    m = Mix()
    m.add(whoosh(0.16, 2200, 900, 300, 1.2, 0.4, 0.15), 0, 0.35)
    m.add(thud(150, 52, 0.35, 0.085, 0.7), 0.14, 1.0)
    m.add(wood(210, 0.2, 0.04), 0.14, 0.6)
    m.add(metal(1900, 0.5, 0.13, 0.5), 0.15, 0.16)
    return space(m.out(), "mid")


@event("feat_pop", "ui", 1, 1.4)
def _():
    m = Mix().add(notes(9, [76, 83, 88], 0.055, 0.4, 82), 0, 0.65).add(droplet(700, 900)(), 0, 0.28)
    return space(m.out(), "small")


@event("reward", "event", 1, 2.8)
def _():
    m = Mix()
    m.add(grains(0.45, 26, ping(2800, 6800, (0.01, 0.07)), lambda r: r ** 0.8), 0, 0.42)  # coins
    m.add(notes(46, [69, 76, 81], 0.08, 0.6, 76), 0.12, 0.5)
    m.add(chord(52, [64, 72], 0.7, 62), 0.28, 0.3)
    return space(m.out(), "mid")


# ================================================================================================ every skill's own voice

from sfx_skills import register_skills  # noqa: E402


def slug(name: str) -> str:
    return re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_")


def main() -> int:
    ffmpeg = shutil.which("ffmpeg")
    if not ffmpeg:
        raise SystemExit("forge_sfx needs ffmpeg on PATH")
    skill_map = register_skills(sys.modules[__name__], GODOT)
    (GODOT / "data" / "sound_map.json").write_text(json.dumps({
        "_doc": "Which sounds each skill uses (SkillSound). Written by tools/audio/forge_sfx.py; do not edit by hand.",
        "skills": skill_map}, indent=1, ensure_ascii=False) + "\n", encoding="utf-8", newline="\n")
    only = sys.argv[1:]
    made = 0
    for name, (fn, family, variants, secs) in EVENTS.items():
        if only and not any(name.startswith(p) for p in only):
            continue
        for v in range(variants):
            file = name if v == 0 else f"{name}__{v + 1}"
            D.seed(file)
            x = D.finish(fn(), LEVEL[family], secs)
            D.write_ogg(OUT / f"{file}.ogg", x, ffmpeg)
            made += 1
        if made % 50 < variants:
            print(f"... {made} files ({name})", flush=True)
    print(f"made {made} files from {len(EVENTS)} events")
    return 0


if __name__ == "__main__":
    sys.modules.setdefault("forge_sfx", sys.modules[__name__])
    sys.exit(main())
