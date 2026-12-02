"""Shared engine for the game-voice skill: Kokoro TTS + pitch, emotion presets, lip-sync shapes, loudness.

Free and offline. Kokoro-82M (Apache-2.0) via the kokoro-onnx package (MIT), on CPU.
"""
import hashlib
import json
import os
import re
import sys
from pathlib import Path

import numpy as np

import fx

SR = 24000
MODEL_FILE = "kokoro-v1.0.onnx"
VOICES_FILE = "voices-v1.0.bin"
# Release "model-files-v1.1" of thewh1teagle/kokoro-onnx: this export also reports phoneme timings (for lip sync).
MODEL_URLS = {
    MODEL_FILE: "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.1/kokoro-v1.0.onnx",
    VOICES_FILE: "https://github.com/thewh1teagle/kokoro-onnx/releases/download/model-files-v1.1/voices-v1.0.bin",
}
MODEL_SHA256 = {
    MODEL_FILE: "beb0d1848dee9a49da392cc3df26958d46cfa35d321edf434f52949153f0df3a",
    VOICES_FILE: "bca610b8308e8d99f32e6fe4197e7ec01679264efed0cac9140fe9c29f1fbf7d",
}

# English voices with the quality grade from Kokoro's own VOICES.md (A best .. F weakest).
VOICES = {
    # American female
    "af_heart": ("US", "female", "A", "warm, expressive; the best voice"),
    "af_bella": ("US", "female", "A-", "bright, lively young woman"),
    "af_nicole": ("US", "female", "B-", "soft, breathy, close-mic"),
    "af_aoede": ("US", "female", "C+", "gentle, light"),
    "af_kore": ("US", "female", "C+", "clear, confident"),
    "af_sarah": ("US", "female", "C+", "calm, mature"),
    "af_alloy": ("US", "female", "C", "neutral, even"),
    "af_nova": ("US", "female", "C", "crisp, assistant-like"),
    "af_sky": ("US", "female", "C-", "airy, youthful"),
    "af_jessica": ("US", "female", "D", "casual"),
    "af_river": ("US", "female", "D", "low-key"),
    # American male
    "am_michael": ("US", "male", "C+", "steady, everyman hero"),
    "am_fenrir": ("US", "male", "C+", "deep, rough, gruff"),
    "am_puck": ("US", "male", "C+", "playful, youthful"),
    "am_echo": ("US", "male", "D", "smooth, light"),
    "am_eric": ("US", "male", "D", "plain, reporter-like"),
    "am_liam": ("US", "male", "D", "young, friendly"),
    "am_onyx": ("US", "male", "D", "deep, slow"),
    "am_santa": ("US", "male", "D-", "jolly old man"),
    "am_adam": ("US", "male", "F+", "flat; avoid for leads"),
    # British female
    "bf_emma": ("UK", "female", "B-", "polished, composed"),
    "bf_isabella": ("UK", "female", "C", "warm, refined"),
    "bf_alice": ("UK", "female", "D", "brisk"),
    "bf_lily": ("UK", "female", "D", "young, soft"),
    # British male
    "bm_fable": ("UK", "male", "C", "storyteller, narrator"),
    "bm_george": ("UK", "male", "C", "older, authoritative"),
    "bm_lewis": ("UK", "male", "D+", "deep, measured"),
    "bm_daniel": ("UK", "male", "D", "soft-spoken"),
}
# Other languages Kokoro ships (lower quality; first letter = language).
LANG_BY_PREFIX = {"a": "en-us", "b": "en-gb", "e": "es", "f": "fr-fr", "h": "hi", "i": "it", "p": "pt-br",
                  "j": "ja", "z": "cmn"}

# Emotion presets. Kokoro can't act on command, so these nudge delivery (pace, pitch, loudness, colour).
# Most of the emotion comes from the words and punctuation you write.
EMOTIONS = {
    "neutral":  dict(speed=1.00, pitch=0.0, gain=0, filter=None),
    "calm":     dict(speed=0.93, pitch=-0.3, gain=-1, filter=None),
    "warm":     dict(speed=0.95, pitch=0.0, gain=0, filter=None),
    "sad":      dict(speed=0.86, pitch=-0.8, gain=-3, filter=None),
    "tired":    dict(speed=0.85, pitch=-0.6, gain=-3, filter=None),
    "serious":  dict(speed=0.94, pitch=-0.5, gain=0, filter=None),
    "menacing": dict(speed=0.88, pitch=-1.2, gain=0, filter=None),
    "urgent":   dict(speed=1.12, pitch=0.3, gain=1, filter=None),
    "excited":  dict(speed=1.10, pitch=0.9, gain=2, filter=None),
    "happy":    dict(speed=1.05, pitch=0.6, gain=1, filter=None),
    "playful":  dict(speed=1.06, pitch=0.6, gain=1, filter=None),
    "scared":   dict(speed=1.08, pitch=0.8, gain=-1, filter=None),
    "angry":    dict(speed=1.07, pitch=-0.3, gain=3, filter="drive"),
    "shout":    dict(speed=1.04, pitch=0.6, gain=4, filter="drive"),
    "quiet":    dict(speed=0.92, pitch=0.0, gain=-7, filter="airy"),
    "whisper":  dict(speed=0.90, pitch=0.0, gain=-9, filter="airy"),
    "dying":    dict(speed=0.80, pitch=-1.0, gain=-5, filter="airy"),
}

