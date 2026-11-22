// Smoke test for live output: 1-bar count-in then 2 bars at 100 bpm.
#include <chrono>
#include <cstdio>
#include <thread>

#include "metronome.h"

int main() {
  MetroEngine* e = metro_create(48000);
  MetroSection s{};
  s.bars = 2; s.bpmStart = s.bpmEnd = 100; s.num = 4; s.den = 4; s.subdiv = 1; s.countInBars = 1;
  metro_set_song(e, &s, 1, 0);
  MetroAudio* a = metro_audio_open(e, 48000);
  if (!a) { std::printf("no audio device\n"); return 2; }
  std::printf("device open, latency ~%d ms\n", metro_audio_latency_ms(a));
  metro_start(e);
  int polls = 0;
  while (metro_is_running(e) && polls++ < 200) {
    MetroPosition p; metro_get_position(e, &p);
    std::printf("\rsection %d bar %d beat %d %s bpm %.0f   ", p.section, p.bar, p.beat,
                p.countIn ? "count-in" : "        ", p.bpm);
    std::fflush(stdout);
    std::this_thread::sleep_for(std::chrono::milliseconds(50));
  }
  std::printf("\nfinished after ~%.1f s\n", polls * 0.05);
  metro_audio_close(a);
  metro_destroy(e);
  return 0;
}
