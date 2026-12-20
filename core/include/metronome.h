/* Metronome core - public C API (consumed from Dart via FFI).
 *
 * The same engine renders both live audio and exported files, so an
 * exported WAV is identical to what you hear on screen.
 * Timing is counted in output samples, never in wall-clock time.
 */
#ifndef METRONOME_H
#define METRONOME_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#if defined(_WIN32)
#define METRO_API __declspec(dllexport)
#else
#define METRO_API __attribute__((visibility("default")))
#endif

/* Each role has its own sound, pitch, decay and gain. */
enum {
  METRO_ROLE_ACCENT = 0,       /* first beat of a bar (and group starts, quieter) */
  METRO_ROLE_BEAT = 1,         /* ordinary beat */
  METRO_ROLE_SUB = 2,          /* subdivision ticks */
  METRO_ROLE_COUNTIN_ACCENT = 3,
  METRO_ROLE_COUNTIN_BEAT = 4,
  METRO_ROLE_COUNT = 5
};

#define METRO_MAX_GROUPS 8
#define METRO_VOICE_WORDS 16 /* spoken counts "one".."sixteen" */
#define METRO_CUE_WORDS 13   /* spoken section names (intro, verse, ...) */

/* Drum machine. The kit has METRO_DRUM_COUNT drums, each with 3 hit strengths (soft, normal,
 * loud), loaded as ordinary sounds and mapped with metro_set_drum_kit. */
enum {
  METRO_DRUM_KICK = 0,
  METRO_DRUM_SNARE = 1,
  METRO_DRUM_SNARE_ALT = 2,
  METRO_DRUM_HAT_CLOSED = 3,  /* closing the hat cuts a ringing open hat */
  METRO_DRUM_HAT_OPEN = 4,
  METRO_DRUM_TOM1 = 5,
  METRO_DRUM_TOM2 = 6,
  METRO_DRUM_TOM3 = 7,
  METRO_DRUM_TOM4 = 8,
  METRO_DRUM_CRASH_L = 9,
  METRO_DRUM_CRASH_R = 10,
  METRO_DRUM_RIDE = 11,
  METRO_DRUM_RIDE_BELL = 12,
  METRO_DRUM_CHINA = 13,
  METRO_DRUM_COUNT = 14
};
#define METRO_DRUM_LAYERS 3
#define METRO_MAX_PATTERNS 512
#define METRO_MAX_PATTERN_STEPS 128

/* One section of a song. bpm is per denominator-note (6/8 @120 = 120 eighths/min). */
typedef struct {
  int32_t bars;         /* 0 = repeat forever (last section only) */
  double bpmStart;
  double bpmEnd;        /* == bpmStart for constant tempo; otherwise linear ramp per beat */
  int32_t num;          /* time signature numerator, 1..32 */
  int32_t den;          /* time signature denominator: 1,2,4,8,16 */
  int32_t subdiv;       /* ticks per beat, 1..8 (1 = none) */
  int32_t countInBars;  /* count-in bars played before this section (0 = none) */
  int32_t groupCount;   /* odd-meter grouping, e.g. 7/8 = {2,2,3}; 0 or 1 = none */
  int32_t groups[METRO_MAX_GROUPS];
  int32_t cue;          /* section name to announce before it starts: 0 = none, k = cue word k (1-based) */
} MetroSection;

typedef struct {
  int32_t section;
  int32_t bar;          /* 0-based within the current phase (count-in or main) */
  int32_t beat;         /* 0-based */
  int32_t countIn;      /* 1 while in a count-in */
  int32_t finished;     /* 1 when the song has ended */
  double bpm;
} MetroPosition;

typedef struct MetroEngine MetroEngine;

METRO_API const char* metro_version(void);

METRO_API MetroEngine* metro_create(int32_t sampleRate);
METRO_API void metro_destroy(MetroEngine* e);

/* Built-in placeholder sounds (procedurally generated). */
METRO_API int32_t metro_sound_count(MetroEngine* e);
METRO_API const char* metro_sound_name(MetroEngine* e, int32_t id);

/* Load a mono float PCM sample. Returns the new sound id, or -1. */
METRO_API int32_t metro_load_sound(MetroEngine* e, const float* data, int32_t frames,
                                   int32_t srcRate, const char* name);

