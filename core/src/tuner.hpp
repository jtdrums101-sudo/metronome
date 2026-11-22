// Pitch detection for the guitar tuner: pure DSP, no audio I/O.
#pragma once
#include <atomic>
#include <complex>
#include <cstdint>
#include <vector>

namespace metro {

struct PitchResult {
  bool valid = false;
  double frequency = 0;  // Hz
  double clarity = 0;    // 0..1, how periodic the signal is (1 = a clean tone)
  double level = 0;      // RMS of the analysed block, 0..1 full scale
};

// Finds the fundamental of a plucked string in a block of samples.
//
// Method: the normalised square difference function (McLeod pitch method), computed
// with an FFT, picks the period without octave mistakes, also when the fundamental
// is weak (small speakers and microphones lose the low strings' fundamentals).
// The period is then re-measured over several repetitions of itself (the same
// function at 2x, 3x, ... the lag), which divides the interpolation error by the
// number of periods. For a clean harmonic tone this is accurate to a few hundredths
// of a cent.
class PitchDetector {
 public:
  explicit PitchDetector(int sampleRate);

  // [x, x+n): mono samples. Needs at least ~4 periods of the lowest note you expect.
  PitchResult detect(const float* x, int n, double minHz, double maxHz);

  // Blocks quieter than this (RMS, full scale = 1) are reported as silence.
  void setGate(double rms) { gate_ = rms; }
  // A block counts as a pitched tone when its clarity is at least this.
  void setMinClarity(double c) { minClarity_ = c; }
  // 0: the period of the whole signal; 1: also fit the fundamental's exact spectral peak
  // (default; not pulled by the sharp overtones of a stiff string).
  void setRefineMode(int m) { refineMode_ = m; }

 private:
  using cd = std::complex<double>;
  void fft(std::vector<cd>& a, bool inverse);
  // Fills nsdf_ for the signal s (n samples) up to maxLag+1.
  void computeNsdf(const std::vector<double>& s, int n, int maxLag);
  // Position (in samples, fractional) of the peak of nsdf_ near lag.
  double peakNear(int lag) const;
  // Frequency (Hz) at which the Hann-windowed spectrum of s peaks within [lo, hi], and
  // the magnitude there (power).
  double spectralPeak(const std::vector<double>& s, int n, double lo, double hi, double* power);

  int sr_;
  double gate_ = 0.002;
  double minClarity_ = 0.80;
  int refineMode_ = 1;
  std::vector<cd> buf_;
  std::vector<double> hann_;
  std::vector<double> nsdf_, sq_;
};

// Collects microphone samples (from the audio thread) and analyses the latest block
// (from any other thread).
class Tuner {
 public:
  explicit Tuner(int sampleRate);
  int sampleRate() const { return sr_; }

  // Audio thread: append mono samples.
  void feed(const float* mono, int frames);
  // Analyses the newest samples; pitch of the low strings needs a longer block.
  PitchResult analyze();
  void reset();

 private:
  static constexpr int kRing = 1 << 15;
  int sr_;
  PitchDetector det_;
  std::vector<float> ring_;
  std::atomic<uint64_t> written_{0};
  std::vector<float> block_;
};

}  // namespace metro
