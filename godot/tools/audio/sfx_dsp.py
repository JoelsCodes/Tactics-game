"""Sound-design building blocks for forge_sfx.py: numpy only, plus recorded instruments from a SoundFont through FluidSynth.

Filters are the exact response of causal biquads applied in the frequency domain, so transients keep their edge (no pre-ring).
Everything is deterministic: each sound gets its own random seed from its name.
"""
from __future__ import annotations

import os
import shutil
import struct
import subprocess
import tempfile
import wave
import zlib
from pathlib import Path

import numpy as np

SR = 44100
SF2_DEFAULT = Path.home() / "codex" / ".claude" / "skills" / "game-music" / "soundfonts" / "GeneralUser-GS.sf2"
FLUID_DEFAULT = Path.home() / "codex" / "tools" / "fluidsynth" / "bin" / "fluidsynth.exe"
RNG = np.random.default_rng(1)


def seed(name: str) -> np.random.Generator:
    global RNG
    RNG = np.random.default_rng(zlib.crc32(name.encode()))
    return RNG


def n_of(secs: float) -> int:
    return max(1, int(round(secs * SR)))


def times(n: int) -> np.ndarray:
    return np.arange(n) / SR


# ---------- envelopes ----------

def perc(secs: float, tau: float, attack: float = 0.002) -> np.ndarray:
    """A struck envelope: fast rise, exponential fall."""
    n = n_of(secs)
    e = np.exp(-times(n) / tau)
    a = min(n, n_of(attack))
    e[:a] *= np.linspace(0, 1, a)
    return e


