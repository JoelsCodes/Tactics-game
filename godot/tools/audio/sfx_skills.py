"""A voice for every skill in data/skills/*.json (used by forge_sfx.py).

Each skill gets `skill_<name>.ogg`, played as it starts. Most are composed from the skill itself: its element, its rank
(bigger ranks are longer, deeper and wetter), what it does (several strikes, an area, draining, pulling, speeding up ...)
and a short instrument figure that no other skill of that element shares. The ones with a strong character of their own are
designed by hand below. The impact that follows is the element's (or the weapon's) hit sound.
"""
from __future__ import annotations

import itertools
import json

import numpy as np

import sfx_dsp as D
from sfx_dsp import Mix, bp, drum, glide, hp, inst, lp, modal, moving_band, noise, osc, perc, pink, reso, shape, unit, wander, wide

F = None  # the forge module (its shared sound pieces), set by register_skills

TIER = {"E": 0, "D": 0, "C": 1, "B": 1, "A": 2, "S": 2}

WORDS = [  # first match wins (elemental skills, and look hints for the rest)
    ("earth", ["pebble", "mudslide", "tremor", "worldsplitter", "meteor"]),
    ("water", ["soak"]),
    ("wind", ["gust", "wind", "tempest"]),
    ("ice", ["frost", "ice", "glacier", "snow", "blizzard", "zero"]),
    ("spark", ["spark", "static", "thunder", "storm"]),
    ("fire", ["ember", "fire", "flame", "scorch", "inferno", "phoenix", "hot potato"]),
]
TIME_NAMES = {"Time Stop", "Borrowed Hour", "Slow Spell", "Lethargy", "Hasten", "Haste", "Mass Haste", "Time Fold"}
DREAD_NAMES = {"Doom Mark", "Death Knell", "Doom Shroud", "Final Lament", "Final Absolution", "Soul Lantern", "Judgment Chains",
               "Ether Drain", "Griefbound"}
POISON_NAMES = {"Slow Venom", "Choke Spores", "Witherblight", "Plague Cloud", "Poison Spit"}
MOTIF_INSTRUMENT = {"fire": 15, "ice": 98, "spark": 8, "wind": 75, "water": 11, "earth": 12, "holy": 46, "poison": 11,
                    "void": 44, "hex": 11, "tactic": 60, "time": 9, "dread": 14, "steel": 45}

DAGGERS = {"Quick Jab", "Hamstring Cut", "Feinting Lunge", "Step-Aside Strike", "Grip Loosen", "Thousand Cuts"}
HEAVIES = {"Crescent Strike", "Bonk", "Shoulder Barge", "Shield Prod", "Cleaver of Ruin", "Hammer Slam", "Executioner's Cut",
           "Crippling Blow", "Sundering Blow", "Shatter Guard", "Barrel Roll", "Reckless Charge", "Tavern Brawl", "Stunning Blow"}


def element_of(name: str, group: str) -> str:
    low = name.lower()
    if group == "physical":
        return "steel"
    if group == "void":
        return "void"
    if name in TIME_NAMES:
        return "time"
    if name in DREAD_NAMES:
        return "dread"
    if name in POISON_NAMES:
        return "poison"
    if group == "healing":
        return "holy"
    if group == "tactical":
        return "tactic"
    if group == "status":
        if name == "Blinding Flash":
            return "holy"
        if name == "Rage Song":
            return "tactic"
        if name == "Unbroken Oath":
            return "holy"
        return "hex"
    for el, words in WORDS:
        if any(w in low for w in words):
            return el
    return "spark"


# ---------------------------------------------------------------------------------------------- the composed voices

def motif(el: str, index: int, tier: int):
    """A figure of 3 or 4 notes; the index picks one no other skill of the element has."""
    pool = [0, 2, 3, 4, 5, 7, 8]  # steps of the five-note A minor scale
    shapes = [p for p in itertools.permutations(pool, 3)]
    picked = shapes[(index * 37 + 11) % len(shapes)]
    base = {"dread": -12, "void": -5, "earth": -3, "tactic": 0, "steel": -5}.get(el, 3)
    seq = [F.PENTA[i] + (12 if base > 0 else base) for i in picked]
    if tier == 2:
        seq = seq + [seq[0] + 12]
    return seq


def trait_layers(m: Mix, fx: dict, start: float, length: float):
    """What the skill does, heard on top of its element."""
    if "blast" in fx:
        r = int(fx["blast"])
        m.add(lp(pink(length, 1.0), 120 + 30 * r) * shape(length, [(0, 0), (0.9, 1), (1, 0)]), start, 0.2 + 0.1 * r)
        m.add(wide(F.whoosh(length, 160, 900 + 300 * r, 300, 1.4, 0.8, 0.05), 0.9), start, 0.18 + 0.06 * r)
    if "hits" in fx:
        n = int(fx["hits"])
        for i in range(n):
            m.add(F.crack(0.05, 1800, 8000, 0.008), start + 0.12 + i * 0.1, 0.26, (-1) ** i * 0.55)
    if "chaos" in fx:
        at = 0.05
        for i in range(8):
            f = F.rnd(500, 2600)
            m.add(osc(glide(0.06, f, f * F.rnd(0.6, 1.7)), kind="tri") * perc(0.06, 0.025, 0.004), at, 0.2, F.rnd(-0.8, 0.8))
            at += F.rnd(0.035, 0.09)
    if "drain" in fx or (fx.get("self") or {}).get("heal_pct"):
        m.add(F.swell(F.space(F.chord(52, [57, 60], 0.35, 74), "mid"), length * 0.8), start, 0.22)
    if "sp_drain" in fx:
        m.add(F.notes(98, [88, 83, 76, 71], 0.07, 0.25, 70), start + 0.15, 0.24)
    if "sp_give" in fx:
        m.add(F.notes(98, [71, 76, 83, 88], 0.07, 0.25, 70), start + 0.15, 0.24)
    if "delay" in fx:
        for i, g in enumerate(itertools.accumulate([0.0, 0.08, 0.13, 0.2])):
            m.add(F.wood(1400 - i * 150, 0.05, 0.008), start + 0.1 + g, 0.28)
    if "rush" in fx:
        for i, g in enumerate(itertools.accumulate([0.0, 0.12, 0.08, 0.05, 0.035])):
            m.add(F.wood(1100 + i * 170, 0.04, 0.007), start + 0.1 + g, 0.28)
    if "pull" in fx:
        m.add(F.swell(F.space(Mix().add(F.whoosh(0.3, 2600, 900, 300), 0, 1).out(), "small"), 0.4), start + 0.15, 0.36)
    if fx.get("swap"):
        m.add(D.pan_sweep(F.whoosh(0.3, 500, 3000, 800), -0.9, 0.9), start + 0.05, 0.36)
        m.add(D.pan_sweep(F.whoosh(0.3, 700, 4000, 1100), 0.9, -0.9), start + 0.15, 0.36)
    if fx.get("guard"):
        m.add(F.metal(340, 0.6, 0.15, 0.7), start + 0.1, 0.24)
    if fx.get("cleanse"):
        m.add(F.notes(9, [81, 84, 88, 93], 0.05, 0.3, 66), start + 0.2, 0.22)
    if fx.get("telegraph") or fx.get("soul"):
        for at in (0.0, 0.24, 0.72, 0.96):
            m.add(F.thud(74, 40, 0.2, 0.05, 0.1), start + at, 0.36)
    mods = fx.get("mods") or []
    if any(int(x.get("pct", 0)) < 0 for x in mods):
        m.add(osc(glide(0.5, 520, 170)) * perc(0.5, 0.18, 0.02), start + 0.2, 0.13)
    if any(int(x.get("pct", 0)) > 0 for x in mods):
        m.add(osc(glide(0.5, 330, 880)) * shape(0.5, [(0, 0), (0.6, 1), (1, 0)]), start + 0.15, 0.12)


