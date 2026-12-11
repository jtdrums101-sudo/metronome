#!/usr/bin/env python3
"""Turns the Muldjord rock/metal drum kit into the app's drum sounds.

Usage:  python3 -I tools/prepare_drums.py <kit_dir> <out_dir>

<kit_dir> is the unpacked MuldjordKit (the FreePats "MuldjordKit-20201018.h2drumkit", a
tar.gz: https://freepats.zenvoid.org/Percussion/acoustic-drum-kit.html), holding files named
"<layer>-<Drum>.flac" (layer 1 = softest). Licence: Creative Commons Attribution 4.0, recorded
by Lars Muldjord, assembled by the FreePats project. Credit must stay in the app (CREDITS.txt).

For each drum it picks three velocity layers (soft / medium / hard), decodes them with
macOS `afconvert` (there is no FLAC decoder in plain Python), mixes to mono, trims the silence
before the hit, cuts the tail at a length cap with a fade, and levels the three together so the
hardest hit peaks at a per-drum level (VOICING; hi-hats well below the kit; the soft hits stay
proportionally softer). Kick, snare and toms get a low shelf for weight and soft saturation for
density; kick, snare, toms and hi-hats are noise-gated so the multi-mic bleed does not ring on. Writes 16-bit mono
44.1 kHz WAVs, kit.json and CREDITS.txt. Pure Python otherwise, no dependencies.
"""
import json
import math
import os
import struct
import subprocess
import sys
import tempfile
import wave

# (id, display name, source drum in the kit, max length in seconds)
DRUMS = [
    ("kick", "Kick", "KdrumL", 0.45),
    ("snare", "Snare", "Snare", 0.32),
    ("snare-alt", "Snare (alt)", "Snare2", 0.32),
    ("hihat-closed", "Hi-hat closed", "HihatClosed", 0.22),
    ("hihat-open", "Hi-hat open", "HihatOpen", 0.80),
    ("tom-1", "Tom 1", "Tom1", 0.38),
    ("tom-2", "Tom 2", "Tom2", 0.4),
    ("tom-3", "Tom 3", "Tom3", 0.45),
    ("tom-4", "Floor tom", "Tom4", 0.5),
    ("crash-left", "Crash left", "CrashL", 2.40),
    ("crash-right", "Crash right", "CrashR", 2.40),
    ("ride", "Ride", "RideR", 1.60),
    ("ride-bell", "Ride bell", "RideRBell", 1.30),
    ("china", "China", "China", 1.80),
]
RATE = 44100
# Longer, smoother fade-outs (seconds) for the drums whose natural tail rings too long.
FADE = {"snare": 0.20, "snare-alt": 0.20, "tom-1": 0.22, "tom-2": 0.22, "tom-3": 0.25, "tom-4": 0.28}


def db(v):
    return 10 ** (v / 20)


# Per drum: the loudness of the hardest hit (RMS over its first 250 ms, in dBFS; this, not the peak,
# is what makes a long-ringing tom or a bright cymbal seem louder than a kick, so it sets the
# balance of the kit; the peak is capped at -1 dBFS), low-end weight (a low shelf: Hz, dB),
# an optional peak for crack/attack (Hz, dB, Q), saturation drive (1 = none) and a noise gate
# (threshold in dB below that hit's own peak, hold ms, release ms) that closes the tail so the
# multi-mic bleed and room rumble do not ring on. Cymbals are not gated: their sustain is the sound. The hi-hats are
# kept well below the kit; kick, snare and toms get body and density.
VOICING = {
    "kick": dict(loud=-18.0, shelf=(95, 4.5), bump=(3200, 1.5, 1.0)),
    "snare": dict(loud=-18.5, shelf=(190, 3.0), bump=(2600, 2.0, 0.9)),
    "snare-alt": dict(loud=-18.5, shelf=(190, 3.0), bump=(2600, 2.0, 0.9)),
    "tom-1": dict(loud=-21.5, shelf=(130, 3.5)),
    "tom-2": dict(loud=-21.0, shelf=(120, 4.0)),
    "tom-3": dict(loud=-21.0, shelf=(110, 4.0)),
    "tom-4": dict(loud=-21.5, shelf=(90, 4.5)),
    "hihat-closed": dict(loud=-35.0),
    "hihat-open": dict(loud=-33.0),
    "crash-left": dict(loud=-30.0),
    "crash-right": dict(loud=-30.0),
    "china": dict(loud=-30.5),
    "ride": dict(loud=-32.0),
    "ride-bell": dict(loud=-34.0),
}


