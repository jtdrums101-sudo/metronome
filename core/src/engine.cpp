#include "engine.hpp"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <mutex>

namespace metro {

MetroSection sanitize(MetroSection s) {
  s.cue = (s.cue >= 0 && s.cue <= METRO_CUE_WORDS) ? s.cue : 0;
  s.bars = std::max(0, s.bars);
  s.bpmStart = std::clamp(s.bpmStart, 10.0, 400.0);
  s.bpmEnd = std::clamp(s.bpmEnd, 10.0, 400.0);
  s.num = std::clamp(s.num, 1, 32);
  if (s.den != 1 && s.den != 2 && s.den != 4 && s.den != 8 && s.den != 16) s.den = 4;
  s.subdiv = std::clamp(s.subdiv, 1, 8);
  s.countInBars = std::clamp(s.countInBars, 0, 16);
  s.groupCount = std::clamp(s.groupCount, 0, METRO_MAX_GROUPS);
  int sum = 0;
  for (int i = 0; i < s.groupCount; ++i) {
    s.groups[i] = std::max(1, s.groups[i]);
    sum += s.groups[i];
  }
  if (sum != s.num) s.groupCount = 0;  // grouping must add up to the numerator
  return s;
}

Player::Player(Config cfg, int sampleRate) : cfg_(std::move(cfg)), sr_(sampleRate) {
  voices_.reserve(160);
}

void Player::start(int fromSection) {
  c_ = Cursor{};
  jumpTo_ = -1;
  announceAt_ = -1;
  framesDone_ = 0;
  endFrame_ = 0;
  voices_.clear();
  log_.clear();
  voiceLog_.clear();
  cueLog_.clear();
  drumLog_.clear();
  firstEventDone_ = false;
  pendingPos_.clear();
  pos_ = MetroPosition{};
  if (cfg_.song.empty()) {
    running_ = false;
    return;
  }
  if (fromSection >= 0) c_.sec = std::min(fromSection, int(cfg_.song.size()) - 1);
  c_.countIn = fromSection >= 0 || cfg_.song[c_.sec].countInBars > 0;
  running_ = true;
}

void Player::stop() {
  running_ = false;
  voices_.clear();
}

double Player::currentBpm(const MetroSection& s) const {
  if (c_.countIn || s.bars == 0 || s.bpmEnd == s.bpmStart) return s.bpmStart;
  double total = double(s.bars) * s.num;
  return s.bpmStart + (s.bpmEnd - s.bpmStart) * (double(c_.mainBeat) / total);
}

bool Player::isGroupStart(const MetroSection& s, int beat) {
  if (s.groupCount < 2) return false;
  int acc = 0;
  for (int i = 0; i < s.groupCount; ++i) {
    if (acc == beat) return true;
    acc += s.groups[i];
  }
  return false;
}

// Looking ahead lets a sound with an anchor start before its beat. It must be at
// least as long as the largest anchor (80 ms) so starts never fall in the past.
static int64_t lookaheadFrames(int sr) { return int64_t(0.1 * sr); }

void Player::triggerRole(int role, float gain, int64_t frame, int64_t blockStart) {
  const RoleCfg& r = cfg_.roles[role];
  triggerSound(r.soundId, r.semitones, r.decayMs, r.gain * gain, frame, blockStart, false);
}

// frame = when the sound's beat should be heard; with useAnchor the sound starts
// earlier by its anchor so that the beat lands on `frame`.
void Player::triggerSound(int soundId, float semitones, float decayMs, float gain,
                          int64_t frame, int64_t blockStart, bool useAnchor) {
  if (soundId < 0 || soundId >= int(cfg_.sounds.size())) return;
  Voice v;
  v.s = cfg_.sounds[soundId];
  const double pitch = std::pow(2.0, semitones / 12.0);
  v.step = pitch * v.s->rate / double(sr_);
  v.gain = gain * cfg_.masterGain;
  // decayMs is the time to fade by 20 dB (amplitude x0.1); 0 = natural.
  v.envMul = decayMs > 0 ? float(std::exp(-std::log(10.0) / (decayMs * 0.001 * sr_))) : 1.0f;
  int64_t start = frame;
  if (useAnchor) start -= std::llround(v.s->anchorMs * 0.001 * sr_ / pitch);
  start = std::max(start, blockStart);  // never earlier than the block being rendered
  v.delay = int(start - blockStart);
  v.startFrame = start;
  if (voices_.size() >= 160) voices_.erase(voices_.begin());
  voices_.push_back(std::move(v));
}

void Player::triggerDrum(int drum, int strength, int64_t frame, int64_t blockStart) {
  if (drum < 0 || drum >= METRO_DRUM_COUNT || strength < 1) return;
  const int layer = std::clamp(strength, 1, METRO_DRUM_LAYERS) - 1;
  const int id = cfg_.drums.kit[drum * METRO_DRUM_LAYERS + layer];
  if (id < 0 || id >= int(cfg_.sounds.size())) return;
  // a closed hat shuts a ringing open hat, at the closed hat's own time (hits are scheduled
  // ahead, so the open hat keeps ringing until then)
  if (drum == METRO_DRUM_HAT_CLOSED)
    for (Voice& v : voices_)
      if (v.drum == METRO_DRUM_HAT_OPEN && v.startFrame <= frame && (v.chokeFrame < 0 || frame < v.chokeFrame))
        v.chokeFrame = frame;
  triggerSound(id, 0, 0, cfg_.drums.gain, frame, blockStart, false);
  if (!voices_.empty()) voices_.back().drum = drum;
}

// Schedules every drum step of the beat that starts at c_.nextTime. Called once per beat, on the
// click's own clock, so drums and click cannot drift apart (also through tempo ramps).
void Player::emitDrums(const MetroSection& S, double beatFrames, int64_t blockStart) {
  if (!cfg_.drums.enabled || c_.sec >= int(cfg_.drums.sections.size())) return;
  const SectionDrums sd = cfg_.drums.sections[c_.sec];
  const bool fill = sd.fill >= 0 && S.bars > 0 && c_.bar == S.bars - 1;
  const int pid = fill ? sd.fill : sd.pattern;
  if (pid < 0 || pid >= int(cfg_.drums.patterns.size())) return;
  const Pattern& P = cfg_.drums.patterns[pid];
  if (P.steps < 1 || P.grid.size() < size_t(P.steps) * METRO_DRUM_COUNT) return;
  for (int j = 0; j < P.stepsPerBeat; ++j) {
    const int step = (c_.beat * P.stepsPerBeat + j) % P.steps;
    const int64_t frame =
        std::max<int64_t>(std::llround(c_.nextTime + beatFrames * j / P.stepsPerBeat), blockStart);
    for (int d = 0; d < METRO_DRUM_COUNT; ++d) {
      const int v = P.grid[size_t(d) * P.steps + step];
      if (v < 1) continue;
      triggerDrum(d, v, frame, blockStart);
      if (logOn_) drumLog_.push_back({frame, d, v, c_.sec, c_.bar, step, fill});
    }
  }
}

void Player::announce(int cue, int64_t frame, int64_t blockStart) {
  if (!cfg_.cues.enabled || cue < 1 || cue > METRO_CUE_WORDS) return;
  const int id = cfg_.cues.words[cue - 1];
  if (id < 0 || id >= int(cfg_.sounds.size())) return;
  triggerSound(id, 0, 0, cfg_.cues.gain, frame, blockStart, false);
  if (logOn_) cueLog_.push_back({frame, cue});
}

void Player::previewCue(int cue) {
  if (cue < 0 || cue >= METRO_CUE_WORDS) return;
  const int id = cfg_.cues.words[cue];
  if (id >= 0) triggerSound(id, 0, 0, cfg_.cues.gain, framesDone_, framesDone_, false);
}

void Player::previewVoice(int word) {
  if (word < 0 || word >= METRO_VOICE_WORDS) return;
  triggerSound(cfg_.voice.words[word], 0, 0, cfg_.voice.gain, framesDone_, framesDone_, true);
}

void Player::nextSection() {
  c_.bar = c_.beat = c_.sub = 0;
  c_.mainBeat = 0;
  c_.sec++;
  if (c_.sec >= int(cfg_.song.size())) {
    if (cfg_.loop) {
      c_.sec = 0;
      c_.firstPass = false;
    } else {
      c_.done = true;
      endFrame_ = std::llround(c_.nextTime);
      return;
    }
  }
  // When looping, the very first count-in is not repeated.
  c_.countIn = cfg_.song[c_.sec].countInBars > 0 && !(c_.sec == 0 && !c_.firstPass);
}

void Player::emitNext(int64_t blockStart) {
  if (c_.sec >= int(cfg_.song.size())) c_.sec = int(cfg_.song.size()) - 1;
  const MetroSection S = cfg_.song[c_.sec];
  const bool ci = c_.countIn;
  const int subdiv = ci ? 1 : std::max(1, S.subdiv);
  const double bpm = currentBpm(S);
  const double beatFrames = 60.0 / bpm * sr_;

  int role;
  float g = 1.0f;
  if (c_.sub > 0) {
    role = METRO_ROLE_SUB;
  } else if (c_.beat == 0) {
    role = ci ? METRO_ROLE_COUNTIN_ACCENT : METRO_ROLE_ACCENT;
  } else if (!ci && isGroupStart(S, c_.beat)) {
    role = METRO_ROLE_ACCENT;
    g = 0.7f;  // secondary accent at the start of an odd-meter group
  } else {
    role = ci ? METRO_ROLE_COUNTIN_BEAT : METRO_ROLE_BEAT;
  }

  int64_t frame = std::max<int64_t>(std::llround(c_.nextTime), blockStart);
  // "count-in only": the counting (and the click being muted for it) stops with the count-in
  const bool voiceOn = cfg_.voice.enabled && (!cfg_.voice.countInOnly || ci);
  const bool muted = cfg_.voice.muteClick && (!cfg_.voice.countInOnly || ci);
  if (!muted && (cfg_.drums.clickOn || ci)) triggerRole(role, g, frame, blockStart);
  if (!ci && c_.sub == 0) emitDrums(S, beatFrames, blockStart);
  if (voiceOn && c_.sub == 0 && c_.beat < METRO_VOICE_WORDS) {
    const int id = cfg_.voice.words[c_.beat];
    if (id >= 0 && id < int(cfg_.sounds.size())) {
      triggerSound(id, 0, 0, cfg_.voice.gain, frame, blockStart, true);
      if (logOn_) {
        const double a = cfg_.sounds[id]->anchorMs * 0.001 * sr_;
        voiceLog_.push_back({std::max<int64_t>(frame - std::llround(a), blockStart), c_.beat});
      }
    }
  }

  // Section announcements. The first section is announced on the very first beat;
  // every later one during the last two beats of the bar before it starts.
  if (!firstEventDone_) {
    firstEventDone_ = true;
    announce(cfg_.song[c_.sec].cue, frame, blockStart);
  }
  if (announceAt_ >= 0 && c_.sub == 0 && c_.beat == 0) {
    announce(cfg_.song[announceAt_].cue, frame, blockStart);
    announceAt_ = -1;
  }
  if (!ci && c_.sub == 0 && S.bars > 0 && c_.bar == S.bars - 1 &&
      c_.beat == std::max(0, S.num - 2)) {
    int next = c_.sec + 1;
    if (next >= int(cfg_.song.size())) next = cfg_.loop ? 0 : -1;
    if (next >= 0) announce(cfg_.song[next].cue, frame, blockStart);
  }

  MetroPosition p{};
  p.section = c_.sec;
  p.bar = c_.bar;
  p.beat = c_.beat;
  p.countIn = ci ? 1 : 0;
  p.bpm = bpm;
  pendingPos_.emplace_back(frame, p);  // reported when the frame is actually reached
  if (logOn_) log_.push_back({frame, role, g, p});

  // advance the cursor
  c_.nextTime += beatFrames / subdiv;
  if (++c_.sub < subdiv) return;
  c_.sub = 0;
  if (!ci) c_.mainBeat++;
  if (++c_.beat < S.num) return;
  c_.beat = 0;
  c_.bar++;
  if (jumpTo_ >= 0) {  // bar end: switch section, counting in
    const int target = std::min(jumpTo_, int(cfg_.song.size()) - 1);
    jumpTo_ = -1;
    c_.sec = target;
    c_.bar = c_.beat = c_.sub = 0;
    c_.mainBeat = 0;
    c_.countIn = true;
    announceAt_ = target;
    return;
  }
  if (ci) {
    if (c_.bar >= S.countInBars) {
      c_.countIn = false;
      c_.bar = 0;
      c_.mainBeat = 0;
    }
    return;
  }
  if (S.bars > 0 && c_.bar >= S.bars) nextSection();
}

void Player::render(float* out, int frames) {
  std::memset(out, 0, sizeof(float) * 2 * size_t(frames));
  if (!running_ && voices_.empty()) return;

  const int64_t blockEnd = framesDone_ + frames;
  if (running_) {
    const int64_t horizon = blockEnd + lookaheadFrames(sr_);
    while (!c_.done && std::llround(c_.nextTime) < horizon) emitNext(framesDone_);
  }

  for (Voice& v : voices_) {
    const std::vector<float>& d = v.s->data;
    const size_t n = d.size();
    if (v.delay >= frames) {  // starts in a later block
      v.delay -= frames;
      continue;
    }
    int i = v.delay;
    v.delay = 0;
    // 5 ms fade-out from the choke frame on
    const int chokeAt = v.chokeFrame < 0 ? INT32_MAX : int(std::max<int64_t>(v.chokeFrame - framesDone_, 0));
    const float chokeMul = float(std::exp(-std::log(10.0) * 3.0 / (0.005 * sr_)));
    for (; i < frames; ++i) {
      if (i >= chokeAt) v.env *= chokeMul;
      size_t k = size_t(v.pos);
      if (k + 1 >= n) { v.alive = false; break; }
      float fr = float(v.pos - double(k));
      float s = d[k] * (1.0f - fr) + d[k + 1] * fr;
      float a = s * v.gain * v.env;
      out[2 * i] += a;
      out[2 * i + 1] += a;
      v.pos += v.step;
      v.env *= v.envMul;
      if (v.env < 0.001f) { v.alive = false; break; }
    }
  }
  // Master limiter: a stateless soft knee above 0.9, so busy drum passages never clip and the
  // output stays identical whatever the block size. Below 0.9 it does nothing.
  for (int i = 0; i < 2 * frames; ++i) {
    const float a = std::fabs(out[i]);
    if (a > 0.9f) out[i] = std::copysign(0.9f + 0.1f * std::tanh((a - 0.9f) / 0.1f), out[i]);
  }
  voices_.erase(std::remove_if(voices_.begin(), voices_.end(),
                               [](const Voice& v) { return !v.alive; }),
                voices_.end());
  framesDone_ = blockEnd;
  while (!pendingPos_.empty() && pendingPos_.front().first < blockEnd) {
    pos_ = pendingPos_.front().second;
    pendingPos_.pop_front();
  }
}

}  // namespace metro