def magic_voice(el: str, tier: int, fx: dict, index: int):
    def build():
        big = tier == 2
        m = Mix()
        base = F.element_cast(el, big)
        m.add(base[:D.n_of(2.4 if big else 1.4)] * np.linspace(1, 0.6, min(len(base), D.n_of(2.4 if big else 1.4)))[:, None], 0, 0.8)
        seq = motif(el, index, tier)
        step = 0.085 + 0.018 * (index % 4)
        m.add(F.notes(MOTIF_INSTRUMENT[el], seq, step, 0.45, 80 + 8 * tier), 0.04 + 0.05 * (index % 3), 0.34)
        if tier >= 1:
            m.add(F.notes(MOTIF_INSTRUMENT[el], [seq[-1] - 12], 0.1, 0.8, 70), 0.04 + step * len(seq), 0.2)
        trait_layers(m, fx, 0.0, 1.1 if big else 0.7)
        return F.space(m.out(), "mid" if tier < 2 else "big")
    return build


def steel_voice(name: str, tier: int, fx: dict, index: int):
    weapon = "swing_dagger" if name in DAGGERS else ("swing_heavy" if name in HEAVIES else "swing_sword")

    def build():
        swing = F.EVENTS[weapon][0]
        m = Mix()
        lead = 0.0
        if tier >= 1:  # a drawn breath and the edge singing before a bigger technique
            lead = 0.16 + 0.1 * (tier - 1)
            m.add(moving_band(noise(lead + 0.12), glide(lead + 0.12, 2600, 8800), 0.25) * shape(lead + 0.12, [(0, 0), (0.8, 1), (1, 0)]), 0, 0.2)
            m.add(F.metal(F.hz(F.PENTA[(index * 3) % 8] + 24), 0.5, 0.13, 0.55), lead * 0.6, 0.15)
        if tier == 2:
            m.add(F.swell(F.space(drum(49, 92, 1.2, 48), "mid"), 0.4), 0, 0.28)
            m.add(F.sub_boom(0.7, 75, 34, 0.2), lead, 0.34)
        count = int(fx.get("hits", 1))
        for i in range(count):
            m.add(swing(), lead + i * 0.095, 0.82 if i == 0 else 0.62, 0.0 if count == 1 else (-1) ** i * 0.5)
        if "blast" in fx:  # a turning cut: the blade passes all the way round
            for i in range(3):
                m.add(D.pan_sweep(F.whoosh(0.26, 350, 2100 + i * 400, 600, 1.1, 0.6, 0.15), (-1) ** i, -(-1) ** i), lead + 0.04 + i * 0.11, 0.55)
        if "execute" in fx:
            m.add(F.swell(F.space(F.chord(44, [45, 46], 0.4, 84), "mid"), lead + 0.35), 0, 0.3)
        if "drain" in fx:
            m.add(F.swell(F.space(F.chord(52, [57, 63], 0.4, 74), "mid"), 0.45), lead, 0.3)
        if "pull" in fx:
            m.add(F.grains(0.3, 24, F.ping(1300, 3400, (0.006, 0.02))), lead, 0.34)
        if "chaos" in fx:
            m.add(D.pan_sweep(F.whoosh(0.3, 3200, 700, 2800, 0.8, 0.5, 0.2), -0.8, 0.8), lead + 0.08, 0.4)
        if "desperate" in fx or "scale" in fx:
            m.add(F.formant(0.3, glide(0.3, 120, 150), (620, 980), 0.05) * shape(0.3, [(0, 0), (0.25, 1), (1, 0)]), lead, 0.1)
            m.add(F.thud(80, 45, 0.2, 0.05, 0.1), max(0, lead - 0.14), 0.4)
        figure = motif("steel", index, tier)
        m.add(F.notes(MOTIF_INSTRUMENT["steel"], figure[:3], 0.05, 0.12, 70, 0.4), lead, 0.14)
        return F.space(m.out(), "small" if tier < 2 else "mid")
    return build


# ---------------------------------------------------------------------------------------------- designed by hand

def hand(name: str):
    def wrap(fn):
        HAND[name] = fn
        return fn
    return wrap


HAND: dict = {}


def squawk(secs, f0, f1):
    wob = 1 + 0.12 * np.sin(2 * np.pi * 23 * D.times(D.n_of(secs)))
    return F.formant(secs, glide(secs, f0, f1) * wob, (1100, 2300), 0.08) * shape(secs, [(0, 0), (0.1, 1), (0.75, 0.7), (1, 0)])