def biquad(x, kind, f0, gain_db, q=0.707):
    """RBJ audio-EQ-cookbook filter: "lowshelf" or "peak"."""
    a = 10 ** (gain_db / 40)
    w = 2 * math.pi * f0 / RATE
    cw, sw = math.cos(w), math.sin(w)
    if kind == "lowshelf":
        al = sw / 2 * math.sqrt(2)  # shelf slope 1
        r = 2 * math.sqrt(a) * al
        b0, b1, b2 = a * ((a + 1) - (a - 1) * cw + r), 2 * a * ((a - 1) - (a + 1) * cw), a * ((a + 1) - (a - 1) * cw - r)
        a0, a1, a2 = (a + 1) + (a - 1) * cw + r, -2 * ((a - 1) + (a + 1) * cw), (a + 1) + (a - 1) * cw - r
    else:
        al = sw / (2 * q)
        b0, b1, b2 = 1 + al * a, -2 * cw, 1 - al * a
        a0, a1, a2 = 1 + al / a, -2 * cw, 1 - al / a
    b0, b1, b2, a1, a2 = b0 / a0, b1 / a0, b2 / a0, a1 / a0, a2 / a0
    y, x1, x2, y1, y2 = [], 0.0, 0.0, 0.0, 0.0
    for v in x:
        o = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        y.append(o)
        x2, x1, y2, y1 = x1, v, y1, o
    return y


def gate(x, thresh_db, hold_ms, release_ms):
    """Noise gate: the hit opens it at once; once the level has stayed under the threshold
    (relative to the hit's own peak) for the hold time, the gain falls away over the release."""
    peak = max(abs(v) for v in x) or 1.0
    thr = peak * db(thresh_db)
    follow = math.exp(-1.0 / (0.004 * RATE))  # level follower: instant up, 4 ms down
    rel = math.exp(-1.0 / (release_ms / 1000 * RATE / 4))  # ~4 time constants over the release
    hold = int(hold_ms / 1000 * RATE)
    env = g = 1.0
    quiet = 0
    out = []
    for v in x:
        a = abs(v)
        env = a if a > env else env * follow
        if env > thr:
            quiet = 0
            g = 1.0
        else:
            quiet += 1
            if quiet > hold:
                g *= rel
        out.append(v * g)
    return out


def voice(x, v):
    """Body and density for one hit: low shelf, attack bump, soft saturation, then the gate."""
    if "shelf" in v:
        x = biquad(x, "lowshelf", v["shelf"][0], v["shelf"][1])
    if "bump" in v:
        x = biquad(x, "peak", v["bump"][0], v["bump"][1], v["bump"][2])
    d = v.get("drive", 1.0)
    if d > 1.0:
        t = math.tanh(d)
        x = [math.tanh(d * s) / t for s in x]
    if "gate" in v:
        x = gate(x, *v["gate"])
    return x


def decode(flac, tmp):
    """FLAC -> float mono samples + source rate, through afconvert's 16-bit WAV."""
    wav = os.path.join(tmp, "x.wav")
    subprocess.run(["afconvert", "-f", "WAVE", "-d", "LEI16", flac, wav], check=True)
    with open(wav, "rb") as f:
        data = f.read()
    # the WAV header may be WAVE_FORMAT_EXTENSIBLE, which Python's wave module refuses: read the chunks
    pos, ch, rate, bits, pcm = 12, 1, 44100, 16, b""
    while pos + 8 <= len(data):
        tag, size = data[pos:pos + 4], struct.unpack("<I", data[pos + 4:pos + 8])[0]
        body = data[pos + 8:pos + 8 + size]
        if tag == b"fmt ":
            ch, rate, bits = struct.unpack("<H", body[2:4])[0], struct.unpack("<I", body[4:8])[0], struct.unpack("<H", body[14:16])[0]
        elif tag == b"data":
            pcm = body
        pos += 8 + size + (size & 1)
    assert bits == 16, bits
    n = len(pcm) // 2
    s = struct.unpack("<%dh" % n, pcm[:n * 2])
    mono = [sum(s[i:i + ch]) / (ch * 32768.0) for i in range(0, n - ch + 1, ch)]
    return mono, rate


