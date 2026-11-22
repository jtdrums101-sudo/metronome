#!/usr/bin/env python3
"""Generates the app's spoken counts and section cues in ONE voice.

Voice: Piper "ljspeech" (medium), a neural voice trained on the public-domain
LJ Speech dataset (https://keithito.com/LJ-Speech-Dataset/), model card:
https://huggingface.co/rhasspy/piper-voices/tree/main/en/en_US/ljspeech/medium

Usage (needs numpy + onnxruntime, e.g. in a venv):
  python3 tools/make_voice.py <ljspeech.onnx> <ljspeech.onnx.json> <app/assets>

The Piper phonemizer is not used: each word's pronunciation is written out below
(espeak "en" style phonemes, which is what this model was trained on) and fed
straight to the model. Writes assets/voice (1..16) and assets/cues (section
words), each with library.json, plus CREDITS.txt.
Output sounds are trimmed, loudness-matched and faded like the other assets;
for the counts we also measure "anchorMs" (where the vowel starts) so the
engine can start the word early and land it on the beat.
"""
import json
import math
import os
import sys
import wave

import numpy as np
import onnxruntime as ort

# n, word, phonemes (terminator "." is added)
NUMBERS = [
    (1, "one", "wˈʌn"), (2, "two", "tˈuː"), (3, "three", "θɹˈiː"), (4, "four", "fˈɔː"),
    (5, "five", "fˈaɪv"), (6, "six", "sˈɪks"), (7, "seven", "sˈɛvən"), (8, "eight", "ˈeɪt"),
    (9, "nine", "nˈaɪn"), (10, "ten", "tˈɛn"), (11, "eleven", "ɪlˈɛvən"), (12, "twelve", "twˈɛlv"),
    (13, "thirteen", "θɜːtˈiːn"), (14, "fourteen", "fɔːtˈiːn"), (15, "fifteen", "fɪftˈiːn"),
    (16, "sixteen", "sɪkstˈiːn"),
]
# key (stored in songs), label, phonemes
CUES = [
    ("intro", "Intro", "ˈɪntɹəʊ"), ("verse", "Verse", "vˈɜːs"), ("preChorus", "Pre-chorus", "pɹˈiːkˈɔːɹəs"),
    ("chorus", "Chorus", "kˈɔːɹəs"), ("bridge", "Bridge", "bɹˈɪdʒ"), ("solo", "Solo", "sˈəʊləʊ"),
    ("breakSection", "Break", "bɹˈeɪk"), ("fill", "Fill", "fˈɪl"), ("outro", "Outro", "ˈaʊtɹəʊ"),
    ("end", "End", "ˈɛnd"),
]
# NOTE: app/assets/cues/bridge.wav was picked by ear from several takes and is NOT
# reproduced by this script. The model turns a final "dg" into a long unvoiced hiss
# ("bridtsch"); the kept take was made with phonemes "bɹˈɪdʒə" (a vowel after the word
# voices the "dg"), the trailing vowel cut off right after the "dg", at
# noise_scale 0.3, length_scale 1.3, noise_w 0.3. Same voice and loudness as the rest.
# Re-running this script replaces it with the plain version, so copy it back.
COUNT_SPEED = 0.85  # counts are spoken ~15% faster so they fit fast tempos
TARGET_RMS_DB = -19.0
PEAK_LIMIT = 0.89
FADE_SEC = 0.015
WIN_SEC = 0.005


class Voice:
    def __init__(self, model, config):
        cfg = json.load(open(config))
        self.map = cfg["phoneme_id_map"]
        inf = cfg["inference"]
        self.scales = np.array([inf["noise_scale"], inf["length_scale"], inf["noise_w"]], dtype=np.float32)
        self.rate = cfg["audio"]["sample_rate"]
        self.session = ort.InferenceSession(model, providers=["CPUExecutionProvider"])

    def synth(self, phonemes, length_scale=None):
        ids = list(self.map["^"]) + list(self.map["_"])
        for ch in phonemes + ".":
            if ch not in self.map:
                raise SystemExit("phoneme %r is not in the voice's table (word %r)" % (ch, phonemes))
            ids += list(self.map[ch]) + list(self.map["_"])
        ids += list(self.map["$"])
        arr = np.expand_dims(np.array(ids, dtype=np.int64), 0)
        scales = self.scales.copy()
        if length_scale is not None:
            scales[1] = length_scale  # <1 = faster speech
        out = self.session.run(None, {"input": arr, "input_lengths": np.array([arr.shape[1]], dtype=np.int64),
                                      "scales": scales})
        return [float(v) for v in out[0].squeeze()]