def slide(secs, f0, f1):
    p = glide(secs, f0, f1) * (1 + 0.012 * np.sin(2 * np.pi * 6.5 * D.times(D.n_of(secs))))
    return (osc(p) + osc(p * 2) * 0.12 + bp(noise(secs), 1500, 5000) * 0.05) * shape(secs, [(0, 0), (0.08, 1), (0.9, 0.85), (1, 0)])


def clock_run(m, at, gaps, start_hz, step_hz, gain=0.55):
    t = at
    for i, g in enumerate(gaps):
        m.add(F.wood(start_hz + i * step_hz, 0.05, 0.008), t, gain, (-1) ** i * 0.35)
        t += g
    return t


@hand("Rubber Chicken Slap")
def _():
    m = Mix().add(F.whoosh(0.2, 500, 2400, 900), 0, 0.5)
    m.add(F.meat(500, 3200, 0.1, 0.022), 0.16, 0.9)
    m.add(squawk(0.34, 720, 460), 0.19, 0.62)
    m.add(squawk(0.12, 560, 760), 0.55, 0.32)
    return F.space(m.out(), "small")


@hand("Banana Peel")
def _():
    m = Mix().add(slide(0.42, 500, 1500), 0, 0.55)
    m.add(slide(0.3, 1400, 380), 0.42, 0.5)
    m.add(F.thud(150, 55, 0.3, 0.07, 0.5), 0.74, 1.0)
    m.add(drum(49, 80, 0.8, 8), 0.74, 0.22)
    m.add(F.notes(115, [72, 67], 0.1, 0.08, 90, 0.4), 0.86, 0.34)
    return F.space(m.out(), "small")


@hand("Bonk")
def _():
    m = Mix().add(F.whoosh(0.18, 300, 1500, 700, 1.1), 0, 0.5)
    m.add(modal(0.4, [(430, 1, 0.09), (655, 0.55, 0.06), (1180, 0.3, 0.035)]), 0.15, 1.0)  # a hollow coconut
    m.add(F.notes(115, [76], 0.1, 0.08, 110, 0.3), 0.15, 0.5)
    m.add(F.notes(9, [91], 0.1, 0.5, 66), 0.24, 0.2)
    return F.space(m.out(), "small")


@hand("Spark Sneeze")
def _():
    m = Mix()
    for at, dur, f in ((0.0, 0.2, 240), (0.24, 0.24, 300)):  # ah ... ah ...
        m.add(F.formant(dur, glide(dur, f, f * 1.25), (760, 1250), 0.03) * shape(dur, [(0, 0), (0.5, 1), (1, 0)]), at, 0.17)
    m.add(bp(noise(0.22), 900, 6800) * perc(0.22, 0.055, 0.004), 0.58, 0.8)  # CHOO
    m.add(F.zap(0.4, 150, 100) * perc(0.4, 0.13), 0.6, 0.62)
    m.add(F.crack(0.1, 1200, 11000, 0.018), 0.59, 0.7)
    return F.space(m.out(), "small")


@hand("Existential Hiccup")
def _():
    m = Mix()
    m.add(F.formant(0.13, glide(0.13, 210, 430, 2.0), (520, 1500)) * shape(0.13, [(0, 0), (0.2, 1), (0.85, 0.8), (1, 0)]), 0, 0.32)
    m.add(F.swell(F.space(F.thud(120, 50, 0.3, 0.1), "big"), 0.6), 0.14, 0.5)
    m.add(F.sub_boom(0.7, 100, 27, 0.2), 0.72, 0.7)
    m.add(F.formant(0.1, glide(0.1, 200, 390, 2.0), (520, 1500)) * perc(0.1, 0.05, 0.01), 1.0, 0.12)
    return F.space(m.out(), "mid")


@hand("Cosmic Wedgie")
def _():
    m = Mix()
    stretch = osc(glide(0.65, 90, 520, 1.5) * (1 + 0.05 * wander(0.65, 38)), kind="saw")
    m.add(lp(stretch, 2600) * shape(0.65, [(0, 0), (0.9, 1), (1, 0)]), 0, 0.4)
    m.add(F.crack(0.06, 900, 7000, 0.01), 0.66, 0.85)
    m.add(osc(glide(0.5, 620, 190) * (1 + 0.18 * np.sin(2 * np.pi * 15 * D.times(D.n_of(0.5))))) * perc(0.5, 0.17), 0.67, 0.45)
    m.add(F.element_cast("void", False)[:D.n_of(1.2)], 0, 0.4)
    return F.space(m.out(), "mid")


@hand("Void Pun")
def _():
    m = Mix()
    m.add(drum(48, 100, 0.5, 8), 0.0, 0.7)  # ba
    m.add(drum(45, 108, 0.5, 8), 0.14, 0.7)  # dum
    m.add(drum(49, 112, 1.2, 8), 0.34, 0.5)  # tss
    m.add(drum(36, 100, 0.5, 8), 0.34, 0.5)
    m.add(F.swell(F.space(F.chord(44, [45, 51], 0.4, 80), "big"), 0.5), 0.65, 0.5)
    return F.space(m.out(), "mid")


@hand("Hot Potato")
def _():
    m = Mix()
    m.add(hp(noise(0.9), 3000) * (0.35 + wander(0.9, 34)) * shape(0.9, [(0, 0), (0.2, 0.8), (0.85, 1), (1, 0)]), 0, 0.3)
    for i, at in enumerate((0.05, 0.3, 0.5, 0.66)):  # juggled, hand to hand, faster
        m.add(osc(glide(0.14, 220 + i * 40, 520 + i * 90, 0.5)) * perc(0.14, 0.05, 0.004), at, 0.45, (-1) ** i * 0.7)
        m.add(F.meat(300, 1800, 0.06, 0.014), at, 0.3, (-1) ** i * 0.7)
    m.add(F.fire_roar(0.55, 400, 2600) * perc(0.55, 0.17, 0.05), 0.75, 0.6)
    return F.space(m.out(), "small")