def resample(x, src, dst):
    if src == dst:
        return x
    r = src / dst
    out = []
    for i in range(int(len(x) / r)):
        p = i * r
        j = int(p)
        f = p - j
        a = x[j]
        b = x[j + 1] if j + 1 < len(x) else a
        out.append(a + (b - a) * f)
    return out


def trim_and_fade(x, max_len, fade_s=0.12):
    peak = max(abs(v) for v in x) or 1.0
    start = next((i for i, v in enumerate(x) if abs(v) > 0.05 * peak), 0)
    start = max(0, start - int(0.002 * RATE))  # keep 2 ms before the hit
    x = x[start:start + int(max_len * RATE)]
    fade = min(len(x) // 2, int(fade_s * RATE))
    for i in range(fade):
        x[len(x) - fade + i] *= 0.5 * (1 + math.cos(math.pi * i / fade))
    return x


def pick_layers(kit, drum):
    """Three layers (soft, medium, hard) out of the ones this drum has."""
    have = sorted(int(n.split("-")[0]) for n in os.listdir(kit) if n.endswith("-%s.flac" % drum))
    if not have:
        raise SystemExit("no samples for %s" % drum)
    if len(have) <= 3:
        return have
    return [have[round(q * (len(have) - 1))] for q in (0.25, 0.6, 0.95)]


def main(kit, out):
    os.makedirs(out, exist_ok=True)
    kit_json = []
    total = 0
    with tempfile.TemporaryDirectory() as tmp:
        for ident, name, drum, max_len in DRUMS:
            layers = pick_layers(kit, drum)
            hits = []
            for n in layers:
                x, rate = decode(os.path.join(kit, "%d-%s.flac" % (n, drum)), tmp)
                hits.append(trim_and_fade(resample(x, rate, RATE), max_len, FADE.get(ident, 0.12)))
            v = VOICING.get(ident, {})
            hits = [voice(h, v) for h in hits]
            loudest = max(max(abs(s) for s in h) for h in hits) or 1.0
            first = max(hits, key=lambda h: max(abs(t) for t in h))[:int(0.25 * RATE)]
            rms = math.sqrt(sum(t * t for t in first) / len(first)) or 1.0
            gain = min(db(v["loud"]) / rms, db(-1.0) / loudest)
            files = []
            for i, h in enumerate(hits):
                fn = "%s-%d.wav" % (ident, i + 1)
                with wave.open(os.path.join(out, fn), "wb") as w:
                    w.setnchannels(1)
                    w.setsampwidth(2)
                    w.setframerate(RATE)
                    w.writeframes(struct.pack("<%dh" % len(h), *[max(-32768, min(32767, int(round(v * gain * 32767)))) for v in h]))
                files.append(fn)
                total += os.path.getsize(os.path.join(out, fn))
            kit_json.append({"id": ident, "name": name, "layers": files})
            print("%-14s layers %s  %.2fs" % (ident, layers, len(hits[-1]) / RATE))
    with open(os.path.join(out, "kit.json"), "w") as f:
        json.dump({"name": "Muldjord rock kit", "drums": kit_json}, f, indent=1)
    with open(os.path.join(out, "CREDITS.txt"), "w") as f:
        f.write(
            "Drum sounds: MuldjordKit, recorded by Lars Muldjord (2010); the stereo version assembled by the\n"
            "FreePats project (https://freepats.zenvoid.org/Percussion/acoustic-drum-kit.html).\n"
            "Licence: Creative Commons Attribution 4.0 International (https://creativecommons.org/licenses/by/4.0/).\n"
            "Changes: three velocity layers chosen per drum, converted to mono 44.1 kHz, trimmed, faded, equalised and levelled.\n")
    print("total %.1f KB" % (total / 1024))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
