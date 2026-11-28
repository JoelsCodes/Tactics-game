#!/usr/bin/env python3
"""Cuts the generated effect sheets (art_src/effects/gen_<look>.png: one element each, five rows projectile / burst / ring / aura / beam of
six frames on a flat key colour, made with the Codex image tool) into the same strips as the owner's sheet:
assets/sprites/effects/fx_<look>_<piece>.png, six frames of 134 x 100.

The generator does not hold the grid exactly, so the cell borders are found at the emptiest line near each fifth and sixth. The key colour is
removed softly (a glow stays see-through). Every piece is then sized and placed like the same frame of the owner's "spark" strip, so
EffectLibrary's numbers (the projectile's head, the ring's width, the aura's feet, the beam's length) hold for the new looks too.
Usage: python3 godot/tools/art/effect_sheet_gen.py water wind poison void (needs Pillow and NumPy)."""
import os
import sys

import numpy as np
from PIL import Image

ROOT = os.path.normpath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', '..'))
SRC = os.path.join(ROOT, 'art_src', 'effects')
OUT = os.path.join(ROOT, 'assets', 'sprites', 'effects')
PIECES = ['projectile', 'burst', 'ring', 'aura', 'beam']
REF = 'spark'
FW, FH = 134, 100
NO_PINK = ('water', 'wind')  # nothing in these is purple: any magenta left in them is the key colour
SEEN = 24  # alpha below this does not count towards a frame's outline


def keyed(path, full_spill=False):
    """The sheet as RGBA floats: alpha from the distance to the background colour (sampled at the corners), the colour unmixed from it."""
    rgb = np.asarray(Image.open(path).convert('RGB')).astype(np.float32)
    h, w, _ = rgb.shape
    corners = np.concatenate([rgb[:12, :12], rgb[:12, -12:], rgb[-12:, :12], rgb[-12:, -12:]]).reshape(-1, 3)
    bg = np.median(corners, axis=0)
    d = np.sqrt(((rgb - bg) ** 2).sum(axis=2))
    a = np.clip((d - 40.0) / 170.0, 0.0, 1.0)
    fg = np.clip((rgb - (1.0 - a[..., None]) * bg) / np.maximum(a[..., None], 0.05), 0, 255)
    # spill: take what is left of the key colour out of the soft edges
    if bg[1] < 100:  # magenta key
        spill = np.clip(np.minimum(fg[..., 0], fg[..., 2]) - fg[..., 1], 0, None) * (1.0 if full_spill else 1.0 - a)
        fg[..., 0] -= spill
        fg[..., 2] -= spill
    else:  # green key
        spill = np.clip(fg[..., 1] - np.maximum(fg[..., 0], fg[..., 2]), 0, None)
        fg[..., 1] -= spill
    out = np.dstack([fg, a * 255.0])
    out[a < 0.04] = 0
    return out


def cuts(profile, n):
    """n + 1 borders along an axis: each inner one at the emptiest line within a third of a cell of the even split."""
    size = len(profile)
    cell = size / n
    out = [0]
    for i in range(1, n):
        lo, hi = int(i * cell - cell / 3), int(i * cell + cell / 3)
        window = profile[lo:hi]
        low = window.min()
        spots = np.flatnonzero(window <= low + 1e-6) + lo
        out.append(int(spots[np.argmin(np.abs(spots - i * cell))]))
    out.append(size)
    return out


def bbox(alpha):
    rows = np.flatnonzero((alpha > SEEN).sum(axis=1) > 1)
    cols = np.flatnonzero((alpha > SEEN).sum(axis=0) > 1)
    if not len(rows) or not len(cols):
        return None
    return int(cols[0]), int(rows[0]), int(cols[-1]) + 1, int(rows[-1]) + 1


def frames_of(sheet):
    """{piece: [six cropped RGBA images]}"""
    mask = (sheet[..., 3] > 90).astype(np.float32)
    ys = cuts(mask.sum(axis=1), len(PIECES))
    out = {}
    for r, piece in enumerate(PIECES):
        band = sheet[ys[r]:ys[r + 1]]
        xs = cuts(mask[ys[r]:ys[r + 1]].sum(axis=0), 6)
        row = []
        for i in range(6):
            cell = band[:, xs[i]:xs[i + 1]]
            b = bbox(cell[..., 3])
            assert b is not None, (piece, i, 'empty frame')
            crop = cell[b[1]:b[3], b[0]:b[2]]
            row.append(Image.fromarray(crop.round().astype(np.uint8), 'RGBA'))
        out[piece] = row
    return out


def reference(piece):
    strip = np.asarray(Image.open(os.path.join(OUT, 'fx_%s_%s.png' % (REF, piece))).convert('RGBA'))
    return [bbox(strip[:, i * FW:(i + 1) * FW, 3]) for i in range(6)]


def fit(piece, frames):
    ref = reference(piece)
    rw = max(b[2] - b[0] for b in ref)
    rh = max(b[3] - b[1] for b in ref)
    nw = max(f.width for f in frames)
    nh = max(f.height for f in frames)
    sx, sy = rw / nw, rh / nh
    if piece in ('projectile', 'burst', 'aura'):  # keep the drawn shape: one scale, between the two fits
        sx = sy = min(float(np.sqrt(sx * sy)), (FW - 2) / nw, (FH - 2) / nh)
    strip = Image.new('RGBA', (FW * 6, FH), (0, 0, 0, 0))
    for i, f in enumerate(frames):
        w, h = max(1, round(f.width * sx)), max(1, round(f.height * sy))
        # premultiplied resize, so no colour of the empty pixels bleeds into the edges
        small = f.convert('RGBa').resize((w, h), Image.LANCZOS).convert('RGBA')
        x0, y0, x1, y1 = ref[i]
        if piece == 'projectile':  # the head (right end) where the owner's head is
            x, y = x1 - w, round((y0 + y1 - h) / 2)
        elif piece == 'beam':  # the source flare (left end) where the owner's is
            x, y = x0, round((y0 + y1 - h) / 2)
        elif piece == 'ring':
            x, y = round((x0 + x1 - w) / 2), round((y0 + y1 - h) / 2)
        else:  # burst and aura stand on the same ground line
            x, y = round((x0 + x1 - w) / 2), y1 - h
        x = int(np.clip(x, 0, max(0, FW - w)))
        y = int(np.clip(y, 0, max(0, FH - h)))
        tile = Image.new('RGBA', (FW, FH), (0, 0, 0, 0))
        tile.paste(small, (x, y))
        strip.paste(tile, (i * FW, 0))
    return strip


def build(looks):
    n = 0
    for look in looks:
        frames = frames_of(keyed(os.path.join(SRC, 'gen_%s.png' % look), look in NO_PINK))
        for piece in PIECES:
            fit(piece, frames[piece]).save(os.path.join(OUT, 'fx_%s_%s.png' % (look, piece)))
            n += 1
    return n


if __name__ == '__main__':
    print('wrote', build(sys.argv[1:] or ['water', 'wind', 'poison', 'void']), 'strips')