@hand("Sentient Snowball")
def _():
    m = Mix()
    for at, f0, f1 in ((0.0, 480, 760), (0.16, 640, 520), (0.3, 600, 940)):  # it has something to say
        m.add(F.formant(0.12, glide(0.12, f0, f1), (850, 1900), 0.03) * shape(0.12, [(0, 0), (0.25, 1), (1, 0)]), at, 0.2)
    m.add(F.grains(0.2, 36, F.chip(900, 3600, (0.002, 0.008))), 0.42, 0.35)
    m.add(F.whoosh(0.45, 500, 3000, 1100, 1.0, 0.6), 0.48, 0.62)
    m.add(F.notes(98, [83, 88], 0.08, 0.3, 66), 0.5, 0.2)
    return F.space(m.out(), "small")


@hand("Lucky Lollipop")
def _():
    m = Mix().add(F.notes(10, [69, 72, 76, 81, 76, 84], 0.09, 0.3, 84), 0, 0.7)
    m.add(F.droplet(500, 700)(), 0.6, 0.45)
    m.add(F.grains(0.5, 22, F.ping(3600, 8800)), 0.4, 0.22)
    return F.space(m.out(), "mid")


@hand("Chicken Soup")
def _():
    m = Mix().add(F.grains(1.0, 34, F.bubble(170, 480)), 0, 0.45)
    m.add(F.chord(48, [57, 64, 72], 1.0, 70), 0.1, 0.42)
    m.add(F.notes(46, [64, 69, 72, 76], 0.1, 0.6, 76), 0.45, 0.45)
    m.add(squawk(0.1, 780, 640), 0.12, 0.1)
    return F.space(m.out(), "mid")


@hand("Spit Shine")
def _():
    m = Mix().add(bp(noise(0.08), 1200, 6000) * perc(0.08, 0.018, 0.004), 0, 0.6)
    for i in range(3):  # the rag squeaking
        m.add(osc(glide(0.14, 1500 + i * 120, 2300 + i * 150) * (1 + 0.02 * wander(0.14, 60))) * shape(0.14, [(0, 0), (0.4, 1), (1, 0)]), 0.16 + i * 0.15, 0.2, (-1) ** i * 0.4)
    m.add(F.notes(9, [88, 93], 0.07, 0.4, 80), 0.64, 0.45)
    return F.space(m.out(), "small")


@hand("Bandage Hat")
def _():
    m = Mix()
    for i in range(3):
        m.add(bp(noise(0.18), 700, 3800) * shape(0.18, [(0, 0), (0.5, 1), (1, 0)]) * (0.4 + wander(0.18, 90)), i * 0.16, 0.4, (-1) ** i * 0.4)
    m.add(F.notes(8, [76, 81, 84], 0.09, 0.45, 76), 0.46, 0.5)
    return F.space(m.out(), "small")


@hand("Hum a Tune")
def _():
    m = Mix().add(inst(53, [(69, 0, 0.3, 82), (72, 0.3, 0.3, 80), (76, 0.6, 0.3, 84), (74, 0.9, 0.25, 76), (69, 1.15, 0.7, 80)], 0.8), 0, 0.8)
    m.add(F.notes(46, [57, 64, 69], 0.45, 0.8, 58), 0, 0.3)
    return F.space(m.out(), "mid")


@hand("HP Roulette")
def _():
    m = Mix()
    gaps = [0.045, 0.045, 0.05, 0.055, 0.065, 0.078, 0.095, 0.12, 0.155, 0.2]
    t = clock_run(m, 0, gaps, 1750, -45, 0.7)
    m.add(F.metal(1760, 0.8, 0.3, 0.6), t + 0.04, 0.4)
    m.add(F.notes(9, [88], 0.1, 0.6, 90), t + 0.04, 0.5)
    return F.space(m.out(), "small")


@hand("Chance!")
def _():
    m = Mix()
    at = 0.0
    for i in range(11):  # dice in the hand, then thrown
        m.add(F.wood(F.rnd(850, 1900), 0.05, 0.008), at, 0.6, F.rnd(-0.6, 0.6))
        at += F.rnd(0.03, 0.07) if i < 7 else 0.09 + (i - 7) * 0.02
    m.add(F.notes(9, [81, 88], 0.08, 0.5, 86), at + 0.05, 0.5)
    return F.space(m.out(), "small")


@hand("Pray")
def _():
    m = Mix().add(F.chord(52, [57, 64, 69], 1.0, 66), 0, 0.6)
    m.add(F.chord(14, [76], 0.9, 66, 1.8), 0.3, 0.42)
    return F.space(m.out(), "big")


@hand("Miracle")
def _():
    m = Mix()
    m.add(F.swell(F.space(F.chord(52, [57, 64, 69, 76], 1.0, 86), "huge"), 1.1), 0, 0.5)
    m.add(F.gliss(46, 45, 93, 0.95, 74), 0.5, 0.45)
    m.add(F.chord(52, [57, 64, 69, 73, 76, 81], 1.3, 100), 1.1, 0.55)  # the one bright major chord: a miracle
    m.add(F.chord(48, [45, 57, 64, 73], 1.3, 80), 1.1, 0.4)
    m.add(F.chord(14, [81, 85], 1.0, 84, 2.0), 1.1, 0.34)
    m.add(F.grains(1.2, 60, F.ping(3600, 9500, (0.04, 0.18))), 1.1, 0.2)
    m.add(inst(47, [(45, 1.1, 0.6, 96)], 1.4), 0, 0.3)
    return F.space(m.out(), "big")


@hand("Angel's Grace")
def _():
    m = Mix()
    for i in range(7):  # wings
        m.add(F.whoosh(0.2, 350, 1300 + 120 * i, 500, 1.1, 0.5, 0.15), i * 0.14, 0.3 + 0.03 * i, (-1) ** i * 0.7)
    m.add(F.chord(52, [64, 69, 72, 76, 81], 1.5, 84), 0.35, 0.55)
    m.add(F.gliss(46, 57, 93, 0.9, 66), 0.5, 0.4)
    m.add(F.notes(9, [88, 93, 91, 88], 0.2, 0.8, 70), 0.9, 0.24)
    return F.space(m.out(), "big")


