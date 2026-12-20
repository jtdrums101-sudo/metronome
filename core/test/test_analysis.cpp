// Tests for audio analysis, on audio generated here (clicks and a drum-like mix with a
// tempo that ramps), plus real files written and read back.
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <functional>
#include <random>
#include <string>
#include <vector>

#include "../src/analysis.hpp"
#include "../src/engine.hpp"
#include "metronome.h"

using namespace metro;

static int* gChecks;
static int* gFailures;
#define CHECK(cond, ...)                                  \
  do {                                                    \
    ++*gChecks;                                           \
    if (!(cond)) {                                        \
      ++*gFailures;                                       \
      std::printf("  FAIL line %d: %s  ", __LINE__, #cond); \
      std::printf(__VA_ARGS__);                           \
      std::printf("\n");                                  \
    }                                                     \
  } while (0)

static const int R = kAnalysisRate;

// Beat times for a tempo that goes linearly from b0 to b1 BPM over d seconds (then holds).
static std::vector<double> rampBeats(double b0, double b1, double d, double total, double first = 0.5) {
  std::vector<double> t;
  for (int k = 0;; ++k) {
    // phase(t) = (b0 t + (b1-b0) t^2 / (2d)) / 60 = k
    const double target = k * 60.0;
    double s;
    if (std::fabs(b1 - b0) < 1e-9) s = target / b0;
    else {
      const double a = (b1 - b0) / (2 * d);
      s = (-b0 + std::sqrt(b0 * b0 + 4 * a * target)) / (2 * a);
      if (s > d) s = d + (target - (b0 * d + (b1 - b0) * d / 2)) / b1;
    }
    if (first + s > total) break;
    t.push_back(first + s);
  }
  return t;
}

static void addClick(std::vector<float>& x, double t, float amp) {
  const long s0 = long(t * R);
  for (int i = 0; i < 260; ++i) {  // ~6 ms woodblock-ish burst
    const long k = s0 + i;
    if (k < 0 || k >= long(x.size())) continue;
    x[size_t(k)] += amp * float(std::sin(2 * 3.14159265 * 1800.0 * i / R) * std::exp(-i / 60.0));
  }
}

static std::vector<float> clickTrack(const std::vector<double>& beats, double total, int perBar, float noise) {
  std::vector<float> x(size_t(total * R), 0.f);
  std::mt19937 g(1);
  std::uniform_real_distribution<float> u(-1, 1);
  for (float& v : x) v = noise * u(g);
  for (size_t i = 0; i < beats.size(); ++i) addClick(x, beats[i], i % size_t(perBar) == 0 ? 0.9f : 0.5f);
  return x;
}

// A rough drum mix: kick on every beat, snare on 2 and 4, hats on the eighths, a bass hum
// and a little noise. Not music, but the beat is only in the onsets, which is what is tracked.
static std::vector<float> drumMix(const std::vector<double>& beats, double total) {
  std::vector<float> x(size_t(total * R), 0.f);
  std::mt19937 g(7);
  std::uniform_real_distribution<float> u(-1, 1);
  for (size_t b = 0; b < beats.size(); ++b) {
    const double t = beats[b];
    const long s0 = long(t * R);
    for (int i = 0; i < 6000; ++i) {  // kick
      const long k = s0 + i; if (k >= long(x.size())) break;
      x[size_t(k)] += 0.8f * float(std::sin(2 * 3.14159265 * (55.0 + 90.0 * std::exp(-i / 400.0)) * i / R) * std::exp(-i / 2000.0));
    }
    if (b % 2 == 1) for (int i = 0; i < 5000; ++i) {  // snare
      const long k = s0 + i; if (k >= long(x.size())) break;
      x[size_t(k)] += 0.5f * u(g) * float(std::exp(-i / 1200.0));
    }
    const double half = b + 1 < beats.size() ? 0.5 * (beats[b] + beats[b + 1]) : t + 0.25;
    for (double th : {t, half}) {  // hats
      const long h0 = long(th * R);
      for (int i = 0; i < 1500; ++i) {
        const long k = h0 + i; if (k >= long(x.size())) break;
        x[size_t(k)] += 0.12f * u(g) * float(std::exp(-i / 350.0));
      }
    }
  }
  for (size_t i = 0; i < x.size(); ++i) x[i] += 0.01f * u(g) + 0.03f * float(std::sin(2 * 3.14159265 * 82.0 * i / R));
  return x;
}

static double maxErrMs(const std::vector<double>& found, const std::vector<double>& truth, size_t* matched) {
  double worst = 0; *matched = 0;
  for (double t : truth) {
    double best = 1e9;
    for (double f : found) best = std::min(best, std::fabs(f - t));
    if (best < 0.05) { ++*matched; worst = std::max(worst, best); }
  }
  return worst * 1000;
}

static void test_click_exact() {
  std::printf("analysis: click track\n");
  for (auto [b0, b1] : {std::pair<double, double>{120, 120}, {118, 142}, {90, 175}}) {
    const double total = 100;
    const auto truth = rampBeats(b0, b1, total, total - 1.0);
    const auto x = clickTrack(truth, total, 4, 0.003f);
    const BeatAnalysis a = detectClickTicks(x, R);
    size_t matched;
    const double err = maxErrMs(a.time, truth, &matched);
    CHECK(a.time.size() == truth.size(), "%g->%g BPM: found %zu of %zu", b0, b1, a.time.size(), truth.size());
    CHECK(matched == truth.size(), "matched %zu of %zu", matched, truth.size());
    CHECK(err < 1.0, "%g->%g BPM: worst error %.3f ms", b0, b1, err);
    CHECK(a.confidence > 0.7f || b0 != b1 ? true : false, "confidence %.2f", double(a.confidence));
    // accents (every 4th, louder) are visible in the strengths
    bool accents = a.strength.size() > 8;
    for (size_t i = 0; i + 1 < a.strength.size() && accents; ++i)
      if ((i % 4 == 0) != (a.strength[i] > 0.75f)) accents = false;
    CHECK(accents, "accents on every fourth tick");
  }
}

static void test_click_robust() {
  std::printf("analysis: click track, awkward cases\n");
  std::vector<double> truth = rampBeats(100, 100, 10, 60);
  // louder noise floor, and one softer subdivision-like extra tick between beats is not expected
  auto x = clickTrack(truth, 60, 4, 0.02f);
  const BeatAnalysis a = detectClickTicks(x, R);
  CHECK(a.time.size() == truth.size(), "with noise: %zu of %zu", a.time.size(), truth.size());
  // silence and noise only
  std::vector<float> silent(size_t(R) * 5, 0.f);
  CHECK(detectClickTicks(silent, R).time.empty(), "silence has no ticks");
  // a click track with a count-in gap: ticks resume at the same grid
  auto truth2 = truth;
  truth2.erase(truth2.begin() + 10, truth2.begin() + 14);
  const auto y = clickTrack(truth2, 60, 4, 0.003f);
  CHECK(detectClickTicks(y, R).time.size() == truth2.size(), "gap handled");
}

static void test_mix_tracking() {
  std::printf("analysis: full mix\n");
  struct Case { double b0, b1, d; } cases[] = {{120, 120, 10}, {110, 140, 80}, {100, 128, 40}, {160, 160, 10}};
  for (auto c : cases) {
    const double total = 90;
    const auto truth = rampBeats(c.b0, c.b1, c.d, total - 2.0, 1.0);
    const auto x = drumMix(truth, total);
    const BeatAnalysis a = trackBeats(x, R);
    size_t matched;
    const double err = maxErrMs(a.time, truth, &matched);
    const double frac = double(matched) / double(truth.size());
    CHECK(frac > 0.92, "%g->%g BPM: matched %.1f%% (found %zu of %zu, worst %.0f ms)", c.b0, c.b1,
          frac * 100, a.time.size(), truth.size(), err);
    CHECK(std::fabs(double(a.time.size()) / double(truth.size()) - 1) < 0.06, "beat count %zu vs %zu", a.time.size(), truth.size());
    {
      std::vector<double> errs;
      for (double t : truth) { double best = 1e9; for (double f : a.time) best = std::min(best, std::fabs(f - t)); errs.push_back(best * 1000); }
      if (c.b0 == 120) for (size_t i = 10; i < 18 && i < a.time.size(); ++i) std::printf("      truth %.4f found %.4f\n", truth[i], a.time[i]);
      std::sort(errs.begin(), errs.end());
      std::printf("    %g->%g: median %.1f ms, 90%% %.1f ms, max %.1f ms\n", c.b0, c.b1, errs[errs.size() / 2], errs[errs.size() * 9 / 10], errs.back());
    }
    CHECK(err < 30, "worst timing error %.1f ms", err);
  }
}

// Harder: a loud steady noise bed (like distorted guitars), 16th hats, kick only on 1 and 3,
// random double-kick bursts between beats that do not fall on the beat.
static std::vector<float> busyMix(const std::vector<double>& beats, double total) {
  std::vector<float> x(size_t(total * R), 0.f);
  std::mt19937 g(11);
  std::uniform_real_distribution<float> u(-1, 1);
  std::uniform_real_distribution<double> ur(0, 1);
  auto burst = [&](double t, float amp, int len, double tau) {
    const long s0 = long(t * R);
    for (int i = 0; i < len; ++i) { const long k = s0 + i; if (k >= long(x.size())) break; x[size_t(k)] += amp * u(g) * float(std::exp(-i / tau)); }
  };
  auto thump = [&](double t, float amp) {
    const long s0 = long(t * R);
    for (int i = 0; i < 5000; ++i) { const long k = s0 + i; if (k >= long(x.size())) break; x[size_t(k)] += amp * float(std::sin(2 * 3.14159265 * 60.0 * i / R) * std::exp(-i / 1500.0)); }
  };
  for (size_t b = 0; b + 1 < beats.size(); ++b) {
    const double d = beats[b + 1] - beats[b];
    if (b % 4 == 0 || b % 4 == 2) thump(beats[b], 0.8f);
    if (b % 4 == 1 || b % 4 == 3) { burst(beats[b], 0.5f, 5000, 1200); thump(beats[b], 0.3f); }
    for (int q = 0; q < 4; ++q) burst(beats[b] + q * d / 4, 0.08f, 1200, 300);
    if (ur(g) < 0.5) thump(beats[b] + d * 0.75, 0.35f);  // stray off-beat kick
  }
  for (size_t i = 0; i < x.size(); ++i) x[i] += 0.12f * u(g) * (0.6f + 0.4f * float(std::sin(2 * 3.14159265 * 0.25 * i / R)));
  return x;
}

static void test_mix_busy() {
  std::printf("analysis: busy mix\n");
  for (auto [b0, b1] : {std::pair<double, double>{125, 125}, {105, 135}}) {
    const double total = 80;
    const auto truth = rampBeats(b0, b1, 60, total - 2.0, 1.0);
    const BeatAnalysis a = trackBeats(busyMix(truth, total), R);
    size_t matched; const double err = maxErrMs(a.time, truth, &matched);
    const double frac = double(matched) / double(truth.size());
    std::printf("    %g->%g: matched %.1f%%, found %zu of %zu, worst %.0f ms, confidence %.2f\n", b0, b1, frac * 100, a.time.size(), truth.size(), err, double(a.confidence));
    CHECK(frac > 0.85, "busy mix %g->%g matched %.1f%%", b0, b1, frac * 100);
  }
}

static void test_features() {
  std::printf("analysis: loudness features\n");
  const double total = 40;
  const auto truth = rampBeats(120, 120, 10, total - 1.0, 0.5);
  auto x = drumMix(truth, total);
  for (size_t i = size_t(20 * R); i < x.size(); ++i) x[i] *= 0.2f;  // second half quieter
  std::vector<float> loud, bright;
  beatFeatures(x, R, truth, loud, bright);
  double a = 0, b = 0; int na = 0, nb = 0;
  for (size_t i = 0; i < truth.size(); ++i) { if (truth[i] < 19) { a += loud[i]; ++na; } else if (truth[i] > 21) { b += loud[i]; ++nb; } }
  CHECK(a / na > 3.0 * (b / nb), "loud %.4f vs quiet %.4f", a / na, b / nb);
}


// ---------------------------------------------------------------- awkward click sounds
// A click that rings: the click itself, then fainter hits after it (a woodblock's tail, a
// double knock). Only the click is a tick.
static std::vector<float> ringingClicks(const std::vector<double>& beats, double total, bool accentLoud,
                                        double regular, double secondHit, double ringAt1, double ringAt2) {
  std::vector<float> x(size_t(total * R), 0.f);
  const double PI = 3.14159265358979;
  auto burst = [&](double t, double amp, double freq) {
    const long s0 = long(t * R);
    for (int i = 0; i < 900; ++i) { const long k = s0 + i; if (k >= 0 && k < long(x.size())) x[size_t(k)] += float(amp * std::sin(2 * PI * freq * i / R) * std::exp(-i / 160.0)); }
  };
  for (size_t b = 0; b < beats.size(); ++b) {
    const bool acc = accentLoud && b % 4 == 0;
    const double amp = acc ? 1.0 : regular;
    burst(beats[b], amp, acc ? 1500.0 : 1100.0);
    if (secondHit > 0) burst(beats[b] + 0.030, amp * secondHit, 900.0);   // double knock, 30 ms later
    if (ringAt1 > 0) burst(beats[b] + 0.110, amp * ringAt1, 700.0);       // tail
    if (ringAt2 > 0) burst(beats[b] + 0.170, amp * ringAt2, 600.0);
  }
  return x;
}

static void test_awkward_clicks() {
  std::printf("analysis: ringing, double-knock and quiet clicks\n");
  struct Tempo { double bpm; int beats; };
  std::vector<double> truth;
  double now = 1.0;
  for (const Tempo& t : {Tempo{120, 32}, Tempo{140, 32}, Tempo{160, 32}, Tempo{123, 32}}) {
    for (int k = 0; k < t.beats; ++k) { truth.push_back(now); now += 60.0 / t.bpm; }
  }
  const double total = now + 1;
  struct Case { const char* name; bool accent; double regular, second, r1, r2; } cases[] = {
      {"a faint ring 110 ms and 170 ms after", true, 0.7, 0, 0.15, 0.08},
      {"a double knock 30 ms later at 70%", true, 0.6, 0.7, 0.1, 0},
      {"a double knock where the second hit is louder", true, 0.6, 1.3, 0, 0},
      {"regular ticks at 8% next to a loud accent", true, 0.08, 0, 0, 0},
      {"a slow chain of fading hits", true, 0.7, 0.5, 0.35, 0.17},
  };
  for (const Case& c : cases) {
    const auto a = detectClickTicks(ringingClicks(truth, total, c.accent, c.regular, c.second, c.r1, c.r2), R);
    CHECK(a.time.size() == truth.size(), "%s: found %zu ticks, expected %zu", c.name, a.time.size(), truth.size());
    if (a.time.size() == truth.size()) {
      double worst = 0;
      for (size_t k = 0; k < truth.size(); ++k) worst = std::max(worst, std::fabs(a.time[k] - truth[k]));
      CHECK(worst < 0.0045, "%s: worst timing error %.1f ms", c.name, worst * 1000);
    }
  }
}

static void test_files() {
  std::printf("analysis: real files (decoders)\n");
  const auto truth = rampBeats(118, 142, 60, 59.0);
  const auto x = clickTrack(truth, 60, 4, 0.003f);
  // the platform's temp folder (Windows has no /tmp); the working folder as a last resort
  std::string dir = ".";
  for (const char* var : {"TMPDIR", "TEMP", "TMP"}) {
    if (const char* v = std::getenv(var)) { if (*v) { dir = v; break; } }
  }
  struct F { std::string name; int bits; bool flac; int channels; int rate; } files[] = {
      {"a16.wav", 16, false, 1, 44100}, {"a24.wav", 24, false, 2, 48000}, {"a.flac", 16, true, 1, 44100}, {"b.flac", 24, true, 2, 44100}};
  for (auto& f : files) {
    std::vector<float> out;
    // resample naively by regenerating at the file's rate
    std::vector<float> src;
    if (f.rate == 44100) src = x; else {
      src.assign(size_t(60.0 * f.rate), 0.f);
      for (double t : truth) { const long s0 = long(t * f.rate); for (int i = 0; i < 260; ++i) { long k = s0 + i; if (k < long(src.size())) src[size_t(k)] += 0.7f * float(std::sin(2 * 3.14159265 * 1800.0 * i / f.rate) * std::exp(-i / 60.0)); } }
    }
    for (float v : src) { out.push_back(v); if (f.channels == 2) out.push_back(v * 0.5f); }
    const std::string path = dir + "/" + f.name;
    const bool ok = f.flac ? writeFlac(path, out.data(), int64_t(src.size()), f.channels, f.rate, f.bits)
                           : writeWav(path, out.data(), int64_t(src.size()), f.channels, f.rate, f.bits);
    CHECK(ok, "wrote %s", f.name.c_str());
    int32_t err = -1;
    MetroAnalysis* a = metro_analyze_beats(path.c_str(), 0, &err);
    CHECK(a != nullptr, "%s: analysis failed (error %d)", f.name.c_str(), err);
    if (a) {
      CHECK(metro_analysis_count(a) == int32_t(truth.size()), "%s: %d ticks, expected %zu", f.name.c_str(), metro_analysis_count(a), truth.size());
      std::vector<double> t(size_t(metro_analysis_count(a)));
      std::vector<float> s(t.size());
      metro_analysis_copy(a, t.data(), s.data(), int32_t(t.size()));
      size_t matched;
      const double e = maxErrMs(t, truth, &matched);
      CHECK(matched == truth.size() && e < 1.5, "%s: matched %zu, worst %.2f ms", f.name.c_str(), matched, e);
      CHECK(std::fabs(metro_analysis_duration(a) - 60.0) < 0.1, "duration %.2f", metro_analysis_duration(a));
      metro_analysis_free(a);
    }
    std::remove(path.c_str());
  }
  int32_t err = 0;
  CHECK(metro_analyze_beats("/no/such/file.wav", 0, &err) == nullptr && err == 1, "missing file is error 1 (got %d)", err);
  // a text file is not audio
  const std::string junk = dir + "/junk.wav";
  if (FILE* f = std::fopen(junk.c_str(), "wb")) { std::fputs("this is not audio", f); std::fclose(f); }
  CHECK(metro_analyze_beats(junk.c_str(), 0, &err) == nullptr && err == 1, "junk is error 1 (got %d)", err);
  std::remove(junk.c_str());
  // silence decodes but has no beats
  std::vector<float> silent(size_t(R) * 3, 0.f);
  const std::string sp = dir + "/silent.wav";
  writeWav(sp, silent.data(), int64_t(silent.size()), 1, R, 16);
  CHECK(metro_analyze_beats(sp.c_str(), 0, &err) == nullptr && err == 2, "silence is error 2 (got %d)", err);
  std::remove(sp.c_str());
}


// ---------------------------------------------------------------- stress (informational)
// Beat times from any tempo function bpm(t).
template <class F> static std::vector<double> beatsFrom(F bpm, double total, double first = 1.0) {
  std::vector<double> t; double now = first;
  while (now < total) { t.push_back(now); now += 60.0 / bpm(now - first); }
  return t;
}

struct Score { double matched = 0; double extra = 0; double worstMs = 0; double medianMs = 0; size_t found = 0, truth = 0; };

static Score score(const std::vector<double>& found, const std::vector<double>& truth, double tolSec = 0.05) {
  Score sc; sc.found = found.size(); sc.truth = truth.size();
  std::vector<double> errs; size_t m = 0;
  for (double t : truth) { double best = 1e9; for (double f : found) best = std::min(best, std::fabs(f - t)); if (best < tolSec) { ++m; errs.push_back(best * 1000); } }
  std::sort(errs.begin(), errs.end());
  sc.matched = truth.empty() ? 0 : 100.0 * double(m) / double(truth.size());
  sc.worstMs = errs.empty() ? 0 : errs.back(); sc.medianMs = errs.empty() ? 0 : errs[errs.size() / 2];
  sc.extra = double(found.size()) - double(truth.size());
  return sc;
}

static void line(const char* kind, const char* name, const Score& s) {
  std::printf("  %-5s %-34s matched %5.1f%%  found %4zu / %4zu  median %5.1f ms  worst %5.1f ms\n", kind, name, s.matched, s.found, s.truth, s.medianMs, s.worstMs);
}

static void test_stress() {
  std::printf("analysis STRESS (not pass/fail: how it really does)\n");
  const double PI = 3.14159265358979;
  struct Tempo { const char* name; std::function<double(double)> bpm; double total; };
  std::vector<Tempo> tempos = {
      {"fast ramp 80->160 in 20 s", [](double t) { return t < 20 ? 80 + 4.0 * t : 160.0; }, 60},
      {"oscillating +-10% (30 s cycle)", [=](double t) { return 120 * (1 + 0.10 * std::sin(2 * PI * t / 30)); }, 90},
      {"fast oscillation +-8% (8 s cycle)", [=](double t) { return 120 * (1 + 0.08 * std::sin(2 * PI * t / 8)); }, 60},
      {"accel then ritard 100>150>100", [](double t) { return t < 30 ? 100 + 50 * t / 30 : 150 - 50 * (t - 30) / 30; }, 60},
      {"tempo jump 100 -> 130 at 30 s", [](double t) { return t < 30 ? 100.0 : 130.0; }, 60},
      {"very slow 48 BPM", [](double) { return 48.0; }, 60},
      {"very fast 250 BPM", [](double) { return 250.0; }, 40},
      {"staircase +6 BPM every 12 s", [](double t) { return 100 + 6 * std::floor(t / 12); }, 72},
  };
  for (auto& tp : tempos) {
    const auto truth = beatsFrom(tp.bpm, tp.total - 1.0);
    line("click", tp.name, score(detectClickTicks(clickTrack(truth, tp.total, 4, 0.003f), R).time, truth, 0.005));
  }
  for (auto& tp : tempos) {
    const auto truth = beatsFrom(tp.bpm, tp.total - 1.0);
    line("mix", tp.name, score(trackBeats(drumMix(truth, tp.total), R).time, truth));
  }
  // curveballs that are not about the tempo function
  {
    const auto truth = beatsFrom([](double) { return 120.0; }, 59);
    std::mt19937 g(5); std::normal_distribution<double> n(0, 0.010);
    std::vector<double> wob = truth; for (double& t : wob) t += n(g);  // a human, 10 ms sd
    line("mix", "human timing wobble (10 ms)", score(trackBeats(drumMix(wob, 60), R).time, wob));
    line("click", "human timing wobble (10 ms)", score(detectClickTicks(clickTrack(wob, 60, 4, 0.003f), R).time, wob, 0.005));
  }
  {  // a stop: 3 s of nothing, then the click carries on from a new grid
    std::vector<double> t = beatsFrom([](double) { return 110.0; }, 20);
    const double last = t.back();
    for (int k = 0; k < 40; ++k) t.push_back(last + 3.0 + 0.5 + k * 60.0 / 110.0 * 0.9);
    line("click", "3 s stop, restart off the grid", score(detectClickTicks(clickTrack(t, t.back() + 2, 4, 0.003f), R).time, t, 0.005));
    line("mix", "3 s stop, restart off the grid", score(trackBeats(drumMix(t, t.back() + 2), R).time, t));
  }
  {  // click stem with the band bleeding into it, 12 dB below the click
    const auto truth = beatsFrom([](double t) { return 110 + 0.4 * t; }, 59);
    auto x = clickTrack(truth, 60, 4, 0.003f);
    const auto band = drumMix(beatsFrom([](double t) { return 110 + 0.4 * t; }, 59, 1.02), 60);
    for (size_t i = 0; i < x.size(); ++i) x[i] += 0.25f * band[i];
    line("click", "click with band bleed (-12 dB)", score(detectClickTicks(x, R).time, truth, 0.005));
  }
  {  // half-time feel: only 2 and 4 on the snare, kick on 1, no hats: sparse
    const auto truth = beatsFrom([](double) { return 128.0; }, 59);
    std::vector<float> x(size_t(60.0 * R), 0.f); std::mt19937 g(2); std::uniform_real_distribution<float> u(-1, 1);
    for (size_t b = 0; b < truth.size(); ++b) {
      const long s0 = long(truth[b] * R);
      if (b % 4 == 0) for (int i = 0; i < 6000; ++i) { long k = s0 + i; if (k < long(x.size())) x[size_t(k)] += 0.8f * float(std::sin(2 * PI * 60.0 * i / R) * std::exp(-i / 2000.0)); }
      if (b % 4 == 2) for (int i = 0; i < 5000; ++i) { long k = s0 + i; if (k < long(x.size())) x[size_t(k)] += 0.5f * u(g) * float(std::exp(-i / 1200.0)); }
    }
    line("mix", "sparse: hits only on beats 1 and 3", score(trackBeats(x, R).time, truth));
  }
  {  // swung eighths: off-beats late, hats busy
    const auto truth = beatsFrom([](double) { return 100.0; }, 59);
    std::vector<float> x(size_t(60.0 * R), 0.f); std::mt19937 g(4); std::uniform_real_distribution<float> u(-1, 1);
    for (size_t b = 0; b + 1 < truth.size(); ++b) {
      const double d = truth[b + 1] - truth[b];
      for (double th : {truth[b], truth[b] + d * 0.66}) { const long s0 = long(th * R); for (int i = 0; i < 1800; ++i) { long k = s0 + i; if (k < long(x.size())) x[size_t(k)] += (th == truth[b] ? 0.5f : 0.3f) * u(g) * float(std::exp(-i / 500.0)); } }
    }
    line("mix", "swung eighths (triplet feel)", score(trackBeats(x, R).time, truth));
  }
}

void run_analysis_tests(int* checks, int* failures) {
  gChecks = checks;
  gFailures = failures;
  test_click_exact();
  test_click_robust();
  test_mix_tracking();
  test_mix_busy();
  test_features();
  test_awkward_clicks();
  test_files();
  test_stress();
}
