#include "analysis.hpp"

#include <algorithm>
#include <cmath>
#include <numeric>

namespace metro {
namespace {

constexpr double kPi = 3.14159265358979323846;

// ---- FFT (radix 2, in place)
void fft(std::vector<float>& re, std::vector<float>& im) {
  const size_t n = re.size();
  for (size_t i = 1, j = 0; i < n; ++i) {
    size_t bit = n >> 1;
    for (; j & bit; bit >>= 1) j ^= bit;
    j ^= bit;
    if (i < j) { std::swap(re[i], re[j]); std::swap(im[i], im[j]); }
  }
  for (size_t len = 2; len <= n; len <<= 1) {
    const double ang = -2 * kPi / double(len);
    const float wr = float(std::cos(ang)), wi = float(std::sin(ang));
    for (size_t i = 0; i < n; i += len) {
      float cr = 1, ci = 0;
      for (size_t k = 0; k < len / 2; ++k) {
        const size_t a = i + k, b = i + k + len / 2;
        const float tr = re[b] * cr - im[b] * ci, ti = re[b] * ci + im[b] * cr;
        re[b] = re[a] - tr; im[b] = im[a] - ti;
        re[a] += tr; im[a] += ti;
        const float nr = cr * wr - ci * wi;
        ci = cr * wi + ci * wr; cr = nr;
      }
    }
  }
}

// ---- frame features: onset strength (spectral flux), rms, centroid
struct Frames {
  double fps = 100;
  int hop = 441;
  std::vector<float> flux, rms, centroid;
};

Frames computeFrames(const std::vector<float>& x, int rate) {
  Frames f;
  const int N = 2048;
  f.hop = std::max(1, rate / 100);
  f.fps = double(rate) / f.hop;
  const int frames = int(x.size() / size_t(f.hop)) + 1;
  f.flux.assign(frames, 0); f.rms.assign(frames, 0); f.centroid.assign(frames, 0);
  std::vector<float> win(N);
  for (int i = 0; i < N; ++i) win[i] = float(0.5 - 0.5 * std::cos(2 * kPi * i / N));
  // 40 log-spaced bands, 40 Hz .. 12 kHz
  const int bands = 40, bins = N / 2;
  std::vector<int> edge(bands + 1);
  for (int b = 0; b <= bands; ++b) {
    const double hz = 40.0 * std::pow(12000.0 / 40.0, double(b) / bands);
    edge[b] = std::min(bins - 1, std::max(b ? edge[b - 1] + 1 : 1, int(hz * N / rate)));
  }
  std::vector<float> re(N), im(N), prev(bands, 0), cur(bands);
  for (int t = 0; t < frames; ++t) {
    const long start = long(t) * f.hop - N / 2;
    double e = 0;
    for (int i = 0; i < N; ++i) {
      const long k = start + i;
      const float s = (k >= 0 && k < long(x.size())) ? x[size_t(k)] : 0.f;
      re[i] = s * win[i]; im[i] = 0;
      if (i >= N / 2 - f.hop / 2 && i < N / 2 + f.hop / 2) e += double(s) * s;
    }
    f.rms[t] = float(std::sqrt(e / std::max(1, f.hop)));
    fft(re, im);
    double num = 0, den = 0;
    for (int k = 1; k < bins; ++k) {
      const double m = std::sqrt(double(re[k]) * re[k] + double(im[k]) * im[k]);
      num += m * k; den += m;
    }
    f.centroid[t] = den > 1e-9 ? float(num / den / bins) : 0.f;
    double flux = 0;
    for (int b = 0; b < bands; ++b) {
      double s = 0;
      for (int k = edge[b]; k < std::max(edge[b] + 1, edge[b + 1]); ++k)
        s += std::sqrt(double(re[k]) * re[k] + double(im[k]) * im[k]);
      cur[b] = float(std::log1p(s * 30.0 / N));
      if (t > 0) flux += std::max(0.f, cur[b] - prev[b]);
    }
    f.flux[t] = float(flux);
    prev = cur;
  }
  return f;
}

// Zero-mean, unit-variance onset curve (the average over about a second removed first).
std::vector<float> normaliseOnset(const std::vector<float>& flux, double fps) {
  const int n = int(flux.size()), half = std::max(1, int(fps * 0.5));
  std::vector<double> csum(n + 1, 0);
  for (int i = 0; i < n; ++i) csum[i + 1] = csum[i] + flux[i];
  std::vector<float> o(n);
  double sq = 0;
  for (int i = 0; i < n; ++i) {
    const int a = std::max(0, i - half), b = std::min(n, i + half + 1);
    const double mean = (csum[b] - csum[a]) / (b - a);
    o[i] = float(std::max(0.0, flux[i] - mean));
    sq += double(o[i]) * o[i];
  }
  const double sd = std::sqrt(sq / std::max(1, n));
  if (sd > 1e-9) for (float& v : o) v = float(v / sd);
  return o;
}

// ---- tempo over time: autocorrelation per window, then the best path through tempos
// (so the tempo can ramp, but not jump by an octave between neighbouring windows).
struct TempoPath {
  std::vector<double> centre;  // window centres, frames
  std::vector<double> bpm;
};

TempoPath trackTempo(const std::vector<float>& o, double fps) {
  TempoPath tp;
  const int n = int(o.size());
  const int win = int(fps * 8), step = std::max(1, int(fps * 1));
  const int maxLag = int(fps * 60.0 / 50.0) * 2 + 2;  // 2x the slowest beat (50 BPM)
  std::vector<double> bpmBin;
  for (double b = 55; b <= 260; b *= 1.012) bpmBin.push_back(b);
  const int K = int(bpmBin.size());
  struct Col { std::vector<double> obs; double centre; };
  std::vector<Col> cols;
  for (int start = -win / 2; start < n - win / 2; start += step) {
    const int a = std::max(0, start), b = std::min(n, start + win);
    if (b - a < int(fps * 3)) continue;
    std::vector<double> acf(size_t(maxLag) + 1, 0);
    double e0 = 0;
    for (int i = a; i < b; ++i) e0 += double(o[i]) * o[i];
    if (e0 < 1e-6) { cols.push_back({std::vector<double>(K, 0.0), 0.5 * (a + b)}); continue; }
    for (int l = 0; l <= maxLag && l < b - a; ++l) {
      double s = 0;
      for (int i = a; i + l < b; ++i) s += double(o[i]) * o[i + l];
      acf[l] = s / e0 * (double(b - a) / double(b - a - l));  // unbiased
    }
    Col c; c.centre = 0.5 * (a + b); c.obs.assign(K, 0);
    auto lagVal = [&](double lag) {
      if (lag < 1 || lag >= maxLag) return 0.0;
      const size_t i = size_t(lag); const double fr = lag - double(i);
      return acf[i] * (1 - fr) + acf[i + 1] * fr;
    };
    double top = 1e-9;
    for (int k = 0; k < K; ++k) {
      const double lag = fps * 60.0 / bpmBin[size_t(k)];
      double s = std::max(0.0, lagVal(lag)) + 0.5 * std::max(0.0, lagVal(2 * lag));
      const double oct = std::log2(bpmBin[size_t(k)] / 125.0);
      s *= std::exp(-0.5 * oct * oct / (0.9 * 0.9));  // gentle prior around 125 BPM
      c.obs[size_t(k)] = s; top = std::max(top, s);
    }
    for (double& v : c.obs) v /= top;
    cols.push_back(std::move(c));
  }
  if (cols.empty()) return tp;
  // Viterbi: maximise sum(obs) - lambda * |bin change|
  const double lambda = 0.06;
  const size_t T = cols.size();
  std::vector<std::vector<double>> score(T, std::vector<double>(K, 0));
  std::vector<std::vector<int>> back(T, std::vector<int>(K, 0));
  score[0] = cols[0].obs;
  for (size_t t = 1; t < T; ++t) {
    for (int k = 0; k < K; ++k) {
      double best = -1e18; int arg = k;
      for (int j = std::max(0, k - 14); j <= std::min(K - 1, k + 14); ++j) {
        const double v = score[t - 1][size_t(j)] - lambda * std::abs(j - k);
        if (v > best) { best = v; arg = j; }
      }
      score[t][size_t(k)] = best + cols[t].obs[size_t(k)];
      back[t][size_t(k)] = arg;
    }
  }
  int k = int(std::max_element(score[T - 1].begin(), score[T - 1].end()) - score[T - 1].begin());
  std::vector<double> path(T);
  for (size_t t = T; t-- > 0;) { path[t] = bpmBin[size_t(k)]; k = back[t][size_t(k)]; }
  for (size_t t = 0; t < T; ++t) { tp.centre.push_back(cols[t].centre); tp.bpm.push_back(path[t]); }
  return tp;
}

double periodFrames(const TempoPath& tp, double frame, double fps) {
  const auto& c = tp.centre;
  size_t i = size_t(std::upper_bound(c.begin(), c.end(), frame) - c.begin());
  double bpm;
  if (i == 0) bpm = tp.bpm.front();
  else if (i >= c.size()) bpm = tp.bpm.back();
  else {
    const double fr = (frame - c[i - 1]) / (c[i] - c[i - 1]);
    bpm = tp.bpm[i - 1] * (1 - fr) + tp.bpm[i] * fr;
  }
  return fps * 60.0 / bpm;
}

// Ellis-style dynamic programming, but with a period that changes along the song.
std::vector<int> beatFrames(const std::vector<float>& o, const TempoPath& tp, double fps) {
  const int n = int(o.size());
  std::vector<double> C(size_t(n), 0.0);
  std::vector<int> prev(size_t(n), -1);
  const double alpha = 120.0;
  for (int t = 0; t < n; ++t) {
    const double p = periodFrames(tp, t, fps);
    const int lo = std::max(0, t - int(std::round(2.0 * p))), hi = t - int(std::round(0.5 * p));
    double best = -1e18; int arg = -1;
    for (int s = lo; s <= hi; ++s) {
      const double d = std::log(double(t - s) / p);
      const double v = C[size_t(s)] - alpha * d * d;
      if (v > best) { best = v; arg = s; }
    }
    if (arg >= 0 && (best > 0 || t > 2 * p)) { C[size_t(t)] = o[size_t(t)] + std::max(best, 0.0); prev[size_t(t)] = best > 0 ? arg : -1; }
    else C[size_t(t)] = o[size_t(t)];
  }
  // end: the best frame in the last couple of beats
  const double pe = periodFrames(tp, n - 1, fps);
  int endLo = std::max(0, n - 1 - int(2 * pe));
  int e = int(std::max_element(C.begin() + endLo, C.end()) - C.begin());
  std::vector<int> beats;
  while (e >= 0) { beats.push_back(e); e = prev[size_t(e)]; }
  std::reverse(beats.begin(), beats.end());
  return beats;
}

// ---- time-domain onset refinement: the sharpest rise of the 1 ms envelope near [t]
struct Env1ms {
  std::vector<float> rise;  // positive change of the high-passed energy envelope, per ms
};

Env1ms riseEnvelope(const std::vector<float>& x, int rate) {
  Env1ms e;
  const int blk = std::max(1, rate / 1000);
  const size_t n = x.size() / size_t(blk);
  std::vector<float> env(n, 0);
  float p = 0;
  for (size_t b = 0; b < n; ++b) {
    float m = 0;
    for (int i = 0; i < blk; ++i) {
      const float s = x[b * size_t(blk) + size_t(i)];
      m = std::max(m, std::fabs(s - p)); p = s;  // first difference = crude high-pass
    }
    env[b] = m;
  }
  e.rise.assign(n, 0);
  for (size_t b = 1; b < n; ++b) e.rise[b] = std::max(0.f, env[b] - env[b - 1]);
  return e;
}

}  // namespace

// ---------------------------------------------------------------- click track

BeatAnalysis detectClickTicks(const std::vector<float>& x, int rate) {
  BeatAnalysis r;
  r.duration = double(x.size()) / rate;
  if (x.size() < size_t(rate) / 10) return r;
  const int blk = std::max(1, rate / 1000);
  const size_t n = x.size() / size_t(blk);
  std::vector<float> env(n, 0);
  float p = 0;
  for (size_t b = 0; b < n; ++b) {
    float m = 0;
    for (int i = 0; i < blk; ++i) {
      const float s = x[b * size_t(blk) + size_t(i)];
      m = std::max(m, std::fabs(s - p)); p = s;
    }
    env[b] = m;
  }
  std::vector<float> sorted(env);
  std::sort(sorted.begin(), sorted.end());
  const float top = sorted[size_t(double(n - 1) * 0.999)], med = sorted[n / 2];
  if (top < 1e-4f) return r;
  const size_t refractory = 40;  // ms
  // A peak is the ring of the last real tick (not a tick) if it comes soon after it and is clearly
  // weaker, or comes a little later and is very faint. Compared with the last REAL tick, so a slow
  // chain of fading hits cannot walk its way through one step at a time.
  const float echoRatio = 0.6f, tailRatio = 0.12f;

  // Finds the ticks above [thr]. A faint peak soon after a tick ([echoMs]) is the click's own
  // ring (clicks often have a faint second hit), not a new tick.
  auto detect = [&](float thr, size_t echoMs, size_t tailMs, long dblMs, std::vector<double>& time, std::vector<float>& strength) {
    time.clear(); strength.clear();
    float mainAmp = 0;
    long mainAt = -100000;
    size_t i = 1;
    while (i < n) {
      if (env[i] > thr && env[i] >= env[i - 1]) {
        size_t peak = i;
        for (size_t j = i; j < std::min(n, i + 10); ++j) if (env[j] > env[peak]) peak = j;
        const float amp = env[peak];
        const long since = long(peak) - mainAt;
        // nothing ticks twice within 70 ms: a double hit (a clap, a woodblock's second knock) is one
        // tick, timed by its first hit; a louder second hit only raises its strength
        if (since < dblMs && !time.empty()) {
          if (amp > mainAmp) { strength.back() = amp; mainAmp = amp; }
          i = peak + 1;
          continue;
        }
        if ((since < long(echoMs) && amp < echoRatio * mainAmp) || (since < long(tailMs) && amp < tailRatio * mainAmp) || (since < 450 && amp < 0.05f * mainAmp)) { i = peak + 1; continue; }
        // leading edge: first block that reaches 10% of the peak (a soft pre-hit counts as the start), then the first sample in it
        size_t edge = peak;
        while (edge > 0 && env[edge - 1] > std::max(0.04f * amp, 4.f * med) && peak - edge < 25) --edge;
        // a soft pre-hit just before the knock (separated by a dip) belongs to the same tick; whether
        // it crossed the threshold must not depend on the tick's loudness
        for (size_t b = edge > 20 ? edge - 20 : 0; b < edge; ++b) {
          if (env[b] > std::max(0.05f * amp, 4.f * med)) { edge = b; break; }
        }
        size_t s0 = edge * size_t(blk);
        const size_t s1 = std::min(x.size(), (edge + 1) * size_t(blk) + size_t(blk));
        size_t sample = s0;
        float prevS = s0 > 0 ? x[s0 - 1] : 0;
        for (size_t s = s0; s < s1; ++s) { if (std::fabs(x[s] - prevS) > std::max(0.04f * amp, 4.f * med)) { sample = s; break; } prevS = x[s]; }
        time.push_back(double(sample) / rate);
        strength.push_back(amp);
        mainAmp = amp; mainAt = long(peak);
        i = peak + refractory;
      } else {
        ++i;
      }
    }
  };

  // First the clear ticks, to learn the spacing; then everything down to a low level, where
  // anything faint that falls within about half a spacing of a tick is taken as its ring.
  std::vector<double> t1; std::vector<float> s1;
  detect(std::max(0.12f * top, 3.f * med), 120, 150, 70, t1, s1);
  size_t echoMs = 120, tailMs = 150;
  long dblMs = 70;
  {
    // the spacing of the strong ticks (the click's own ring is much weaker than the click)
    std::vector<float> a(s1);
    std::sort(a.begin(), a.end());
    const float p90 = a.empty() ? 0.f : a[size_t(double(a.size() - 1) * 0.9)];
    std::vector<double> strong;
    for (size_t k = 0; k < t1.size(); ++k) if (s1[k] >= 0.5f * p90) strong.push_back(t1[k]);
    if (strong.size() >= 4) {
      std::vector<double> d;
      for (size_t k = 1; k < strong.size(); ++k) d.push_back(strong[k] - strong[k - 1]);
      std::nth_element(d.begin(), d.begin() + long(d.size() / 2), d.end());
      const double spacing = d[d.size() / 2] * 1000.0;
      echoMs = size_t(std::max(120.0, std::min(250.0, 0.45 * spacing)));
      tailMs = size_t(std::max(150.0, std::min(260.0, 0.7 * spacing)));
      // a click pitched down rings and knocks more slowly: the second knock can come ~90 ms later
      dblMs = long(std::max(70.0, std::min(110.0, 0.2 * spacing)));
    }
  }
  detect(std::max(0.04f * top, 3.f * med), echoMs, tailMs, dblMs, r.time, r.strength);
  // A click that rings (or knocks twice) leaves a short gap inside each click and a long gap
  // between clicks. When the gaps split cleanly into those two groups, the short-gap ticks are
  // the click's own ring: fold each into the click before it (its time stays the first hit).
  for (int pass = 0; pass < 2 && r.time.size() >= 8; ++pass) {
    std::vector<double> g;
    for (size_t k = 1; k < r.time.size(); ++k) g.push_back(r.time[k] - r.time[k - 1]);
    std::vector<double> sg(g);
    std::sort(sg.begin(), sg.end());
    size_t cut = 0;
    double best = 0;
    for (size_t k = 0; k + 1 < sg.size(); ++k) {
      const double ratio = sg[k + 1] / std::max(1e-6, sg[k]);
      if (ratio > best) { best = ratio; cut = k + 1; }
    }
    const size_t lower = cut, upper = sg.size() - cut;
    // the short gaps are a ring only if they are clearly separate (2.2x), short (< 330 ms) and
    // there are about as many clicks as there are rings (a long stop is not a pattern)
    if (best < 2.2 || sg[cut - 1] > 0.33 || upper * 10 < lower * 3 || lower * 5 < upper) break;
    const double limit = std::sqrt(sg[cut - 1] * sg[cut]);
    std::vector<double> nt; std::vector<float> ns;
    for (size_t k = 0; k < r.time.size(); ++k) {
      if (!nt.empty() && r.time[k] - r.time[k - 1] < limit) { ns.back() = std::max(ns.back(), r.strength[k]); continue; }
      nt.push_back(r.time[k]); ns.push_back(r.strength[k]);
    }
    r.time.swap(nt); r.strength.swap(ns);
  }
  // A weak tick that sits between two ticks of the grid (taking it away leaves exactly one normal
  // gap) is a ring too, even when only some of the clicks ring (usually the loud accents). One
  // exactly halfway is not: that is a quiet beat between loud ones.
  if (r.time.size() >= 8) {
    // the grid spacing comes from the clear ticks only (the rings would halve the median gap)
    std::vector<float> st(r.strength);
    std::sort(st.begin(), st.end());
    const float p90 = st[size_t(double(st.size() - 1) * 0.9)];
    std::vector<double> strongT, g;
    for (size_t k = 0; k < r.time.size(); ++k) if (r.strength[k] >= 0.5f * p90) strongT.push_back(r.time[k]);
    for (size_t k = 1; k < strongT.size(); ++k) g.push_back(strongT[k] - strongT[k - 1]);
    if (g.size() < 4) g.assign(4, 1e9);
    std::nth_element(g.begin(), g.begin() + long(g.size() / 2), g.end());
    const double m = g[g.size() / 2];
    std::vector<double> nt; std::vector<float> ns;
    for (size_t k = 0; k < r.time.size(); ++k) {
      if (k > 0 && k + 1 < r.time.size() && !nt.empty() && nt.back() == r.time[k - 1]) {
        const double before = r.time[k] - r.time[k - 1], across = r.time[k + 1] - r.time[k - 1];
        if (before < 0.6 * m && std::fabs(across / m - 1) < 0.1 && std::fabs(before / across - 0.5) > 0.12 && r.strength[k] < 0.4f * r.strength[k - 1]) {
          ns.back() = std::max(ns.back(), r.strength[k]);
          continue;
        }
      }
      nt.push_back(r.time[k]); ns.push_back(r.strength[k]);
    }
    r.time.swap(nt); r.strength.swap(ns);
  }
  float maxAmp = 0;
  for (float v : r.strength) maxAmp = std::max(maxAmp, v);
  for (float& s : r.strength) s = maxAmp > 0 ? s / maxAmp : 0;
  // confidence: how evenly the ticks are spaced
  if (r.time.size() >= 4) {
    std::vector<double> d;
    for (size_t k = 1; k < r.time.size(); ++k) d.push_back(r.time[k] - r.time[k - 1]);
    int ok = 0;
    for (size_t k = 1; k < d.size(); ++k) if (std::fabs(d[k] / d[k - 1] - 1) < 0.12) ++ok;
    r.confidence = float(ok) / float(d.size() - 1);
  }
  return r;
}

// ------------------------------------------------------------------- full mix

BeatAnalysis trackBeats(const std::vector<float>& x, int rate) {
  BeatAnalysis r;
  r.duration = double(x.size()) / rate;
  if (x.size() < size_t(rate) * 6) return r;
  const Frames f = computeFrames(x, rate);
  const std::vector<float> o = normaliseOnset(f.flux, f.fps);
  const TempoPath tp = trackTempo(o, f.fps);
  if (tp.bpm.empty()) return r;
  const std::vector<int> bf = beatFrames(o, tp, f.fps);
  const Env1ms env = riseEnvelope(x, rate);
  const double oMean = std::accumulate(o.begin(), o.end(), 0.0) / double(o.size());
  double onBeat = 0;
  for (int t : bf) {
    // parabolic peak of the onset curve, then snap to the sharpest rise within +-35 ms
    double tt = t;
    if (t > 0 && t + 1 < int(o.size())) {
      const double a = o[size_t(t) - 1], b = o[size_t(t)], c = o[size_t(t) + 1];
      const double den = a - 2 * b + c;
      if (std::fabs(den) > 1e-9) tt += std::max(-0.5, std::min(0.5, 0.5 * (a - c) / den));
    }
    double sec = tt / f.fps - 0.5 * f.hop / double(rate) * 0;  // frame t is centred on t*hop
    const int blk = std::max(1, rate / 1000);          // samples per envelope step
    const double step = double(blk) / rate;           // seconds per step
    const long centre = long(std::round(sec / step));
    const long span = long(std::round(0.035 / step));
    long bestI = centre; float bestV = 0;
    for (long k = centre - span; k <= centre + span; ++k) {
      if (k < 1 || k >= long(env.rise.size())) continue;
      if (env.rise[size_t(k)] > bestV) { bestV = env.rise[size_t(k)]; bestI = k; }
    }
    if (bestV > 0) sec = double(bestI) * step;
    r.time.push_back(sec);
    r.strength.push_back(o[size_t(t)]);
    onBeat += o[size_t(t)];
  }
  // drop duplicates created by snapping two beats onto the same transient
  std::vector<double> t2; std::vector<float> s2;
  for (size_t k = 0; k < r.time.size(); ++k) {
    if (!t2.empty() && r.time[k] - t2.back() < 0.12) { if (r.strength[k] > s2.back()) { t2.back() = r.time[k]; s2.back() = r.strength[k]; } continue; }
    t2.push_back(r.time[k]); s2.push_back(r.strength[k]);
  }
  r.time = t2; r.strength = s2;
  float mx = 0;
  for (float s : r.strength) mx = std::max(mx, s);
  if (mx > 0) for (float& s : r.strength) s /= mx;
  const double ratio = (onBeat / double(std::max<size_t>(1, bf.size()))) / std::max(1e-6, oMean + 1.0);
  r.confidence = float(std::max(0.0, std::min(1.0, (ratio - 0.8) / 1.5)));
  return r;
}

// ------------------------------------------------------------------- features

void beatFeatures(const std::vector<float>& x, int rate, const std::vector<double>& beat,
                  std::vector<float>& loud, std::vector<float>& bright) {
  loud.assign(beat.size(), 0); bright.assign(beat.size(), 0);
  if (beat.empty() || x.size() < size_t(rate)) return;
  const Frames f = computeFrames(x, rate);
  for (size_t i = 0; i < beat.size(); ++i) {
    const double t0 = beat[i];
    const double t1 = i + 1 < beat.size() ? beat[i + 1] : beat[i] + (i ? beat[i] - beat[i - 1] : 0.5);
    const int a = std::max(0, int(t0 * f.fps)), b = std::min(int(f.rms.size()), std::max(a + 1, int(t1 * f.fps)));
    double sr = 0, sc = 0, sw = 0;
    for (int k = a; k < b; ++k) { sr += double(f.rms[size_t(k)]) * f.rms[size_t(k)]; sc += double(f.centroid[size_t(k)]) * f.rms[size_t(k)]; sw += f.rms[size_t(k)]; }
    loud[i] = float(std::sqrt(sr / std::max(1, b - a)));
    bright[i] = sw > 1e-9 ? float(sc / sw) : 0.f;  // centroid weighted by loudness
  }
}

}  // namespace metro