@hand("Phoenix Dive")
def _():
    m = Mix()
    cry = F.formant(0.65, glide(0.65, 950, 1500, 0.4) * (1 + 0.05 * np.sin(2 * np.pi * 13 * D.times(D.n_of(0.65)))), (1900, 3200), 0.04)
    m.add(cry * shape(0.65, [(0, 0), (0.12, 1), (0.6, 0.7), (1, 0)]), 0, 0.4)
    m.add(F.whoosh(0.95, 400, 4200, 500, 1.4, 0.8, 0.2), 0.35, 0.72)
    m.add(wide(F.fire_roar(1.5, 300, 3000) * shape(1.5, [(0, 0), (0.55, 1), (1, 0)]), 0.9), 0.4, 0.8)
    m.add(F.grains(1.2, 70, F.chip(2000, 8000), lambda r: r ** 0.7), 0.5, 0.25)
    m.add(F.chord(52, [57, 64, 69], 0.9, 80), 0.35, 0.3)
    return F.space(m.out(), "big")


@hand("Meteor Fall")
def _():
    m = Mix()
    m.add(slide(1.25, 2600, 380) * np.linspace(0.25, 1, D.n_of(1.25)), 0, 0.2)  # falling
    m.add(wide(F.fire_roar(1.5, 180, 1500) * shape(1.5, [(0, 0), (0.85, 1), (1, 0.15)]), 0.9), 0, 0.85)
    m.add(lp(pink(1.7, 1.0), 150) * shape(1.7, [(0, 0), (0.85, 1), (1, 0)]), 0, 0.85)
    m.add(F.whoosh(1.4, 3600, 1400, 200, 1.4, 0.35, 0.1), 0.1, 0.5)
    m.add(F.grains(1.3, 36, lambda: F.wood(F.rnd(90, 320), 0.12, 0.025), lambda r: r ** 0.5), 0.2, 0.32)
    return F.space(m.out(), "big")


@hand("Worldsplitter")
def _():
    m = Mix().add(F.crack(0.2, 300, 5000, 0.05), 0, 0.95)
    m.add(F.thud(110, 28, 0.9, 0.25, 0.6), 0, 1.0)
    for i in range(6):  # the split running away from you
        m.add(F.crack(0.09, 250, 2600 - i * 220, 0.02), 0.12 + i * 0.11 + F.rnd(0, 0.04), 0.7 - i * 0.07, -0.8 + i * 0.32)
    m.add(wide(lp(pink(1.9, 1.0), 210) * (0.35 + wander(1.9, 13)) * perc(1.9, 0.65, 0.03), 0.7), 0.04, 1.0)
    m.add(F.grains(1.5, 80, lambda: F.wood(F.rnd(80, 380), 0.14, 0.025), lambda r: r ** 1.6), 0.1, 0.38)
    return F.space(m.out(), "big")


@hand("Absolute Zero")
def _():
    m = Mix()
    m.add(wide(F.grains(1.3, 170, F.ping(2400, 9600, (0.01, 0.08)), lambda r: r ** 0.45), 0.9), 0, 0.5)  # everything crystallizing
    m.add(moving_band(noise(1.4), glide(1.4, 7600, 900, 0.7), 0.5) * shape(1.4, [(0, 0), (0.8, 1), (1, 0)]), 0, 0.5)
    m.add(osc(glide(1.4, 900, 2700, 2.0)) * shape(1.4, [(0, 0), (0.95, 1), (1, 0)]), 0, 0.1)
    m.add(F.chord(98, [76, 81, 83, 88], 1.1, 84), 0.2, 0.3)
    m.add(F.crack(0.12, 1500, 12000, 0.025), 1.42, 0.9)
    m.add(F.sub_boom(0.8, 70, 28, 0.2), 1.42, 0.6)
    return F.space(m.out(), "big")


@hand("Thunderclap")
def _():
    m = Mix().add(F.whoosh(0.2, 800, 5000, 3000, 1.0, 0.9), 0, 0.3)
    m.add(F.crack(0.2, 500, 13000, 0.03), 0.19, 1.0)
    m.add(F.crack(0.16, 400, 8000, 0.03), 0.235, 0.7, 0.5)
    m.add(F.thunder(1.5), 0.2, 0.95)
    m.add(F.thud(150, 38, 0.45, 0.12, 0.5), 0.19, 0.8)
    return F.space(m.out(), "big")


@hand("Pocket Thunderstorm")
def _():
    m = Mix()
    m.add(bp(noise(1.5), 2600, 9500) * (0.4 + wander(1.5, 55)) * shape(1.5, [(0, 0), (0.2, 0.8), (0.85, 1), (1, 0)]), 0, 0.2)  # tiny rain
    m.add(F.grains(1.4, 60, F.droplet(1400, 3600)), 0, 0.18)
    for at, g in ((0.35, 0.55), (0.75, 0.4), (1.05, 0.75)):  # tiny thunder, pitched up
        m.add(F.crack(0.07, 2000, 12000, 0.01), at, g, F.rnd(-0.5, 0.5))
        m.add(bp(pink(0.4, 0.9), 180, 1600) * perc(0.4, 0.1, 0.01), at + 0.02, g * 0.8)
    m.add(F.notes(8, [88, 83, 91], 0.12, 0.3, 68), 0.1, 0.2)
    return F.space(m.out(), "mid")


@hand("Singularity")
def _():
    m = Mix()
    pull = F.space(Mix().add(F.thud(150, 50, 0.4, 0.13), 0, 1).add(drum(49, 100, 1.2, 48), 0, 0.6).add(F.chord(52, [45, 46, 52], 0.7, 90), 0, 0.7).out(), "huge")
    m.add(F.swell(pull, 1.45), 0, 0.85)
    ring = osc(glide(1.45, 60, 1900, 2.4)) * osc(53.0, 1.45) * shape(1.45, [(0, 0), (0.96, 1), (1, 0)])
    m.add(wide(ring, 0.9), 0, 0.28)
    m.add(moving_band(noise(1.45), glide(1.45, 150, 5600, 2.0), 0.5) * shape(1.45, [(0, 0), (0.97, 1), (1, 0)]), 0, 0.45)
    m.add(F.sub_boom(1.0, 55, 22, 0.3), 1.6, 0.9)  # after a held breath of nothing
    return F.space(m.out(), "big")


