// Procedurally generated PLACEHOLDER sounds so the engine runs with no assets.
// These get replaced/augmented by real CC0 samples in the sound-library step.
#include <algorithm>
#include <cmath>
#include <cstdint>

#include "engine.hpp"

namespace metro {
namespace {

struct Rng {
  uint32_t s = 2463534242u;
  float next() {  // deterministic noise in [-1, 1]
    s ^= s << 13; s ^= s >> 17; s ^= s << 5;
    return (float(s) / 4294967295.0f) * 2.0f - 1.0f;
  }
};

struct Mode { double ratio, amp, decaySec; };

SamplePtr modal(const char* name, int rate, double f0, const std::vector<Mode>& modes,
                double lengthSec, double noiseAmp, double noiseSec) {
  auto s = std::make_shared<Sample>();
  s->rate = rate;
  s->name = name;
  const int n = int(lengthSec * rate);
  s->data.assign(n, 0.0f);
  Rng rng;
  const double TWO_PI = 6.283185307179586;
  for (int i = 0; i < n; ++i) {
    double t = double(i) / rate, v = 0;
    for (const Mode& m : modes)
      v += m.amp * std::exp(-t * 6.9078 / m.decaySec) * std::sin(TWO_PI * f0 * m.ratio * t);
    v += noiseAmp * rng.next() * std::exp(-t * 6.9078 / noiseSec);
    s->data[i] = float(v);
  }
  // normalise to -3 dBFS peak
  float peak = 0;
  for (float x : s->data) peak = std::max(peak, std::fabs(x));
  if (peak > 0) for (float& x : s->data) x *= 0.708f / peak;
  return s;
}

}  // namespace

std::vector<SamplePtr> makeBuiltinSounds(int rate) {
  std::vector<SamplePtr> v;
  v.push_back(modal("Woodblock (placeholder)", rate, 1200,
                    {{1.0, 1.0, 0.060}, {2.32, 0.5, 0.030}, {3.9, 0.25, 0.015}},
                    0.15, 0.6, 0.004));
  v.push_back(modal("Click (placeholder)", rate, 2500, {{1.0, 1.0, 0.008}}, 0.05, 0.4, 0.002));
  v.push_back(modal("Beep (placeholder)", rate, 1000, {{1.0, 1.0, 0.060}}, 0.12, 0.0, 0.001));
  v.push_back(modal("Cowbell (placeholder)", rate, 540,
                    {{1.0, 1.0, 0.25}, {1.565, 0.8, 0.20}}, 0.5, 0.2, 0.003));
  v.push_back(modal("Hi-hat (placeholder)", rate, 7000,
                    {{1.0, 0.2, 0.05}}, 0.15, 1.0, 0.05));
  return v;
}

}  // namespace metro
