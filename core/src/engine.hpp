#pragma once
#include <cstdint>
#include <memory>
#include <string>
#include <vector>

#include "metronome.h"

namespace metro {

struct Sample {
  std::vector<float> data;
  int rate = 44100;
  std::string name;
};
using SamplePtr = std::shared_ptr<const Sample>;

struct RoleCfg {
  int soundId = 0;
  float semitones = 0;
  float decayMs = 0;  // time to -20 dB; 0 = natural
  float gain = 1;
};

struct Config {
  std::vector<SamplePtr> sounds;
  RoleCfg roles[METRO_ROLE_COUNT];
  std::vector<MetroSection> song;
  bool loop = false;
  float masterGain = 0.8f;  // headroom so accent + sub never clip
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

  void start();
  void stop();
  void preview(int role) { trigger(role, 1.0f, 0); }  // one-shot, works while stopped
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

 private:
  struct Voice {
    SamplePtr s;
    double pos = 0, step = 1;
    float gain = 1, env = 1, envMul = 1;
    int delay = 0;
    bool alive = true;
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
  void nextSection();
  void trigger(int role, float gain, int delay);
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
  bool logOn_ = false;
  std::vector<Event> log_;
};

std::vector<SamplePtr> makeBuiltinSounds(int rate);
bool writeWav(const std::string& path, const float* interleaved, int64_t frames,
              int channels, int rate, int bits);

// Normalises a user-supplied section into safe ranges.
MetroSection sanitize(MetroSection s);

}  // namespace metro
