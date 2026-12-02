"""Audio effects for voice lines: radio, phone, PS1/PS2-era grit, rooms, robot...

Pure numpy, mono float32. Every filter is a function f(audio, sr, rng) -> audio.
Filters chain in order, e.g. ["ps2", "room"].
"""
import numpy as np


# ---------- building blocks ----------

def _fft_filter(x, sr, low=None, high=None, slope=1.0, tilt_db_per_oct=0.0):
    """Zero-phase band filter in the frequency domain with smooth (Butterworth-like) edges."""
    if len(x) == 0:
        return x
    n = int(2 ** np.ceil(np.log2(len(x) + 1)))
    spec = np.fft.rfft(x, n)
    f = np.fft.rfftfreq(n, 1.0 / sr)
    f[0] = 1e-3
    gain = np.ones_like(f)
    order = 2 * slope
    if high:
        gain *= 1.0 / np.sqrt(1.0 + (f / high) ** (2 * order))
    if low:
        gain *= 1.0 / np.sqrt(1.0 + (low / f) ** (2 * order))
    if tilt_db_per_oct:
        gain *= 10 ** (tilt_db_per_oct * np.log2(f / 1000.0) / 20.0)
    gain[0] = 0.0 if low else gain[0]
    y = np.fft.irfft(spec * gain, n)[: len(x)]
    return y.astype(np.float32)


def _convolve(x, ir):
    n = int(2 ** np.ceil(np.log2(len(x) + len(ir))))
    y = np.fft.irfft(np.fft.rfft(x, n) * np.fft.rfft(ir, n), n)[: len(x) + len(ir) - 1]
    return y.astype(np.float32)


def _reverb_ir(sr, decay, rng, predelay=0.0, brightness=6000.0, early=True):
    length = int(sr * (decay * 1.2 + predelay)) + 1
    t = np.arange(length) / sr
    noise = rng.standard_normal(length).astype(np.float32)
    env = np.exp(-6.9 * np.maximum(t - predelay, 0) / max(decay, 0.05))
    env[t < predelay] = 0
    ir = _fft_filter(noise * env, sr, high=brightness)
    if early:
        for d, g in ((0.011, 0.5), (0.019, 0.35), (0.027, 0.3), (0.037, 0.2)):
            i = int((predelay + d) * sr)
            if i < length:
                ir[i] += g * (1 if rng.random() > 0.5 else -1)
    ir /= np.sqrt(np.sum(ir ** 2)) + 1e-9
    return ir


def reverb(x, sr, rng, decay=0.6, mix=0.2, predelay=0.01, brightness=6000.0):
    tail = int(sr * decay * 0.8)
    xp = np.concatenate([x, np.zeros(tail, np.float32)])
    wet = _convolve(xp, _reverb_ir(sr, decay, rng, predelay, brightness))[: len(xp)]
    wet = _fft_filter(wet, sr, low=180)  # keep the low end dry so speech stays clear
    dry_rms = np.sqrt(np.mean(x ** 2)) + 1e-9
    wet_rms = np.sqrt(np.mean(wet[: len(x)] ** 2)) + 1e-9
    wet *= dry_rms / wet_rms
    return (xp * (1 - mix * 0.5) + wet * mix).astype(np.float32)


def compress(x, sr, threshold_db=-24.0, ratio=4.0, attack=0.005, release=0.08, makeup_db=0.0):
    """Simple feed-forward compressor on a smoothed RMS envelope (vectorised)."""
    if len(x) == 0:
        return x
    win = max(1, int(sr * attack * 2))
    env = np.sqrt(np.convolve(x ** 2, np.ones(win) / win, mode="same") + 1e-12)
    # release smoothing: running max over release window, then average
    rel = max(1, int(sr * release))
    env = np.convolve(env, np.ones(rel) / rel, mode="same")
    lvl = 20 * np.log10(env + 1e-9)
    over = np.maximum(lvl - threshold_db, 0)
    gain_db = -over * (1 - 1 / ratio) + makeup_db
    return (x * 10 ** (gain_db / 20)).astype(np.float32)


