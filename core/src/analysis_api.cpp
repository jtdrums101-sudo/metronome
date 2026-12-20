#include <cstring>

#include "analysis.hpp"
#include "metronome.h"

struct MetroAnalysis {
  metro::BeatAnalysis r;
};

extern "C" {

MetroAnalysis* metro_analyze_beats(const char* path, int32_t mode, int32_t* error) {
  if (error) *error = 0;
  std::vector<float> x;
  std::string err;
  if (!path || !metro::decodeFileMono(path, metro::kAnalysisRate, x, err)) {
    if (error) *error = 1;
    return nullptr;
  }
  auto* a = new MetroAnalysis();
  a->r = mode == 0 ? metro::detectClickTicks(x, metro::kAnalysisRate)
                   : metro::trackBeats(x, metro::kAnalysisRate);
  if (a->r.time.size() < 4) {
    delete a;
    if (error) *error = 2;
    return nullptr;
  }
  return a;
}

int32_t metro_analysis_count(const MetroAnalysis* a) { return a ? int32_t(a->r.time.size()) : 0; }
double metro_analysis_duration(const MetroAnalysis* a) { return a ? a->r.duration : 0; }
float metro_analysis_confidence(const MetroAnalysis* a) { return a ? a->r.confidence : 0; }

int32_t metro_analysis_copy(const MetroAnalysis* a, double* times, float* strengths, int32_t cap) {
  if (!a) return 0;
  const int32_t n = int32_t(a->r.time.size()) < cap ? int32_t(a->r.time.size()) : cap;
  for (int32_t i = 0; i < n; ++i) {
    if (times) times[i] = a->r.time[size_t(i)];
    if (strengths) strengths[i] = a->r.strength[size_t(i)];
  }
  return n;
}

void metro_analysis_free(MetroAnalysis* a) { delete a; }

int32_t metro_analyze_features(const char* path, const double* beatTimes, int32_t n, float* loud,
                               float* bright) {
  std::vector<float> x;
  std::string err;
  if (!path || !metro::decodeFileMono(path, metro::kAnalysisRate, x, err)) return 1;
  std::vector<double> t(beatTimes, beatTimes + n);
  std::vector<float> l, b;
  metro::beatFeatures(x, metro::kAnalysisRate, t, l, b);
  for (int32_t i = 0; i < n; ++i) { loud[i] = l[size_t(i)]; bright[i] = b[size_t(i)]; }
  return 0;
}

}  // extern "C"