def process(x, sr, max_sec):
    pk = max(abs(v) for v in x)
    onset = next(i for i, v in enumerate(x) if abs(v) > 0.04 * pk)
    x = x[max(0, onset - int(sr * 0.003)):]
    # cut trailing silence: last point where the 5 ms envelope is above -45 dB of its peak
    win = int(sr * WIN_SEC)
    env = [math.sqrt(sum(v * v for v in x[i:i + win]) / win) for i in range(0, len(x) - win, win)]
    emax = max(env)
    last = max(k for k, e in enumerate(env) if e > emax * 0.0056)
    x = x[: min(len(x), (last + 2) * win, int(sr * max_sec))]

    rms = math.sqrt(sum(v * v for v in x) / len(x))
    gain = 10 ** (TARGET_RMS_DB / 20) / rms
    peak = max(abs(v) for v in x) * gain
    if peak > PEAK_LIMIT:
        gain *= PEAK_LIMIT / peak
    x = [v * gain for v in x]
    f = min(int(sr * FADE_SEC), len(x))
    for i in range(f):
        x[len(x) - f + i] *= 0.5 * (1 + math.cos(math.pi * (i + 1) / f))

    env = [math.sqrt(sum(v * v for v in x[i:i + win]) / win) for i in range(0, len(x) - win, win)]
    emax = max(env)
    first = next(k for k, e in enumerate(env) if e >= 0.5 * emax)
    anchor_ms = min(80.0, max(10.0, first * WIN_SEC * 1000 - 10.0))
    return x, anchor_ms


def write_wav(path, x, sr):
    w = wave.open(path, "wb")
    w.setnchannels(1)
    w.setsampwidth(2)
    w.setframerate(sr)
    w.writeframes(b"".join(int(round(max(-1, min(1, v)) * 32767)).to_bytes(2, "little", signed=True) for v in x))
    w.close()


CREDITS = (
    'Spoken words are generated with the Piper "ljspeech" voice (MIT-licensed Piper TTS),\n'
    "trained on the public-domain LJ Speech dataset by Keith Ito.\n"
    "https://keithito.com/LJ-Speech-Dataset/\n"
    "https://huggingface.co/rhasspy/piper-voices/tree/main/en/en_US/ljspeech/medium\n"
    "Edits: trimmed, loudness-matched and faded.\n"
)


def main(model, config, assets):
    voice = Voice(model, config)
    sr = voice.rate

    vdir = os.path.join(assets, "voice")
    os.makedirs(vdir, exist_ok=True)
    manifest = []
    for n, word, ph in NUMBERS:
        y, anchor = process(voice.synth(ph, COUNT_SPEED), sr, 1.0)
        fname = "%02d-%s.wav" % (n, word)
        write_wav(os.path.join(vdir, fname), y, sr)
        manifest.append({"n": n, "word": word, "file": fname, "anchorMs": round(anchor, 1)})
        print(f"count {n:2d} {word:9s} {len(y) / sr * 1000:4.0f} ms  anchor {anchor:4.0f} ms")
    json.dump(manifest, open(os.path.join(vdir, "library.json"), "w"), indent=2)
    open(os.path.join(vdir, "CREDITS.txt"), "w").write(CREDITS)

    cdir = os.path.join(assets, "cues")
    os.makedirs(cdir, exist_ok=True)
    manifest = []
    for key, label, ph in CUES:
        y, _ = process(voice.synth(ph), sr, 1.2)
        fname = key + ".wav"
        write_wav(os.path.join(cdir, fname), y, sr)
        manifest.append({"key": key, "label": label, "file": fname})
        print(f"cue   {label:10s} {len(y) / sr * 1000:4.0f} ms")
    json.dump(manifest, open(os.path.join(cdir, "library.json"), "w"), indent=2)
    open(os.path.join(cdir, "CREDITS.txt"), "w").write(CREDITS)


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
