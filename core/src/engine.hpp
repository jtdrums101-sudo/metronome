#pragma once
#include <cstdint>
#include <deque>
#include <memory>
#include <string>
#include <vector>

#include "metronome.h"

namespace metro {

struct Sample {
  std::vector<float> data;
  int rate = 44100;
  std::string name;
  double anchorMs = 0;  // perceived beat position inside the recording
};
using SamplePtr = std::shared_ptr<const Sample>;

struct RoleCfg {
  int soundId = 0;
  float semitones = 0;
  float decayMs = 0;  // time to -20 dB; 0 = natural
  float gain = 1;
};

struct VoiceCfg {
  bool enabled = false;
  bool muteClick = false;
  bool countInOnly = false;  // speak the counts during the count-in only
  float gain = 1.0f;
  int words[METRO_VOICE_WORDS];
  VoiceCfg() { for (int& w : words) w = -1; }
};

struct CueCfg {
  bool enabled = false;
  float gain = 1.0f;
  int words[METRO_CUE_WORDS];
  CueCfg() { for (int& w : words) w = -1; }
};

struct Pattern {
  int stepsPerBeat = 4;
  int steps = 16;
  std::vector<uint8_t> grid;  // METRO_DRUM_COUNT rows x steps columns, 0 off .. 3 loud
};

struct SectionDrums {
  int pattern = -1;
  int fill = -1;
};

struct DrumCfg {
  bool enabled = false;
  bool clickOn = true;
  float gain = 1.0f;
  int kit[METRO_DRUM_COUNT * METRO_DRUM_LAYERS];
  std::vector<Pattern> patterns;
  std::vector<SectionDrums> sections;
  DrumCfg() { for (int& k : kit) k = -1; }
};

struct Config {
  std::vector<SamplePtr> sounds;
  VoiceCfg voice;
  CueCfg cues;
  DrumCfg drums;
  RoleCfg roles[METRO_ROLE_COUNT];
  std::vector<MetroSection> song;
  bool loop = false;
  float masterGain = 0.8f;  // headroom so accent + sub never clip
};

// A spoken word that was started (for tests): actual start frame and word index.
struct VoiceEvent {
  int64_t startFrame;
  int word;
};

// A section announcement that was started (for tests): start frame and cue (1-based).
struct CueEvent {
  int64_t startFrame;
  int cue;
};

// A drum hit that was scheduled (for tests).
struct DrumEvent {
  int64_t frame;
  int drum;
  int strength;
  int section, bar, step;
  bool fill;
};

struct Event {
  int64_t frame;
  int role;
  float gain;
  MetroPosition pos;
};

// Streaming renderer. Used for live audio and offline export alike.
class Player {
 public:
  Player(Config cfg, int sampleRate);

  Config& config() { return cfg_; }
  int sampleRate() const { return sr_; }

  // fromSection >= 0 starts at that section, always with a count-in of at least one bar.
  void start(int fromSection = -1);
  // Go to this section when the current bar ends (with a count-in). Thread-safe via the
  // C API's lock; a later call replaces an earlier one that has not happened yet.
  void jumpTo(int section) { jumpTo_ = section; }
  void stop();
  // One-shots that work while stopped.
  void preview(int role) { triggerRole(role, 1.0f, framesDone_, framesDone_); }
  void previewVoice(int word);
  void previewCue(int cue);  // cue is 0-based
  void previewDrum(int drum, int strength) {
    triggerDrum(drum, strength, framesDone_, framesDone_);
  }
  bool running() const { return running_; }

  // Interleaved stereo. Output is bit-identical regardless of block size.
  void render(float* out, int frames);

  bool songDone() const { return c_.done; }
  // Finished only once the musical end has been reached AND all voices have rung out.
  bool finished() const {
    return !running_ || (c_.done && voices_.empty() && framesDone_ >= endFrame_);
  }
  int64_t songEndFrame() const { return endFrame_; }
  MetroPosition position() const { return pos_; }

  void enableEventLog(bool on) { logOn_ = on; }
  const std::vector<Event>& log() const { return log_; }
  const std::vector<VoiceEvent>& voiceLog() const { return voiceLog_; }
  const std::vector<CueEvent>& cueLog() const { return cueLog_; }
  const std::vector<DrumEvent>& drumLog() const { return drumLog_; }

 private:
  struct Voice {
    SamplePtr s;
    double pos = 0, step = 1;
    float gain = 1, env = 1, envMul = 1;
    int delay = 0;
    bool alive = true;
    int drum = -1;  // which drum this voice is, for the hi-hat choke
    int64_t startFrame = 0;
    int64_t chokeFrame = -1;  // the frame a closed hat shuts this voice (-1 = never)
  };
  struct Cursor {
    int sec = 0;
    bool countIn = false;
    int bar = 0, beat = 0, sub = 0;
    int64_t mainBeat = 0;
    double nextTime = 0;
    bool done = false;
    bool firstPass = true;
  };

  void emitNext(int64_t blockStart);
  void announce(int cue, int64_t frame, int64_t blockStart);
  void nextSection();
  void emitDrums(const MetroSection& s, double beatFrames, int64_t blockStart);
  void triggerDrum(int drum, int strength, int64_t frame, int64_t blockStart);
  void triggerRole(int role, float gain, int64_t frame, int64_t blockStart);
  void triggerSound(int soundId, float semitones, float decayMs, float gain,
                    int64_t frame, int64_t blockStart, bool useAnchor);
  double currentBpm(const MetroSection& s) const;
  static bool isGroupStart(const MetroSection& s, int beat);

  Config cfg_;
  int sr_;
  Cursor c_;
  std::vector<Voice> voices_;
  bool running_ = false;
  int64_t framesDone_ = 0;
  int64_t endFrame_ = 0;
  MetroPosition pos_{};
  std::deque<std::pair<int64_t, MetroPosition>> pendingPos_;  // reported once audible
  bool logOn_ = false;
  std::vector<Event> log_;
  std::vector<VoiceEvent> voiceLog_;
  std::vector<CueEvent> cueLog_;
  std::vector<DrumEvent> drumLog_;
  bool firstEventDone_ = false;
  int jumpTo_ = -1;
  int announceAt_ = -1;  // section whose name is spoken on the next downbeat
};

std::vector<SamplePtr> makeBuiltinSounds(int rate);
// Lossless FLAC (1 or 2 channels, 16 or 24 bit).
bool writeFlac(const std::string& path, const float* interleaved, int64_t frames,
               int channels, int rate, int bits);
bool writeWav(const std::string& path, const float* interleaved, int64_t frames,
              int channels, int rate, int bits);

// Normalises a user-supplied section into safe ranges.
MetroSection sanitize(MetroSection s);

}  // namespace metro
