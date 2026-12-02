#!/usr/bin/env python3
"""Render a cutscene script (JSON) to voiced lines + a manifest the game loads.

  python3 render_scene.py scenes/intro.json --out voice            # render
  python3 render_scene.py scenes/intro.json --check                # validate only, no audio
  python3 render_scene.py scenes/intro.json --out voice --only 3,4 # re-render some lines

Output in <out>/<scene>/:
  <scene>_<id>_<who>.ogg     one file per line
  <scene>.json               manifest: timing, subtitles, lip-sync shapes, files
  <scene>.srt / .vtt         subtitles for the whole scene
  <scene>_full.ogg           whole scene mixed on its timeline, to listen to
"""
import argparse
import json
import re
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import numpy as np  # noqa: E402

import fx  # noqa: E402
import voice_engine as ve  # noqa: E402

LINE_KEYS = {"id", "who", "text", "subtitle", "emotion", "speed", "pitch", "gain", "filter", "voice", "lang",
             "pause_before", "pause_after", "phonemes", "note", "pronounce"}
CAST_KEYS = {"voice", "name", "speed", "pitch", "gain", "filter", "lang", "emotion", "color", "note"}
TOP_KEYS = {"scene", "title", "defaults", "cast", "lines", "pronounce", "note"}
DEFAULT_KEYS = {"speed", "gap", "sentence_gap", "filter", "loudness", "format", "rate"}


def slug(s):
    return re.sub(r"[^a-z0-9]+", "_", str(s).lower()).strip("_") or "x"


def as_list(f):
    if not f:
        return []
    return [f] if isinstance(f, str) else list(f)


def validate(scene):
    errs, warns = [], []
    for k in scene:
        if k not in TOP_KEYS:
            warns.append(f"unknown top-level key '{k}'")
    if "scene" not in scene:
        errs.append("missing \"scene\" (a short name like \"reactor_breach\")")
    cast = scene.get("cast") or {}
    lines = scene.get("lines") or []
    if not cast:
        errs.append("\"cast\" is empty")
    if not lines:
        errs.append("\"lines\" is empty")
    for k in (scene.get("defaults") or {}):
        if k not in DEFAULT_KEYS:
            warns.append(f"unknown key in defaults: '{k}'")
    for f in as_list((scene.get("defaults") or {}).get("filter")):
        if f not in fx.FILTERS:
            errs.append(f"defaults.filter: unknown filter '{f}' (options: {', '.join(fx.FILTERS)})")

    def check_voice(where, v):
        try:
            for n, _ in ve.parse_voice(v):
                if not ve.known_voice(n):
                    errs.append(f"{where}: unknown voice '{n}' (run audition.py --list)")
                elif n in ve.VOICES and ve.VOICES[n][2] in ("D-", "F+", "F"):
                    warns.append(f"{where}: voice '{n}' is graded {ve.VOICES[n][2]}; fine for extras, weak for a lead")
        except Exception as e:  # noqa: BLE001
            errs.append(f"{where}: {e}")

    for who, c in cast.items():
        if not isinstance(c, dict) or "voice" not in c:
            errs.append(f"cast '{who}': needs at least {{\"voice\": ...}}")
            continue
        for k in c:
            if k not in CAST_KEYS:
                warns.append(f"cast '{who}': unknown key '{k}'")
        check_voice(f"cast '{who}'", c["voice"])
        for f in as_list(c.get("filter")):
            if f not in fx.FILTERS:
                errs.append(f"cast '{who}': unknown filter '{f}'")
        if c.get("emotion") and c["emotion"] not in ve.EMOTIONS:
            errs.append(f"cast '{who}': unknown emotion '{c['emotion']}'")
    seen = set()
    for i, ln in enumerate(lines):
        where = f"line {i + 1}"
        if not isinstance(ln, dict):
            errs.append(f"{where}: must be an object")
            continue
        for k in ln:
            if k not in LINE_KEYS:
                warns.append(f"{where}: unknown key '{k}'")
        who = ln.get("who")
        if who not in cast:
            errs.append(f"{where}: who='{who}' is not in the cast")
        if not str(ln.get("text", "")).strip() and not ln.get("phonemes"):
            errs.append(f"{where}: empty text")
        lid = str(ln.get("id", f"{i + 1:02d}"))
        if lid in seen:
            errs.append(f"{where}: duplicate id '{lid}'")
        seen.add(lid)
        if ln.get("emotion") and ln["emotion"] not in ve.EMOTIONS:
            errs.append(f"{where}: unknown emotion '{ln['emotion']}' (options: {', '.join(ve.EMOTIONS)})")
        for f in as_list(ln.get("filter")):
            if f not in fx.FILTERS:
                errs.append(f"{where}: unknown filter '{f}'")
        if "voice" in ln:
            check_voice(where, ln["voice"])
        _, tw = ve.split_segments(str(ln.get("text", "")))
        warns += [f"{where}: {w}" for w in tw]
        txt = ve.subtitle_text(str(ln.get("text", "")))
        if len(txt) > 260:
            warns.append(f"{where}: {len(txt)} characters; consider splitting into two lines for pacing and subtitles")
        if re.search(r"\([^)]*\)|\*[^*]+\*", txt):
            warns.append(f"{where}: text in (brackets) or *asterisks* will be read aloud; use \"note\" or [tags] for stage directions")
        if re.search(r"[A-Z]{4,}", txt):
            warns.append(f"{where}: ALL CAPS words may be spelled out letter by letter; use the \"shout\" emotion instead")
    return errs, warns