def shape(secs: float, points: list) -> np.ndarray:
    """An envelope through (position 0..1, level) points, smoothed."""
    n = n_of(secs)
    x = np.linspace(0, 1, n)
    e = np.interp(x, [p[0] for p in points], [p[1] for p in points])
    w = min(n // 4, n_of(0.004))
    if w > 1:
        e = np.convolve(np.pad(e, (w, w), mode="edge"), np.ones(w) / w, mode="same")[w:w + n]
    return e


def fit(x: np.ndarray, n: int) -> np.ndarray:
    return x[:n] if len(x) >= n else np.concatenate([x, np.zeros((n - len(x),) + x.shape[1:])])


# ---------- sources ----------

def noise(secs: float) -> np.ndarray:
    return RNG.uniform(-1, 1, n_of(secs))


def pink(secs: float, slope: float = 0.5) -> np.ndarray:
    """slope 0.5 is pink noise, 1.0 is brown (rumble)."""
    n = n_of(secs)
    spec = np.fft.rfft(RNG.standard_normal(n))
    f = np.maximum(np.fft.rfftfreq(n, 1 / SR), 20.0)
    x = np.fft.irfft(spec / f ** slope, n)
    return x / (np.max(np.abs(x)) + 1e-9)


def wander(secs: float, rate: float) -> np.ndarray:
    """A smooth random curve in 0..1 that changes about `rate` times a second (turbulence, flicker)."""
    n = n_of(secs)
    k = max(3, int(secs * rate) + 3)
    pts = RNG.uniform(0, 1, k)
    x = np.linspace(0, k - 1.001, n)
    i = x.astype(int)
    fr = x - i
    fr = fr * fr * (3 - 2 * fr)
    return pts[i] * (1 - fr) + pts[i + 1] * fr


def glide(secs: float, f0: float, f1: float, curve: float = 1.0) -> np.ndarray:
    """Per-sample frequency from f0 to f1 (exponential)."""
    k = np.linspace(0, 1, n_of(secs)) ** curve
    return f0 * (f1 / f0) ** k


def osc(freq, secs: float | None = None, kind: str = "sine", phase: float = 0.0) -> np.ndarray:
    if np.isscalar(freq):
        freq = np.full(n_of(secs), float(freq))
    p = np.cumsum(freq) / SR + phase
    if kind == "sine":
        return np.sin(2 * np.pi * p)
    # band-limited by summing partials below Nyquist (enough for effects)
    top = max(1, int(min(24, (SR * 0.42) / max(float(np.max(freq)), 20.0))))
    out = np.zeros(len(freq))
    for h in range(1, top + 1):
        if kind == "saw":
            out += np.sin(2 * np.pi * p * h) / h
        elif kind == "square" and h % 2 == 1:
            out += np.sin(2 * np.pi * p * h) / h
        elif kind == "tri" and h % 2 == 1:
            out += (-1) ** ((h - 1) // 2) * np.sin(2 * np.pi * p * h) / h ** 2
    return out * 0.6


def modal(secs: float, partials: list, attack: float = 0.0008, spread: float = 0.006) -> np.ndarray:
    """A struck body: damped sine partials given as (Hz, level, decay time)."""
    n = n_of(secs)
    t = times(n)
    out = np.zeros(n)
    for f, a, tau in partials:
        f *= 1 + RNG.normal(0, spread)
        if f >= SR * 0.45:
            continue
        out += a * np.sin(2 * np.pi * f * t + RNG.uniform(0, 6.28)) * np.exp(-t / tau)
    a_n = min(n, n_of(attack))
    out[:a_n] *= np.linspace(0, 1, a_n)
    return out


# ---------- filters ----------

def _biquad_coeffs(kind: str, f: float, q: float, gain_db: float):
    w = 2 * np.pi * min(max(f, 10.0), SR * 0.48) / SR
    cw, sw = np.cos(w), np.sin(w)
    alpha = sw / (2 * q)
    A = 10 ** (gain_db / 40)
    if kind == "lp":
        b = [(1 - cw) / 2, 1 - cw, (1 - cw) / 2]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "hp":
        b = [(1 + cw) / 2, -(1 + cw), (1 + cw) / 2]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "bp":
        b = [alpha, 0, -alpha]
        a = [1 + alpha, -2 * cw, 1 - alpha]
    elif kind == "peak":
        b = [1 + alpha * A, -2 * cw, 1 - alpha * A]
        a = [1 + alpha / A, -2 * cw, 1 - alpha / A]
    else:  # high shelf
        s = 2 * np.sqrt(A) * alpha
        b = [A * ((A + 1) + (A - 1) * cw + s), -2 * A * ((A - 1) + (A + 1) * cw), A * ((A + 1) + (A - 1) * cw - s)]
        a = [(A + 1) - (A - 1) * cw + s, 2 * ((A - 1) - (A + 1) * cw), (A + 1) - (A - 1) * cw - s]
    return b, a


def filt(x: np.ndarray, kind: str, f: float, q: float = 0.707, gain_db: float = 0.0, order: int = 1) -> np.ndarray:
    n = len(x)
    size = 1 << (n + 16384).bit_length()
    z = np.exp(-2j * np.pi * np.arange(size // 2 + 1) / size)
    b, a = _biquad_coeffs(kind, f, q, gain_db)
    h = ((b[0] + b[1] * z + b[2] * z * z) / (a[0] + a[1] * z + a[2] * z * z)) ** order
    if x.ndim == 2:
        h = h[:, None]
    return np.fft.irfft(np.fft.rfft(x, size, axis=0) * h, size, axis=0)[:n]


def lp(x, f, order=1, q=0.707):
    return filt(x, "lp", f, q, order=order)


def hp(x, f, order=1, q=0.707):
    return filt(x, "hp", f, q, order=order)


def bp(x, lo, hi, order=1):
    return lp(hp(x, lo, order), hi, order)


def reso(x, f, q):
    return filt(x, "bp", f, q)


def moving_band(x: np.ndarray, centre: np.ndarray, width: float = 0.6) -> np.ndarray:
    """A band-pass whose centre follows `centre` (Hz per sample); width in octaves."""
    size, hop = 1024, 256
    n = len(x)
    pad = np.concatenate([np.zeros(size), x, np.zeros(size)])
    out = np.zeros(len(pad))
    norm = np.zeros(len(pad))
    win = np.hanning(size)
    f = np.maximum(np.fft.rfftfreq(size, 1 / SR), 15.0)
    for i in range(0, len(pad) - size, hop):
        c = float(centre[min(max(i - size // 2, 0), n - 1)])
        g = np.exp(-0.5 * (np.log2(f / c) / (width / 2)) ** 2)
        seg = np.fft.irfft(np.fft.rfft(pad[i:i + size] * win) * g, size)
        out[i:i + size] += seg * win
        norm[i:i + size] += win ** 2
    return (out / np.maximum(norm, 1e-6))[size:size + n]


# ---------- colour and space ----------

def sat(x: np.ndarray, drive: float = 2.0) -> np.ndarray:
    return np.tanh(x * drive) / np.tanh(drive)


def unit(x: np.ndarray) -> np.ndarray:
    return x / (np.max(np.abs(x)) + 1e-9)


def stereo(x: np.ndarray, pan: float = 0.0) -> np.ndarray:
    if x.ndim == 2:
        return x
    a = (pan + 1) * np.pi / 4
    return np.stack([x * np.cos(a), x * np.sin(a)], axis=1) * 1.4142


def wide(x: np.ndarray, amount: float = 0.5) -> np.ndarray:
    """Spread a mono sound across the speakers without losing it in mono: add a decorrelated side signal above 300 Hz."""
    if x.ndim == 2:
        return x
    ir = RNG.standard_normal(n_of(0.018)) * np.exp(-times(n_of(0.018)) / 0.005)
    ir /= np.sqrt(np.sum(ir ** 2))
    size = 1 << (len(x) + len(ir)).bit_length()
    side = np.fft.irfft(np.fft.rfft(x, size) * np.fft.rfft(ir, size), size)[:len(x)]
    side = hp(side, 300) * amount * 0.55
    return np.stack([x + side, x - side], axis=1)


def pan_sweep(x: np.ndarray, a: float, b: float) -> np.ndarray:
    p = (np.linspace(a, b, len(x)) + 1) * np.pi / 4
    return np.stack([x * np.cos(p), x * np.sin(p)], axis=1) * 1.4142


_IR_CACHE: dict = {}


def _room_ir(decay: float, predelay: float, damp: float) -> np.ndarray:
    key = (decay, predelay, damp)
    if key not in _IR_CACHE:
        r = np.random.default_rng(zlib.crc32(repr(key).encode()))
        n = n_of(decay * 1.25 + predelay)
        pre = n_of(predelay)
        ir = np.zeros((n, 2))
        body = r.standard_normal((n - pre, 2)) * np.exp(-times(n - pre) * 6.9 / decay)[:, None]
        dark = lp(body, damp * 0.35)
        mix = np.exp(-times(n - pre) / (decay * 0.25))[:, None]  # the tail gets darker as it dies
        ir[pre:] = lp(body, damp) * mix + dark * (1 - mix)
        for k, (ms, g) in enumerate([(7, .5), (11, .42), (17, .34), (23, .28), (31, .2)]):
            i = n_of(ms / 1000)
            if i < n:
                ir[i, k % 2] += g * 6
        ir /= np.sqrt(np.sum(ir ** 2, axis=0, keepdims=True))
        _IR_CACHE[key] = ir
    return _IR_CACHE[key]


def room(x: np.ndarray, decay: float, wet: float, predelay: float = 0.008, damp: float = 6000.0) -> np.ndarray:
    x = stereo(x)
    if wet <= 0:
        return x
    ir = _room_ir(decay, predelay, damp)
    n = len(x) + len(ir)
    size = 1 << n.bit_length()
    w = np.fft.irfft(np.fft.rfft(x, size, axis=0) * np.fft.rfft(ir, size, axis=0), size, axis=0)[:n]
    w = hp(w, 220)
    out = np.zeros((n, 2))
    out[:len(x)] = x
    return out + w * wet


class Mix:
    """Layers placed on a stereo timeline."""

    def __init__(self):
        self.buf = np.zeros((n_of(0.05), 2))

    def add(self, x: np.ndarray, at: float = 0.0, gain: float = 1.0, pan: float = 0.0, level: bool = True) -> "Mix":
        """level: scale the layer to a peak of `gain`, so gains read as mix levels."""
        if level:
            x = unit(x)
        x = stereo(x, pan)
        i = n_of(at) if at > 0 else 0
        need = i + len(x)
        if need > len(self.buf):
            self.buf = fit(self.buf, need)
        self.buf[i:need] += x * gain
        return self

    def out(self) -> np.ndarray:
        return self.buf


# ---------- recorded instruments ----------

_SF_CACHE: dict = {}


def _vlq(v: int) -> bytes:
    out = [v & 0x7F]
    v >>= 7
    while v:
        out.append(0x80 | (v & 0x7F))
        v >>= 7
    return bytes(reversed(out))


def _tools():
    fs = os.environ.get("FLUIDSYNTH") or shutil.which("fluidsynth") or (str(FLUID_DEFAULT) if FLUID_DEFAULT.exists() else None)
    sf2 = Path(os.environ.get("GAME_MUSIC_SF2") or SF2_DEFAULT)
    if not fs or not sf2.exists():
        raise SystemExit("forge_sfx needs FluidSynth (FLUIDSYNTH=...) and a General MIDI SoundFont (GAME_MUSIC_SF2=...)")
    return fs, sf2


def inst(program: int, notes: list, tail: float = 1.2, drum: bool = False) -> np.ndarray:
    """notes: (midi, start s, length s, velocity 1-127). Returns dry stereo."""
    key = (program, tuple(tuple(n) for n in notes), tail, drum)
    if key in _SF_CACHE:
        return _SF_CACHE[key].copy()
    fs, sf2 = _tools()
    ch = 9 if drum else 0
    ev = [(0, bytes([0xB0 | ch, 7, 110])), (0, bytes([0xB0 | ch, 91, 0])), (0, bytes([0xB0 | ch, 93, 0])),
          (0, bytes([0xC0 | ch, program]))]
    for midi, start, length, vel in notes:
        ev.append((int(start * 960) + 1, bytes([0x90 | ch, int(midi), int(max(1, min(127, vel)))])))
        ev.append((int((start + length) * 960) + 1, bytes([0x80 | ch, int(midi), 0])))
    end = max(s + ln for _, s, ln, _ in notes) + tail
    ev.append((int(end * 960) + 2, b"\xff\x2f\x00"))
    ev.sort(key=lambda e: (e[0], 0 if e[1][0] & 0xF0 == 0x80 else 1))
    data, last = bytearray(b"\x00\xff\x51\x03\x07\xa1\x20"), 0  # 120 bpm: 960 ticks a second at 480 tpq
    for tick, msg in ev:
        data += _vlq(tick - last) + msg
        last = tick
    midi_bytes = b"MThd" + struct.pack(">IHHH", 6, 0, 1, 480) + b"MTrk" + struct.pack(">I", len(data)) + bytes(data)
    with tempfile.TemporaryDirectory() as td:
        mid, wav = Path(td) / "n.mid", Path(td) / "n.wav"
        mid.write_bytes(midi_bytes)
        r = subprocess.run([fs, "-ni", "-q", "-g", "0.8", "-R", "0", "-C", "0", "-r", str(SR), "-F", str(wav), str(sf2), str(mid)],
                           capture_output=True, text=True)
        if r.returncode != 0 or not wav.exists():
            raise SystemExit(f"fluidsynth failed: {r.stderr[:300]}")
        with wave.open(str(wav), "rb") as w:
            raw = np.frombuffer(w.readframes(w.getnframes()), "<i2").astype(np.float64) / 32768
            out = raw.reshape(-1, w.getnchannels())
    out = fit(out, n_of(end))
    _SF_CACHE[key] = out
    return out.copy()


def drum(note: int, vel: int = 100, tail: float = 1.2, kit: int = 8) -> np.ndarray:
    """kit 8 = room, 16 = power, 48 = orchestra."""
    return inst(kit, [(note, 0.0, 0.1, vel)], tail, drum=True)


# ---------- finishing ----------

def _weighted(x: np.ndarray) -> np.ndarray:
    m = x.mean(axis=1) if x.ndim == 2 else x
    return filt(hp(m, 90), "shelf", 1800, 0.707, 4.0)


def loudness(x: np.ndarray) -> float:
    """The loudest 100 ms, weighted roughly as ears hear it (dB)."""
    w = _weighted(x) ** 2
    k = min(len(w), n_of(0.1))
    c = np.concatenate([[0], np.cumsum(w)])
    return 10 * np.log10(np.max(c[k:] - c[:-k]) / k + 1e-12)


def limit(x: np.ndarray, ceiling: float) -> np.ndarray:
    """A short look-ahead peak limiter."""
    peak = np.max(np.abs(x), axis=1)
    w = n_of(0.003)
    need = np.minimum(1.0, ceiling / np.maximum(peak, 1e-9))
    held = need.copy()
    for shift in range(1, w, 8):  # look ahead and hold
        held[:-shift] = np.minimum(held[:-shift], need[shift:])
        held[shift:] = np.minimum(held[shift:], need[:-shift])
    k = n_of(0.002)
    smooth = np.convolve(np.pad(held, (k, k), mode="edge"), np.ones(k) / k, mode="same")[k:-k]
    y = x * np.minimum(smooth, need)[:, None]
    return np.clip(y, -ceiling, ceiling)


def finish(x: np.ndarray, level_db: float, max_secs: float = 6.0, tail_floor: float = -52.0) -> np.ndarray:
    """Clean low end, no dead air at the start, a natural but not endless tail, matched loudness, peaks under -1 dBFS."""
    x = hp(stereo(x), 28, order=2)
    x = filt(x, "shelf", 120, 0.6, 3.0)  # (after levelling: the deep end 3 dB down, so punch and detail survive small speakers)
    amp = np.max(np.abs(x), axis=1)
    top = amp.max() + 1e-9
    start = int(np.argmax(amp > top * 10 ** (-46 / 20)))
    x = x[max(0, start - n_of(0.002)):]
    amp = np.max(np.abs(x), axis=1)
    k = n_of(0.02)
    env = np.convolve(amp, np.ones(k) / k, mode="same")
    live = np.nonzero(env > top * 10 ** (tail_floor / 20))[0]
    end = min(len(x), (live[-1] + n_of(0.03)) if len(live) else len(x), n_of(max_secs))
    x = x[:end].copy()
    fade_in = min(len(x), n_of(0.001))
    x[:fade_in] *= np.linspace(0, 1, fade_in)[:, None]
    fade = min(len(x) // 3, n_of(max(0.012, min(0.25, len(x) / SR * 0.2))))
    x[-fade:] *= (np.linspace(1, 0, fade) ** 2)[:, None]
    x *= 10 ** ((level_db - loudness(x)) / 20)
    return limit(x, 10 ** (-1.2 / 20))


def write_ogg(path: Path, x: np.ndarray, ffmpeg: str) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory() as td:
        wav = Path(td) / "a.wav"
        with wave.open(str(wav), "wb") as w:
            w.setnchannels(2)
            w.setsampwidth(2)
            w.setframerate(SR)
            w.writeframes((np.clip(x, -1, 1) * 32767).astype("<i2").tobytes())
        subprocess.run([ffmpeg, "-y", "-loglevel", "error", "-i", str(wav), "-c:a", "libvorbis", "-q:a", "6",
                        "-bitexact", "-map_metadata", "-1", str(path)], check=True)