@hand("Annihilate")
def _():
    m = Mix()
    m.add(F.swell(F.space(F.chord(57, [33, 34, 40], 0.9, 118), "huge"), 1.1), 0, 0.75)
    growl = osc(glide(1.2, 48, 70) * (1 + 0.05 * wander(1.2, 31)), kind="saw")
    m.add(wide(sat_(lp(growl, 900)) * shape(1.2, [(0, 0), (0.9, 1), (1, 0)]), 0.8), 0, 0.4)
    m.add(F.sub_boom(1.2, 110, 24, 0.36), 1.1, 1.0)
    m.add(F.crack(0.16, 500, 8000, 0.03), 1.1, 0.75)
    m.add(wide(moving_band(noise(1.2), glide(1.2, 4200, 120), 1.0) * perc(1.2, 0.36), 0.9), 1.1, 0.7)
    return F.space(m.out(), "big")


def sat_(x):
    return D.sat(unit(x), 2.6)


@hand("Time Stop")
def _():
    m = Mix()
    t = clock_run(m, 0, [0.14, 0.15, 0.17, 0.2, 0.24, 0.31], 1600, -70, 0.65)
    m.add(F.swell(F.space(F.chord(14, [69, 81], 0.7, 100, 2.0), "huge"), 0.9), t - 0.5, 0.55)
    m.add(F.thud(190, 40, 0.5, 0.13, 0.5), t + 0.42, 0.9)
    m.add(osc(2350.0, 0.9) * shape(0.9, [(0, 0), (0.05, 1), (1, 0)]), t + 0.46, 0.07)  # the ringing in a stopped world
    return F.space(m.out(), "big")


@hand("Death Knell")
def _():
    m = Mix()
    for i, at in enumerate((0.0, 0.72, 1.44)):
        m.add(inst(14, [(33, 0, 1.0, 100 + i * 10), (45, 0, 1.0, 76)], 1.8), at, 0.7 + 0.1 * i)
        m.add(F.thud(72, 36, 0.35, 0.09, 0.1), at, 0.5)
    m.add(F.chord(52, [45, 48, 51], 2.0, 68), 0.1, 0.34)
    return F.space(m.out(), "huge")


@hand("Doom Shroud")
def _():
    m = Mix().add(F.element_cast("dread", True), 0, 0.8)
    for pan in (-0.85, 0.85):
        m.add(moving_band(noise(1.6), 500 + 1700 * wander(1.6, 7), 0.4) * shape(1.6, [(0, 0), (0.7, 1), (1, 0)]), 0.1, 0.4, pan)
    m.add(F.grains(1.2, 30, F.bubble(90, 280)), 0.2, 0.26)
    return F.space(m.out(), "huge")


@hand("Commander's Aura")
def _():
    m = Mix()
    m.add(inst(47, [(45, i * 0.07, 0.07, 50 + i * 8) for i in range(8)], 0.8), 0, 0.38)
    m.add(F.notes(60, [57, 64, 69], 0.2, 0.8, 100, 1.0), 0.45, 0.55)
    m.add(F.chord(61, [45, 52, 57, 64], 1.1, 96), 0.9, 0.5)
    m.add(F.chord(52, [64, 69, 76], 1.1, 70), 0.9, 0.3)
    m.add(F.whoosh(0.7, 250, 1300, 600, 1.4, 0.65, 0.2), 0.3, 0.3)  # the banner
    m.add(drum(36, 110, 1.0, 48), 0.9, 0.4)
    return F.space(m.out(), "big")


@hand("Battle Hymn")
def _():
    m = Mix().add(inst(52, [(57, 0, 0.28, 92), (64, 0.28, 0.28, 92), (69, 0.56, 0.8, 100), (60, 0.56, 0.8, 86)], 0.8), 0, 0.6)
    m.add(inst(60, [(45, 0, 0.5, 84), (52, 0.56, 0.8, 90)], 0.8), 0, 0.4)
    for at, v in ((0.0, 100), (0.28, 76), (0.42, 66), (0.56, 112)):
        m.add(drum(41, v, 0.7, 48), at, 0.4)
    return F.space(m.out(), "mid")


@hand("Rally Cry")
def _():
    m = Mix().add(inst(60, [(57, 0, 0.18, 96), (64, 0.18, 0.7, 108)], 0.8), 0, 0.75)
    m.add(inst(56, [(69, 0.18, 0.55, 80)], 0.6), 0, 0.3)
    m.add(drum(41, 104, 0.8, 48), 0.18, 0.4)
    return F.space(m.out(), "mid")


@hand("Taunting Shout")
def _():
    m = Mix()
    m.add(F.formant(0.3, glide(0.3, 175, 150), (700, 1150), 0.05) * shape(0.3, [(0, 0), (0.1, 1), (0.7, 0.8), (1, 0)]), 0, 0.34)
    m.add(F.formant(0.3, glide(0.3, 130, 112), (640, 1000), 0.05) * shape(0.3, [(0, 0), (0.15, 1), (1, 0)]), 0.02, 0.2, 0.4)
    for at in (0.34, 0.48):
        m.add(drum(41, 116, 0.8, 48), at, 0.6)
    return F.space(m.out(), "mid")


@hand("Checkmate")
def _():
    m = Mix().add(F.wood(520, 0.14, 0.028), 0, 0.9)
    m.add(F.wood(330, 0.22, 0.045), 0.34, 1.0)  # the last piece set down
    m.add(F.crack(0.03, 1500, 6000, 0.005), 0.34, 0.5)
    m.add(F.chord(48, [33, 45, 52, 57], 0.7, 108, 1.0), 0.52, 0.55)
    m.add(inst(47, [(33, 0.52, 0.4, 104)], 0.9), 0, 0.42)
    for i, at in enumerate((0.66, 0.78)):
        m.add(F.metal(260 - i * 40, 0.4, 0.09, 0.8), at, 0.24)
    return F.space(m.out(), "mid")


