#!/usr/bin/env python3
"""Generates the app's spoken counts and section cues in ONE voice.

Voice: Kokoro 82M v1.0 (Apache-2.0), voice "af_heart" blended 60/40 with "af_nicole"
(a calmer delivery: the plain voice sounded too insistent for an announcer).
https://huggingface.co/hexgrad/Kokoro-82M  /  ONNX files:
https://github.com/thewh1teagle/kokoro-onnx/releases/tag/model-files-v1.0
  kokoro-v1.0.int8.onnx, voices-v1.0.bin; config.json is the "vocab" file from the
  kokoro-onnx package (kokoro_onnx/config.json).

Usage (needs numpy + onnxruntime, e.g. in a venv):
  python3 tools/make_voice.py <kokoro.onnx> <voices.bin> <config.json> <app/assets>

The text front end is not used: each word's pronunciation is written out below in
Kokoro's own phoneme alphabet (A = "ay" as in day, I = "eye", O = "oh", W = "ow",
ʤ = "j") and fed straight to the model. Writes assets/voice (1..16) and assets/cues
(section words), each with library.json, plus CREDITS.txt. Output sounds are trimmed,
loudness-matched and faded like the other assets; for the counts we also measure
"anchorMs" (where the vowel starts) so the engine can start the word early and land it
on the beat. Every spelling and setting below was picked by ear: a lone short word is
easily spelled out, stressed wrongly, or ends in a puff of breath.
"""
import json
import math
import os
import sys
import wave

import numpy as np
import onnxruntime as ort

COUNT_SPEED = 1.15  # counts: brisker than the section words so they fit fast tempos
CUE_SPEED = 0.9     # section words: slower = calmer
TARGET_RMS_DB = -19.0
PEAK_LIMIT = 0.89
FADE_SEC = 0.015
WIN_SEC = 0.005
TAIL_HARD = 0.0056  # trailing silence cut: level below this share of the peak is dropped
TAIL_SOFT = 0.0008  # gentler: keeps the quiet final "n" of the teens

# n, word, phonemes, tail trim, extra ms kept after the word's main sound (None = keep all)
NUMBERS = [
    (1, "one", "wˈʌn", TAIL_HARD, None), (2, "two", "tˈu", TAIL_HARD, None),
    (3, "three", "θɹˈi", TAIL_HARD, None), (4, "four", "fˈɔɹ", TAIL_HARD, None),
    (5, "five", "fˈIv", TAIL_HARD, 80),  # ended early: the "v" came out as "fives"
    (6, "six", "sˈɪks", TAIL_HARD, 100), (7, "seven", "sˈɛvən", TAIL_HARD, None),
    (8, "eight", "ˈAt", TAIL_HARD, None), (9, "nine", "nˈIn", TAIL_HARD, None),
    (10, "ten", "tˈɛn", TAIL_HARD, None), (11, "eleven", "ɪlˈɛvən", TAIL_SOFT, None),
    (12, "twelve", "twˈɛlv", TAIL_HARD, 100), (13, "thirteen", "θɜɹtˈin", TAIL_SOFT, None),
    (14, "fourteen", "fɔɹtˈin", TAIL_SOFT, None), (15, "fifteen", "fɪftˈin", TAIL_SOFT, None),
    (16, "sixteen", "sɪkstˈin", TAIL_SOFT, None),
]
# key (stored in songs), label, phonemes, extra ms kept after the main sound
CUES = [
    ("intro", "Intro", "ˈɪntɹoʊ", None), ("verse", "Verse", "vˈɜɹs", None),
    ("preChorus", "Pre-chorus", "pɹˈikˈɔɹəs", None), ("chorus", "Chorus", "kˈɔɹəs", None),
    ("bridge", "Bridge", "bɹˈɪʤ", None), ("solo", "Solo", "sˈOlO", None),
    ("breakSection", "Break", "bɹˈAk", 100),  # the "k" otherwise trails a second sound
    ("fill", "Fill", "fˈɪl", None), ("outro", "Outro", "ˈWtɹˌoʊ", 100), ("end", "End", "ˈɛnd", None),
    ("riff", "Riff", "ɹˈɪf", None), ("breakdown", "Breakdown", "bɹˈAkdˌWn", None),
    ("turnaround", "Turnaround", "tˈɜɹnɚɹˌWnd", None),
]
VOICE_MIX = (("af_heart", 0.6), ("af_nicole", 0.4))