// ---------------------------------------------------------------- C API

using namespace metro;

struct MetroEngine {
  std::mutex m;  // setters hold it for microseconds; see README "known limits"
  Player p;
  int sr;
  MetroEngine(Config c, int rate) : p(std::move(c), rate), sr(rate) {}
};

static Config defaultConfig(int sr) {
  Config c;
  c.sounds = makeBuiltinSounds(sr);
  // ids: 0 woodblock, 1 click, 2 beep, 3 cowbell, 4 hi-hat
  c.roles[METRO_ROLE_ACCENT] = {0, 4.0f, 0, 1.0f};
  c.roles[METRO_ROLE_BEAT] = {0, 0.0f, 0, 0.9f};
  c.roles[METRO_ROLE_SUB] = {0, -3.0f, 0, 0.5f};
  c.roles[METRO_ROLE_COUNTIN_ACCENT] = {3, 0.0f, 0, 1.0f};
  c.roles[METRO_ROLE_COUNTIN_BEAT] = {3, -2.0f, 0, 0.8f};
  MetroSection s{};
  s.bars = 0; s.bpmStart = s.bpmEnd = 120; s.num = 4; s.den = 4; s.subdiv = 1;
  c.song.push_back(s);
  return c;
}

extern "C" {

const char* metro_version(void) { return "0.1.0"; }

MetroEngine* metro_create(int32_t sampleRate) {
  if (sampleRate < 8000 || sampleRate > 192000) return nullptr;
  return new MetroEngine(defaultConfig(sampleRate), sampleRate);
}

void metro_destroy(MetroEngine* e) { delete e; }

int32_t metro_sound_count(MetroEngine* e) {
  std::lock_guard<std::mutex> l(e->m);
  return int32_t(e->p.config().sounds.size());
}

const char* metro_sound_name(MetroEngine* e, int32_t id) {
  std::lock_guard<std::mutex> l(e->m);
  auto& s = e->p.config().sounds;
  return (id >= 0 && id < int32_t(s.size())) ? s[id]->name.c_str() : "";
}

int32_t metro_load_sound(MetroEngine* e, const float* data, int32_t frames,
                         int32_t srcRate, const char* name) {
  if (!data || frames < 2 || srcRate < 8000) return -1;
  auto s = std::make_shared<Sample>();
  s->data.assign(data, data + frames);
  s->rate = srcRate;
  s->name = name ? name : "sound";
  std::lock_guard<std::mutex> l(e->m);
  e->p.config().sounds.push_back(std::move(s));
  return int32_t(e->p.config().sounds.size()) - 1;
}

int32_t metro_set_role(MetroEngine* e, int32_t role, int32_t soundId, float semitones,
                       float decayMs, float gain) {
  if (role < 0 || role >= METRO_ROLE_COUNT) return -1;
  std::lock_guard<std::mutex> l(e->m);
  if (soundId < 0 || soundId >= int32_t(e->p.config().sounds.size())) return -2;
  e->p.config().roles[role] = {soundId, std::clamp(semitones, -24.0f, 24.0f),
                               std::max(0.0f, decayMs), std::clamp(gain, 0.0f, 2.0f)};
  return 0;
}

int32_t metro_set_song(MetroEngine* e, const MetroSection* sections, int32_t count,
                       int32_t loop) {
  if (!sections || count < 1 || count > 256) return -1;
  std::vector<MetroSection> song;
  for (int i = 0; i < count; ++i) {
    MetroSection s = sanitize(sections[i]);
    if (s.bars == 0 && i != count - 1) s.bars = 1;  // only the last may be endless
    song.push_back(s);
  }
  std::lock_guard<std::mutex> l(e->m);
  e->p.config().song = std::move(song);
  e->p.config().loop = loop != 0;
  return 0;
}

int32_t metro_set_sound_anchor(MetroEngine* e, int32_t soundId, float anchorMs) {
  std::lock_guard<std::mutex> l(e->m);
  auto& s = e->p.config().sounds;
  if (soundId < 0 || soundId >= int32_t(s.size())) return -1;
  auto copy = std::make_shared<Sample>(*s[soundId]);
  copy->anchorMs = std::clamp(double(anchorMs), 0.0, 80.0);
  s[soundId] = std::move(copy);
  return 0;
}

int32_t metro_set_voice(MetroEngine* e, int32_t enabled, float gain, int32_t muteClick,
                        int32_t countInOnly, const int32_t* soundIds, int32_t count) {
  if (count < 0 || count > METRO_VOICE_WORDS || (count > 0 && !soundIds)) return -1;
  std::lock_guard<std::mutex> l(e->m);
  VoiceCfg& v = e->p.config().voice;
  v.enabled = enabled != 0;
  v.gain = std::clamp(gain, 0.0f, 2.0f);
  v.muteClick = muteClick != 0;
  v.countInOnly = countInOnly != 0;
  for (int i = 0; i < METRO_VOICE_WORDS; ++i) v.words[i] = i < count ? soundIds[i] : -1;
  return 0;
}

int32_t metro_set_cues(MetroEngine* e, int32_t enabled, float gain, const int32_t* soundIds,
                       int32_t count) {
  if (count < 0 || count > METRO_CUE_WORDS || (count > 0 && !soundIds)) return -1;
  std::lock_guard<std::mutex> l(e->m);
  CueCfg& c = e->p.config().cues;
  c.enabled = enabled != 0;
  c.gain = std::clamp(gain, 0.0f, 2.0f);
  for (int i = 0; i < METRO_CUE_WORDS; ++i) c.words[i] = i < count ? soundIds[i] : -1;
  return 0;
}

void metro_preview_cue(MetroEngine* e, int32_t cueIndex) {
  std::lock_guard<std::mutex> l(e->m);
  e->p.previewCue(cueIndex);
}

void metro_preview_voice(MetroEngine* e, int32_t wordIndex) {
  std::lock_guard<std::mutex> l(e->m);
  e->p.previewVoice(wordIndex);
}

int32_t metro_set_drum_kit(MetroEngine* e, const int32_t* soundIds, int32_t count) {
  if (count < 0 || count > METRO_DRUM_COUNT * METRO_DRUM_LAYERS || (count > 0 && !soundIds)) return -1;
  std::lock_guard<std::mutex> l(e->m);
  DrumCfg& d = e->p.config().drums;
  for (int i = 0; i < METRO_DRUM_COUNT * METRO_DRUM_LAYERS; ++i) d.kit[i] = i < count ? soundIds[i] : -1;
  return 0;
}

int32_t metro_set_drums(MetroEngine* e, int32_t enabled, int32_t clickOn, float gain) {
  std::lock_guard<std::mutex> l(e->m);
  DrumCfg& d = e->p.config().drums;
  d.enabled = enabled != 0;
  d.clickOn = clickOn != 0;
  d.gain = std::clamp(gain, 0.0f, 2.0f);
  return 0;
}

int32_t metro_set_pattern(MetroEngine* e, int32_t id, int32_t stepsPerBeat, int32_t steps,
                          const uint8_t* grid) {
  if (id < 0 || id >= METRO_MAX_PATTERNS || stepsPerBeat < 1 || stepsPerBeat > 12 || steps < 1 ||
      steps > METRO_MAX_PATTERN_STEPS || !grid)
    return -1;
  Pattern p;
  p.stepsPerBeat = stepsPerBeat;
  p.steps = steps;
  p.grid.assign(grid, grid + size_t(steps) * METRO_DRUM_COUNT);
  for (uint8_t& c : p.grid) c = std::min<uint8_t>(c, 3);
  std::lock_guard<std::mutex> l(e->m);
  auto& v = e->p.config().drums.patterns;
  if (int(v.size()) <= id) v.resize(size_t(id) + 1);
  v[size_t(id)] = std::move(p);
  return 0;
}

int32_t metro_set_section_drums(MetroEngine* e, int32_t section, int32_t pattern, int32_t fillPattern) {
  if (section < 0 || section >= 256) return -1;
  std::lock_guard<std::mutex> l(e->m);
  auto& v = e->p.config().drums.sections;
  if (int(v.size()) <= section) v.resize(size_t(section) + 1);
  v[size_t(section)] = {pattern, fillPattern};
  return 0;
}

void metro_preview_drum(MetroEngine* e, int32_t drum, int32_t strength) {
  std::lock_guard<std::mutex> l(e->m);
  e->p.previewDrum(drum, strength);
}

void metro_preview(MetroEngine* e, int32_t role) {
  if (role < 0 || role >= METRO_ROLE_COUNT) return;
  std::lock_guard<std::mutex> l(e->m);
  e->p.preview(role);
}

void metro_start(MetroEngine* e) { std::lock_guard<std::mutex> l(e->m); e->p.start(); }
void metro_start_at(MetroEngine* e, int32_t section) {
  std::lock_guard<std::mutex> l(e->m);
  e->p.start(section < 0 ? 0 : section);
}
void metro_jump_to(MetroEngine* e, int32_t section) {
  std::lock_guard<std::mutex> l(e->m);
  if (section >= 0) e->p.jumpTo(section);
}
void metro_stop(MetroEngine* e) { std::lock_guard<std::mutex> l(e->m); e->p.stop(); }
int32_t metro_is_running(MetroEngine* e) {
  std::lock_guard<std::mutex> l(e->m);
  return e->p.running() && !e->p.finished();
}

void metro_render(MetroEngine* e, float* out, int32_t frames) {
  std::lock_guard<std::mutex> l(e->m);
  e->p.render(out, frames);
}

void metro_get_position(MetroEngine* e, MetroPosition* out) {
  std::lock_guard<std::mutex> l(e->m);
  *out = e->p.position();
  out->finished = e->p.running() && e->p.finished() ? 1 : 0;
}

int32_t metro_export(MetroEngine* e, const char* path, int32_t format, int32_t bits,
                     int32_t sampleRate, int32_t channels, int64_t* outFrames) {
  const bool wavOk = format == METRO_FORMAT_WAV && (bits == 16 || bits == 24 || bits == 32);
  const bool flacOk = format == METRO_FORMAT_FLAC && (bits == 16 || bits == 24);
  if (!wavOk && !flacOk) return -5;
  if (sampleRate < 8000 || sampleRate > 192000 || (channels != 1 && channels != 2)) return -6;
  Config cfg;
  {
    std::lock_guard<std::mutex> l(e->m);
    cfg = e->p.config();
  }
  if (cfg.song.empty()) return -1;
  for (auto& s : cfg.song) if (s.bars == 0) return -2;
  cfg.loop = false;

  Player q(cfg, sampleRate);  // its own player: live playback is not disturbed
  q.start();
  const int B = 4096;
  std::vector<float> all, blk(size_t(B) * 2);
  const size_t cap = size_t(sampleRate) * 2 * 3600;  // 1 hour
  while (!q.finished()) {
    q.render(blk.data(), B);
    all.insert(all.end(), blk.begin(), blk.end());
    if (all.size() > cap) return -3;
  }
  // Length = exact musical end, or the end of the last audible ring-out if longer.
  int64_t total = int64_t(all.size() / 2), lastAudible = 0;
  for (int64_t i = total - 1; i >= 0; --i)
    if (std::fabs(all[2 * i]) > 1e-5f) { lastAudible = i + 1; break; }
  int64_t len = std::min(total, std::max(q.songEndFrame(), lastAudible));

  std::vector<float> mono;
  const float* data = all.data();
  if (channels == 1) {  // the click is the same in both channels: keep the left one
    mono.resize(size_t(len));
    for (int64_t i = 0; i < len; ++i) mono[size_t(i)] = all[size_t(2 * i)];
    data = mono.data();
  }
  const bool ok = format == METRO_FORMAT_FLAC ? writeFlac(path, data, len, channels, sampleRate, bits)
                                              : writeWav(path, data, len, channels, sampleRate, bits);
  if (!ok) return -4;
  if (outFrames) *outFrames = len;
  return 0;
}

int32_t metro_export_wav(MetroEngine* e, const char* path, int32_t bits, int64_t* outFrames) {
  return metro_export(e, path, METRO_FORMAT_WAV, bits, e->sr, 2, outFrames);
}

}  // extern "C"