# Lip sync: Rhubarb-style mouth shapes, the de-facto standard for 2D games.
# A=closed (M B P)  B=slightly open, teeth (most consonants, EE)  C=open (EH AE AH)  D=wide open (AA)
# E=rounded (AO ER)  F=puckered (OO W)  G=teeth on lip (F V)  H=tongue up (L)  X=rest
MOUTH_OPEN = {"X": 0.0, "A": 0.0, "B": 0.25, "C": 0.6, "D": 1.0, "E": 0.5, "F": 0.35, "G": 0.2, "H": 0.4}
_VISEME = {}
for chars, shape in (("mbp", "A"), ("fv", "G"), ("l", "H"), ("wʍ", "F"), ("uʊ", "F"),
                     ("ɔoɒɚɝ", "E"), ("ɑaɐ", "D"), ("ɛæeʌəɜ", "C"),
                     ("iɪjyʏkgtdnszʃʒθðhŋɹrʔçxɾʧʤɡ", "B")):
    for c in chars:
        _VISEME[c] = shape


class VoiceError(Exception):
    pass


# ---------------- model location ----------------

def default_model_dir():
    if os.environ.get("GAME_VOICE_MODELS"):
        return Path(os.environ["GAME_VOICE_MODELS"]).expanduser()
    if sys.platform.startswith("win"):
        base = Path(os.environ.get("LOCALAPPDATA", Path.home() / "AppData" / "Local"))
        return base / "game-voice-kit" / "models"
    return Path.home() / ".cache" / "game-voice-kit" / "models"


def find_model_dir(explicit=None):
    cands = []
    if explicit:
        cands.append(Path(explicit).expanduser())
    cands.append(default_model_dir())
    cands.append(Path(__file__).resolve().parent.parent / "models")
    cands.append(Path.cwd() / "models" / "voice")
    for c in cands:
        if (c / MODEL_FILE).exists() and (c / VOICES_FILE).exists():
            return c
    raise VoiceError(
        "Voice model not found. Run the one-time setup:\n  python3 "
        f"{Path(__file__).resolve().parent / 'setup_voice.py'}\n(looked in: "
        + ", ".join(str(c) for c in cands) + ")")


_KOKORO = {}


def load_kokoro(model_dir=None):
    d = find_model_dir(model_dir)
    if str(d) not in _KOKORO:
        try:
            from kokoro_onnx import Kokoro
        except ImportError:
            raise VoiceError("Missing Python package. Install with:\n  python3 -m pip install kokoro-onnx soundfile numpy")
        _KOKORO[str(d)] = Kokoro(str(d / MODEL_FILE), str(d / VOICES_FILE))
    return _KOKORO[str(d)]


# ---------------- voices ----------------

def parse_voice(spec):
    """'af_heart' or 'af_heart:0.7+af_bella:0.3' (blend) or {'af_heart': 0.7, 'af_bella': 0.3}.
    Returns a list of (voice, weight) with weights summing to 1."""
    if isinstance(spec, dict):
        parts = list(spec.items())
    else:
        parts = []
        for p in re.split(r"[+,]", str(spec)):
            p = p.strip()
            if not p:
                continue
            if ":" in p:
                n, w = p.split(":", 1)
                parts.append((n.strip(), float(w)))
            else:
                parts.append((p, 1.0))
    if not parts:
        raise VoiceError(f"empty voice '{spec}'")
    tot = sum(w for _, w in parts)
    if tot <= 0:
        raise VoiceError(f"voice weights must be positive: '{spec}'")
    return [(n, w / tot) for n, w in parts]


