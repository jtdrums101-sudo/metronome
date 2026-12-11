# MetronomeX

A metronome and click-track app.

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
  Settings tab (sound/pitch/decay/volume per role, preview, reset).

- Sound library: 22 real recordings (6 woodblocks, claves, log drums, cowbells,
  agogo, hi-hats, cajon, clap) from VCSL (CC0). Rebuild with
  `python3 -I tools/prepare_sounds.py <raw_dir> app/assets/sounds`; credits in
  `app/assets/sounds/CREDITS.txt`.
- Decay = time for the sound to fade 20 dB; the far right of the slider is the
  recording untouched. Dark theme by default.

- Voice: ONE voice for everything - the Kokoro 82M neural voice (Apache-2.0; "af_heart"
  blended with the calmer "af_nicole"). Spoken counts "one".."sixteen" on every
  beat (also in the count-in, optional click mute; each word starts slightly
  early via a per-word anchor so its vowel lands on the beat) and section
  announcements (Intro, Verse, Pre-chorus, Chorus, Bridge, Solo, Break, Fill,
  Outro, End, Riff, Breakdown, Turnaround) spoken in the last two beats before a section starts. Regenerate
  with `tools/make_voice.py` (needs numpy + onnxruntime + the Kokoro model files, see the script header).
  "Only during the count-in" (Voice settings) counts you in by voice and then leaves the song with
  the plain click (the same applies to exports).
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

- Name and icon: the app is called MetronomeX. The icon is drawn by `tools/make_icon.py` into
  `app/assets/icon/`; `cd app && dart run flutter_launcher_icons` writes the Android and
  Windows icons from it. Still to settle before a Play Store release: the Android application
  id (`com.example.metronome_app`), which cannot change once uploaded.