def resolve(scene, ln, idx):
    d = scene.get("defaults") or {}
    c = scene["cast"][ln["who"]]
    emo_name = ln.get("emotion") or c.get("emotion") or "neutral"
    emo = ve.EMOTIONS[emo_name]
    speed = float(d.get("speed", 1.0)) * float(c.get("speed", 1.0)) * float(ln.get("speed", 1.0)) * emo["speed"]
    pitch = float(c.get("pitch", 0.0)) + float(ln.get("pitch", 0.0)) + emo["pitch"]
    gain = float(c.get("gain", 0.0)) + float(ln.get("gain", 0.0)) + emo["gain"]
    filters = as_list(c.get("filter")) + as_list(ln.get("filter"))
    pron = dict(scene.get("pronounce") or {})
    pron.update(ln.get("pronounce") or {})
    return dict(
        id=str(ln.get("id", f"{idx + 1:02d}")), who=ln["who"], name=c.get("name", ln["who"]),
        voice=ln.get("voice", c["voice"]), lang=ln.get("lang", c.get("lang")),
        text=str(ln.get("text", "")), subtitle=ln.get("subtitle"), phonemes=ln.get("phonemes"),
        emotion=emo_name, emo_filter=emo["filter"], speed=speed, pitch=pitch, gain=gain, filters=filters,
        pronounce=pron, pause_before=float(ln.get("pause_before", 0.0)),
        pause_after=ln.get("pause_after"))


def estimate_seconds(text, speed):
    words = len(ve.subtitle_text(text).split())
    tags = ve.split_segments(text)[0]
    return words / 2.7 / max(speed, 0.3) + sum(p for _, p in tags)


