#!/usr/bin/env python3
"""One-time setup for the game-voice skill: checks Python packages, downloads the free Kokoro voice
model (about 340 MB, once per computer), verifies it, and reads a test line.

  python3 setup_voice.py                 # download to the default folder and test
  python3 setup_voice.py --dir D:/models # put the model somewhere else (then set GAME_VOICE_MODELS to it)
  python3 setup_voice.py --check         # only report what's installed

The model is Kokoro-82M (Apache-2.0 license, free for commercial use) by hexgrad, packaged for
ONNX Runtime by the kokoro-onnx project (MIT license). Files come from that project's GitHub releases.
"""
import argparse
import hashlib
import shutil
import sys
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))


def sha256(p):
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def download(url, dest):
    tmp = dest.with_suffix(dest.suffix + ".part")
    with urllib.request.urlopen(url) as r, open(tmp, "wb") as f:
        total = int(r.headers.get("Content-Length") or 0)
        got = 0
        while True:
            chunk = r.read(1 << 20)
            if not chunk:
                break
            f.write(chunk)
            got += len(chunk)
            if total:
                print(f"\r  {dest.name}: {got / 1e6:6.1f} / {total / 1e6:.1f} MB", end="", flush=True)
    print()
    tmp.replace(dest)


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--dir", help="where to keep the model files")
    ap.add_argument("--check", action="store_true")
    a = ap.parse_args()

    ok = True
    v = sys.version_info
    print(f"Python {v.major}.{v.minor}.{v.micro}")
    if not ((3, 10) <= (v.major, v.minor) <= (3, 13)):
        print("  ! kokoro-onnx needs Python 3.10 to 3.13. Install Python 3.12 from python.org and run this with it.")
        ok = False
    missing = []
    for mod, pkg in (("numpy", "numpy"), ("soundfile", "soundfile"), ("kokoro_onnx", "kokoro-onnx")):
        try:
            __import__(mod)
        except Exception:  # noqa: BLE001
            missing.append(pkg)
    if missing:
        py = "python" if sys.platform.startswith("win") else "python3"
        print(f"  ! missing packages: {' '.join(missing)}\n    install with:  {py} -m pip install {' '.join(missing)}")
        ok = False
    else:
        print("  packages: numpy, soundfile, kokoro-onnx OK")

    import voice_engine as ve
    d = Path(a.dir).expanduser() if a.dir else ve.default_model_dir()
    print(f"Model folder: {d}")
    need = []
    for fname in (ve.MODEL_FILE, ve.VOICES_FILE):
        p = d / fname
        if p.exists() and sha256(p) == ve.MODEL_SHA256[fname]:
            print(f"  {fname}: OK")
        else:
            print(f"  {fname}: {'wrong or damaged file' if p.exists() else 'not downloaded yet'}")
            need.append(fname)
    if a.check:
        print("Ready." if ok and not need else "Not ready yet: run this script without --check.")
        return 0 if ok and not need else 1
    if need:
        d.mkdir(parents=True, exist_ok=True)
        free = shutil.disk_usage(d).free / 1e9
        if free < 1:
            print(f"  ! only {free:.1f} GB free in {d}; the model needs about 0.4 GB")
            return 1
        for fname in need:
            try:
                download(ve.MODEL_URLS[fname], d / fname)
            except Exception as e:  # noqa: BLE001
                print(f"  ! download failed for {fname}: {e}\n    You can download it in a browser from:\n    "
                      f"{ve.MODEL_URLS[fname]}\n    and put it in {d}")
                return 1
            got = sha256(d / fname)
            if got != ve.MODEL_SHA256[fname]:
                print(f"  ! {fname} downloaded but its checksum doesn't match (got {got[:12]}...). Delete it and retry.")
                return 1
            print(f"  {fname}: downloaded and verified")
    if not ok:
        return 1
    if a.dir:
        print(f"\nNote: you used a custom folder. Set the environment variable GAME_VOICE_MODELS={d}\n"
              "so the scripts find it (or pass --models to each script).")
    print("\nTest line...")
    import time
    t = time.time()
    kok = ve.load_kokoro(d)
    audio, cues, vis, _ = ve.render_line_audio(kok, "Voice kit online. Ready for the first scene.", "af_heart")
    out = d / "voice_test.ogg"
    ve.write_audio(str(out.with_suffix("")), ve.normalize(audio), "ogg")
    print(f"  rendered {len(audio) / ve.SR:.1f}s of speech in {time.time() - t:.1f}s -> {out}")
    print(f"  lip-sync shapes: {len(vis)} {'(OK)' if len(vis) > 3 else '(missing: old model file?)'}")
    print("\nAll set. Ask Claude Code to voice a cutscene.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