def quantize(x, bits):
    q = 2 ** (bits - 1)
    return (np.round(x * q) / q).astype(np.float32)


def resample(x, sr_in, sr_out):
    """High-quality FFT resample (fine for clips up to a few minutes)."""
    if sr_in == sr_out or len(x) == 0:
        return x.astype(np.float32)
    n_out = int(round(len(x) * sr_out / sr_in))
    pad = int(0.05 * sr_in)
    xp = np.concatenate([np.zeros(pad, np.float32), x, np.zeros(pad, np.float32)])
    spec = np.fft.rfft(xp)
    n_out_p = int(round(len(xp) * sr_out / sr_in))
    keep = n_out_p // 2 + 1
    if keep <= len(spec):
        new = spec[:keep].copy()
    else:
        new = np.zeros(keep, complex)
        new[: len(spec)] = spec
    y = np.fft.irfft(new, n_out_p) * (n_out_p / len(xp))
    start = int(round(pad * sr_out / sr_in))
    return y[start:start + n_out].astype(np.float32)


def _hiss(n, rng, level):
    return (rng.standard_normal(n) * level).astype(np.float32)


def _squelch(sr, rng, length=0.06, level=0.08):
    n = int(sr * length)
    burst = _fft_filter(rng.standard_normal(n).astype(np.float32), sr, low=1500, high=5000)
    burst *= np.linspace(1, 0, n) ** 2 * level / (np.abs(burst).max() + 1e-9)
    return burst


# ---------- the filters ----------

def f_radio(x, sr, rng):
    """Walkie-talkie / comms: narrow band, overdriven, hiss, click in and out."""
    y = _fft_filter(x, sr, low=400, high=2800, slope=2)
    y = np.tanh(y * 4.0 / (np.abs(y).max() + 1e-9)) * 0.5
    y = compress(y, sr, -20, 6)
    y = y + _hiss(len(y), rng, 0.012)
    pre = _squelch(sr, rng)
    post = _squelch(sr, rng, 0.12, 0.12)
    gap = np.zeros(int(sr * 0.03), np.float32)
    return np.concatenate([pre, gap, y, gap, post]).astype(np.float32)


def f_phone(x, sr, rng):
    """Telephone: 300-3400 Hz, a little squashed."""
    y = _fft_filter(x, sr, low=320, high=3300, slope=2)
    y = compress(y, sr, -22, 4)
    return np.tanh(y * 1.5).astype(np.float32)


def f_ps2(x, sr, rng):
    """Early-2000s console cutscene: slightly dull, compressed, a touch of codec grit and room."""
    y = _fft_filter(x, sr, low=90, high=7500)
    y = compress(y, sr, -22, 3, makeup_db=2)
    y = resample(y, sr, 16000)
    y = quantize(y * 0.9, 12)
    y = resample(y, 16000, sr)
    y = _fft_filter(y, sr, high=7200)
    return reverb(y, sr, rng, decay=0.35, mix=0.10, brightness=4500)


def f_ps1(x, sr, rng):
    """Late-90s console: lo-fi, 11 kHz-ish, crunchy."""
    y = _fft_filter(x, sr, low=150, high=4500)
    y = compress(y, sr, -24, 4, makeup_db=3)
    y = resample(y, sr, 11025)
    y = quantize(y * 0.9, 8)
    y = resample(y, 11025, sr)
    y = _fft_filter(y, sr, high=4800)
    return y + _hiss(len(y), rng, 0.002)


def f_room(x, sr, rng):
    """Small room: makes dry studio voice sit in a scene."""
    return reverb(x, sr, rng, decay=0.45, mix=0.18, brightness=5500)


def f_hall(x, sr, rng):
    """Large hall / throne room / cathedral."""
    return reverb(x, sr, rng, decay=1.8, mix=0.28, predelay=0.03, brightness=4500)


def f_cave(x, sr, rng):
    """Cave / tunnel: long dark echoey tail with a slapback."""
    y = reverb(x, sr, rng, decay=2.0, mix=0.28, predelay=0.04, brightness=3500)
    d = int(0.22 * sr)
    slap = np.concatenate([np.zeros(d, np.float32), y[:-d] * 0.15]) if len(y) > d else y * 0
    return (y + _fft_filter(slap, sr, high=2500)).astype(np.float32)


