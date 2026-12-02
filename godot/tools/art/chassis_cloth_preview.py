"""Previews the chassis clothing recolour (Dec 2026) on each party sheet, exactly as shaders/cloth_recolor.gdshaderinc does it, so the cloth
bands in data/chassis_cloth.json can be tuned by eye: a sheet of rows (one per character), columns = original, then each chassis colour, for
the front, side and back idle frames.  python chassis_cloth_preview.py out.png [sheet ...]"""
import colorsys, json, sys
from pathlib import Path
from PIL import Image

ROOT = Path(__file__).resolve().parents[2]
CFG = json.loads((ROOT / "data/chassis_cloth.json").read_text(encoding="utf-8"))
TARGETS = ["#3c64be", "#8c46be", "#46964f", "#be3246", "#c8a45c"]  # knight, mage, scout, hexer, crown


def hexrgb(h):
    n = int(h[1:], 16)
    return ((n >> 16) / 255, ((n >> 8) & 255) / 255, (n & 255) / 255)


def in_band(h, lo, hi):
    return lo <= h <= hi if lo <= hi else (h >= lo or h <= hi)


def recolour(im, band, target):
    th, ts, tv = colorsys.rgb_to_hsv(*hexrgb(target))
    out = im.copy()
    px = out.load()
    for y in range(out.height):
        for x in range(out.width):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            h, s, v = colorsys.rgb_to_hsv(r / 255, g / 255, b / 255)
            for bd in band:
                if in_band(h, bd["lo"], bd["hi"]) and s >= bd["smin"] and bd.get("vmin", 0) <= v <= bd.get("vmax", 1):
                    ns = min(1.0, max(0.0, s * 0.35 + ts * 0.75))
                    nv = v * (0.82 + 0.3 * tv)
                    rr, gg, bb = colorsys.hsv_to_rgb(th, ns, min(1.0, nv))
                    px[x, y] = (int(rr * 255), int(gg * 255), int(bb * 255), a)
                    break
    return out


def frame(sheet, d):
    base = ROOT / "assets/characters" / sheet / "animations/idle"
    for f in [f"idle_{d}_0.png"]:
        if (base / f).exists():
            return Image.open(base / f).convert("RGBA")
    return None


if __name__ == "__main__":
    out = sys.argv[1]
    sheets = sys.argv[2:] or list(CFG["sheets"])
    rows = []
    for s in sheets:
        band = CFG["sheets"].get(s, {}).get("bands", [])
        cells = []
        for d in ["s", "e", "n"]:
            im = frame(s, d)
            if im is None:
                continue
            cells.append(im)
            for t in TARGETS:
                cells.append(recolour(im, band, t) if band else im)
        rows.append(cells)
    cw = max(c.width for r in rows for c in r)
    ch = max(c.height for r in rows for c in r)
    n = max(len(r) for r in rows)
    sheet = Image.new("RGBA", (cw * n, ch * len(rows)), (36, 36, 44, 255))
    for j, r in enumerate(rows):
        for i, c in enumerate(r):
            sheet.alpha_composite(c, (i * cw, j * ch))
    sheet = sheet.resize((sheet.width * 2, sheet.height * 2), Image.NEAREST)
    sheet.save(out)
    print(out, sheet.size)
