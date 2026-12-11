#!/usr/bin/env python3
"""Builds app/assets/library/songs.json, the play-along song library.

Usage:  python3 tools/make_library.py app/assets/library/songs.json

What is in it, and what is not:
  * tempo: a number per song. Cross-checked on GetSongBPM, SongBPM and Tunebat (public tempo
    databases). Where they disagree by a factor of two (they often do for fast metal) the pulse a
    drummer counts (snare on 2 and 4) was picked; the app lets you halve or double it.
  * running time: the studio length, used to scale the layout below. Facts, not creative content.
  * sections and grooves: NOT a transcription. Each song gets a generic layout (intro, verses,
    choruses, solo, outro) scaled so its total length matches the song, and one of the app's own
    built-in grooves per section. No tabs, notation or recordings are included or copied.
The library is labelled "approximate" in the app; edit a song after adding it to correct it.
"""
import json
import sys

# style -> groove per section kind
STYLES = {
    "heavy": dict(intro="half-time", verse="half-time", pre="rock-driving", chorus="half-time", solo="rock-basic", outro="half-time"),
    "rock": dict(intro="rock-basic", verse="rock-basic", pre="rock-driving", chorus="rock-driving", solo="rock-basic", outro="rock-driving"),
    "gallop": dict(intro="gallop", verse="gallop", pre="gallop", chorus="rock-driving", solo="gallop", outro="gallop"),
    "thrash": dict(intro="skank", verse="rock-driving", pre="skank", chorus="skank", solo="rock-driving", outro="double-kick"),
    "speed": dict(intro="double-kick", verse="double-kick", pre="double-kick", chorus="double-kick", solo="double-kick", outro="double-kick"),
}

# form -> (kind, name, weight)
FORMS = {
    "classic": [("intro", "Intro", 1), ("verse", "Verse", 2), ("chorus", "Chorus", 1), ("verse", "Verse", 2),
                ("chorus", "Chorus", 1), ("solo", "Solo", 2), ("chorus", "Chorus", 1), ("outro", "Outro", 1)],
    "short": [("intro", "Intro", 1), ("verse", "Verse", 2), ("chorus", "Chorus", 1), ("verse", "Verse", 2),
              ("chorus", "Chorus", 1), ("solo", "Solo", 1), ("chorus", "Chorus", 1), ("outro", "Outro", 1)],
    "pre": [("intro", "Intro", 1), ("verse", "Verse", 2), ("pre", "Pre-chorus", 1), ("chorus", "Chorus", 1),
            ("verse", "Verse", 2), ("pre", "Pre-chorus", 1), ("chorus", "Chorus", 1), ("solo", "Solo", 2),
            ("chorus", "Chorus", 1), ("outro", "Outro", 2)],
    "epic": [("intro", "Intro", 2), ("verse", "Verse", 2), ("chorus", "Chorus", 1), ("verse", "Verse", 2),
             ("chorus", "Chorus", 1), ("solo", "Solo", 3), ("verse", "Verse", 2), ("chorus", "Chorus", 1),
             ("solo", "Solo", 2), ("outro", "Outro", 2)],
}

# artist, title, bpm, studio length "m:ss", style, form, tempo note
SONGS = [
    ("Metallica", "Enter Sandman", 123, "5:32", "heavy", "pre", "All three tempo sites agree on 123."),
    ("Metallica", "Seek & Destroy", 140, "4:15", "thrash", "classic", "Sites say 140 to 141."),
    ("Metallica", "Whiplash", 160, "4:09", "thrash", "classic", "Sites say 158 to 161."),
    ("Metallica", "Sad But True", 88, "5:24", "heavy", "classic", "Sites say 86 to 89."),
    ("Metallica", "For Whom the Bell Tolls", 115, "5:09", "heavy", "classic", "Sites say 112 to 118."),
    ("Metallica", "Battery", 196, "5:12", "gallop", "classic", "Main riff tempo; the acoustic intro is not included."),
    ("Metallica", "Master of Puppets", 212, "8:36", "gallop", "epic", "Main riff tempo (212); the clean middle section is slower and is not modelled."),
    ("Iron Maiden", "The Trooper", 162, "4:11", "gallop", "classic", "One listing says 162; the 87 on another is half of it."),
    ("Iron Maiden", "Run to the Hills", 172, "3:53", "gallop", "short", "Sites say 172 to 174."),
    ("Iron Maiden", "Aces High", 130, "4:29", "gallop", "classic", "Sites say 129 to 134."),
    ("Iron Maiden", "The Number of the Beast", 100, "4:50", "heavy", "classic", "Sites say 100; one lists 196, which is double."),
    ("Iron Maiden", "Wasted Years", 154, "5:07", "rock", "classic", "All sites say 154."),
    ("Iron Maiden", "Fear of the Dark", 110, "7:18", "heavy", "epic", "Sites say 109 to 110; 218 is double. The first part is slow, later parts speed up."),
    ("Iron Maiden", "2 Minutes to Midnight", 96, "6:01", "gallop", "epic", "Sites say 94 to 95; one says 192, which is double."),
    ("Judas Priest", "Breaking the Law", 164, "2:35", "rock", "short", "Most sites say 164 to 167; 82 is half."),
    ("Judas Priest", "Painkiller", 207, "6:06", "speed", "epic", "One site says 207."),
    ("Judas Priest", "Living After Midnight", 136, "3:30", "rock", "short", "Sites say 135 to 136."),
    ("Judas Priest", "You've Got Another Thing Comin'", 148, "5:09", "rock", "classic", "One site says 148."),
    ("Judas Priest", "Hell Bent for Leather", 192, "2:39", "rock", "short", "Sites say 192; 96 is half."),
    ("Judas Priest", "Electric Eye", 97, "3:38", "rock", "short", "Sites say 97; 192 is double."),
    ("Judas Priest", "Turbo Lover", 152, "5:33", "rock", "classic", "Sites say 151 to 152."),
    ("Judas Priest", "Metal Gods", 101, "3:58", "heavy", "classic", "Sites say 99 to 101."),
]


def seconds(t):
    m, s = t.split(":")
    return int(m) * 60 + int(s)


def slug(s):
    return "".join(c.lower() if c.isalnum() else "-" for c in s).strip("-").replace("--", "-")


def layout(bpm, length, style, form):
    """Sections whose bars add up to the song's length (in whole 4-bar groups)."""
    parts = FORMS[form]
    total_bars = max(len(parts), round(seconds(length) / (240.0 / bpm)))
    wsum = sum(w for _, _, w in parts)
    bars = [max(4, int(round(total_bars * w / wsum / 4.0)) * 4) for _, _, w in parts]
    g = STYLES[style]
    out = []
    for (kind, name, _), b in zip(parts, bars):
        sec = {"name": name, "bars": b, "groove": g[kind]}
        if kind != "intro":
            sec["fill"] = "fill-snare"
        out.append(sec)
    return out


def main(path):
    songs = []
    for artist, title, bpm, length, style, form, note in SONGS:
        songs.append({
            "id": "lib-%s-%s" % (slug(artist), slug(title)),
            "artist": artist,
            "title": title,
            "bpm": bpm,
            "length": length,
            "tempoNote": note,
            "sections": layout(bpm, length, style, form),
        })
    with open(path, "w") as f:
        json.dump({"version": 1, "songs": songs}, f, indent=1, ensure_ascii=False)
    for s in songs:
        bars = sum(x["bars"] for x in s["sections"])
        print("%-12s %-34s %3d bpm  %3d bars  ~%s" % (s["artist"], s["title"], s["bpm"], bars, s["length"]))


if __name__ == "__main__":
    main(sys.argv[1])