/* pitch in semitones (-24..24), decayMs = time to fade -20 dB (0 = natural), gain 0..2 */
METRO_API int32_t metro_set_role(MetroEngine* e, int32_t role, int32_t soundId,
                                 float semitones, float decayMs, float gain);

METRO_API int32_t metro_set_song(MetroEngine* e, const MetroSection* sections,
                                 int32_t count, int32_t loop);

/* Sets the sound's "anchor": how many ms into the recording its perceived beat
 * falls (e.g. where a spoken word's vowel starts). The engine starts the sound
 * that much early so the anchor lands exactly on the beat. */
METRO_API int32_t metro_set_sound_anchor(MetroEngine* e, int32_t soundId, float anchorMs);

/* Voice counting: on every beat the word for that beat number is spoken.
 * soundIds[i] is the sound for beat i+1 (-1 = none), count <= METRO_VOICE_WORDS.
 * muteClick = no click (applies even when the voice count is off). gain 0..2.
 * countInOnly = the counting (and muteClick) applies to the count-in only; the song itself
 * is then played with the plain click. */
METRO_API int32_t metro_set_voice(MetroEngine* e, int32_t enabled, float gain,
                                  int32_t muteClick, int32_t countInOnly, const int32_t* soundIds, int32_t count);
/* Section announcements: when a section has a cue, its word is spoken during the
 * last two beats of the bar before the section starts (for the first section: at
 * the very start). soundIds[i] is cue word i+1 (-1 = missing), count <= METRO_CUE_WORDS. */
METRO_API int32_t metro_set_cues(MetroEngine* e, int32_t enabled, float gain,
                                 const int32_t* soundIds, int32_t count);
/* Speak cue word cueIndex (0-based) now, for previews. */
METRO_API void metro_preview_cue(MetroEngine* e, int32_t cueIndex);
/* Speak one word now (wordIndex 0 = "one"), for previews. */
METRO_API void metro_preview_voice(MetroEngine* e, int32_t wordIndex);

/* Play one hit of a role's sound right now (for sound-settings previews). */
METRO_API void metro_preview(MetroEngine* e, int32_t role);

/* ---- Drums ---- */
/* soundIds[drum * METRO_DRUM_LAYERS + layer] is the loaded sound for that drum and strength
 * (-1 = none); count = number of entries (<= METRO_DRUM_COUNT * METRO_DRUM_LAYERS). */
METRO_API int32_t metro_set_drum_kit(MetroEngine* e, const int32_t* soundIds, int32_t count);
/* enabled: play drums in the song's sections. clickOn: 0 mutes the click (the count-in and the
 * spoken counts are not affected). gain 0..2. */
METRO_API int32_t metro_set_drums(MetroEngine* e, int32_t enabled, int32_t clickOn, float gain);
/* A pattern is a grid of METRO_DRUM_COUNT rows x `steps` columns, row-major (grid[drum*steps+step]),
 * each cell 0 = off, 1 = soft, 2 = normal, 3 = loud. stepsPerBeat (1..12) says how many steps make
 * one beat of the song, so 16 steps at 4 per beat is one bar of 4/4 in sixteenths. A pattern
 * longer than the bar is cut at the bar end; a shorter one repeats. id 0..METRO_MAX_PATTERNS-1. */
METRO_API int32_t metro_set_pattern(MetroEngine* e, int32_t id, int32_t stepsPerBeat, int32_t steps,
                                    const uint8_t* grid);
/* Which pattern a section plays (-1 = no drums) and which one replaces it on the section's last
 * bar (-1 = none; not used in an endless section). Sections are as set by metro_set_song. */
METRO_API int32_t metro_set_section_drums(MetroEngine* e, int32_t section, int32_t pattern,
                                          int32_t fillPattern);
/* Play one drum hit now (strength 1..3), for previews. */
METRO_API void metro_preview_drum(MetroEngine* e, int32_t drum, int32_t strength);

METRO_API void metro_start(MetroEngine* e);
/* Start at a section (0-based), always with at least one bar of count-in. */
METRO_API void metro_start_at(MetroEngine* e, int32_t section);
/* While playing: go to a section when the current bar ends, with a count-in. */
METRO_API void metro_jump_to(MetroEngine* e, int32_t section);
METRO_API void metro_stop(MetroEngine* e);
METRO_API int32_t metro_is_running(MetroEngine* e);

