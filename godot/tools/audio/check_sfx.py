#!/usr/bin/env python3
"""Measures every forged sound: clipping, dead air at the start, loudness against its family, lengths, abrupt ends, DC.
    python godot/tools/audio/check_sfx.py [--sheet out.png name name ...]
--sheet draws a waveform and spectrogram of each named sound, to look over. Exits 1 if any sound fails. Needs numpy, ffmpeg
(and pillow for --sheet). It cannot judge how a sound feels: only listening can."""
from __future__ import annotations

import shutil
import subprocess
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).parent))
import forge_sfx as F  # noqa: E402
import sfx_dsp as D  # noqa: E402


def load(path: Path) -> np.ndarray:
    raw = subprocess.run([shutil.which("ffmpeg"), "-v", "error", "-i", str(path), "-f", "f32le", "-ac", "2", "-ar", str(D.SR), "-"],
                         capture_output=True, check=True).stdout
    return np.frombuffer(raw, "<f4").astype(np.float64).reshape(-1, 2)


def main() -> int:
    F.register_skills(F, F.GODOT)
    problems, stats = [], defaultdict(list)
    total_s, files = 0.0, 0
    for name, (_fn, family, variants, secs) in F.EVENTS.items():
        for v in range(variants):
            file = name if v == 0 else f"{name}__{v + 1}"
            path = F.OUT / f"{file}.ogg"
            if not path.exists():
                problems.append(f"{file}: missing")
                continue
            x = load(path)
            files += 1
            total_s += len(x) / D.SR
            amp = np.abs(x).max(axis=1)
            peak = 20 * np.log10(amp.max() + 1e-12)
            onset = np.argmax(amp > amp.max() * 10 ** (-30 / 20)) / D.SR
            level = D.loudness(x)
            end = 20 * np.log10(np.abs(x[-D.n_of(0.004):]).max() + 1e-12)
            low = np.abs(np.fft.rfft(x.mean(axis=1))) ** 2
            f = np.fft.rfftfreq(len(x), 1 / D.SR)
            stats[family].append((level, len(x) / D.SR, onset, low[f < 150].sum() / (low.sum() + 1e-12)))
            if peak > -0.2:
                problems.append(f"{file}: peak {peak:.1f} dBFS")
            if abs(level - F.LEVEL[family]) > 3.0:
                problems.append(f"{file}: loudness {level:.1f}, family {family} wants {F.LEVEL[family]}")
            if end > -34:
                problems.append(f"{file}: ends abruptly ({end:.1f} dB)")
            if len(x) / D.SR > secs + 0.05:
                problems.append(f"{file}: {len(x) / D.SR:.2f} s, limit {secs}")
            if abs(float(x.mean())) > 0.004:
                problems.append(f"{file}: DC offset")
            # a hit must speak at once; swells and slides are allowed to build
            if family in ("impact", "impact_big", "hit", "hit_big", "ui", "hover", "tick", "step") and onset > 0.09 \
                    and not name.startswith(("hit_void", "fire_burn")):
                problems.append(f"{file}: starts late ({onset * 1000:.0f} ms)")
    print(f"{files} files, {total_s / 60:.1f} minutes")
    print(f"{'family':12s} {'files':>5s} {'loudness':>16s} {'length s':>12s} {'onset ms':>9s} {'<150 Hz':>8s}")
    for fam, rows in sorted(stats.items()):
        a = np.array(rows)
        print(f"{fam:12s} {len(rows):5d} {a[:, 0].min():7.1f} .. {a[:, 0].max():6.1f} {a[:, 1].min():5.2f}..{a[:, 1].max():4.2f} "
              f"{np.median(a[:, 2]) * 1000:9.0f} {np.median(a[:, 3]) * 100:7.0f}%")
    if "--sheet" in sys.argv:
        i = sys.argv.index("--sheet")
        sheet(Path(sys.argv[i + 1]), sys.argv[i + 2:])
    for p in problems:
        print("PROBLEM", p)
    print(f"{len(problems)} problems")
    return 1 if problems else 0


def sheet(out: Path, names: list) -> None:
    from PIL import Image, ImageDraw

    cw, ch, cols = 380, 170, 4
    img = Image.new("RGB", (cw * cols, ch * ((len(names) + cols - 1) // cols)), (16, 16, 22))
    draw = ImageDraw.Draw(img)
    for k, name in enumerate(names):
        x = load(F.OUT / f"{name}.ogg").mean(axis=1)
        ox, oy = (k % cols) * cw, (k // cols) * ch
        draw.text((ox + 6, oy + 3), f"{name}  {len(x) / D.SR:.2f}s", fill=(235, 225, 200))
        w = cw - 12
        for px, seg in enumerate(np.array_split(x, w)):
            if len(seg):
                top = float(np.abs(seg).max())
                draw.line([(ox + 6 + px, oy + 40 - top * 24), (ox + 6 + px, oy + 40 + top * 24)], fill=(120, 190, 255))
        n = 1024
        pad = np.pad(x, (n // 2, n))
        step = max(1, len(x) // w)
        frames = [np.abs(np.fft.rfft(pad[i:i + n] * np.hanning(n))) for i in range(0, len(x), step)][:w]
        spec = 20 * np.log10(np.array(frames).T + 1e-6)
        freqs = np.fft.rfftfreq(n, 1 / D.SR)
        rows = np.geomspace(40, 18000, 98)[::-1]
        pic = np.array([[np.interp(rows, freqs, col)] for col in spec.T])[:, 0, :].T
        pic = np.clip((pic - (pic.max() - 70)) / 70, 0, 1)
        rgb = np.stack([pic ** 0.8 * 255, pic ** 1.8 * 210, 40 + pic ** 3 * 120], axis=2).astype(np.uint8)
        img.paste(Image.fromarray(rgb), (ox + 6, oy + 68))
    img.save(out)


if __name__ == "__main__":
    sys.exit(main())
