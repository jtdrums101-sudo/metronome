#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include <algorithm>
#include "../src/engine.hpp"
#include "../src/tuner.hpp"

using namespace metro;

static int failures = 0, checks = 0;
#define CHECK(cond, ...)                                  \
  do {                                                    \
    ++checks;                                             \
    if (!(cond)) {                                        \
      ++failures;                                         \
      std::printf("  FAIL line %d: %s  ", __LINE__, #cond); \
      std::printf(__VA_ARGS__);                           \
      std::printf("\n");                                  \
    }                                                     \
  } while (0)

static const int SR = 44100;

static MetroSection sec(int bars, double bpm, int num, int den, int subdiv = 1, int ci = 0) {
  MetroSection s{};
  s.bars = bars; s.bpmStart = s.bpmEnd = bpm; s.num = num; s.den = den;
  s.subdiv = subdiv; s.countInBars = ci;
  return sanitize(s);
}

static Config baseConfig(std::vector<MetroSection> song, bool loop = false) {
  Config c;
  c.sounds = makeBuiltinSounds(SR);
  c.song = std::move(song);
  c.loop = loop;
  return c;
}

static std::vector<float> renderAll(Player& p, int64_t total, int block) {
  std::vector<float> out(size_t(total) * 2), tmp(size_t(block) * 2);
  int64_t done = 0;
  while (done < total) {
    int n = int(std::min<int64_t>(block, total - done));
    p.render(tmp.data(), n);
    std::memcpy(&out[size_t(done) * 2], tmp.data(), sizeof(float) * 2 * n);
    done += n;
  }
  return out;
}

static Player makeLogged(Config c) {
  Player p(std::move(c), SR);
  p.enableEventLog(true);
  return p;
}

static void runToEnd(Player& p) {
  std::vector<float> b(8192);
  int guard = 0;
  while (!p.finished() && guard++ < 100000) p.render(b.data(), 4096);
}

static void test_count_in_timing() {
  std::printf("count-in + constant tempo\n");
  Player p = makeLogged(baseConfig({sec(2, 120, 4, 4, 1, 1)}));
  p.start(); runToEnd(p);
  auto& L = p.log();
  CHECK(L.size() == 12, "got %zu events", L.size());
  for (size_t i = 0; i < L.size() && i < 12; ++i)
    CHECK(L[i].frame == int64_t(i) * 22050, "event %zu at %lld", i, (long long)L[i].frame);
  int expect[12] = {3, 4, 4, 4, 0, 1, 1, 1, 0, 1, 1, 1};
  for (size_t i = 0; i < L.size() && i < 12; ++i)
    CHECK(L[i].role == expect[i], "event %zu role %d", i, L[i].role);
  CHECK(L[3].pos.countIn == 1 && L[4].pos.countIn == 0, "countIn flag");
  CHECK(p.songEndFrame() == 12 * 22050, "end %lld", (long long)p.songEndFrame());
}

static void test_odd_meter() {
  std::printf("7/8 grouped 2+2+3\n");
  MetroSection s = sec(1, 120, 7, 8);
  s.groupCount = 3; s.groups[0] = 2; s.groups[1] = 2; s.groups[2] = 3;
  s = sanitize(s);
  CHECK(s.groupCount == 3, "grouping kept");
  Player p = makeLogged(baseConfig({s}));
  p.start(); runToEnd(p);
  auto& L = p.log();
  CHECK(L.size() == 7, "got %zu", L.size());
  for (size_t i = 0; i < L.size(); ++i) {
    bool start = (i == 0 || i == 2 || i == 4);
    CHECK((L[i].role == METRO_ROLE_ACCENT) == start, "beat %zu role %d", i, L[i].role);
  }
  CHECK(L[0].gain == 1.0f && L[2].gain < 1.0f, "secondary accent quieter");
  // grouping that does not add up is dropped
  MetroSection bad = sec(1, 120, 7, 8);
  bad.groupCount = 2; bad.groups[0] = 3; bad.groups[1] = 3;
  CHECK(sanitize(bad).groupCount == 0, "bad grouping dropped");
}

static void test_subdivision() {
  std::printf("triplet subdivision\n");
  Player p = makeLogged(baseConfig({sec(1, 90, 4, 4, 3)}));
  p.start(); runToEnd(p);
  auto& L = p.log();
  CHECK(L.size() == 12, "got %zu", L.size());
  for (size_t i = 0; i < L.size(); ++i) {
    CHECK(L[i].frame == int64_t(i) * 9800, "event %zu at %lld", i, (long long)L[i].frame);
    CHECK((L[i].role == METRO_ROLE_SUB) == (i % 3 != 0), "role %zu", i);
  }
}

static void test_ramp() {
  std::printf("tempo ramp 60 -> 120 over 4 bars\n");
  MetroSection s = sec(4, 60, 4, 4);
  s.bpmEnd = 120;
  Player p = makeLogged(baseConfig({s}));
  p.start(); runToEnd(p);
  auto& L = p.log();
  CHECK(L.size() == 16, "got %zu", L.size());
  double t = 0;
  for (int j = 0; j < 16 && j < int(L.size()); ++j) {
    CHECK(std::llabs(L[j].frame - std::llround(t)) <= 1, "beat %d: %lld vs %.1f", j,
          (long long)L[j].frame, t);
    t += 60.0 / (60.0 + 60.0 * j / 16.0) * SR;
  }
  int64_t first = L[1].frame - L[0].frame, last = L[15].frame - L[14].frame;
  CHECK(last * 1.8 < first, "intervals shrink: %lld -> %lld", (long long)first, (long long)last);
}

static void test_multi_section() {
  std::printf("multi-section song with tempo/meter changes and separate count-ins\n");
  Player p = makeLogged(baseConfig({sec(1, 120, 4, 4, 1, 1), sec(1, 60, 3, 4, 1, 2)}));
  p.start(); runToEnd(p);
  auto& L = p.log();
  // sec0: 4 count-in + 4 main @22050 ; sec1: 6 count-in + 3 main @44100
  CHECK(L.size() == 8 + 9, "got %zu", L.size());
  CHECK(L[8].frame == 8 * 22050, "section 2 starts at %lld", (long long)L[8].frame);
  CHECK(L[8].pos.section == 1 && L[8].pos.countIn == 1, "section/countIn");
  CHECK(L[9].frame - L[8].frame == 44100, "tempo changed");
  CHECK(L[11].role == METRO_ROLE_COUNTIN_ACCENT, "3/4 count-in bar 2 starts with accent");
  CHECK(L[14].role == METRO_ROLE_ACCENT && L[14].pos.countIn == 0, "main starts");
}

static void test_loop() {
  std::printf("looping skips the first count-in\n");
  Player p = makeLogged(baseConfig({sec(1, 120, 4, 4, 1, 1)}, true));
  p.start();
  renderAll(p, SR * 8, 1024);  // 16 beats at 0.5 s
  auto& L = p.log();
  CHECK(L.size() >= 16, "got %zu", L.size());
  CHECK(L[0].role == METRO_ROLE_COUNTIN_ACCENT, "first pass counts in");
  CHECK(L[8].role == METRO_ROLE_ACCENT && L[8].pos.countIn == 0, "second pass role %d", L[8].role);
  CHECK(L[8].frame == 8 * 22050, "no gap at loop point");
}

static void test_start_at_section() {
  std::printf("starting at a section counts in\n");
  Player p = makeLogged(baseConfig({sec(2, 120, 4, 4), sec(2, 60, 3, 4)}));
  p.start(1);
  runToEnd(p);
  auto& L = p.log();
  CHECK(L.size() == 3 + 6, "got %zu", L.size());  // one 3/4 count-in bar + two bars
  CHECK(L[0].pos.section == 1 && L[0].pos.countIn == 1, "starts in section 2's count-in");
  CHECK(L[0].role == METRO_ROLE_COUNTIN_ACCENT, "count-in accent");
  CHECK(L[1].frame - L[0].frame == SR, "section tempo");
  CHECK(L[3].pos.countIn == 0 && L[3].pos.section == 1 && L[3].role == METRO_ROLE_ACCENT, "then the section");
  Player q = makeLogged(baseConfig({sec(1, 120, 4, 4)}));
  q.start(0);
  runToEnd(q);
  CHECK(q.log().size() == 8 && q.log()[0].pos.countIn == 1, "section 1 gets a count-in too");
}

static void test_jump() {
  std::printf("jumping lands on the next bar line, with a count-in\n");
  Player p = makeLogged(baseConfig({sec(4, 120, 4, 4), sec(4, 60, 3, 4, 1, 0)}));
  p.start();
  renderAll(p, SR, 512);       // 2 beats in (bar 1)
  p.jumpTo(1);
  renderAll(p, SR * 12, 512);
  auto& L = p.log();
  // bar 1 plays out: beats 3 and 4 at 1.0 s and 1.5 s
  CHECK(L[2].frame == SR && L[3].frame == SR * 3 / 2 && L[3].pos.countIn == 0, "rest of the bar plays");
  CHECK(L[4].frame == SR * 2, "next event is exactly on the bar line");
  CHECK(L[4].pos.section == 1 && L[4].pos.countIn == 1 && L[4].pos.bar == 0, "count-in of section 2");
  CHECK(L[4].role == METRO_ROLE_COUNTIN_ACCENT, "accent");
  CHECK(L[5].frame - L[4].frame == SR, "count-in at the section's tempo");
  CHECK(L[7].pos.section == 1 && L[7].pos.countIn == 0, "then section 2 itself");
  // jumping back is possible too, and a jump past the end is clamped
  Player q = makeLogged(baseConfig({sec(2, 120, 4, 4), sec(2, 120, 4, 4)}));
  q.start();
  q.jumpTo(99);
  runToEnd(q);
  bool sawSec1 = false;
  for (auto& e : q.log()) if (e.pos.section == 1) sawSec1 = true;
  CHECK(sawSec1, "clamped to the last section");
}

static void test_endless() {
  std::printf("endless section\n");
  Player p = makeLogged(baseConfig({sec(0, 120, 4, 4)}));
  p.start();
  renderAll(p, SR * 3, 512);
  size_t audible = 0;  // beats scheduled slightly ahead (look-ahead) don't count yet
  for (auto& e : p.log()) if (e.frame < SR * 3) ++audible;
  CHECK(audible == 6, "got %zu", audible);
  CHECK(!p.songDone(), "never ends");
}

static void test_block_invariance() {
  std::printf("output is bit-identical for any block size\n");
  MetroSection a = sec(3, 100, 4, 4, 2, 1), b = sec(2, 140, 7, 8, 1, 1);
  b.groupCount = 3; b.groups[0] = 2; b.groups[1] = 2; b.groups[2] = 3;
  b.bpmEnd = 100;
  a = sanitize(a); b = sanitize(b);
  std::vector<float> ref;
  for (int block : {64, 333, 1000, 4096}) {
    Player p(baseConfig({a, b}), SR);
    p.start();
    auto out = renderAll(p, SR * 20, block);
    if (ref.empty()) ref = out;
    CHECK(out == ref, "block %d differs", block);
  }
  float peak = 0; for (float x : ref) peak = std::max(peak, std::fabs(x));
  CHECK(peak > 0.1f && peak <= 1.0f, "peak %.3f", peak);
}

static std::shared_ptr<const Sample> sine(double hz, double sec_) {
  auto s = std::make_shared<Sample>();
  s->rate = SR; s->name = "sine";
  s->data.resize(size_t(sec_ * SR));
  for (size_t i = 0; i < s->data.size(); ++i) s->data[i] = float(std::sin(6.283185307 * hz * i / SR));
  return s;
}
static int zeroCrossings(const std::vector<float>& v, int frames) {
  int n = 0;
  for (int i = 1; i < frames; ++i) if (v[2 * (i - 1)] < 0 && v[2 * i] >= 0) ++n;
  return n;
}

static std::shared_ptr<const Sample> tone(double hz, double sec_, double anchorMs = 0) {
  auto s = std::make_shared<Sample>();
  s->rate = SR; s->name = "tone"; s->anchorMs = anchorMs;
  s->data.resize(size_t(sec_ * SR));
  for (size_t i = 0; i < s->data.size(); ++i) s->data[i] = float(std::sin(6.283185307 * hz * i / SR));
  return s;
}

static Config voiceConfig(std::vector<MetroSection> song) {
  Config c = baseConfig(std::move(song));
  c.sounds = {tone(1000, 0.05), tone(500, 0.2, 40.0), tone(600, 0.2, 40.0),
              tone(700, 0.2, 40.0), tone(800, 0.2, 40.0)};  // 0 = click, 1..4 = words
  for (auto& r : c.roles) r = {0, 0, 0, 1.0f};
  c.voice.enabled = true;
  for (int i = 0; i < 4; ++i) c.voice.words[i] = i + 1;
  return c;
}

static MetroSection withCue(MetroSection s, int cue) { s.cue = cue; return sanitize(s); }

static Config cueConfig(std::vector<MetroSection> song, bool loop = false) {
  Config c = baseConfig(std::move(song), loop);
  c.sounds = {tone(1000, 0.05), tone(400, 0.3), tone(450, 0.3), tone(500, 0.3), tone(550, 0.3)};
  for (auto& r : c.roles) r = {0, 0, 0, 1.0f};
  c.cues.enabled = true;
  for (int i = 0; i < METRO_CUE_WORDS; ++i) c.cues.words[i] = 1 + (i % 4);
  return c;
}

static void test_cues() {
  std::printf("section cues\n");
  // 120 bpm = 22050 frames/beat. A: 2 bars 4/4 (beats 0-7), B: 2 bars (8-15), C: 1 bar 3/4 (16-18)
  Player p(cueConfig({withCue(sec(2, 120, 4, 4), 1), withCue(sec(2, 120, 4, 4), 4),
                      withCue(sec(1, 120, 3, 4, 1, 1), 9)}), SR);
  p.enableEventLog(true);
  p.start(); runToEnd(p);
  auto& C = p.cueLog();
  CHECK(C.size() == 3, "got %zu announcements", C.size());
  if (C.size() == 3) {
    CHECK(C[0].cue == 1 && C[0].startFrame == 0, "first section announced on the first beat");
    // chorus (cue 4): last bar of A = beats 4-7, announce at its 3rd beat = beat 6
    CHECK(C[1].cue == 4 && C[1].startFrame == 6 * 22050, "chorus at %lld", (long long)C[1].startFrame);
    // outro (cue 9): last bar of B = beats 12-15, announced at beat 14, i.e. before C's count-in
    CHECK(C[2].cue == 9 && C[2].startFrame == 14 * 22050, "outro at %lld", (long long)C[2].startFrame);
  }

  // in a 3/4 last bar the announcement is at beat 2 of 3
  Player q(cueConfig({sec(1, 120, 3, 4), withCue(sec(1, 120, 4, 4), 2)}), SR);
  q.enableEventLog(true);
  q.start(); runToEnd(q);
  CHECK(q.cueLog().size() == 1 && q.cueLog()[0].startFrame == 1 * 22050, "3/4: announced on beat 2 of the last bar");

  // looping: the last section announces the first section's cue again
  Player l(cueConfig({withCue(sec(1, 120, 4, 4), 1), sec(1, 120, 4, 4)}, true), SR);
  l.enableEventLog(true);
  l.start();
  renderAll(l, SR * 12, 1024);
  auto& L = l.cueLog();
  CHECK(L.size() >= 2 && L[0].startFrame == 0 && L[1].cue == 1 && L[1].startFrame == 6 * 22050,
        "loop wrap announces the first section at the end of the last: %zu", L.size());

  // a section with no cue, a disabled cue switch, or an empty word table: silence
  Player n(cueConfig({sec(1, 120, 4, 4), sec(1, 120, 4, 4)}), SR);
  n.enableEventLog(true); n.start(); runToEnd(n);
  CHECK(n.cueLog().empty(), "sections without a cue are not announced");
  Config off = cueConfig({withCue(sec(1, 120, 4, 4), 1)});
  off.cues.enabled = false;
  Player o(off, SR); o.enableEventLog(true); o.start(); runToEnd(o);
  CHECK(o.cueLog().empty(), "cues switched off");
  Config none = cueConfig({withCue(sec(1, 120, 4, 4), 1)});
  for (int& w : none.cues.words) w = -1;
  Player m(none, SR); m.enableEventLog(true); m.start(); runToEnd(m);
  CHECK(m.cueLog().empty(), "no recordings loaded");
  // out-of-range cue numbers are ignored by sanitize
  MetroSection bad = sec(1, 120, 4, 4); bad.cue = 99;
  CHECK(sanitize(bad).cue == 0, "bad cue repaired");
}

static void test_cue_audio() {
  std::printf("cue audio is audible and identical for any block size\n");
  auto render = [&](int block, bool cuesOn) {
    Config c = cueConfig({sec(2, 120, 4, 4), withCue(sec(1, 120, 4, 4), 2)});
    c.cues.enabled = cuesOn;
    Player p(c, SR); p.start();
    return renderAll(p, 22050 * 12, block);
  };
  auto ref = render(4096, true);
  CHECK(render(64, true) == ref, "block 64 differs");
  CHECK(render(500, true) == ref, "block 500 differs");
  auto off = render(4096, false);
  // cue 2 = 450 Hz tone, announced at beat 6 (frame 132300); the 1 kHz click dies in 50 ms
  auto maxIn = [](const std::vector<float>& v, int64_t a, int64_t b) {
    float m = 0; for (int64_t i = a; i < b; ++i) m = std::max(m, std::fabs(v[2 * i])); return m;
  };
  CHECK(maxIn(ref, 132300 + 3000, 132300 + 6000) > 0.3f, "cue is audible");
  CHECK(maxIn(off, 132300 + 3000, 132300 + 6000) < 0.01f, "and absent when switched off");
}

static void test_voice() {
  std::printf("voice counting\n");
  // 4/4 at 120 bpm (22050 frames/beat), 1 bar count-in + 1 bar
  Player p(voiceConfig({sec(1, 120, 4, 4, 1, 1)}), SR);
  p.enableEventLog(true);
  p.start(); runToEnd(p);
  auto& V = p.voiceLog();
  CHECK(V.size() == 8, "got %zu word triggers", V.size());   // counts in the count-in too
  const int64_t anchor = std::llround(0.040 * SR);          // 1764 frames early
  for (size_t i = 0; i < V.size() && i < 8; ++i) {
    CHECK(V[i].word == int(i % 4), "word %zu", i);
    int64_t beat = int64_t(i) * 22050;
    CHECK(V[i].startFrame == std::max<int64_t>(beat - anchor, 0), "word %zu starts %lld", i, (long long)V[i].startFrame);
  }
  CHECK(V[0].startFrame == 0, "first word cannot start before the song");
  CHECK(V[1].startFrame == 22050 - anchor, "later words start early so the vowel lands on the beat");

  // beat numbers beyond the configured words and subdivision ticks stay silent
  Player q(voiceConfig({sec(1, 120, 6, 4, 2)}), SR);
  q.enableEventLog(true);
  q.start(); runToEnd(q);
  CHECK(q.voiceLog().size() == 4, "words only for beats 1-4, only on beats: %zu", q.voiceLog().size());

  // voice off => nothing spoken
  Config off = voiceConfig({sec(1, 120, 4, 4)});
  off.voice.enabled = false;
  Player r(off, SR); r.enableEventLog(true); r.start(); runToEnd(r);
  CHECK(r.voiceLog().empty(), "voice off");
}

static void test_voice_count_in_only() {
  std::printf("voice counting during the count-in only\n");
  // 1 count-in bar + 2 song bars at 120 bpm: 12 beats in all, the first 4 are the count-in
  Config c = voiceConfig({sec(2, 120, 4, 4, 1, 1)});
  c.voice.countInOnly = true;
  Player p(c, SR); p.enableEventLog(true); p.start(); runToEnd(p);
  CHECK(p.voiceLog().size() == 4, "only the count-in is spoken: %zu", p.voiceLog().size());
  for (size_t i = 0; i < p.voiceLog().size() && i < 4; ++i)
    CHECK(p.voiceLog()[i].word == int(i), "count-in word %zu", i);

  // no count-in in the song => nothing is spoken at all
  Config n = voiceConfig({sec(2, 120, 4, 4)});
  n.voice.countInOnly = true;
  Player q(n, SR); q.enableEventLog(true); q.start(); runToEnd(q);
  CHECK(q.voiceLog().empty(), "no count-in, no counting");

  // with the click muted, the muting also ends with the count-in: the song is not silent
  auto render = [&](bool countInOnly) {
    Config m = voiceConfig({sec(1, 120, 4, 4, 1, 1)});
    m.voice.muteClick = true;
    m.voice.countInOnly = countInOnly;
    Player r(m, SR); r.start();
    return renderAll(r, 22050 * 8, 4096);
  };
  auto maxIn = [](const std::vector<float>& v, int64_t a, int64_t b) {
    float m = 0; for (int64_t i = a; i < b; ++i) m = std::max(m, std::fabs(v[2 * i])); return m;
  };
  auto countInOnly = render(true);
  // the song bar starts at beat 5 (frame 4 * 22050); no word is spoken there, so any sound is the click
  CHECK(maxIn(countInOnly, 4 * 22050, 4 * 22050 + 40) > 0.05f,
        "count-in only: the song after the count-in has its click");
  CHECK(maxIn(countInOnly, 22050 - 1764 + 5, 22050 - 1764 + 400) > 0.3f, "count-in words are audible");
}

static void test_voice_audio() {
  std::printf("voice audio: mute click, early start, block invariance\n");
  auto render = [&](bool muteClick, int block) {
    Config c = voiceConfig({sec(1, 120, 4, 4)});
    c.voice.muteClick = muteClick;
    Player p(c, SR); p.start();
    return renderAll(p, 22050 * 2, block);
  };
  auto ref = render(false, 4096);
  CHECK(render(false, 64) == ref, "block size 64 differs");
  CHECK(render(false, 333) == ref, "block size 333 differs");
  CHECK(render(true, 777) == render(true, 4096), "muted click: block sizes differ");

  auto maxIn = [](const std::vector<float>& v, int64_t a, int64_t b) {
    float m = 0; for (int64_t i = a; i < b; ++i) m = std::max(m, std::fabs(v[2 * i])); return m;
  };
  auto muted = render(true, 4096);
  // second beat at 22050; word 2 starts 1764 frames earlier and nothing else plays before it
  CHECK(maxIn(muted, 22050 - 1764 - 2000, 22050 - 1764 - 10) < 1e-6f, "silence before the early word start");
  CHECK(maxIn(muted, 22050 - 1764 + 5, 22050 - 1764 + 400) > 0.3f, "word 2 is audible from its early start");
  // with the click on, the 1 kHz click is also present on the beat
  CHECK(maxIn(ref, 22050, 22050 + 40) > maxIn(muted, 22050, 22050 + 40), "click adds on the beat");
}

static void test_pitch_and_decay() {
  std::printf("pitch and decay\n");
  auto run = [&](float semis, float decay) {
    Config c = baseConfig({sec(1, 120, 4, 4)});
    c.sounds = {sine(1000, 0.2)};
    for (auto& r : c.roles) r = {0, semis, decay, 1.0f};
    Player p(c, SR); p.start();
    return renderAll(p, 8000, 512);
  };
  auto base = run(0, 0), up = run(12, 0), down = run(-12, 0);
  int cb = zeroCrossings(base, 2205), cu = zeroCrossings(up, 2205), cd = zeroCrossings(down, 2205);
  CHECK(std::abs(cb - 50) <= 2, "base %d", cb);
  CHECK(std::abs(cu - 100) <= 2, "+12 st: %d", cu);
  CHECK(std::abs(cd - 25) <= 2, "-12 st: %d", cd);

  auto longT = run(0, 0), shortT = run(0, 50);
  auto maxIn = [](const std::vector<float>& v, int a, int b) {
    float m = 0; for (int i = a; i < b; ++i) m = std::max(m, std::fabs(v[2 * i])); return m;
  };
  CHECK(maxIn(longT, 3000, 4000) > 0.5f, "natural keeps ringing");
  // decay = time to -20 dB: at 50 ms the level is x0.1, at 136 ms about x0.002
  float at68 = maxIn(shortT, 3000, 4000);
  CHECK(at68 > 0.01f && at68 < 0.06f, "50 ms decay is ~-20 dB by 68 ms: %f", at68);
  CHECK(maxIn(shortT, 6000, 6500) < 0.003f, "and nearly silent by 136 ms: %f", maxIn(shortT, 6000, 6500));
  CHECK(maxIn(shortT, 0, 200) > 0.5f, "attack intact");
  auto mid = run(0, 200);
  CHECK(maxIn(mid, 3000, 4000) > 0.2f, "200 ms decay is still loud at 70 ms");
}

// ---- a small independent FLAC decoder, used to check the encoder
struct FlacInfo { int rate = 0, channels = 0, bits = 0; int64_t total = 0; };
struct Bits {
  const std::vector<uint8_t>& d; size_t pos = 0;  // bit position
  explicit Bits(const std::vector<uint8_t>& v) : d(v) {}
  uint64_t get(int n) { uint64_t v = 0; for (int i = 0; i < n; ++i, ++pos) v = (v << 1) | ((d.at(pos >> 3) >> (7 - (pos & 7))) & 1); return v; }
  int64_t getSigned(int n) { uint64_t v = get(n); return (v >> (n - 1)) ? int64_t(v) - (int64_t(1) << n) : int64_t(v); }
  uint32_t unary() { uint32_t q = 0; while (get(1) == 0) ++q; return q; }
  void align() { pos = (pos + 7) & ~size_t(7); }
};
static uint8_t tcrc8(const uint8_t* d, size_t n) { uint8_t c = 0; for (size_t i = 0; i < n; ++i) { c ^= d[i]; for (int k = 0; k < 8; ++k) c = uint8_t((c & 0x80) ? (c << 1) ^ 0x07 : c << 1); } return c; }
static uint16_t tcrc16(const uint8_t* d, size_t n) { uint16_t c = 0; for (size_t i = 0; i < n; ++i) { c ^= uint16_t(d[i]) << 8; for (int k = 0; k < 8; ++k) c = uint16_t((c & 0x8000) ? (c << 1) ^ 0x8005 : c << 1); } return c; }

static bool decodeSubframe(Bits& b, int n, int bps, std::vector<int64_t>& out) {
  if (b.get(1) != 0) return false;
  int type = int(b.get(6));
  if (b.get(1) != 0) return false;  // wasted bits never used by our encoder
  out.assign(size_t(n), 0);
  if (type == 0) { int64_t v = b.getSigned(bps); for (auto& s : out) s = v; return true; }
  if (type == 1) { for (auto& s : out) s = b.getSigned(bps); return true; }
  if (type < 8 || type > 12) return false;
  int order = type - 8;
  for (int i = 0; i < order; ++i) out[size_t(i)] = b.getSigned(bps);
  if (b.get(2) != 0) return false;
  int po = int(b.get(4));
  int part = n >> po;
  size_t pos = size_t(order);
  for (int p = 0; p < (1 << po); ++p) {
    int k = int(b.get(4));
    size_t cnt = size_t(p == 0 ? part - order : part);
    for (size_t i = 0; i < cnt; ++i, ++pos) {
      uint32_t q = b.unary();
      uint32_t u = (q << k) | (k ? uint32_t(b.get(k)) : 0);
      int64_t r = (u & 1) ? -int64_t((u + 1) >> 1) : int64_t(u >> 1);
      int64_t pred = 0;
      auto& o = out;
      size_t j = pos;
      switch (order) {
        case 1: pred = o[j - 1]; break;
        case 2: pred = 2 * o[j - 1] - o[j - 2]; break;
        case 3: pred = 3 * o[j - 1] - 3 * o[j - 2] + o[j - 3]; break;
        case 4: pred = 4 * o[j - 1] - 6 * o[j - 2] + 4 * o[j - 3] - o[j - 4]; break;
        default: break;
      }
      out[j] = pred + r;
    }
  }
  return true;
}

// Decodes interleaved samples; returns false on any format violation or CRC mismatch.
static bool decodeFlac(const std::vector<uint8_t>& f, FlacInfo& info, std::vector<int64_t>& samples) {
  if (f.size() < 42 || std::memcmp(f.data(), "fLaC", 4) != 0) return false;
  Bits s(f); s.pos = 32;
  if (s.get(8) != 0x80 || s.get(24) != 34) return false;
  s.get(16); s.get(16); s.get(24); s.get(24);
  info.rate = int(s.get(20)); info.channels = int(s.get(3)) + 1; info.bits = int(s.get(5)) + 1; info.total = int64_t(s.get(36));
  s.pos += 128;
  samples.clear();
  while (s.pos / 8 < f.size()) {
    size_t frameStart = s.pos / 8;
    if (s.get(14) != 0x3FFE || s.get(1) != 0 || s.get(1) != 0) return false;
    int bsCode = int(s.get(4)); int rCode = int(s.get(4));
    int chan = int(s.get(4)); int bpsCode = int(s.get(3)); s.get(1);
    int bps = bpsCode == 4 ? 16 : bpsCode == 6 ? 24 : -1;
    if (bps != info.bits) return false;
    uint64_t first = s.get(8); int extra = 0; uint64_t number = first;
    if (first >= 0xC0) { extra = 1; while (first & (0x80 >> (extra + 1))) ++extra; number = first & ((1u << (6 - extra)) - 1); for (int i = 0; i < extra; ++i) number = (number << 6) | (s.get(8) & 0x3F); }
    int n = bsCode == 0b1100 ? 4096 : -1;
    if (bsCode == 0b0111) n = int(s.get(16)) + 1;
    if (n < 0) return false;
    static const int kRates[12] = {0, 88200, 176400, 192000, 8000, 16000, 22050, 24000, 32000, 44100, 48000, 96000};
    int hdrRate = (rCode >= 1 && rCode <= 11) ? kRates[rCode] : rCode == 0b1101 ? int(s.get(16)) : rCode == 0b1110 ? int(s.get(16)) * 10 : -1;
    if (hdrRate != info.rate) return false;  // every frame must state the rate explicitly
    size_t hdrEnd = s.pos / 8;
    if (tcrc8(f.data() + frameStart, hdrEnd - frameStart) != uint8_t(s.get(8))) return false;
    std::vector<int64_t> c[2];
    int nch = chan >= 8 ? 2 : chan + 1;
    for (int ch = 0; ch < nch; ++ch) {
      int sbps = bps + ((chan == 8 && ch == 1) || (chan == 9 && ch == 0) || (chan == 10 && ch == 1) ? 1 : 0);
      if (!decodeSubframe(s, n, sbps, c[ch])) return false;
    }
    s.align();
    size_t end = s.pos / 8;
    uint16_t want = uint16_t(s.get(16));
    if (tcrc16(f.data() + frameStart, end - frameStart) != want) return false;
    if (chan == 8) for (int i = 0; i < n; ++i) c[1][size_t(i)] = c[0][size_t(i)] - c[1][size_t(i)];
    for (int i = 0; i < n; ++i) for (int ch = 0; ch < nch; ++ch) samples.push_back(c[ch][size_t(i)]);
    (void)number;
  }
  return int64_t(samples.size()) == info.total * info.channels;
}

static std::vector<uint8_t> slurp(const char* path) {
  std::vector<uint8_t> v; FILE* f = std::fopen(path, "rb"); if (!f) return v;
  uint8_t buf[65536]; size_t n;
  while ((n = std::fread(buf, 1, sizeof buf, f)) > 0) v.insert(v.end(), buf, buf + n);
  std::fclose(f); return v;
}

static void flacRoundTrip(const char* label, const std::vector<float>& in, int channels, int rate, int bits) {
  const char* path = "out/test.flac";
  int64_t frames = int64_t(in.size()) / channels;
  CHECK(writeFlac(path, in.data(), frames, channels, rate, bits), "%s: write", label);
  FlacInfo info; std::vector<int64_t> got;
  bool ok = decodeFlac(slurp(path), info, got);
  CHECK(ok, "%s: decodes with valid CRCs", label);
  if (!ok) return;
  CHECK(info.rate == rate && info.channels == channels && info.bits == bits && info.total == frames, "%s: streaminfo", label);
  const float scale = bits == 16 ? 32767.0f : 8388607.0f;
  size_t bad = 0;
  for (size_t i = 0; i < in.size(); ++i)
    if (got[i] != std::lround(std::clamp(in[i], -1.0f, 1.0f) * scale)) ++bad;
  CHECK(bad == 0, "%s: %zu samples differ", label, bad);
}

static void test_flac() {
  std::printf("FLAC encoder (checked with an independent decoder)\n");
  std::vector<float> sil(2 * 10000, 0.0f);
  flacRoundTrip("silence stereo", sil, 2, 44100, 16);
  std::vector<float> sine;
  for (int i = 0; i < 2 * 9001; ++i) sine.push_back(0.6f * float(std::sin(6.283185307 * 440.0 * (i / 2) / 48000.0)));
  for (size_t i = 0; i + 1 < sine.size(); i += 2) sine[i + 1] = sine[i];  // identical channels -> left/side
  flacRoundTrip("sine identical channels", sine, 2, 48000, 16);
  std::vector<float> diff = sine;
  for (size_t i = 1; i < diff.size(); i += 2) diff[i] *= -0.5f;
  flacRoundTrip("sine different channels", diff, 2, 48000, 16);
  std::vector<float> mono;
  for (size_t i = 0; i < sine.size(); i += 2) mono.push_back(sine[i]);
  flacRoundTrip("mono", mono, 1, 44100, 16);
  flacRoundTrip("22.05 kHz", mono, 1, 22050, 16);
  flacRoundTrip("12345 Hz (rate written as 16-bit Hz)", mono, 1, 12345, 16);
  flacRoundTrip("24-bit", sine, 2, 48000, 24);
  std::vector<float> noise;
  uint32_t r = 12345;
  for (int i = 0; i < 2 * 5000; ++i) { r = r * 1664525u + 1013904223u; noise.push_back(float((r >> 8) & 0xFFFF) / 32768.0f - 1.0f); }
  flacRoundTrip("white noise (verbatim/rice extremes)", noise, 2, 48000, 16);
  std::vector<float> loud = {1.0f, -1.0f, 1.0f, -1.0f, 1.0f, -1.0f, 1.0f, -1.0f};
  flacRoundTrip("full-scale square", loud, 2, 48000, 16);
  flacRoundTrip("one sample", std::vector<float>{0.25f, 0.25f}, 2, 48000, 16);
  flacRoundTrip("exactly one block", std::vector<float>(2 * 4096, 0.1f), 2, 48000, 16);
  flacRoundTrip("one block + 1", std::vector<float>(2 * 4097, 0.1f), 2, 48000, 16);
  CHECK(!writeFlac("out/x.flac", sil.data(), 10, 3, 48000, 16), "3 channels refused");
  CHECK(!writeFlac("out/x.flac", sil.data(), 10, 2, 48000, 12), "12 bit refused");

  // a click track compresses far below WAV size
  {
    std::vector<float> clicks(2 * 48000 * 20, 0.0f);
    for (int beat = 0; beat < 40; ++beat)
      for (int i = 0; i < 1500; ++i) {
        float v = 0.5f * float(std::sin(6.283185307 * 1200 * i / 48000.0)) * float(std::exp(-i / 300.0));
        clicks[size_t(2 * (beat * 24000 + i))] = v; clicks[size_t(2 * (beat * 24000 + i) + 1)] = v;
      }
    writeFlac("out/clicks.flac", clicks.data(), 48000 * 20, 2, 48000, 16);
    auto bytes = slurp("out/clicks.flac");
    double wavBytes = 48000.0 * 20 * 2 * 2;
    CHECK(double(bytes.size()) < wavBytes * 0.1, "click track FLAC is %.1f%% of WAV", 100.0 * bytes.size() / wavBytes);
    FlacInfo info; std::vector<int64_t> got;
    CHECK(decodeFlac(bytes, info, got), "click track decodes");
  }
}

static void test_export_options() {
  std::printf("export: FLAC, sample rate, mono\n");
  MetroEngine* e = metro_create(48000);
  MetroSection s = sec(2, 120, 4, 4, 1, 1);   // 12 beats = 6 s
  metro_set_song(e, &s, 1, 0);
  int64_t frames = 0;
  CHECK(metro_export(e, "out/o48.wav", METRO_FORMAT_WAV, 16, 48000, 2, &frames) == 0 && frames == 6 * 48000, "48k wav: %lld", (long long)frames);
  CHECK(metro_export(e, "out/o44.wav", METRO_FORMAT_WAV, 16, 44100, 2, &frames) == 0 && frames == 6 * 44100, "44.1k wav: %lld", (long long)frames);
  CHECK(slurp("out/o44.wav").size() == 44 + size_t(6 * 44100) * 4, "stereo wav size");
  CHECK(metro_export(e, "out/om.wav", METRO_FORMAT_WAV, 24, 48000, 1, &frames) == 0, "mono wav");
  CHECK(slurp("out/om.wav").size() == 44 + size_t(6 * 48000) * 3, "mono 24-bit wav size");

  // FLAC decodes to exactly the samples of the WAV export
  CHECK(metro_export(e, "out/o.flac", METRO_FORMAT_FLAC, 16, 48000, 2, &frames) == 0, "flac export");
  FlacInfo info; std::vector<int64_t> got;
  CHECK(decodeFlac(slurp("out/o.flac"), info, got), "exported flac decodes");
  auto wav = slurp("out/o48.wav");
  size_t mismatches = 0;
  for (size_t i = 0; i < got.size() && 44 + 2 * i + 1 < wav.size(); ++i) {
    int16_t w = int16_t(wav[44 + 2 * i] | (wav[45 + 2 * i] << 8));
    if (got[i] != w) ++mismatches;
  }
  CHECK(mismatches == 0 && got.size() == size_t(6 * 48000 * 2), "flac == wav samples (%zu differ)", mismatches);
  CHECK(slurp("out/o.flac").size() < wav.size() / 4, "flac much smaller than wav");

  CHECK(metro_export(e, "out/x", METRO_FORMAT_FLAC, 32, 48000, 2, nullptr) == -5, "flac 32-bit refused");
  CHECK(metro_export(e, "out/x", 7, 16, 48000, 2, nullptr) == -5, "unknown format refused");
  CHECK(metro_export(e, "out/x", METRO_FORMAT_WAV, 16, 100, 2, nullptr) == -6, "silly sample rate refused");
  CHECK(metro_export(e, "out/x", METRO_FORMAT_WAV, 16, 48000, 3, nullptr) == -6, "3 channels refused");
  MetroSection endless = sec(0, 120, 4, 4);
  metro_set_song(e, &endless, 1, 0);
  CHECK(metro_export(e, "out/x", METRO_FORMAT_FLAC, 16, 48000, 2, nullptr) == -2, "endless refused");
  metro_destroy(e);
}

static void test_wav_export() {
  std::printf("WAV export through the C API\n");
  MetroEngine* e = metro_create(SR);
  MetroSection s = sec(2, 120, 4, 4, 1, 1);
  CHECK(metro_set_song(e, &s, 1, 0) == 0, "set_song");
  int64_t frames = 0;
  const char* path = "out/test_export.wav";
  CHECK(metro_export_wav(e, path, 24, &frames) == 0, "export");
  CHECK(frames == 12 * 22050, "length %lld", (long long)frames);
  FILE* f = std::fopen(path, "rb");
  CHECK(f != nullptr, "file exists");
  if (f) {
    unsigned char h[44];
    CHECK(std::fread(h, 1, 44, f) == 44, "header");
    CHECK(!std::memcmp(h, "RIFF", 4) && !std::memcmp(h + 8, "WAVE", 4) && !std::memcmp(h + 36, "data", 4), "tags");
    uint32_t dataBytes = h[40] | h[41] << 8 | h[42] << 16 | uint32_t(h[43]) << 24;
    CHECK(dataBytes == uint32_t(frames) * 2 * 3, "data size %u", dataBytes);
    std::fseek(f, 0, SEEK_END);
    CHECK(std::ftell(f) == long(44 + dataBytes), "file size");
    std::fclose(f);
  }
  MetroSection endless = sec(0, 120, 4, 4);
  metro_set_song(e, &endless, 1, 0);
  CHECK(metro_export_wav(e, path, 16, nullptr) == -2, "endless refused");
  CHECK(metro_export_wav(e, path, 12, nullptr) == -5, "bad bit depth refused");
  metro_destroy(e);
}


// ------------------------------------------------------------------ drums

// A kit of the built-in sounds (ids 0..4), every strength the same sound: enough to test timing.
static void giveKit(Config& c) {
  for (int d = 0; d < METRO_DRUM_COUNT; ++d)
    for (int l = 0; l < METRO_DRUM_LAYERS; ++l) c.drums.kit[d * METRO_DRUM_LAYERS + l] = d % 5;
}

static Pattern makePattern(int stepsPerBeat, int steps,
                           std::vector<std::vector<int>> hits /* {drum, step, strength} */) {
  Pattern p;
  p.stepsPerBeat = stepsPerBeat;
  p.steps = steps;
  p.grid.assign(size_t(steps) * METRO_DRUM_COUNT, 0);
  for (auto& h : hits) p.grid[size_t(h[0]) * steps + h[1]] = uint8_t(h[2]);
  return p;
}

static Config drumConfig(std::vector<MetroSection> song) {
  Config c = baseConfig(std::move(song));
  giveKit(c);
  c.drums.enabled = true;
  // 0: rock beat in sixteenths   1: fill (snare on every step of the last beat)
  c.drums.patterns.push_back(makePattern(4, 16, {{METRO_DRUM_KICK, 0, 3}, {METRO_DRUM_SNARE, 4, 2},
                                                {METRO_DRUM_KICK, 8, 3}, {METRO_DRUM_SNARE, 12, 2},
                                                {METRO_DRUM_HAT_CLOSED, 2, 1}}));
  c.drums.patterns.push_back(makePattern(4, 16, {{METRO_DRUM_KICK, 0, 3}, {METRO_DRUM_TOM1, 12, 3},
                                                {METRO_DRUM_TOM2, 13, 3}, {METRO_DRUM_TOM3, 14, 3},
                                                {METRO_DRUM_TOM4, 15, 3}}));
  c.drums.sections.push_back({0, -1});
  return c;
}

static void test_drums_timing() {
  std::printf("drums: hits land exactly on the click's beats\n");
  Config c = drumConfig({sec(2, 120, 4, 4)});
  Player p = makeLogged(c);
  p.start();
  runToEnd(p);
  const auto& d = p.drumLog();
  const double sixteenth = 60.0 / 120 * SR / 4;
  // kick 0, snare 4, kick 8, snare 12, hat 2 => 5 hits per bar, 2 bars
  CHECK(d.size() == 10, "hit count %zu", d.size());
  int kicks = 0;
  for (auto& e : d) {
    if (e.drum == METRO_DRUM_KICK && e.bar == 1 && e.step == 8) {
      CHECK(std::llabs(e.frame - std::llround((16 + 8) * sixteenth)) <= 1, "kick on 8 at %lld", (long long)e.frame);
      ++kicks;
    }
    if (e.drum == METRO_DRUM_SNARE && e.bar == 0 && e.step == 4)
      CHECK(std::llabs(e.frame - std::llround(4 * sixteenth)) <= 1, "snare on 4 at %lld", (long long)e.frame);
    CHECK(!e.fill, "no fill expected");
  }
  CHECK(kicks == 1, "kicks on bar 2 step 8: %d", kicks);
  // every kick on step 0 coincides with the click's first beat of that bar
  for (auto& e : d) {
    if (e.step != 0) continue;
    bool match = false;
    for (auto& ev : p.log())
      if (ev.pos.bar == e.bar && ev.pos.beat == 0 && ev.pos.section == e.section && !ev.pos.countIn)
        match = std::llabs(ev.frame - e.frame) <= 1 || match;
    CHECK(match, "kick at %lld has a matching click beat", (long long)e.frame);
  }
}

static void test_drums_fill_and_count_in() {
  std::printf("drums: fill on the last bar, silent count-in, off when disabled\n");
  Config c = drumConfig({sec(4, 100, 4, 4, 1, 1)});
  c.drums.sections[0] = {0, 1};
  Player p = makeLogged(c);
  p.start();
  runToEnd(p);
  int fillHits = 0, normalAfterFill = 0, inCount = 0;
  const int64_t countInEnd = std::llround(60.0 / 100 * SR * 4);
  for (auto& e : p.drumLog()) {
    if (e.frame < countInEnd - 2) ++inCount;
    if (e.fill) { ++fillHits; CHECK(e.bar == 3, "fill only on the last bar (bar %d)", e.bar); }
    if (!e.fill && e.bar == 3) ++normalAfterFill;
  }
  CHECK(inCount == 0, "%d drum hits during the count-in", inCount);
  CHECK(fillHits == 5, "fill hits %d", fillHits);
  CHECK(normalAfterFill == 0, "normal pattern on the fill bar: %d", normalAfterFill);

  Config off = drumConfig({sec(2, 100, 4, 4)});
  off.drums.enabled = false;
  Player q = makeLogged(off);
  q.start();
  runToEnd(q);
  CHECK(q.drumLog().empty(), "no drums when disabled");

  Config none = drumConfig({sec(2, 100, 4, 4)});
  none.drums.sections[0] = {-1, -1};
  Player r = makeLogged(none);
  r.start();
  runToEnd(r);
  CHECK(r.drumLog().empty(), "no drums in a section without a pattern");
}

static void test_drums_odd_meter_and_ramp() {
  std::printf("drums: odd meters, tempo ramps and per-section patterns\n");
  // 7/8 at 140 eighths/min with a 14-step pattern at 2 steps per beat: one hit on every step 0
  Config c = drumConfig({sec(3, 140, 7, 8)});
  c.drums.patterns.push_back(makePattern(2, 14, {{METRO_DRUM_KICK, 0, 3}, {METRO_DRUM_SNARE, 6, 2}, {METRO_DRUM_SNARE, 10, 2}}));
  c.drums.sections[0] = {2, -1};
  Player p = makeLogged(c);
  p.start();
  runToEnd(p);
  int kick = 0, snare = 0;
  const double eighth = 60.0 / 140 * SR;
  for (auto& e : p.drumLog()) {
    if (e.drum == METRO_DRUM_KICK) { ++kick; CHECK(std::llabs(e.frame - std::llround(e.bar * 7 * eighth)) <= 1, "7/8 kick"); }
    if (e.drum == METRO_DRUM_SNARE) ++snare;
  }
  CHECK(kick == 3 && snare == 6, "7/8 kicks %d snares %d", kick, snare);

  // a ramp: every beat's first step stays on the click's beat, whatever the tempo is doing
  MetroSection r = sec(4, 80, 4, 4);
  r.bpmEnd = 160;
  Config rc = drumConfig({sanitize(r)});
  rc.drums.patterns[0] = makePattern(1, 4, {{METRO_DRUM_KICK, 0, 3}, {METRO_DRUM_KICK, 1, 3}, {METRO_DRUM_KICK, 2, 3}, {METRO_DRUM_KICK, 3, 3}});
  Player q = makeLogged(rc);
  q.start();
  runToEnd(q);
  size_t matched = 0;
  for (auto& e : q.drumLog())
    for (auto& ev : q.log())
      if (!ev.pos.countIn && ev.pos.bar == e.bar && ev.pos.beat == e.step && std::llabs(ev.frame - e.frame) <= 1) { ++matched; break; }
  CHECK(q.drumLog().size() == 16 && matched == 16, "ramp: %zu hits, %zu on a click beat", q.drumLog().size(), matched);

  // two sections, different patterns
  Config two = drumConfig({sec(1, 120, 4, 4), sec(1, 120, 4, 4)});
  two.drums.sections.push_back({1, -1});
  Player t = makeLogged(two);
  t.start();
  runToEnd(t);
  int s0 = 0, s1 = 0;
  for (auto& e : t.drumLog()) (e.section == 0 ? s0 : s1)++;
  CHECK(s0 == 5 && s1 == 5, "sections %d %d", s0, s1);
  bool toms = false;
  for (auto& e : t.drumLog()) if (e.section == 1 && e.drum == METRO_DRUM_TOM4) toms = true;
  CHECK(toms, "section 1 plays its own pattern");
}

static void test_drums_choke_click_limiter() {
  std::printf("drums: hat choke, click on/off, limiter, block invariance\n");
  // a long open hat (2 s of steady tone) and a near-silent closed hat
  auto longHat = std::make_shared<Sample>();
  longHat->rate = SR;
  for (int i = 0; i < SR * 2; ++i) longHat->data.push_back(0.5f * std::sin(i * 0.2f));
  auto quiet = std::make_shared<Sample>();
  quiet->rate = SR;
  quiet->data.assign(64, 0.0f);
  Config c = drumConfig({sec(2, 120, 4, 4)});
  c.sounds.push_back(longHat);
  c.sounds.push_back(quiet);
  const int hatId = int(c.sounds.size()) - 2, quietId = hatId + 1;
  for (int l = 0; l < METRO_DRUM_LAYERS; ++l) {
    c.drums.kit[METRO_DRUM_HAT_OPEN * METRO_DRUM_LAYERS + l] = hatId;
    c.drums.kit[METRO_DRUM_HAT_CLOSED * METRO_DRUM_LAYERS + l] = quietId;
  }
  c.drums.clickOn = false;
  auto ring = [&](bool withClosedHat, double from, double to) {
    Config k = c;
    std::vector<std::vector<int>> h = {{METRO_DRUM_HAT_OPEN, 0, 2}};
    if (withClosedHat) h.push_back({METRO_DRUM_HAT_CLOSED, 8, 2});  // two beats in: 1.0 s
    k.drums.patterns[0] = makePattern(4, 16, h);
    Player q(k, SR);
    q.start();
    auto v = renderAll(q, SR * 2, 512);
    double e = 0;
    for (int i = int(SR * from); i < int(SR * to); ++i) e += double(v[size_t(2 * i)]) * v[size_t(2 * i)];
    return e;
  };
  // until the closed hat the open hat rings exactly as without it (the choke is not early) ...
  CHECK(ring(true, 0.2, 0.95) == ring(false, 0.2, 0.95), "open hat rings until the closed hat");
  // ... and from the closed hat on it is silent
  const double ringing = ring(false, 1.05, 1.6), choked = ring(true, 1.05, 1.6);
  CHECK(ringing > 1.0, "the open hat rings on (%f)", ringing);
  CHECK(choked < ringing * 0.0001, "closed hat cuts it (%f vs %f)", choked, ringing);

  // click off: only drums are audible on a beat without a drum hit
  Config co = drumConfig({sec(1, 120, 4, 4)});
  co.drums.clickOn = false;
  co.drums.patterns[0] = makePattern(4, 16, {{METRO_DRUM_KICK, 0, 3}});
  Player pc(co, SR);
  pc.start();
  auto cv = renderAll(pc, SR, 512);
  double beat2 = 0;  // beat 2 starts at 0.5 s: no click, no drum there
  for (int i = SR / 2; i < SR / 2 + 2000; ++i) beat2 += std::fabs(cv[size_t(2 * i)]);
  CHECK(beat2 < 1e-6, "click muted (energy %f)", beat2);

  // the limiter keeps a pile-up of loud hits within full scale
  Config big = drumConfig({sec(1, 120, 4, 4)});
  big.drums.gain = 2.0f;
  std::vector<std::vector<int>> all;
  for (int d = 0; d < METRO_DRUM_COUNT; ++d) all.push_back({d, 0, 3});
  big.drums.patterns[0] = makePattern(4, 16, all);
  Player pb(big, SR);
  pb.start();
  auto bv = renderAll(pb, SR, 512);
  float peak = 0;
  for (float v : bv) peak = std::max(peak, std::fabs(v));
  CHECK(peak <= 1.0f, "limited peak %f", peak);

  // identical output whatever the block size
  Config inv = drumConfig({sec(3, 133, 4, 4, 2, 1)});
  inv.drums.sections[0] = {0, 1};
  Player p1(inv, SR), p2(inv, SR);
  p1.start(); p2.start();
  auto x = renderAll(p1, SR * 5, 64), y = renderAll(p2, SR * 5, 4096);
  CHECK(x == y, "block-size invariance with drums");
}

static void test_drums_c_api() {
  std::printf("drums: C API\n");
  MetroEngine* e = metro_create(SR);
  CHECK(e != nullptr, "engine");
  std::vector<int32_t> kit;
  float tick[200];
  for (int i = 0; i < 200; ++i) tick[i] = (i % 2 ? 0.5f : -0.5f) * (1.0f - i / 200.0f);
  for (int i = 0; i < METRO_DRUM_COUNT * METRO_DRUM_LAYERS; ++i)
    kit.push_back(metro_load_sound(e, tick, 200, SR, "drum"));
  CHECK(metro_set_drum_kit(e, kit.data(), int32_t(kit.size())) == 0, "kit");
  CHECK(metro_set_drum_kit(e, nullptr, 3) == -1, "kit needs ids");
  uint8_t grid[METRO_DRUM_COUNT * 16] = {0};
  grid[METRO_DRUM_KICK * 16 + 0] = 3;
  CHECK(metro_set_pattern(e, 0, 4, 16, grid) == 0, "pattern");
  CHECK(metro_set_pattern(e, METRO_MAX_PATTERNS, 4, 16, grid) == -1, "pattern id range");
  CHECK(metro_set_pattern(e, 0, 0, 16, grid) == -1, "steps per beat range");
  CHECK(metro_set_pattern(e, 0, 4, 0, grid) == -1, "step count range");
  CHECK(metro_set_pattern(e, 0, 4, 16, nullptr) == -1, "grid required");
  MetroSection s{};
  s.bars = 1; s.bpmStart = s.bpmEnd = 120; s.num = 4; s.den = 4; s.subdiv = 1;
  CHECK(metro_set_song(e, &s, 1, 0) == 0, "song");
  CHECK(metro_set_section_drums(e, 0, 0, -1) == 0, "section drums");
  CHECK(metro_set_section_drums(e, -1, 0, -1) == -1, "section range");
  CHECK(metro_set_drums(e, 1, 0, 1.0f) == 0, "drums on, click off");
  int64_t frames = 0;
  CHECK(metro_export(e, "out/test_drums.wav", METRO_FORMAT_WAV, 16, SR, 2, &frames) == 0, "export");
  CHECK(frames >= SR * 2 - 10, "bar of 4/4 at 120 is 2 s (%lld)", (long long)frames);
  metro_preview_drum(e, METRO_DRUM_KICK, 3);
  metro_preview_drum(e, 99, 3);   // out of range: ignored
  metro_preview_drum(e, 0, 0);    // strength 0: ignored
  std::vector<float> out(2 * 256);
  metro_render(e, out.data(), 256);
  float pk = 0;
  for (float v : out) pk = std::max(pk, std::fabs(v));
  CHECK(pk > 0.05f, "preview is audible (%f)", pk);
  metro_destroy(e);
}

static void demo() {
  std::printf("rendering demo song -> out/demo_song.wav\n");
  MetroEngine* e = metro_create(SR);
  // role tweaks via the public API, as the UI will do
  metro_set_role(e, METRO_ROLE_ACCENT, 0, 5.0f, 0, 1.0f);
  metro_set_role(e, METRO_ROLE_COUNTIN_ACCENT, 3, 0, 0, 1.0f);
  MetroSection song[4];
  song[0] = sec(4, 100, 4, 4, 1, 2);
  MetroSection odd = sec(4, 120, 7, 8, 1, 1);
  odd.groupCount = 3; odd.groups[0] = 2; odd.groups[1] = 2; odd.groups[2] = 3;
  song[1] = odd;
  song[2] = sec(4, 120, 4, 4, 2, 0); song[2].bpmEnd = 90;
  song[3] = sec(2, 90, 3, 4, 1, 1);
  metro_set_song(e, song, 4, 0);
  int64_t frames = 0;
  int rc = metro_export_wav(e, "out/demo_song.wav", 16, &frames);
  CHECK(rc == 0, "export rc %d", rc);
  std::printf("  %.1f seconds\n", double(frames) / SR);
  metro_destroy(e);
}


// ---------------------------------------------------------------- guitar tuner

struct Pluck {
  double f0 = 110;
  int sr = 48000;
  double cents = 0;       // detune from f0
  double inharm = 0;      // string stiffness: partial n at n*f*sqrt(1+B*n*n)
  double noise = 0;       // white noise, RMS relative to the signal's RMS
  int firstPartial = 1;   // 2 = the fundamental is missing (small speaker / microphone)
  double decay = 3.0;     // 1/s
  int partials = 14;
  unsigned seed = 1;
};

static std::vector<float> pluck(const Pluck& p, int n) {
  unsigned st = p.seed * 2654435761u + 12345u;
  auto rnd = [&]() { st = st * 1664525u + 1013904223u; return double(st >> 8) / double(1u << 24); };
  const double f = p.f0 * std::pow(2.0, p.cents / 1200.0);
  std::vector<double> ph(size_t(p.partials) + 1), amp(size_t(p.partials) + 1), fr(size_t(p.partials) + 1);
  for (int k = 1; k <= p.partials; ++k) {
    ph[size_t(k)] = rnd() * 6.283185307179586;
    amp[size_t(k)] = k < p.firstPartial ? 0.0 : 1.0 / std::pow(double(k), 1.1);
    fr[size_t(k)] = k * f * std::sqrt(1.0 + p.inharm * k * k);
    if (fr[size_t(k)] > p.sr * 0.45) amp[size_t(k)] = 0;
  }
  std::vector<double> x(static_cast<size_t>(n));
  double sum = 0;
  for (int i = 0; i < n; ++i) {
    const double t = double(i) / p.sr;
    double v = 0;
    for (int k = 1; k <= p.partials; ++k)
      v += amp[size_t(k)] * std::exp(-t * p.decay * (1 + 0.25 * k)) *
           std::sin(6.283185307179586 * fr[size_t(k)] * t + ph[size_t(k)]);
    x[size_t(i)] = v;
    sum += v * v;
  }
  const double rms = std::sqrt(sum / n);
  const double scale = 0.12 / (rms > 0 ? rms : 1);  // about -18 dBFS, like a decent signal
  std::vector<float> out(static_cast<size_t>(n));
  for (int i = 0; i < n; ++i) {
    double g = (rnd() + rnd() + rnd() + rnd() - 2.0) * 1.7320508;  // roughly unit variance
    out[size_t(i)] = float(x[size_t(i)] * scale + g * p.noise * 0.12);
  }
  return out;
}

static double centsBetween(double f, double ref) { return 1200.0 * std::log2(f / ref); }

// Analyses what the tuner hears after the signal has been playing for [skip] samples.
static PitchResult hear(const std::vector<float>& x, int sr, size_t upTo) {
  Tuner t(sr);
  t.feed(x.data(), int(upTo));
  return t.analyze();
}

static void test_tuner_accuracy() {
  std::printf("tuner: clean harmonic tones, every string of every tuning, +-0.15 cent\n");
  const double notes[] = {30.87, 41.20, 49.00, 55.00, 61.74, 65.41, 69.30, 73.42, 82.41, 98.00,
                          110.00, 123.47, 146.83, 196.00, 220.00, 246.94, 329.63, 440.0, 659.26, 987.77};
  const double offs[] = {-37.3, -8.1, -0.4, 0.0, 0.7, 12.9, 44.4};
  double worst = 0;
  int bad = 0, total = 0;
  for (int sr : {48000, 44100})
    for (double f0 : notes)
      for (double c : offs) {
        Pluck p;
        p.f0 = f0; p.sr = sr; p.cents = c; p.seed = unsigned(total + 1);
        auto x = pluck(p, 16384);
        PitchResult r = hear(x, sr, 16384);
        ++total;
        if (!r.valid) { ++bad; std::printf("  not detected: %.2f Hz %+.1f c sr %d\n", f0, c, sr); continue; }
        const double err = std::fabs(centsBetween(r.frequency, f0 * std::pow(2.0, c / 1200.0)));
        worst = std::max(worst, err);
        if (err > 0.15) { ++bad; std::printf("  %.2f Hz %+.1f c sr %d: %.3f cent off\n", f0, c, sr, err); }
      }
  std::printf("  %d tones, worst error %.4f cent\n", total, worst);
  CHECK(bad == 0, "%d of %d tones missed the 0.15 cent target", bad, total);
  CHECK(worst < 0.15, "worst %.3f", worst);
}

static void test_tuner_real_strings() {
  std::printf("tuner: stiff strings, decay and noise (about 25 dB signal to noise), +-0.5 cent\n");
  const double notes[] = {41.20, 65.41, 82.41, 110.0, 146.83, 196.0, 246.94, 329.63};
  double worst = 0;
  int bad = 0, total = 0;
  for (double f0 : notes)
    for (double c : {-30.0, -3.3, 0.0, 2.2, 25.0}) {
      Pluck p;
      p.f0 = f0; p.cents = c; p.inharm = 0.00018; p.noise = 0.056; p.decay = 2.5; p.seed = unsigned(total + 50);
      auto x = pluck(p, 16384);
      PitchResult r = hear(x, 48000, 16384);
      ++total;
      // the fundamental of a stiff string is what the player tunes to: the reference is f0 itself
      const double err = r.valid ? std::fabs(centsBetween(r.frequency, f0 * std::pow(2.0, c / 1200.0))) : 99;
      worst = std::max(worst, err);
      if (err > 0.5) { ++bad; std::printf("  %.2f Hz %+.1f c: %.3f cent off\n", f0, c, err); }
    }
  std::printf("  %d tones, worst error %.4f cent\n", total, worst);
  CHECK(bad == 0, "%d of %d real-string tones outside 0.5 cent", bad, total);
}

static void test_tuner_bass_range() {
  std::printf("tuner: the bass range (down to a 5-string bass B0), noisy and stiff, +-1 cent\n");
  int bad = 0, total = 0;
  for (double f0 : {30.87, 32.70, 34.65, 36.71, 38.89, 41.20, 43.65, 46.25, 49.00}) {
    for (double c : {-47.0, -20.0, -3.0, 0.0, 6.0, 21.0, 47.0}) {
      Pluck p;
      p.f0 = f0; p.cents = c; p.inharm = 0.00018; p.noise = 0.056; p.seed = unsigned(total * 17 + 1138);
      auto x = pluck(p, 16384);
      PitchResult r = hear(x, 48000, 16384);
      ++total;
      const double err = r.valid ? std::fabs(centsBetween(r.frequency, f0 * std::pow(2.0, c / 1200.0))) : 9999;
      if (err > 1.0) { ++bad; std::printf("  %.2f Hz %+.1f c: %.2f cent off (%.2f Hz)\n", f0, c, err, r.frequency); }
    }
  }
  CHECK(bad == 0, "%d of %d bass tones outside 1 cent", bad, total);
}

static void test_tuner_missing_fundamental() {
  std::printf("tuner: weak or missing fundamental still gives the right note, not the octave\n");
  int bad = 0;
  for (double f0 : {65.41, 82.41, 110.0, 146.83, 196.0}) {
    for (int first : {2, 3}) {
      Pluck p;
      p.f0 = f0; p.firstPartial = first; p.cents = 4.0; p.seed = 9;
      auto x = pluck(p, 16384);
      PitchResult r = hear(x, 48000, 16384);
      const double err = r.valid ? std::fabs(centsBetween(r.frequency, f0 * std::pow(2.0, 4.0 / 1200.0))) : 9999;
      if (err > 0.5) { ++bad; std::printf("  %.2f Hz from partial %d: %.1f cent off (%.2f Hz)\n", f0, first, err, r.frequency); }
    }
  }
  CHECK(bad == 0, "%d octave or accuracy errors", bad);
}

static void test_tuner_rejects_non_tones() {
  std::printf("tuner: silence, noise and very quiet signals are not reported as notes\n");
  std::vector<float> silence(16384, 0.0f);
  CHECK(!hear(silence, 48000, 16384).valid, "silence");
  Pluck n; n.f0 = 110; n.firstPartial = 99; n.partials = 99;  // no partials: only noise
  n.noise = 1.0;
  auto hiss = pluck(n, 16384);
  CHECK(!hear(hiss, 48000, 16384).valid, "white noise");
  Pluck q; q.f0 = 196;
  auto quiet = pluck(q, 16384);
  for (auto& v : quiet) v *= 0.005f;  // about -66 dBFS
  CHECK(!hear(quiet, 48000, 16384).valid, "inaudible signal");
  auto ok = pluck(q, 16384);
  CHECK(hear(ok, 48000, 16384).valid, "the same tone at normal level is heard");
}

static void test_tuner_follows_the_note() {
  std::printf("tuner: moves to a new note quickly, and the ring buffer survives wrap-around\n");
  Pluck a; a.f0 = 82.41; a.seed = 3;
  Pluck b; b.f0 = 110.0; b.seed = 4;
  auto xa = pluck(a, 40000), xb = pluck(b, 40000);
  Tuner t(48000);
  // feed in small device-sized chunks, well past the ring size, so the ring wraps
  for (size_t i = 0; i + 480 <= xa.size(); i += 480) t.feed(&xa[i], 480);
  PitchResult r = t.analyze();
  CHECK(r.valid && std::fabs(centsBetween(r.frequency, 82.41)) < 0.1, "E2 heard, got %.3f Hz", r.frequency);
  // a new string: after 8192 new samples (170 ms) the answer must be the new note
  for (size_t i = 0; i + 480 <= 8640; i += 480) t.feed(&xb[i], 480);
  r = t.analyze();
  CHECK(r.valid && std::fabs(centsBetween(r.frequency, 110.0)) < 0.2, "A2 heard, got %.3f Hz", r.frequency);
  // chunked and one-shot feeding give the same answer
  Tuner one(48000);
  one.feed(xa.data(), 30000);
  Tuner chunked(48000);
  for (size_t i = 0; i + 300 <= 30000; i += 300) chunked.feed(&xa[i], 300);
  CHECK(std::fabs(one.analyze().frequency - chunked.analyze().frequency) < 1e-9, "chunking changes nothing");
}

static void test_tuner_c_api() {
  std::printf("tuner: C API\n");
  CHECK(metro_tuner_create(100) == nullptr, "absurd rate refused");
  MetroTuner* t = metro_tuner_create(48000);
  CHECK(t != nullptr, "created");
  MetroPitch out;
  metro_tuner_analyze(t, &out);
  CHECK(out.valid == 0, "nothing heard yet");
  Pluck p; p.f0 = 196.0; p.cents = -12.0;
  auto x = pluck(p, 16384);
  metro_tuner_feed(t, x.data(), 16384);
  metro_tuner_analyze(t, &out);
  CHECK(out.valid == 1 && std::fabs(centsBetween(out.frequency, 196.0 * std::pow(2.0, -12.0 / 1200.0))) < 0.5,
        "G3 -12 c, got %.3f", out.frequency);
  CHECK(out.clarity > 0.9f && out.level > 0.05f, "clarity %.2f level %.3f", out.clarity, out.level);
  metro_tuner_reset(t);
  metro_tuner_analyze(t, &out);
  CHECK(out.valid == 0, "reset forgets");
  metro_tuner_feed(nullptr, x.data(), 10);  // must not crash
  metro_tuner_analyze(nullptr, &out);
  CHECK(out.valid == 0, "null tuner");
  metro_tuner_destroy(t);
}

void run_analysis_tests(int* checks, int* failures);

int main() {
  test_count_in_timing();
  test_odd_meter();
  test_subdivision();
  test_ramp();
  test_multi_section();
  test_loop();
  test_start_at_section();
  test_jump();
  test_tuner_accuracy();
  test_tuner_real_strings();
  test_tuner_bass_range();
  test_tuner_missing_fundamental();
  test_tuner_rejects_non_tones();
  test_tuner_follows_the_note();
  test_tuner_c_api();
  test_endless();
  test_block_invariance();
  test_cues();
  test_cue_audio();
  test_voice();
  test_voice_audio();
  test_voice_count_in_only();
  test_pitch_and_decay();
  test_flac();
  test_export_options();
  test_wav_export();
  test_drums_timing();
  test_drums_fill_and_count_in();
  test_drums_odd_meter_and_ramp();
  test_drums_choke_click_limiter();
  test_drums_c_api();
  run_analysis_tests(&checks, &failures);
  demo();
  std::printf("\n%d checks, %d failures\n", checks, failures);
  return failures ? 1 : 0;
}
