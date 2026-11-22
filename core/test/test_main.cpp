#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

#include "../src/engine.hpp"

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

int main() {
  test_count_in_timing();
  test_odd_meter();
  test_subdivision();
  test_ramp();
  test_multi_section();
  test_loop();
  test_endless();
  test_block_invariance();
  test_cues();
  test_cue_audio();
  test_voice();
  test_voice_audio();
  test_pitch_and_decay();
  test_wav_export();
  demo();
  std::printf("\n%d checks, %d failures\n", checks, failures);
  return failures ? 1 : 0;
}
