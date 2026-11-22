#!/usr/bin/env python3
"""Cuts the spoken count words (one..sixteen) out of a recording.

Usage:  python3 -I tools/prepare_voice.py <numbers.wav> <out_dir>

<numbers.wav> is "Numbers from one to a million" by rfc1394 (CC0), converted
to 16-bit WAV:  afconvert -f WAVE -d LEI16 numbers.mp3 numbers.wav
https://opengameart.org/content/numbers-one-million

The recording says 1..20 first, each word separated by silence. Words are found
by their energy, trimmed, loudness-matched and faded. For each word we also
measure "anchorMs": roughly where the vowel starts, so the engine can start
the word slightly early and land the vowel on the beat.
"""
import json
import math
import os
import struct
import sys
import wave

WORDS = ["one", "two", "three", "four", "five", "six", "seven", "eight", "nine",
         "ten", "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen"]
WIN_SEC = 0.005
MERGE_GAP_SEC = 0.28     # silence shorter than this stays inside one word
TARGET_RMS_DB = -19.0
PEAK_LIMIT = 0.89
FADE_SEC = 0.012
MAX_WORD_SEC = 0.75


def load_mono(path):
    w = wave.open(path)
    n, ch, sr = w.getnframes(), w.getnchannels(), w.getframerate()
    assert w.getsampwidth() == 2, "expects 16-bit WAV"
    x = struct.unpack("<%dh" % (n * ch), w.readframes(n))
    if ch > 1:
        x = [sum(x[i:i + ch]) / ch for i in range(0, len(x), ch)]
    return [v / 32768.0 for v in x], sr


def find_words(x, sr):
    win = int(sr * WIN_SEC)
    env = [math.sqrt(sum(v * v for v in x[i:i + win]) / win) for i in range(0, len(x) - win, win)]
    thr = max(env) * 0.03
    act = [e > thr for e in env]
    gap = int(MERGE_GAP_SEC / WIN_SEC)
    segs, i = [], 0
    while i < len(act):
        if not act[i]:
            i += 1
            continue
        j = i
        while j < len(act) and any(act[j:j + gap]):
            j += 1
        segs.append((i * win, j * win))
        i = j + gap
    return [(a, b) for a, b in segs if (b - a) / sr > 0.08]


def process(seg, sr):
    pk = max(abs(v) for v in seg)
    onset = next(i for i, v in enumerate(seg) if abs(v) > 0.04 * pk)
    seg = seg[max(0, onset - int(sr * 0.003)):]
    seg = seg[: int(sr * MAX_WORD_SEC)]

    rms = math.sqrt(sum(v * v for v in seg) / len(seg))
    gain = 10 ** (TARGET_RMS_DB / 20) / rms
    peak = max(abs(v) for v in seg) * gain
    if peak > PEAK_LIMIT:
        gain *= PEAK_LIMIT / peak
    seg = [v * gain for v in seg]

    f = min(int(sr * FADE_SEC), len(seg))
    for i in range(f):
        seg[len(seg) - f + i] *= 0.5 * (1 + math.cos(math.pi * (i + 1) / f))

    # anchor: where the 5 ms envelope first reaches half of its maximum
    win = int(sr * WIN_SEC)
    env = [math.sqrt(sum(v * v for v in seg[i:i + win]) / win) for i in range(0, len(seg) - win, win)]
    emax = max(env)
    first = next(k for k, e in enumerate(env) if e >= 0.5 * emax)
    anchor_ms = min(80.0, max(10.0, first * WIN_SEC * 1000 - 10.0))
    return seg, anchor_ms


def write_wav(path, x, sr):
    w = wave.open(path, "wb")
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(sr)
    w.writeframes(b"".join(int(round(max(-1, min(1, v)) * 32767)).to_bytes(2, "little", signed=True) for v in x))
    w.close()


def main(src, out_dir):
    x, sr = load_mono(src)
    segs = find_words(x, sr)
    if len(segs) < len(WORDS):
        sys.exit("expected at least %d words, found %d" % (len(WORDS), len(segs)))
    os.makedirs(out_dir, exist_ok=True)
    manifest = []
    for n, word in enumerate(WORDS, start=1):
        a, b = segs[n - 1]
        y, anchor = process(x[a:b], sr)
        fname = "%02d-%s.wav" % (n, word)
        write_wav(os.path.join(out_dir, fname), y, sr)
        manifest.append({"n": n, "word": word, "file": fname, "anchorMs": round(anchor, 1)})
        print(f"{n:2d} {word:9s} {len(y) / sr * 1000:4.0f} ms  anchor {anchor:5.1f} ms")
    with open(os.path.join(out_dir, "library.json"), "w") as f:
        json.dump(manifest, f, indent=2)
    with open(os.path.join(out_dir, "CREDITS.txt"), "w") as f:
        f.write(
            'Spoken numbers are cut from "Numbers from one to a million" by rfc1394,\n'
            "released under CC0 (public domain).\n"
            "https://opengameart.org/content/numbers-one-million\n"
            "Edits: split into single words, trimmed, loudness-matched and faded.\n"
        )


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(sys.argv[1], sys.argv[2])
