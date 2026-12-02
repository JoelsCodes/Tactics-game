#!/usr/bin/env python3
"""Audition voices: hear one line read by several voices, to cast a character.

  python3 audition.py --list                                   # all voices with grades
  python3 audition.py "Stand down, soldier." --male            # every male English voice
  python3 audition.py "Stand down." --voices am_fenrir,bm_george --pitch -2 --filter ps2
  python3 audition.py "Hello." --voices "af_heart:0.6+bf_emma:0.4"   # try a blend (a new voice)

Writes one file per voice to --out (default voice_auditions/) and, unless --no-reel, one
"reel" file where a narrator announces each voice's number before it reads the line.
"""
import argparse
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import numpy as np  # noqa: E402

import fx  # noqa: E402
import voice_engine as ve  # noqa: E402


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("text", nargs="?")
    ap.add_argument("--list", action="store_true")
    ap.add_argument("--voices", help="comma list; a blend uses + inside one entry, e.g. af_heart:0.6+bf_emma:0.4")
    ap.add_argument("--male", action="store_true")
    ap.add_argument("--female", action="store_true")
    ap.add_argument("--accent", choices=["US", "UK"])
    ap.add_argument("--min-grade", default="D", help="skip voices graded below this (A..F); default D")
    ap.add_argument("--speed", type=float, default=1.0)
    ap.add_argument("--pitch", type=float, default=0.0)
    ap.add_argument("--emotion", default="neutral", choices=list(ve.EMOTIONS))
    ap.add_argument("--filter", help="comma list of filters, e.g. radio or ps2,room")
    ap.add_argument("--out", default="voice_auditions")
    ap.add_argument("--no-reel", action="store_true")
    ap.add_argument("--models")
    a = ap.parse_args()

    if a.list:
        print(f"{'voice':<12} {'accent':<6} {'sex':<7} grade  character")
        for n, (acc, sex, g, desc) in ve.VOICES.items():
            print(f"{n:<12} {acc:<6} {sex:<7} {g:<5}  {desc}")
        print("\nOther languages (lower quality): es: ef_dora em_alex em_santa | fr: ff_siwis | it: if_sara im_nicola |"
              " pt-br: pf_dora pm_alex pm_santa | hi: hf_alpha hf_beta hm_omega hm_psi")
        print("Filters:", ", ".join(f"{k} ({v})" for k, v in fx.describe().items()))
        print("Emotions:", ", ".join(ve.EMOTIONS))
        return 0
    if not a.text:
        ap.error("give a line of text to read (or --list)")

    order = "A A- B+ B B- C+ C C- D+ D D- F+ F".split()
    cutoff = order.index(a.min_grade) if a.min_grade in order else order.index("D")
    if a.voices:
        voices = [v.strip() for v in a.voices.split(",") if v.strip()]
    else:
        voices = [n for n, (acc, sex, g, _) in ve.VOICES.items()
                  if (not a.male or sex == "male") and (not a.female or sex == "female")
                  and (not a.accent or acc == a.accent) and order.index(g) <= cutoff]
    try:
        kok = ve.load_kokoro(a.models)
    except ve.VoiceError as e:
        print("ERROR:", e)
        return 3
    emo = ve.EMOTIONS[a.emotion]
    filters = [f for f in (a.filter or "").split(",") if f]
    out = Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    reel, done = [], []
    for i, v in enumerate(voices, 1):
        try:
            audio, _, _, _ = ve.render_line_audio(kok, a.text, v, speed=a.speed * emo["speed"],
                                                  pitch=a.pitch + emo["pitch"])
        except Exception as e:  # noqa: BLE001
            print(f"  skip {v}: {e}")
            continue
        audio = ve.normalize(audio, -20 + emo["gain"])
        if emo["filter"] == "drive":
            audio = ve.drive(audio)
        elif emo["filter"]:
            audio = fx.apply(audio, ve.SR, [emo["filter"]])
        audio = ve.normalize(fx.apply(audio, ve.SR, filters), -20 + emo["gain"])
        audio = ve.fade(audio)
        fname = f"{i:02d}_" + v.replace(":", "-").replace("+", "_")
        ve.write_audio(str(out / fname), audio, "ogg")
        meta = ve.VOICES.get(v)
        print(f"  {i:2d}. {v:<28} {meta[2] + ' ' + meta[3] if meta else ''}")
        done.append({"number": i, "voice": v, "file": fname + ".ogg"})
        if not a.no_reel:
            label, _, _, _ = ve.render_line_audio(kok, f"Number {i}.", "bm_fable", speed=1.05)
            reel += [ve.normalize(label, -24), np.zeros(int(0.3 * ve.SR), np.float32), audio,
                     np.zeros(int(0.8 * ve.SR), np.float32)]
    files = []
    if reel:
        files = ve.write_audio(str(out / "reel"), ve.limit(np.concatenate(reel)), "ogg")
    (out / "auditions.json").write_text(json.dumps({"text": a.text, "pitch": a.pitch, "speed": a.speed,
                                                    "emotion": a.emotion, "filter": filters, "voices": done},
                                                   indent=1), encoding="utf-8")
    print(json.dumps({"ok": True, "folder": str(out), "voices": len(done), "reel": files[0] if files else None}))
    return 0


if __name__ == "__main__":
    sys.exit(main())
