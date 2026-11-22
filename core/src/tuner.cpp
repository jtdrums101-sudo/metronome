#include "tuner.hpp"

#include <algorithm>
#include <cmath>
#include <cstring>

#include "metronome.h"

namespace metro {

static const double kPi = 3.14159265358979323846;

PitchDetector::PitchDetector(int sampleRate) : sr_(sampleRate) {}

void PitchDetector::fft(std::vector<cd>& a, bool inverse) {
  const size_t n = a.size();
  for (size_t i = 1, j = 0; i < n; ++i) {
    size_t bit = n >> 1;
    for (; j & bit; bit >>= 1) j ^= bit;
    j ^= bit;
    if (i < j) std::swap(a[i], a[j]);
  }
  for (size_t len = 2; len <= n; len <<= 1) {
    const double ang = 2 * kPi / double(len) * (inverse ? 1 : -1);
    const cd wl(std::cos(ang), std::sin(ang));
    for (size_t i = 0; i < n; i += len) {
      cd w(1);
      for (size_t k = 0; k < len / 2; ++k) {
        const cd u = a[i + k], v = a[i + k + len / 2] * w;
        a[i + k] = u + v;
        a[i + k + len / 2] = u - v;
        // recompute from the angle now and then so the twiddle does not drift
        w = ((k & 31) == 31) ? cd(std::cos(ang * double(k + 1)), std::sin(ang * double(k + 1))) : w * wl;
      }
    }
  }
  if (inverse)
    for (auto& v : a) v /= double(n);
}

// Peak of a parabola through three samples: offset of the maximum from the middle sample.
static double parabolicOffset(double a, double b, double c) {
  const double den = a - 2 * b + c;
  if (std::fabs(den) < 1e-18) return 0;
  return 0.5 * (a - c) / den;
}

double PitchDetector::peakNear(int lag) const {
  const int l = std::max(1, std::min(lag, int(nsdf_.size()) - 2));
  return l + parabolicOffset(nsdf_[size_t(l) - 1], nsdf_[size_t(l)], nsdf_[size_t(l) + 1]);
}

double PitchDetector::spectralPeak(const std::vector<double>& s, int n, double lo, double hi,
                                   double* power) {
  if (int(hann_.size()) != n) {
    hann_.resize(size_t(n));
    for (int i = 0; i < n; ++i) hann_[size_t(i)] = 0.5 * (1 - std::cos(2 * kPi * i / (n - 1)));
  }
  auto pw = [&](double f) {
    const double w = 2 * kPi * f / sr_;
    const double cr = std::cos(w), ci = std::sin(w);
    double zr = 1, zi = 0, re = 0, im = 0;
    for (int i = 0; i < n; ++i) {
      const double v = s[size_t(i)] * hann_[size_t(i)];
      re += v * zr;
      im += v * zi;
      const double nr = zr * cr - zi * ci;
      zi = zr * ci + zi * cr;
      zr = nr;
      if ((i & 255) == 255) {  // renormalise so the rotation does not drift
        const double a = 2 * kPi * f / sr_ * double(i + 1);
        zr = std::cos(a);
        zi = std::sin(a);
      }
    }
    return re * re + im * im;
  };
  // golden-section search for the maximum (the peak is a single smooth hump here)
  const double g = 0.6180339887498949;
  double a = lo, b = hi;
  double c = b - g * (b - a), d = a + g * (b - a);
  double fc = pw(c), fd = pw(d);
  for (int it = 0; it < 28; ++it) {
    if (fc > fd) {
      b = d; d = c; fd = fc;
      c = b - g * (b - a); fc = pw(c);
    } else {
      a = c; c = d; fc = fd;
      d = a + g * (b - a); fd = pw(d);
    }
  }
  const double f = 0.5 * (a + b);
  if (power) *power = pw(f);
  return f;
}

void PitchDetector::computeNsdf(const std::vector<double>& s, int n, int maxLag) {
  size_t m = 1;
  while (m < size_t(2 * n)) m <<= 1;
  buf_.assign(m, cd(0));
  for (int i = 0; i < n; ++i) buf_[size_t(i)] = cd(s[size_t(i)]);
  fft(buf_, false);
  for (auto& v : buf_) v = cd(std::norm(v));
  fft(buf_, true);
  // normalised square difference function: 2 r(t) / (energy of both overlapping parts)
  sq_.assign(size_t(n) + 1, 0.0);
  for (int i = 0; i < n; ++i) sq_[size_t(i) + 1] = sq_[size_t(i)] + s[size_t(i)] * s[size_t(i)];
  nsdf_.assign(size_t(maxLag) + 2, 0.0);
  for (int t = 0; t <= maxLag + 1 && t < n; ++t) {
    const double den = sq_[size_t(n - t)] + (sq_[size_t(n)] - sq_[size_t(t)]);
    nsdf_[size_t(t)] = den > 1e-18 ? 2 * buf_[size_t(t)].real() / den : 0;
  }
}

PitchResult PitchDetector::detect(const float* x, int n, double minHz, double maxHz) {
  PitchResult out;
  if (n < 256) return out;

  // remove DC, measure the level
  double mean = 0;
  for (int i = 0; i < n; ++i) mean += x[i];
  mean /= n;
  double energy = 0;
  std::vector<double> s(static_cast<size_t>(n));
  for (int i = 0; i < n; ++i) {
    s[size_t(i)] = double(x[i]) - mean;
    energy += s[size_t(i)] * s[size_t(i)];
  }
  out.level = std::sqrt(energy / n);
  if (out.level < gate_) return out;

  // stage 1: which period? (whole signal, octave-safe)
  const int maxLag = std::min(int(n * 0.6), int(std::ceil(sr_ / minHz)) + 2);
  const int minLag = std::max(2, int(std::floor(sr_ / maxHz)));
  computeNsdf(s, n, maxLag);

  // key maxima: the highest point between each upward and the next downward zero crossing
  struct Peak { int lag; double v; };
  std::vector<Peak> peaks;
  int t = 1;
  while (t < maxLag && nsdf_[size_t(t)] > 0) ++t;  // the lobe around lag 0
  while (t < maxLag) {
    while (t < maxLag && nsdf_[size_t(t)] <= 0) ++t;
    int best = -1;
    double bv = 0;
    while (t < maxLag && nsdf_[size_t(t)] > 0) {
      if (nsdf_[size_t(t)] > bv) { bv = nsdf_[size_t(t)]; best = t; }
      ++t;
    }
    if (best >= minLag) peaks.push_back({best, bv});
  }
  if (peaks.empty()) return out;
  double top = 0;
  for (const auto& p : peaks) top = std::max(top, p.v);
  const Peak* pick = nullptr;
  for (const auto& p : peaks) {
    if (p.v >= 0.93 * top) { pick = &p; break; }  // the first strong peak is the period
  }
  if (!pick) return out;
  out.clarity = pick->v;
  if (pick->v < minClarity_) return out;
  const double coarse = peakNear(pick->lag);  // samples

  // Measures the period over k repetitions of itself on whatever is in nsdf_: an error in
  // the position of a peak then counts 1/k as much. Stops when the peaks fade.
  auto overPeriods = [&](double period, double refValue) {
    double best = period;
    for (int k = 1;; ++k) {
      const double target = k * period;
      const int w = k == 1 ? 3 : int(std::ceil(0.6 + 0.012 * target));
      const int c = int(std::lround(target));
      if (c + w + 1 >= int(nsdf_.size())) break;
      int arg = c - w;
      for (int l = c - w; l <= c + w; ++l)
        if (nsdf_[size_t(l)] > nsdf_[size_t(arg)]) arg = l;
      if (arg <= c - w || arg >= c + w) break;  // no clear peak inside the window
      if (nsdf_[size_t(arg)] < 0.6 * refValue) break;
      best = peakNear(arg) / k;
      period = best;
    }
    return best;
  };

  double period = overPeriods(coarse, pick->v);
  double freq = double(sr_) / period;
  if (refineMode_ == 1) {
    // stage 2: the exact peak of the fundamental in the Hann-windowed spectrum. A Hann
    // window has no sidelobes worth speaking of, so the overtones do not pull it, and a
    // fading note only widens the peak symmetrically. (The period of the whole signal is
    // pulled sharp by the stretched overtones of a stiff string.)
    const double span = 0.012;  // search +-1.2 % (about 20 cents) around the coarse value
    double pw[5] = {0, 0, 0, 0, 0}, fr[5] = {0, 0, 0, 0, 0}, pmax = 0;
    for (int k = 1; k <= 4; ++k) {
      if (k * freq * (1 + span) > sr_ * 0.45) break;
      fr[k] = spectralPeak(s, n, k * freq * (1 - span), k * freq * (1 + span), &pw[k]);
      pmax = std::max(pmax, pw[k]);
    }
    // use the lowest partial that is clearly there: the fundamental if it is, otherwise
    // the second or third (small speakers and microphones lose the low strings'
    // fundamentals); the sharp higher overtones of a stiff string are not used
    for (int k = 1; k <= 4; ++k) {
      if (fr[k] == 0 || pw[k] < 0.25 * pmax) continue;
      const double refined = fr[k] / k;
      if (std::fabs(refined - freq) < freq * span * 0.98) freq = refined;  // at the edge: not trustworthy
      break;
    }
  }
  out.frequency = freq;
  out.valid = out.frequency >= minHz * 0.9 && out.frequency <= maxHz * 1.1;
  return out;
}

Tuner::Tuner(int sampleRate)
    : sr_(sampleRate), det_(sampleRate), ring_(size_t(kRing), 0.0f) {}

void Tuner::feed(const float* mono, int frames) {
  uint64_t w = written_.load(std::memory_order_relaxed);
  for (int i = 0; i < frames; ++i) ring_[size_t((w + uint64_t(i)) & (kRing - 1))] = mono[i];
  written_.store(w + uint64_t(frames), std::memory_order_release);
}

void Tuner::reset() { written_.store(0, std::memory_order_release); }

PitchResult Tuner::analyze() {
  const uint64_t w = written_.load(std::memory_order_acquire);
  auto grab = [&](int n) -> bool {
    if (w < uint64_t(n)) return false;
    block_.resize(size_t(n));
    for (int i = 0; i < n; ++i) block_[size_t(i)] = ring_[size_t((w - uint64_t(n) + uint64_t(i)) & (kRing - 1))];
    return true;
  };
  // a short block reacts quickly; slow (low) notes need a longer one to see enough periods
  const int shortN = int(std::lround(sr_ * 0.0853)), longN = shortN * 2, hugeN = shortN * 4;
  PitchResult r;
  if (grab(shortN)) r = det_.detect(block_.data(), shortN, 60.0, 1100.0);
  if ((!r.valid || r.frequency < 85.0) && grab(longN)) {
    PitchResult l = det_.detect(block_.data(), longN, 40.0, 1100.0);
    if (l.valid || !r.valid) r = l;
  }
  // Below about 65 Hz only a few periods fit in the medium block, and a noisy low note
  // can then give a plausible but wrong answer: check it against the longest block, and
  // take that one when it is at least as clear.
  if ((!r.valid || r.frequency < 65.0 || r.clarity < 0.9) && r.frequency < 85.0 && grab(hugeN)) {
    PitchResult l = det_.detect(block_.data(), hugeN, 25.0, 1100.0);
    if (l.valid && (!r.valid || l.clarity >= r.clarity - 0.02)) r = l;
  }
  return r;
}

}  // namespace metro

extern "C" {

struct MetroTuner {
  explicit MetroTuner(int sr) : t(sr) {}
  metro::Tuner t;
};

MetroTuner* metro_tuner_create(int32_t sampleRate) {
  if (sampleRate < 8000 || sampleRate > 192000) return nullptr;
  return new MetroTuner(sampleRate);
}
void metro_tuner_destroy(MetroTuner* t) { delete t; }
void metro_tuner_feed(MetroTuner* t, const float* mono, int32_t frames) {
  if (t && mono && frames > 0) t->t.feed(mono, frames);
}
void metro_tuner_reset(MetroTuner* t) {
  if (t) t->t.reset();
}
int32_t metro_tuner_sample_rate(MetroTuner* t) { return t ? t->t.sampleRate() : 0; }
void metro_tuner_analyze(MetroTuner* t, MetroPitch* out) {
  if (!out) return;
  *out = MetroPitch{};
  if (!t) return;
  const metro::PitchResult r = t->t.analyze();
  out->valid = r.valid ? 1 : 0;
  out->frequency = r.frequency;
  out->clarity = float(r.clarity);
  out->level = float(r.level);
}

}  // extern "C"