OTHER_VOICES = {"ef_dora", "em_alex", "em_santa", "ff_siwis", "hf_alpha", "hf_beta", "hm_omega", "hm_psi",
                "if_sara", "im_nicola", "jf_alpha", "jf_gongitsune", "jf_nezumi", "jf_tebukuro", "jm_kumo",
                "pf_dora", "pm_alex", "pm_santa", "zf_xiaobei", "zf_xiaoni", "zf_xiaoxiao", "zf_xiaoyi",
                "zm_yunjian", "zm_yunxi", "zm_yunxia", "zm_yunyang"}


def known_voice(name):
    return name in VOICES or name in OTHER_VOICES


def voice_lang(parts, explicit=None):
    if explicit:
        return explicit
    return LANG_BY_PREFIX.get(parts[0][0][0], "en-us")


def voice_style(kokoro, parts):
    if len(parts) == 1:
        return parts[0][0]
    style = None
    for n, w in parts:
        s = kokoro.get_voice_style(n) * w
        style = s if style is None else style + s
    return style.astype(np.float32)


# ---------------- text ----------------

TAG_RE = re.compile(r"\[([^\]]*)\]")


def apply_pronounce(text, pronounce):
    for word, say in (pronounce or {}).items():
        text = re.sub(r"(?<![\w'])" + re.escape(word) + r"(?![\w'])", say, text, flags=re.IGNORECASE)
    return text


def split_segments(text):
    """Split on [pause X] / [beat] / [long pause] tags. Returns [(text, pause_after_seconds)], warnings."""
    out, warns = [], []
    pos = 0
    for m in TAG_RE.finditer(text):
        chunk = text[pos:m.start()]
        tag = m.group(1).strip().lower()
        pause = None
        mm = re.fullmatch(r"(?:pause\s*)?(\d+(?:\.\d+)?)\s*s?", tag)
        if mm:
            pause = float(mm.group(1))
        elif tag in ("beat", "pause"):
            pause = 0.45
        elif tag in ("long pause", "long beat"):
            pause = 1.0
        elif tag in ("short pause", "breath"):
            pause = 0.25
        else:
            warns.append(f"unknown tag [{m.group(1)}] ignored (tags are not spoken)")
            pause = 0.0
        out.append([chunk, pause])
        pos = m.end()
    out.append([text[pos:], 0.0])
    # merge empty chunks' pauses into the previous one
    merged = []
    for chunk, pause in out:
        if chunk.strip():
            merged.append([chunk.strip(), pause])
        elif merged:
            merged[-1][1] += pause
        elif pause:
            merged.append(["", pause])
    return merged, warns


SENT_RE = re.compile(r"(?<=[.!?…])[\"')\]]*\s+(?=\S)")


def split_sentences(text):
    parts = [p.strip() for p in SENT_RE.split(text) if p.strip()]
    return parts or ([text.strip()] if text.strip() else [])


def subtitle_text(text):
    t = TAG_RE.sub(" ", text)
    return re.sub(r"\s+", " ", t).strip()


# ---------------- synthesis ----------------

def _cache_key(**kw):
    return hashlib.sha1(json.dumps(kw, sort_keys=True, default=str).encode()).hexdigest()[:20]


def synth(kokoro, text, parts, speed=1.0, lang="en-us", phonemes=False, cache_dir=None):
    """Synthesize one sentence. Returns (audio float32 @SR, [(phoneme, start, end), ...])."""
    key = _cache_key(t=text, v=parts, s=round(speed, 4), l=lang, p=phonemes, m=MODEL_SHA256[MODEL_FILE][:12])
    if cache_dir:
        cf = Path(cache_dir) / f"{key}.npz"
        if cf.exists():
            z = np.load(cf, allow_pickle=False)
            tim = [(str(p), float(s), float(e)) for p, s, e in zip(z["ph"], z["st"], z["en"])]
            return z["audio"].astype(np.float32), tim
    style = voice_style(kokoro, parts)
    speed = float(min(max(speed, 0.5), 2.0))
    if hasattr(kokoro, "create_timed"):
        audio, sr, timings = kokoro.create_timed(text, voice=style, speed=speed, lang=lang, is_phonemes=phonemes)
        tim = [(t.phoneme, float(t.start), float(t.end)) for t in timings]
    else:
        audio, sr = kokoro.create(text, voice=style, speed=speed, lang=lang, is_phonemes=phonemes)
        tim = []
    audio = np.asarray(audio, np.float32)
    if sr != SR:
        audio = fx.resample(audio, sr, SR)
    if cache_dir:
        Path(cache_dir).mkdir(parents=True, exist_ok=True)
        np.savez(Path(cache_dir) / f"{key}.npz", audio=audio,
                 ph=np.array([p for p, _, _ in tim], dtype="U8"),
                 st=np.array([s for _, s, _ in tim]), en=np.array([e for _, _, e in tim]))
    return audio, tim