def f_distant(x, sr, rng):
    """Shouting from across a field or another room."""
    y = _fft_filter(x, sr, low=200, high=2500) * 0.6
    return reverb(y, sr, rng, decay=1.4, mix=0.6, predelay=0.04, brightness=3000)


def f_helmet(x, sr, rng):
    """Inside a helmet or mask: boxy, metallic, close."""
    y = _fft_filter(x, sr, low=180, high=5000)
    out = y.copy()
    for d, g in ((0.0021, 0.5), (0.0037, 0.35), (0.0053, 0.25)):
        i = int(d * sr)
        out[i:] += y[:-i] * g
    out = compress(out, sr, -20, 3)
    return reverb(out, sr, rng, decay=0.12, mix=0.2, brightness=6000)


def f_robot(x, sr, rng):
    """Robot / AI: ring-modulated, flanged, metallic."""
    t = np.arange(len(x)) / sr
    ring = x * np.sin(2 * np.pi * 55 * t).astype(np.float32)
    y = 0.55 * x + 0.7 * ring
    i = int(0.004 * sr)
    y[i:] += 0.5 * y[:-i]
    y = _fft_filter(y, sr, low=120, high=6500)
    return compress(y, sr, -22, 4).astype(np.float32)


def f_monster(x, sr, rng):
    """Growly creature: gritty saturation with a low rumble layer (pair with a negative pitch)."""
    t = np.arange(len(x)) / sr
    grit = np.tanh(x * 6 / (np.abs(x).max() + 1e-9))
    rumble = x * np.sin(2 * np.pi * 30 * t).astype(np.float32)
    y = 0.6 * x + 0.35 * grit * (np.abs(x).max()) + 0.5 * rumble
    return _fft_filter(y, sr, low=60, high=5000).astype(np.float32)


def f_ghost(x, sr, rng):
    """Ethereal / spirit / memory echo: airy and washed out."""
    y = _fft_filter(x, sr, low=300, high=9000)
    d = int(0.18 * sr)
    out = np.concatenate([y, np.zeros(d * 3, np.float32)])
    for k, g in ((1, 0.45), (2, 0.25), (3, 0.12)):
        out[d * k:d * k + len(y)] += y * g
    return reverb(out, sr, rng, decay=2.5, mix=0.5, predelay=0.02, brightness=7000)


def f_megaphone(x, sr, rng):
    """PA / megaphone / stadium announcer."""
    y = _fft_filter(x, sr, low=600, high=3500, slope=2)
    y = np.tanh(y * 6 / (np.abs(y).max() + 1e-9)) * 0.5
    return reverb(y, sr, rng, decay=0.9, mix=0.25, brightness=3500)


def f_whisper_air(x, sr, rng):
    """Not a real whisper (the voice engine can't whisper); softens and airs out a quiet line."""
    y = _fft_filter(x, sr, low=250, high=9000, tilt_db_per_oct=1.5) * 0.7
    return y + _fft_filter(rng.standard_normal(len(y)).astype(np.float32), sr, low=3000, high=9000) * 0.003


FILTERS = {
    "radio": f_radio, "phone": f_phone, "ps2": f_ps2, "ps1": f_ps1,
    "room": f_room, "hall": f_hall, "cave": f_cave, "distant": f_distant,
    "helmet": f_helmet, "robot": f_robot, "monster": f_monster, "ghost": f_ghost,
    "megaphone": f_megaphone, "airy": f_whisper_air,
}


def describe():
    return {k: (v.__doc__ or "").strip().splitlines()[0] for k, v in FILTERS.items()}


def apply(x, sr, names, seed=0):
    if not names:
        return x
    if isinstance(names, str):
        names = [names]
    rng = np.random.default_rng(seed)
    for n in names:
        if n not in FILTERS:
            raise ValueError(f"unknown filter '{n}'. Options: {', '.join(FILTERS)}")
        x = FILTERS[n](np.asarray(x, np.float32), sr, rng)
    return x