class Voice:
    def __init__(self, model, voices, config):
        self.vocab = json.load(open(config))["vocab"]
        table = np.load(voices)
        self.styles = sum(table[name] * w for name, w in VOICE_MIX)
        self.session = ort.InferenceSession(model, providers=["CPUExecutionProvider"])
        self.rate = 24000

    def synth(self, phonemes, speed):
        for ch in phonemes:
            if ch not in self.vocab:
                raise SystemExit("phoneme %r is not in the voice's table (%r)" % (ch, phonemes))
        toks = [self.vocab[c] for c in phonemes]
        out = self.session.run(None, {
            "tokens": np.array([[0, *toks, 0]], dtype=np.int64),
            "style": self.styles[len(toks) - 1].astype(np.float32),
            "speed": np.array([speed], dtype=np.float32)})
        return [float(v) for v in out[0].squeeze()]


def fade_out(x, sr):
    f = min(int(sr * FADE_SEC), len(x))
    for i in range(f):
        x[len(x) - f + i] *= 0.5 * (1 + math.cos(math.pi * (i + 1) / f))


def process(x, sr, max_sec, tail=TAIL_HARD, keep_ms=None):
    pk = max(abs(v) for v in x)
    onset = next(i for i, v in enumerate(x) if abs(v) > 0.04 * pk)
    x = x[max(0, onset - int(sr * 0.003)):]
    win = int(sr * WIN_SEC)
    env = [math.sqrt(sum(v * v for v in x[i:i + win]) / win) for i in range(0, len(x) - win, win)]
    emax = max(env)
    last = max(k for k, e in enumerate(env) if e > emax * tail)
    x = x[: min(len(x), (last + 2) * win, int(sr * max_sec))]

    rms = math.sqrt(sum(v * v for v in x) / len(x))
    gain = 10 ** (TARGET_RMS_DB / 20) / rms
    peak = max(abs(v) for v in x) * gain
    if peak > PEAK_LIMIT:
        gain *= PEAK_LIMIT / peak
    x = [v * gain for v in x]
    fade_out(x, sr)

    env = [math.sqrt(sum(v * v for v in x[i:i + win]) / win) for i in range(0, len(x) - win, win)]
    emax = max(env)
    first = next(k for k, e in enumerate(env) if e >= 0.5 * emax)
    anchor_ms = min(80.0, max(10.0, first * WIN_SEC * 1000 - 10.0))

    if keep_ms is not None:
        # end `keep_ms` after the voiced body (levels >= 30% of the peak): the faint breath or
        # click that follows a final consonant is dropped, then a short fade
        body = max(k for k, e in enumerate(env) if e >= 0.30 * emax)
        x = x[: min(len(x), (body + 1) * win + int(sr * keep_ms / 1000))]
        fade_out(x, sr)
    return x, anchor_ms


def write_wav(path, x, sr):
    w = wave.open(path, "wb")
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(sr)
    w.writeframes(b"".join(int(round(max(-1, min(1, v)) * 32767)).to_bytes(2, "little", signed=True) for v in x))
    w.close()


CREDITS = (
    'Spoken words are generated with the Kokoro 82M v1.0 text-to-speech model (Apache-2.0),\n'
    'voices "af_heart" and "af_nicole" blended.\n'
    "https://huggingface.co/hexgrad/Kokoro-82M\n"
    "Edits: trimmed, loudness-matched and faded.\n"
)


def main(model, voices, config, assets):
    voice = Voice(model, voices, config)
    sr = voice.rate

    vdir = os.path.join(assets, "voice")
    os.makedirs(vdir, exist_ok=True)
    manifest = []
    for n, word, ph, tail, keep in NUMBERS:
        y, anchor = process(voice.synth(ph, COUNT_SPEED), sr, 1.0, tail, keep)
        fname = "%02d-%s.wav" % (n, word)
        write_wav(os.path.join(vdir, fname), y, sr)
        manifest.append({"n": n, "word": word, "file": fname, "anchorMs": round(anchor, 1)})
        print(f"count {n:2d} {word:9s} {len(y) / sr * 1000:4.0f} ms  anchor {anchor:4.0f} ms")
    json.dump(manifest, open(os.path.join(vdir, "library.json"), "w"), indent=2)
    open(os.path.join(vdir, "CREDITS.txt"), "w").write(CREDITS)

    cdir = os.path.join(assets, "cues")
    os.makedirs(cdir, exist_ok=True)
    manifest = []
    for key, label, ph, keep in CUES:
        y, _ = process(voice.synth(ph, CUE_SPEED), sr, 1.5, TAIL_HARD, keep)
        fname = key + ".wav"
        write_wav(os.path.join(cdir, fname), y, sr)
        manifest.append({"key": key, "label": label, "file": fname})
        print(f"cue   {label:10s} {len(y) / sr * 1000:4.0f} ms")
    json.dump(manifest, open(os.path.join(cdir, "library.json"), "w"), indent=2)
    open(os.path.join(cdir, "CREDITS.txt"), "w").write(CREDITS)


if __name__ == "__main__":
    if len(sys.argv) != 5:
        sys.exit(__doc__)
    main(*sys.argv[1:])