def fmt_ts(t, sep=","):
    t = max(t, 0)
    h, r = divmod(t, 3600)
    m, s = divmod(r, 60)
    return f"{int(h):02d}:{int(m):02d}:{int(s):02d}{sep}{int(round((s - int(s)) * 1000)) % 1000:03d}"


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("scene")
    ap.add_argument("--out", default="voice", help="output folder (a subfolder per scene is made)")
    ap.add_argument("--check", action="store_true", help="validate and estimate timing only")
    ap.add_argument("--only", help="comma list of line ids to re-render (others are reused from the last manifest)")
    ap.add_argument("--format", choices=["ogg", "wav", "both"], help="default: ogg (or defaults.format)")
    ap.add_argument("--rate", type=int, help="output sample rate; default 24000 (the model's own). 44100/48000 if your engine needs it")
    ap.add_argument("--models", help="folder holding kokoro-v1.0.onnx and voices-v1.0.bin")
    ap.add_argument("--no-cache", action="store_true", help="re-synthesize everything")
    ap.add_argument("--no-full", action="store_true", help="skip the whole-scene preview mix")
    ap.add_argument("--seed", type=int, default=7)
    a = ap.parse_args()

    path = Path(a.scene)
    try:
        scene = json.loads(path.read_text(encoding="utf-8"))
    except json.JSONDecodeError as e:
        print(f"ERROR: {path} is not valid JSON: {e}")
        return 2
    errs, warns = validate(scene)
    for w in warns:
        print("warning:", w)
    if errs:
        for e in errs:
            print("ERROR:", e)
        return 2

    d = scene.get("defaults") or {}
    gap_default = float(d.get("gap", 0.35))
    sentence_gap = float(d.get("sentence_gap", 0.28))
    master = as_list(d.get("filter"))
    loud = float(d.get("loudness", -20.0))
    fmt = a.format or d.get("format", "ogg")
    rate = int(a.rate or d.get("rate", ve.SR))
    name = slug(scene["scene"])
    lines = [resolve(scene, ln, i) for i, ln in enumerate(scene["lines"])]

    if a.check:
        t = 0.0
        for L in lines:
            est = estimate_seconds(L["text"], L["speed"])
            t += L["pause_before"]
            print(f"  {L['id']:>4} {L['name'][:12]:<12} ~{est:4.1f}s  [{L['emotion']}] {ve.subtitle_text(L['text'])[:70]}")
            t += est + (gap_default if L["pause_after"] is None else float(L["pause_after"]))
        print(json.dumps({"ok": True, "scene": name, "lines": len(lines), "estimated_seconds": round(t, 1),
                          "warnings": len(warns)}))
        return 0

    try:
        kok = ve.load_kokoro(a.models)
    except ve.VoiceError as e:
        print("ERROR:", e)
        return 3

    out = Path(a.out) / name
    out.mkdir(parents=True, exist_ok=True)
    cache = None if a.no_cache else Path(a.out) / ".voice_cache"
    only = set(s.strip() for s in a.only.split(",")) if a.only else None
    old = {}
    mf_path = out / f"{name}.json"
    if only and mf_path.exists():
        for e in json.loads(mf_path.read_text(encoding="utf-8")).get("lines", []):
            old[e["id"]] = e

    t0 = time.time()
    entries, line_audio, all_warns = [], [], list(warns)
    for i, L in enumerate(lines):
        base = f"{name}_{slug(L['id'])}_{slug(L['who'])}"
        reuse = only is not None and L["id"] not in only and L["id"] in old
        if reuse:
            import soundfile as sf
            prev = old[L["id"]]
            f0 = out / prev["file"]
            audio, sr = sf.read(str(f0), dtype="float32")
            if sr != ve.SR:
                audio = fx.resample(audio, sr, ve.SR)
            cues, vis = prev["cues"], prev["visemes"]
            ve.write_audio(str(out / base), audio, fmt, rate)  # keep format and sample rate consistent
        else:
            spoken = ve.apply_pronounce(L["text"], L["pronounce"])
            try:
                audio, cues, vis, w = ve.render_line_audio(
                    kok, spoken, L["voice"], speed=L["speed"], pitch=L["pitch"], lang=L["lang"],
                    sentence_gap=sentence_gap, phonemes=L["phonemes"], cache_dir=cache)
            except ve.VoiceError as e:
                print(f"ERROR line {L['id']}: {e}")
                return 2
            all_warns += [f"line {L['id']}: {x}" for x in w]
            # subtitles show the original spelling, not the pronunciation respelling
            if L["pronounce"] and not L["phonemes"]:
                orig_sents = []
                for seg, _ in ve.split_segments(L["text"])[0]:
                    orig_sents += [ve.subtitle_text(s) for s in ve.split_sentences(seg)]
                if len(orig_sents) == len(cues):
                    cues = [[s, e, o] for (s, e, _), o in zip(cues, orig_sents)]
            if L["subtitle"]:
                cues = [[cues[0][0] if cues else 0.0, cues[-1][1] if cues else len(audio) / ve.SR, L["subtitle"]]]
            audio = ve.normalize(audio, loud + L["gain"])
            if L["emo_filter"] == "drive":
                audio = ve.normalize(ve.drive(audio, 2.2), loud + L["gain"])
            elif L["emo_filter"]:
                audio = fx.apply(audio, ve.SR, [L["emo_filter"]], seed=a.seed + i)
            n_before = len(audio)
            audio = fx.apply(audio, ve.SR, L["filters"] + master, seed=a.seed + i)
            # filters like radio add a click before the voice: shift timing to match
            lead = 0.0
            if "radio" in L["filters"] + master:
                lead = 0.09
            if lead:
                cues = [[s + lead, e + lead, t] for s, e, t in cues]
                vis = [[0.0, "X"]] + [[t + lead, sh] for t, sh in vis[1:]] if vis else vis
            audio = ve.limit(audio * (10 ** ((loud + L["gain"]) / 20) / max(ve.speech_rms(audio), 1e-9)), -1.0) \
                if L["filters"] + master else audio
            audio = ve.trim_tail(audio)
            audio = ve.fade(audio)
            files = ve.write_audio(str(out / base), audio, fmt, rate)
            print(f"  {L['id']:>4} {L['name'][:12]:<12} {len(audio) / ve.SR:5.2f}s  {Path(files[-1]).name}")
            cues = [[round(s, 3), round(e, 3), t] for s, e, t in cues]
        dur = len(audio) / ve.SR
        ext = "ogg" if fmt in ("ogg", "both") else "wav"
        entries.append(dict(
            id=L["id"], who=L["who"], name=L["name"], text=" ".join(c[2] for c in cues) or ve.subtitle_text(L["text"]),
            file=f"{base}.{ext}", **({"file_wav": f"{base}.wav"} if fmt == "both" else {}),
            duration=round(dur, 3), emotion=L["emotion"], cues=cues, visemes=vis,
            pause_before=L["pause_before"],
            pause_after=gap_default if L["pause_after"] is None else float(L["pause_after"])))
        line_audio.append(audio)

    # timeline
    t = 0.0
    for e in entries:
        t = max(t + e["pause_before"], 0.0)
        e["start"] = round(t, 3)
        e["end"] = round(t + e["duration"], 3)
        t = e["end"] + e["pause_after"]
    total = max((e["end"] for e in entries), default=0.0) + 0.5

    cast_info = {}
    for who, c in scene["cast"].items():
        cast_info[who] = {k: c[k] for k in ("name", "voice", "color") if k in c}
        cast_info[who].setdefault("name", who)
    manifest = {
        "scene": name, "title": scene.get("title", scene["scene"]), "format_version": 1,
        "sample_rate": rate, "duration": round(total, 3), "cast": cast_info,
        "mouth_shapes": "Rhubarb-style A-H,X; 'visemes' are [time_in_line_seconds, shape] pairs, each held until the next",
        "mouth_open": ve.MOUTH_OPEN,
        "lines": [{k: e[k] for k in ("id", "who", "name", "text", "file", "file_wav", "start", "end", "duration",
                                      "pause_after", "emotion", "cues", "visemes") if k in e} for e in entries],
    }
    mf_path.write_text(json.dumps(manifest, indent=1, ensure_ascii=False), encoding="utf-8")

    srt, vtt = [], ["WEBVTT", ""]
    n = 0
    for e in entries:
        for s, en, txt in e["cues"]:
            n += 1
            label = f"{e['name']}: {txt}"
            srt += [str(n), f"{fmt_ts(e['start'] + s)} --> {fmt_ts(e['start'] + en)}", label, ""]
            vtt += [f"{fmt_ts(e['start'] + s, '.')} --> {fmt_ts(e['start'] + en, '.')}", label, ""]
    (out / f"{name}.srt").write_text("\n".join(srt), encoding="utf-8")
    (out / f"{name}.vtt").write_text("\n".join(vtt), encoding="utf-8")

    outputs = [str(mf_path), str(out / f"{name}.srt"), str(out / f"{name}.vtt")]
    if not a.no_full:
        mix = np.zeros(int(total * ve.SR) + 1, np.float32)
        for e, au in zip(entries, line_audio):
            s = int(e["start"] * ve.SR)
            mix[s:s + len(au)] += au[: len(mix) - s]
        mix = ve.limit(mix, -1.0)
        outputs += ve.write_audio(str(out / f"{name}_full"), mix, "ogg", rate)

    print(json.dumps({"ok": True, "scene": name, "folder": str(out), "lines": len(entries),
                      "duration": round(total, 2), "render_seconds": round(time.time() - t0, 1),
                      "files": outputs, "warnings": all_warns}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
