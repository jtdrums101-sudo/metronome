// Audio analysis: finds the beats in a song so the app can build a tempo curve and sections.
// Two ways in: a click track on its own (sharp ticks: exact), or a full mix (beat tracking:
// best effort, follows a changing tempo).
#pragma once
#include <string>
#include <vector>

namespace metro {

constexpr int kAnalysisRate = 44100;

struct BeatAnalysis {
  double duration = 0;              // seconds
  std::vector<double> time;         // beat times, seconds
  std::vector<float> strength;      // 0..1 how strong the onset at each beat was (accents)
  float confidence = 0;             // 0..1
};

enum class AnalysisMode { Click = 0, Mix = 1 };

/// Loads and decodes a WAV, FLAC or MP3 file to mono floats at [rate] (defined where miniaudio is).
bool decodeFileMono(const char* utf8Path, int rate, std::vector<float>& out, std::string& error);

// The detectors, on a mono buffer (so they can be tested without any file).
BeatAnalysis detectClickTicks(const std::vector<float>& mono, int rate);
BeatAnalysis trackBeats(const std::vector<float>& mono, int rate);

/// Loudness (RMS) and brightness (spectral centroid, 0..1 of the spectrum) for the stretch of
/// audio from each beat to the next: lets the app see where a song changes character.
void beatFeatures(const std::vector<float>& mono, int rate, const std::vector<double>& beatTime,
                  std::vector<float>& loud, std::vector<float>& bright);

}  // namespace metro