def trim_silence(x, thresh_db=-50, keep=0.03):
    if len(x) == 0:
        return x, 0
    win = int(0.01 * SR)
    env = np.sqrt(np.convolve(x ** 2, np.ones(win) / win, mode="same"))
    loud = np.where(env > 10 ** (thresh_db / 20) * max(np.abs(x).max(), 1e-6))[0]
    if len(loud) == 0:
        return x, 0
    a = max(loud[0] - int(keep * SR), 0)
    b = min(loud[-1] + int(keep * SR), len(x))
    return x[a:b], a


def trim_tail(x, thresh_db=-55, keep=0.15):
    """Cut a reverb tail once it has died away (relative to the line's peak)."""
    if len(x) == 0:
        return x
    win = int(0.02 * SR)
    env = np.sqrt(np.convolve(x ** 2, np.ones(win) / win, mode="same"))
    loud = np.where(env > 10 ** (thresh_db / 20) * np.abs(x).max())[0]
    if len(loud) == 0:
        return x
    end = min(loud[-1] + int(keep * SR), len(x))
    y = x[:end].copy()
    n = min(int(0.08 * SR), len(y))
    y[-n:] *= np.linspace(1, 0, n, dtype=np.float32) ** 2
    return y


def pitch_factor(semitones):
    return 2.0 ** (semitones / 12.0)


def render_line_audio(kokoro, text, voice, speed=1.0, pitch=0.0, lang=None, sentence_gap=0.28,
                      phonemes=None, cache_dir=None):
    """Render a full line (handles [pause] tags and sentences). Returns audio, cues, visemes, warnings.
    Pitch shift keeps the same pace: synthesize slower, then resample up (or the reverse)."""
    parts = parse_voice(voice)
    lang = voice_lang(parts, lang)
    f = pitch_factor(pitch)
    kspeed = speed / f
    if not (0.5 <= kspeed <= 2.0):
        raise VoiceError(f"speed {speed} with pitch {pitch:+} is out of range; keep speed/2^(pitch/12) between 0.5 and 2")
    warns = []
    pieces = []  # (audio, timings, subtitle_text, pause_after)
    if phonemes:
        a, tim = synth(kokoro, phonemes, parts, kspeed, lang, True, cache_dir)
        pieces.append((a, tim, subtitle_text(text), 0.0))
    else:
        segs, w = split_segments(text)
        warns += w
        for seg_text, pause in segs:
            sents = split_sentences(seg_text)
            for i, s in enumerate(sents):
                a, tim = synth(kokoro, s, parts, kspeed, lang, False, cache_dir)
                gap = pause if i == len(sents) - 1 else sentence_gap
                pieces.append((a, tim, subtitle_text(s), gap))
            if not sents and pause:
                pieces.append((np.zeros(0, np.float32), [], "", pause))
    out, cues, vis = [], [], []
    t = 0.0
    for idx, (a, tim, sub, gap) in enumerate(pieces):
        a, cut = trim_silence(a)
        off = cut / SR
        if len(a):
            start = t
            out.append(a)
            if sub:
                cues.append([start, start + len(a) / SR, sub])
            for ph, s, e in tim:
                vis.append((start + s - off, start + e - off, ph))
            t += len(a) / SR
        if idx < len(pieces) - 1 or gap:
            g = gap if idx < len(pieces) - 1 else 0.0
            if g:
                out.append(np.zeros(int(g * SR), np.float32))
                t += g
    audio = np.concatenate(out) if out else np.zeros(int(0.1 * SR), np.float32)
    if abs(pitch) > 1e-6:
        n_before = len(audio)
        audio = fx.resample(audio, SR, SR / f)
        scale = len(audio) / max(n_before, 1)
        cues = [[s * scale, e * scale, txt] for s, e, txt in cues]
        vis = [(s * scale, e * scale, ph) for s, e, ph in vis]
    track = visemes_from_phonemes(vis, len(audio) / SR)
    return audio.astype(np.float32), cues, close_on_silence(track, audio), warns