- Look: the Runika logo red (#991505) on maroon-black. Three strengths of the red
  (fills / thin shapes / small text), contrast rules enforced in
  `app/test/theme_test.dart` (`app/lib/theme/app_theme.dart`).
- Layouts follow the window width (`app/lib/ui/breakpoints.dart`):
  * under 700 px, phone: big tempo number on top (tap to type), beat dots, a rotary knob with
    Start/Stop in its middle (it turns like a real knob: only movement counts, grabbing it
    anywhere changes nothing, three full turns from 20 to 300 BPM), four setting tiles;
    song sections as simple rows that open a sheet of large controls; Sounds as plain
    rows that open a sheet; bottom navigation bar;
  * 700-900 px: single centred column, section settings open inline;
  * 900 px and up, Windows: side navigation rail; the Metronome tab has the same knob as the
    phone (scale marks, Start/Stop in the middle, mouse wheel over it changes the tempo, 1 BPM
    per notch) with the settings beside it; Songs as list + editor, and from 1300 px the selected
    section's settings in a third pane; Sounds as a list with the selected sound's settings
    beside it; Playlists as list + editor. Everything grows with the window, up to a maximum.
  * Keyboard: Enter confirms a dialog wherever the focus is, Escape cancels.
  * Settings are saved between launches (`settings.json` next to the songs): the click sounds,
    tempo, meter, subdivision, count-in, voice options and the last export choices. Songs keep
    their own tempos and meters in `songs.json`; the click sounds are one set for everything.
  * Defaults: warm claves (beat 4 semitones below the accent); export WAV 24-bit 48 kHz stereo.
- Song sections are shown as coloured strips (list, editor, and per-song).

- Songs: play from any section (the play button on its row) - always with a count-in,
  even if the section has none in a normal playthrough. While a song plays, the same
  button, or Previous / Next section, jumps at the end of the current bar, followed by
  a count-in. Done in the engine (`metro_start_at`, `metro_jump_to`) so the bar line stays exact.
- Guitar tuner (Android only, a fifth tab): choose a tuning (Standard E, half step down,
  Standard D, Drop D / C# / C / B / A, DADGAD, open G / D / E, 7-string, bass) and the reference
  pitch (A4 = 415 to 466 Hz). It listens through the microphone (or a USB audio interface) and
  shows the note, the frequency and the error in cents; it picks the nearest string by itself or
  you lock one. The gauge zooms to +-10 cents close to the note, and +-1 cent counts as in tune.
  Pitch detection is in the C++ core (`core/src/tuner.cpp`): the period is found with a
  normalised autocorrelation (no octave errors, also when a small speaker loses the fundamental),
  then the exact peak of the fundamental is fitted in a Hann-windowed spectrum, which is not
  pulled by the sharp overtones of a stiff string. Tested on synthetic plucked strings: clean
  tones within 0.15 cent (usually 0.01), stiff noisy strings within 0.5 cent, every string of
  every tuning, 41 Hz to 1 kHz. The microphone is only on while the tab is open and the app is
  in front; opening the tab stops the metronome. Real phone microphones are noisier than these tests.
  Steadiness (`app/lib/tuner/tuner_controller.dart`): a ringing string fades into the room, and hum
  or rumble can look like a clean tone, so the tuner learns how loud the room is (first half second,
  then whenever no string rings), follows a note only while it is ~9.5 dB above the room, ignores the
  pick's first 140 ms, treats a jump to another pitch as a new string only after a fresh pluck and a few
  confirming readings, and holds (dimmed, "Held: pluck again") the last good reading when the string
  fades instead of chasing noise. `test/tuner_stream_test.dart` streams plucks with decay, hum and
  noise through the real detector to check this.
- Export several songs at once: "Export songs as audio…" in the menu on the Songs and Playlists
  screens. Choose the songs, choose the settings once (WAV / FLAC / MIDI, bit depth, sample rate,
  stereo or mono, click / voice count / announcements), and every song is rendered with them. Files
  are named "<song name> - click" (repeats become "Intro - click (2)"); several are saved together in one .zip
  with a single save dialog (on Windows: as separate files in a folder you choose, existing files
  are never overwritten), one song as an ordinary file. The files are built in memory, so the
  total is limited to about 400 MB (the page warns first; FLAC or mono keeps it small).
- Background: a maroon-black gradient with a soft red glow, faint dial rings and a faded metronome
  (`app/lib/ui/app_backdrop.dart`), one static layer behind every screen; cards are slightly see-through.
- Android navigation bar: sheets and full-screen lists leave room for it (and for the keyboard);
  `app/test/system_insets_test.dart` simulates it. Text fields close the keyboard on tap-outside / Done
  (`app/lib/ui/keyboard.dart`), which also stops the keyboard from reappearing after a menu closes.
- Sharing between devices: songs and playlists travel as a small `.metro` file (JSON,
  `app/lib/share/`). "Share…" on a song or playlist (a playlist brings its songs), or
  "Share everything…" from the menu on the Songs and Playlists screens; "Import from
  file…" in the same menu (and on the empty screens). Android opens the system share
  sheet (`share_plus`), Windows a Save dialog; import uses the file picker. Importing never
  deletes: new items are added, identical ones ignored, and items that exist but differ
  can be kept both (default), replaced or skipped. Sound settings are not part of the file.
- Playlists (setlists): songs in order (the same song can appear twice), play once
  through with a pause of 0-60 s between songs, or wait for Next. Play from any song,
  Previous / Next / Stop. Each song's own Repeat is ignored in a setlist. On Android the
  background service is held across the pauses. Saved on the device like songs.
  (`PlaylistRunner`, `app/lib/ui/playlists_page.dart`).

Not built yet: ads, song analyzer (idea parked: BPM / beat / section
detection for imported songs).

## Tests (macOS)
    cd core && ./build.sh                 # about 256 engine checks, builds libmetronome_core.dylib
    cd ../app && flutter test             # about 370 tests, incl. real-engine FFI tests
    ./core/out/play_demo                  # live audio smoke test (3 bars)

## Run on the Windows test PC
Prerequisites: Flutter SDK, Visual Studio 2022 with the "Desktop development
with C++" workload (includes CMake). Copy this whole folder (core/ and app/), then:

    cd app
    flutter run -d windows

`app/windows/CMakeLists.txt` builds `core/` into metronome_core.dll next to the exe.

## Android
The cloud build (`.github/workflows/build.yml`, job `android`) produces a release
APK signed with the debug key: download artifact `metronome-android`, copy
`app-release.apk` to the phone, allow "install unknown apps" for the app you open
it with, install. To build locally you need Android Studio / SDK + NDK 28 and
CMake 3.22.1:

    cd app && flutter build apk --release

Playback keeps running with the screen off through a foreground "media playback"
service (`android/.../PlaybackService.kt`, started over the `metronome/playback`
method channel): a notification is shown while the click plays, a partial wake lock
is held (6 h safety cap), and swiping the app away stops it. Android 13+ asks for
notification permission the first time you press play (the service works without it,
the notification is just hidden). The native library is linked for 16 KB pages.

## Updating the app

Every push to `main` builds and tests both apps, then CI publishes them as a GitHub Release
named `build-<run number>` with two files: `metronomex.apk` and `metronomex-windows.zip`.
The app reads the newest release (the repository is public, so no login is needed):

- At launch it checks quietly and shows "Update available" only when a newer build exists.
- **Settings tab → App → Check / Update** does the same on demand.
- **Android:** downloads the APK and opens the system installer; tap Install. The build is
  signed with the same key, so it replaces the old one and keeps its data. The first time,
  Android asks to allow installs from MetronomeX.
- **Windows:** downloads the zip, unpacks it, closes the app, swaps the files, restarts it
  (the old version is restored if the copy fails). The app folder must be writable
  (not `C:\Program Files`).

The installed build number comes from `--dart-define=BUILD_NUMBER` in CI; a local build shows
"development build" and treats every release as newer.

If a Windows update does not apply, the swap script leaves its log in
`%TEMP%\metronomex-update\update.log`.

## Known limits
- Windows is built and tested by CI and by the owner. The Android APK is built by CI but
  not yet tried on a phone (no Android SDK or device here): check audio timing, screen-off
  playback and the save dialog.
- Setters and the audio callback share a mutex (microsecond sections); make lock-free later.
- Decay can shorten a recorded sample but not lengthen it past its natural tail
  (a gentle tail-extension could be added later).
- Position display leads audible output by about one audio buffer.
- `package:flutter/material.dart` is flagged deprecated in Flutter 3.50 (info
  only, still works); migrate to `material_ui` later.
- Packages named com.example.metronome_app are placeholders; set a real
  application id before publishing.