@hand("Stalemate")
def _():
    m = Mix()
    t = clock_run(m, 0, [0.2, 0.2, 0.2], 1500, 0, 0.6)
    for i in range(5):  # chains drawn tight
        m.add(F.grains(0.12, 16, F.ping(1100, 3800, (0.006, 0.03))), t - 0.1 + i * 0.09, 0.5, (-1) ** i * 0.6)
    m.add(F.metal(210, 0.9, 0.24, 0.8), t + 0.4, 0.6)
    m.add(F.thud(120, 42, 0.4, 0.1, 0.4), t + 0.4, 0.8)
    m.add(F.chord(44, [45, 46], 0.7, 76), t + 0.4, 0.3)
    return F.space(m.out(), "big")


@hand("Blade Storm")
def _():
    m = Mix()
    at = 0.0
    for i in range(9):
        m.add(D.pan_sweep(F.whoosh(0.22, 450, 2400 + i * 260, 800, 1.0, 0.6, 0.25), (-1) ** i, -(-1) ** i), at, 0.5 + i * 0.045)
        m.add(F.metal(F.rnd(2200, 4200), 0.2, 0.04, 0.8), at + 0.11, 0.14, F.rnd(-0.8, 0.8))
        at += 0.16 - i * 0.011
    m.add(wide(moving_band(noise(1.3), 300 + 1400 * wander(1.3, 9), 1.0) * shape(1.3, [(0, 0), (0.85, 1), (1, 0)]), 0.9), 0, 0.34)
    return F.space(m.out(), "mid")


@hand("Thousand Cuts")
def _():
    m = Mix()
    at = 0.0
    for i in range(18):
        m.add(F.whoosh(0.09, 1500, F.rnd(4200, 7200), 2200, 0.8, 0.5, 0.4), at, 0.42 + i * 0.02, F.rnd(-0.85, 0.85))
        if i % 2:
            m.add(F.metal(F.rnd(3200, 5600), 0.12, 0.025, 0.8), at + 0.04, 0.16, F.rnd(-0.8, 0.8))
        at += max(0.028, 0.12 * 0.86 ** i)
    m.add(F.metal(1900, 1.0, 0.36, 0.85), at + 0.12, 0.42)  # then one clean ring
    return F.space(m.out(), "mid")


@hand("Whirlwind")
def _():
    m = Mix()
    secs = 1.0
    spin = moving_band(noise(secs), 500 + 1500 * (0.5 + 0.5 * np.sin(2 * np.pi * np.linspace(0, 1, D.n_of(secs)) ** 1.4 * 4)), 1.0)
    m.add(D.stereo(spin * shape(secs, [(0, 0), (0.7, 1), (1, 0)])) * np.stack([0.6 + 0.4 * np.sin(2 * np.pi * 4 * D.times(D.n_of(secs))), 0.6 - 0.4 * np.sin(2 * np.pi * 4 * D.times(D.n_of(secs)))], axis=1), 0, 0.85)
    for i in range(4):
        m.add(F.metal(2400 + i * 260, 0.22, 0.045, 0.8), 0.18 + i * 0.19, 0.15, (-1) ** i * 0.7)
    return F.space(m.out(), "small")


@hand("Hammer Slam")
def _():
    m = Mix().add(F.formant(0.4, glide(0.4, 105, 145), (600, 950), 0.04) * shape(0.4, [(0, 0), (0.7, 1), (1, 0)]), 0, 0.14)
    m.add(wide(F.whoosh(0.62, 110, 1300, 220, 1.5, 0.82, 0.1), 0.8), 0.06, 1.0)
    m.add(lp(pink(0.6, 1.0), 240) * shape(0.6, [(0, 0), (0.85, 1), (1, 0)]), 0.06, 0.6)
    return F.space(m.out(), "mid")


@hand("Barrel Roll")
def _():
    m = Mix()
    at = 0.0
    for i in range(7):
        m.add(F.wood(F.rnd(95, 150), 0.22, 0.045), at, 0.55 + i * 0.07, -0.7 + i * 0.22)
        m.add(F.thud(110, 60, 0.14, 0.035, 0.2), at, 0.4)
        at += 0.15 - i * 0.012
    m.add(F.whoosh(0.5, 200, 1100, 400, 1.3, 0.7), 0.25, 0.45)
    return F.space(m.out(), "small")


@hand("Tavern Brawl")
def _():
    m = Mix().add(F.meat(150, 1100, 0.12, 0.03), 0, 0.8)
    m.add(F.crack(0.08, 2800, 11000, 0.014), 0.17, 0.8, -0.5)  # a bottle
    m.add(F.grains(0.35, 34, F.ping(2400, 8200, (0.008, 0.05)), lambda r: r ** 2.2), 0.18, 0.5, -0.5)
    m.add(F.wood(180, 0.24, 0.05), 0.42, 1.0, 0.5)  # a chair
    m.add(F.grains(0.2, 10, lambda: F.wood(F.rnd(220, 600), 0.1, 0.018)), 0.45, 0.45, 0.5)
    m.add(F.formant(0.16, glide(0.16, 160, 120), (600, 950), 0.05) * perc(0.16, 0.06, 0.01), 0.5, 0.14)
    return F.space(m.out(), "small")


@hand("Dirty Sand Kick")
def _():
    m = Mix().add(bp(noise(0.14), 500, 2600) * shape(0.14, [(0, 0), (0.6, 1), (1, 0)]), 0, 0.6)
    m.add(F.thud(120, 70, 0.12, 0.03, 0.4), 0.11, 0.6)
    m.add(D.pan_sweep(bp(noise(0.55), 1600, 7600) * perc(0.55, 0.16, 0.02) * (0.45 + wander(0.55, 160)), -0.4, 0.6), 0.12, 0.75)
    return F.space(m.out(), "small")


@hand("Shield Prod")
def _():
    m = Mix().add(F.whoosh(0.2, 220, 1000, 450, 1.2), 0, 0.55)
    m.add(F.metal(290, 0.5, 0.1, 0.75), 0.17, 0.7)
    m.add(F.wood(140, 0.2, 0.042), 0.17, 0.85)
    m.add(F.thud(130, 55, 0.22, 0.055, 0.4), 0.17, 0.8)
    return F.space(m.out(), "small")