/* Audio callback: writes `frames` interleaved stereo float frames. */
METRO_API void metro_render(MetroEngine* e, float* out, int32_t frames);
METRO_API void metro_get_position(MetroEngine* e, MetroPosition* out);

/* ---- Guitar tuner: pitch detection on microphone samples ---- */

typedef struct MetroTuner MetroTuner;

typedef struct {
  int32_t valid;     /* 1 when a clear, pitched tone was found */
  double frequency;  /* Hz (0 when not valid) */
  float clarity;     /* 0..1: how clean and periodic the tone is */
  float level;       /* RMS level of the analysed block, 0..1 */
} MetroPitch;

METRO_API MetroTuner* metro_tuner_create(int32_t sampleRate);
METRO_API void metro_tuner_destroy(MetroTuner* t);
/* Mono samples at the tuner's sample rate. Safe to call from the audio thread. */
METRO_API void metro_tuner_feed(MetroTuner* t, const float* mono, int32_t frames);
METRO_API void metro_tuner_reset(MetroTuner* t);
METRO_API int32_t metro_tuner_sample_rate(MetroTuner* t);
/* Analyses the newest samples. Call it from any thread, about 20 times a second. */
METRO_API void metro_tuner_analyze(MetroTuner* t, MetroPitch* out);

/* Opens the default microphone / input device and feeds [t] (which must outlive it).
 * Returns null if no input could be opened (no device, or permission denied). */
typedef struct MetroCapture MetroCapture;
METRO_API MetroCapture* metro_capture_open(MetroTuner* t);
METRO_API void metro_capture_close(MetroCapture* c);

enum { METRO_FORMAT_WAV = 0, METRO_FORMAT_FLAC = 1 };

/* Offline export of the current song, rendered by the same engine as live playback.
 * format: METRO_FORMAT_WAV (bits 16/24/32 = float) or METRO_FORMAT_FLAC (bits 16/24).
 * sampleRate 8000..192000, channels 1 (mono) or 2 (stereo).
 * Returns 0 on success; -1 empty song, -2 infinite section, -3 too long, -4 write
 * error, -5 bad bits/format, -6 bad sample rate or channels. */
METRO_API int32_t metro_export(MetroEngine* e, const char* path, int32_t format, int32_t bits,
                               int32_t sampleRate, int32_t channels, int64_t* outFrames);

/* 48 kHz stereo WAV (the engine's own rate); kept for convenience. */
METRO_API int32_t metro_export_wav(MetroEngine* e, const char* path, int32_t bits,
                                   int64_t* outFrames);

/* Live output device. The engine's sample rate is used for the device. */
typedef struct MetroAudio MetroAudio;
METRO_API MetroAudio* metro_audio_open(MetroEngine* e, int32_t sampleRate); /* NULL on failure */
METRO_API void metro_audio_close(MetroAudio* a);
METRO_API int32_t metro_audio_latency_ms(MetroAudio* a);

/* ---- audio analysis: find the beats in a WAV, FLAC or MP3 file.
 * mode 0 = a click track on its own (exact), 1 = a full mix (beat tracking, best effort).
 * Returns NULL on failure with *error set to 1 (can't read the file) or 2 (no beats found). */
typedef struct MetroAnalysis MetroAnalysis;
METRO_API MetroAnalysis* metro_analyze_beats(const char* utf8Path, int32_t mode, int32_t* error);
METRO_API int32_t metro_analysis_count(const MetroAnalysis* a);
METRO_API double metro_analysis_duration(const MetroAnalysis* a);
METRO_API float metro_analysis_confidence(const MetroAnalysis* a);
/* Copies up to cap beats: times in seconds and onset strengths (0..1). Returns how many. */
METRO_API int32_t metro_analysis_copy(const MetroAnalysis* a, double* times, float* strengths,
                                      int32_t cap);
METRO_API void metro_analysis_free(MetroAnalysis* a);
/* Loudness and brightness of the audio from each beat to the next, for finding where a song
 * changes. Fills loud[n] and bright[n]; returns 0 on success, 1 if the file can't be read. */
METRO_API int32_t metro_analyze_features(const char* utf8Path, const double* beatTimes,
                                         int32_t n, float* loud, float* bright);

#ifdef __cplusplus
}
#endif
#endif