def close_on_silence(track, audio, fps=100, rel=0.06, min_gap=0.08):
    """Phoneme timings stretch the last sound of a sentence over the silence after it.
    Use the audio itself to shut the mouth wherever the line is silent for min_gap seconds or more."""
    if len(audio) == 0 or not track:
        return track
    hop = SR // fps
    n = len(audio) // hop + 1
    pad = np.zeros(n * hop, np.float32)
    pad[: len(audio)] = audio
    env = np.sqrt((pad.reshape(n, hop) ** 2).mean(1))
    env = np.convolve(env, np.ones(3) / 3, mode="same")
    quiet = env < env.max() * rel
    shapes = np.empty(n, dtype="U1")
    for i, (t, sh) in enumerate(track):
        t2 = track[i + 1][0] if i + 1 < len(track) else n / fps
        shapes[int(round(t * fps)):int(round(t2 * fps))] = sh
    shapes[shapes == ""] = "X"
    i = 0
    while i < n:
        if quiet[i]:
            j = i
            while j < n and quiet[j]:
                j += 1
            if (j - i) / fps >= min_gap or i == 0 or j == n:
                shapes[i:j] = "X"
            i = j
        else:
            i += 1
    out = []
    for i, sh in enumerate(shapes):
        if not out or out[-1][1] != sh:
            out.append([round(i / fps, 3), str(sh)])
    if out[-1][1] != "X":
        out.append([round(len(audio) / SR, 3), "X"])
    return out


def visemes_from_phonemes(vis, total):
    """[(start, end, ipa_char)] -> [[time, shape], ...] with repeats merged, X at rests."""
    track = []
    pending_stress = None
    for s, e, ph in vis:
        if ph in "ˈˌ":
            pending_stress = s
            continue
        if ph in "ːˑ" and track:
            continue  # lengthens previous shape
        shape = _VISEME.get(ph[:1].lower(), "X")
        if ph.strip() == "":
            shape = None  # word gap: keep previous shape, don't snap shut
        start = pending_stress if pending_stress is not None else s
        pending_stress = None
        if shape is None:
            continue
        if ph in ".,!?;:—…\"'()" or shape == "X":
            if e - s < 0.12 and track:
                continue  # short punctuation: no visible rest
            shape = "X"
        if track and track[-1][1] == shape:
            continue
        track.append([round(max(start, 0.0), 3), shape])
    if not track or track[0][0] > 0:
        track.insert(0, [0.0, "X"])
    if track[-1][1] != "X":
        track.append([round(total, 3), "X"])
    # drop flickers shorter than 40 ms
    clean = []
    for i, (t, sh) in enumerate(track):
        nxt = track[i + 1][0] if i + 1 < len(track) else total
        if clean and nxt - t < 0.04 and sh != "X":
            continue
        if clean and clean[-1][1] == sh:
            continue
        clean.append([t, sh])
    return clean


# ---------------- mixing helpers ----------------

def db(x):
    return 20 * np.log10(max(x, 1e-9))


def speech_rms(x):
    if len(x) == 0:
        return 0.0
    win = int(0.05 * SR)
    n = len(x) // win
    if n == 0:
        return float(np.sqrt(np.mean(x ** 2)))
    frames = np.sqrt(np.mean(x[: n * win].reshape(n, win) ** 2, axis=1))
    active = frames[frames > frames.max() * 0.1]
    return float(np.sqrt(np.mean(active ** 2))) if len(active) else float(frames.mean())


def normalize(x, target_db=-20.0, peak_db=-1.0):
    r = speech_rms(x)
    if r <= 0:
        return x
    y = x * (10 ** (target_db / 20) / r)
    return limit(y, peak_db)


def limit(x, peak_db=-1.0):
    ceiling = 10 ** (peak_db / 20)
    pk = np.abs(x).max() if len(x) else 0
    if pk <= ceiling:
        return x.astype(np.float32)
    # soft knee above 70% of ceiling
    k = 0.7 * ceiling
    y = x.copy()
    over = np.abs(y) > k
    y[over] = np.sign(y[over]) * (k + (ceiling - k) * np.tanh((np.abs(y[over]) - k) / (ceiling - k)))
    return y.astype(np.float32)


def drive(x, amount=2.5):
    pk = np.abs(x).max() + 1e-9
    return (np.tanh(x / pk * amount) / np.tanh(amount) * pk).astype(np.float32)


def fade(x, ms=6):
    n = min(int(SR * ms / 1000), len(x) // 2)
    if n > 0:
        r = np.linspace(0, 1, n, dtype=np.float32)
        x = x.copy()
        x[:n] *= r
        x[-n:] *= r[::-1]
    return x


def write_audio(path_no_ext, audio, fmt="ogg", rate=SR):
    import soundfile as sf
    if rate != SR:
        audio = fx.resample(audio, SR, rate)
    audio = np.clip(audio, -1, 1).astype(np.float32)
    files = []
    if fmt in ("wav", "both"):
        p = f"{path_no_ext}.wav"
        sf.write(p, audio, rate, subtype="PCM_16")
        files.append(p)
    if fmt in ("ogg", "both"):
        p = f"{path_no_ext}.ogg"
        sf.write(p, audio, rate, format="OGG", subtype="VORBIS")
        files.append(p)
    return files
