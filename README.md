# Metronome

Flutter UI (Android + Windows) on a shared C++ audio core.

    core/   C++17 engine (timing, mixing, WAV export, miniaudio output)
    app/    Flutter app: engine/ (FFI + interface), state/, ui/

## Status
Working and tested:
- Core: sample-counted scheduler, any time signature incl. odd-meter grouping,
  subdivisions, per-section count-ins, tempo ramps, per-role sound/pitch/decay/
  volume, looping, live output, WAV export (16/24/32-bit) from the same renderer.
- App: tempo (slider, ±, hold-to-repeat, type-in, tap tempo), time signature
  with presets and accent grouping, subdivision, count-in, beat indicator,
  Sounds tab (sound/pitch/decay/volume per role, preview, reset).

- Sound library: 22 real recordings (6 woodblocks, claves, log drums, cowbells,
  agogo, hi-hats, cajon, clap) from VCSL (CC0). Rebuild with
  `python3 -I tools/prepare_sounds.py <raw_dir> app/assets/sounds`; credits in
  `app/assets/sounds/CREDITS.txt`.
- Decay = time for the sound to fade 20 dB; the far right of the slider is the
  recording untouched. Dark theme by default.

- Voice: ONE voice for everything - the Piper "ljspeech" neural voice (trained on
  the public-domain LJ Speech data). Spoken counts "one".."sixteen" on every
  beat (also in the count-in, optional click mute; each word starts slightly
  early via a per-word anchor so its vowel lands on the beat) and section
  announcements (Intro, Verse, Pre-chorus, Chorus, Bridge, Solo, Break, Fill,
  Outro, End) spoken in the last two beats before a section starts. Regenerate
  with `tools/make_voice.py` (needs numpy + onnxruntime + the voice model).
  Words use hand-written pronunciations: check by ear. No subdivision words yet.
- Songs: sections with bars, tempo (steady or gradual change), meter + accent
  grouping, subdivision and count-in; drag to reorder, repeat, play from the list
  or editor with live progress; stored on the device (`songs.json`, atomic writes).

- Export (song editor or song list menu -> Export): WAV 16/24/32-bit float, FLAC
  16/24-bit (own encoder in `core/src/flac.cpp`, verified bit-for-bit against
  Apple's decoder) and a MIDI click track (tempo map, time signatures, section
  markers, GM percussion on channel 10). Options: 44.1/48 kHz, stereo/mono, click /
  voice count / section announcements. Saved through the system save dialog
  (`file_picker`); the whole file is held in memory, so very large WAVs are flagged.
  MP3 is not offered: the usual encoder (LAME) is LGPL and needs a licensing decision.

Not built yet: playlists, background playback service on Android, ads.

## Tests (macOS)
    cd core && ./build.sh                 # 224 engine checks, builds libmetronome_core.dylib
    cd ../app && flutter test             # 108 tests, incl. real-engine FFI tests
    ./core/out/play_demo                  # live audio smoke test (3 bars)

## Run on the Windows test PC
Prerequisites: Flutter SDK, Visual Studio 2022 with the "Desktop development
with C++" workload (includes CMake). Copy this whole folder (core/ and app/), then:

    cd app
    flutter run -d windows

`app/windows/CMakeLists.txt` builds `core/` into metronome_core.dll next to the exe.

## Run on Android
Needs Android Studio / SDK + NDK and a phone with USB debugging:

    cd app
    flutter run -d <device>

`app/android/app/build.gradle.kts` builds `core/` via CMake (version 3.22.1, install
it through the SDK Manager). Check that the click stays tight with the screen off
once background playback is added.

## Known limits
- Windows/Android native builds are wired up but NOT yet built or run by me
  (developed on macOS without Android SDK or Windows).
- Setters and the audio callback share a mutex (microsecond sections); make lock-free later.
- Decay can shorten a recorded sample but not lengthen it past its natural tail
  (a gentle tail-extension could be added later).
- Position display leads audible output by about one audio buffer.
- `package:flutter/material.dart` is flagged deprecated in Flutter 3.50 (info
  only, still works); migrate to `material_ui` later.
- Packages named com.example.metronome_app are placeholders; set a real
  application id before publishing.
