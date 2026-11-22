#!/usr/bin/env python3
"""Turns raw VCSL recordings into the app's sound library.

Usage:  python3 -I tools/prepare_sounds.py <raw_dir> <out_dir>

<raw_dir> holds files named "<Folder>_<file>.wav" as downloaded from
https://github.com/sgossner/VCSL (CC0 1.0 public domain). For each entry in
LIBRARY below this: mixes to mono, trims silence before the hit, levels
loudness, cuts the tail where it falls under -60 dB (or at a length cap),
fades the end and writes a 16-bit mono WAV plus library.json and CREDITS.txt.
Pure Python, no dependencies.
"""
import json
import math
import os
import sys
import wave

# (slug, display name, category, source file, max length in seconds)
LIBRARY = [
    ("woodblock-classic", "Woodblock - Classic", "Woodblock", "Woodblock_wood_click_f_rr1.wav", 0.35),
    ("woodblock-bright", "Woodblock - Bright", "Woodblock", "Woodblock_wood_click_ff.wav", 0.35),
    ("woodblock-warm", "Woodblock - Warm", "Woodblock", "Woodblock_wood_click3_vl2.wav", 0.35),
    ("woodblock-soft", "Woodblock - Soft", "Woodblock", "Woodblock_wood_click_mp.wav", 0.35),
    ("woodblock-light", "Woodblock - Light", "Woodblock", "Woodblock_wood_click_pp_rr1.wav", 0.30),
    ("woodblock-high", "Woodblock - High", "Woodblock", "Woodblock_wood_click2_mp.wav", 0.35),
    ("claves-warm", "Claves - Warm", "Wood", "Claves_Claves1_Hit_v2_rr1_Mid.wav", 0.45),
    ("claves-bright", "Claves - Bright", "Wood", "Claves_Claves2_Hit_v3_rr1_Mid.wav", 0.45),
    ("claves-dry", "Claves - Dry", "Wood", "Claves_Legacy_claves_mf.wav", 0.30),
    ("log-drum-high", "Log Drum - High", "Wood", "Slit Drum_LogDrumHi_MedM_v2_rr1_Sum.wav", 0.60),
    ("log-drum-low", "Log Drum - Low", "Wood", "Slit Drum_LogDrumLo_MedM_v2_rr1_Sum.wav", 0.60),
    ("slapstick", "Slapstick", "Wood", "Slapstick_slapstick_rr2.wav", 0.40),
    ("cowbell-open", "Cowbell - Open", "Metal", "Cowbells_Cowbell1_Hit_v3_rr1_Mid.wav", 0.80),
    ("cowbell-muted", "Cowbell - Muted", "Metal", "Cowbells_Cowbell1_Muted_v3_rr1_Mid.wav", 0.40),
    ("cowbell-deep", "Cowbell - Deep", "Metal", "Cowbells_Cowbell2_Normal_v2_rr1_Mid.wav", 0.80),
    ("agogo-high", "Agogo - High", "Metal", "Agogo Bells_Agogo_High_v2_rr1_Mid.wav", 0.70),
    ("agogo-low", "Agogo - Low", "Metal", "Agogo Bells_Agogo_Low_v1_rr1_Mid.wav", 0.70),
    ("brake-drum", "Brake Drum", "Metal", "Brake Drum_BrakeDrum1_Hammer_v2_rr1_Mid.wav", 0.60),
    ("hihat-closed", "Hi-Hat - Closed", "Cymbal", "Hi-Hat Cymbal_HiHat_HitC_v2_rr1_Mid.wav", 0.25),
    ("hihat-tight", "Hi-Hat - Tight", "Cymbal", "Hi-Hat Cymbal_HiHat_Close_rr1_Mid.wav", 0.25),
    ("cajon", "Cajon", "Drum", "Cajon_Cajon_hit1_mp_rr1.wav", 0.45),
    ("clap", "Clap", "Hand", "Claps_Clap_rr1.wav", 0.40),
]

TARGET_RMS_DB = -18.0  # loudness of the first 30 ms after the hit
PEAK_LIMIT = 0.89      # about -1 dBFS
FADE_SEC = 0.015


def load_mono(path):
    w = wave.open(path)
    n, ch, sw, sr = w.getnframes(), w.getnchannels(), w.getsampwidth(), w.getframerate()
    raw = w.readframes(n)
    scale = float(1 << (8 * sw - 1))
    step = sw * ch
    out = []
    for i in range(n):
        acc = 0
        for c in range(ch):
            o = i * step + c * sw
            acc += int.from_bytes(raw[o:o + sw], "little", signed=True)
        out.append(acc / ch / scale)
    return out, sr


def process(x, sr, max_sec):
    peak = max(abs(v) for v in x)
    onset = next(i for i, v in enumerate(x) if abs(v) > 0.03 * peak)
    x = x[max(0, onset - int(sr * 0.0003)):]

    # cut where the 2 ms RMS envelope stays below -60 dB of its maximum
    win = max(1, int(sr * 0.002))
    env = [math.sqrt(sum(v * v for v in x[i:i + win]) / win) for i in range(0, len(x) - win, win)]
    e0 = max(env)
    last = 0
    for k, v in enumerate(env):
        if v > e0 * 0.001:
            last = k
    end = min(len(x), (last + 2) * win, int(sr * max_sec))
    x = x[:end]

    # level by RMS of the first 30 ms, then limit the peak
    head = x[: int(sr * 0.03)]
    rms = math.sqrt(sum(v * v for v in head) / len(head))
    gain = 10 ** (TARGET_RMS_DB / 20) / rms
    pk = max(abs(v) for v in x) * gain
    if pk > PEAK_LIMIT:
        gain *= PEAK_LIMIT / pk
    x = [v * gain for v in x]

    # cosine fade-out so a cut tail never clicks
    f = min(int(sr * FADE_SEC), len(x))
    for i in range(f):
        x[len(x) - f + i] *= 0.5 * (1 + math.cos(math.pi * (i + 1) / f))
    return x


def write_wav(path, x, sr):
    w = wave.open(path, "wb")
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(sr)
    w.writeframes(b"".join(int(round(max(-1, min(1, v)) * 32767)).to_bytes(2, "little", signed=True) for v in x))
    w.close()


def main(raw_dir, out_dir):
    os.makedirs(out_dir, exist_ok=True)
    manifest = []
    for slug, name, cat, src, max_sec in LIBRARY:
        x, sr = load_mono(os.path.join(raw_dir, src))
        y = process(x, sr, max_sec)
        write_wav(os.path.join(out_dir, slug + ".wav"), y, sr)
        manifest.append({"id": slug, "name": name, "category": cat, "file": slug + ".wav"})
        print(f"{slug:18s} {len(y) / sr * 1000:5.0f} ms  {sr} Hz")
    with open(os.path.join(out_dir, "library.json"), "w") as f:
        json.dump(manifest, f, indent=2)
    with open(os.path.join(out_dir, "CREDITS.txt"), "w") as f:
        f.write(
            "Sounds are derived from the Versilian Community Sample Library (VCSL),\n"
            "released under CC0 1.0 Universal (public domain).\n"
            "https://github.com/sgossner/VCSL\n"
            "Edits: mixed to mono, trimmed, loudness-matched and faded.\n"
        )


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