@hand("Pity Pity")
def _():
    m = Mix()
    for at, f in ((0.0, 190), (0.24, 160)):  # two very small pats
        m.add(F.meat(f, 900, 0.07, 0.016), at, 0.55)
    m.add(F.notes(57, [55, 51], 0.22, 0.25, 54, 0.5), 0.34, 0.3)
    return F.space(m.out(), "small")


@hand("Hop")
def _():
    m = Mix().add(osc(glide(0.2, 210, 480, 0.6)) * perc(0.2, 0.085, 0.006), 0, 0.5)
    m.add(F.whoosh(0.22, 400, 1700, 900, 1.2), 0.02, 0.4)
    m.add(F.thud(120, 70, 0.14, 0.035, 0.3), 0.26, 0.7)
    return F.space(m.out(), "dry")


@hand("Surprise Party")
def _():
    m = Mix()
    horn = F.formant(0.45, glide(0.45, 330, 370) * (1 + 0.03 * np.sin(2 * np.pi * 31 * D.times(D.n_of(0.45)))), (900, 1800), 0.02)
    m.add(horn * shape(0.45, [(0, 0), (0.1, 1), (0.8, 0.9), (1, 0)]), 0, 0.4)
    m.add(F.crack(0.08, 900, 9000, 0.014), 0.44, 0.9)  # the popper
    m.add(F.grains(0.8, 60, F.chip(2600, 9000, (0.002, 0.012)), lambda r: r ** 1.3), 0.46, 0.3)  # confetti
    m.add(F.notes(9, [76, 81, 84, 88], 0.07, 0.4, 78), 0.5, 0.36)
    return F.space(m.out(), "mid")


@hand("Mime's Curse")
def _():
    m = Mix()
    for i in range(3):  # gloved hands on an invisible wall
        m.add(osc(glide(0.12, 900 + i * 180, 1500 + i * 220) * (1 + 0.03 * wander(0.12, 55))) * shape(0.12, [(0, 0), (0.4, 1), (1, 0)]), i * 0.2, 0.17, -0.6 + i * 0.6)
    m.add(F.swell(F.space(F.chord(52, [63, 69, 70], 0.4, 84), "mid"), 0.65), 0.5, 0.55)
    m.add(F.thud(110, 55, 0.12, 0.03, 0.1), 1.16, 0.65)  # and then, nothing
    return F.space(m.out(), "small")


@hand("Embarrassing Secret")
def _():
    m = Mix()
    whisper = bp(noise(0.7), 1400, 5200) * (wander(0.7, 17) ** 2) * shape(0.7, [(0, 0), (0.1, 1), (0.9, 0.8), (1, 0)])
    m.add(whisper, 0, 0.55, -0.4)
    m.add(bp(noise(0.2), 700, 3200) * shape(0.2, [(0, 0), (0.85, 1), (1, 0)]), 0.76, 0.4, 0.4)  # a gasp
    m.add(inst(57, [(57, 0, 0.2, 76), (56, 0.24, 0.2, 76), (55, 0.48, 0.55, 80)], 0.6), 0.95, 0.5)
    return F.space(m.out(), "small")


@hand("Lullaby")
def _():
    m = Mix().add(F.notes(10, [76, 72, 69, 72, 76, 74, 71, 69], 0.2, 0.55, 76, 1.2), 0, 0.75)
    m.add(F.chord(89, [57, 64], 1.5, 52), 0, 0.24)
    return F.space(m.out(), "big")


@hand("Sandman's Song")
def _():
    m = Mix().add(F.notes(10, [81, 77, 76, 72, 69], 0.24, 0.6, 72, 1.2), 0.1, 0.65)
    m.add(wide(bp(noise(1.6), 2400, 8000) * (0.3 + wander(1.6, 12)) * shape(1.6, [(0, 0), (0.35, 1), (1, 0)]), 0.9), 0, 0.22)  # sand
    m.add(F.chord(52, [57, 64, 69], 1.4, 58), 0.1, 0.34)
    return F.space(m.out(), "big")


@hand("Rage Song")
def _():
    m = Mix().add(inst(52, [(45, 0, 0.2, 110), (46, 0.2, 0.2, 112), (45, 0.4, 0.2, 114), (51, 0.6, 0.7, 120)], 0.6), 0, 0.6)
    for at in (0.0, 0.2, 0.4, 0.5, 0.6):
        m.add(drum(41, 116, 0.6, 48), at, 0.48)
    m.add(F.chord(57, [33, 34], 0.5, 100, 0.6), 0.6, 0.35)
    return F.space(m.out(), "mid")


# ---------------------------------------------------------------------------------------------- registration

def register_skills(forge, godot) -> dict:
    global F
    F = forge
    out, counters = {}, {}
    for group in ["physical", "elemental", "healing", "status", "tactical", "void"]:
        data = json.loads((godot / "data" / "skills" / f"{group}.json").read_text(encoding="utf-8"))
        lst = data if isinstance(data, list) else data.get("skills", data)
        if isinstance(lst, dict):
            lst = list(lst.values())
        for s in lst:
            if not isinstance(s, dict):
                continue
            name = s.get("name") or s.get("display_name")
            rank = str(s.get("rank", "D"))
            tier = TIER.get(rank, 0)
            el = element_of(name, group)
            fx = s.get("fx") or {}
            key = "skill_" + forge.slug(name)
            index = counters.get(el, 0)
            counters[el] = index + 1
            if name in HAND:
                builder = HAND[name]
            elif el == "steel":
                builder = steel_voice(name, tier, fx, index)
            else:
                builder = magic_voice(el, tier, fx, index)
            forge.add(key, "sig_big" if tier == 2 else "sig", builder, 1, 3.8 if tier == 2 else 2.4)
            entry = {"voice": key, "element": el, "tier": tier}
            if el != "steel":
                entry["hit"] = f"hit_{el}" + ("_big" if tier == 2 else "")
                if el in forge.FLY_ELEMENTS:
                    entry["fly"] = f"fly_{el}"
            out[name] = entry
    unused = sorted(set(HAND) - set(out))
    if unused:
        raise SystemExit(f"hand-designed voices without a skill: {unused}")
    return out
