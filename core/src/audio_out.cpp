// Live audio output via miniaudio (WASAPI on Windows, AAudio/OpenSL on Android,
// CoreAudio on macOS). The device callback just pulls from metro_render().
#define MA_NO_DECODING
#define MA_NO_ENCODING
#define MA_NO_GENERATION
#define MA_NO_ENGINE
#define MA_NO_NODE_GRAPH
#define MA_NO_RESOURCE_MANAGER
#define MINIAUDIO_IMPLEMENTATION
#include "../third_party/miniaudio/miniaudio.h"

#include "metronome.h"

struct MetroAudio {
  ma_device device;
  MetroEngine* engine;
};

static void onData(ma_device* d, void* out, const void*, ma_uint32 frames) {
  MetroAudio* a = static_cast<MetroAudio*>(d->pUserData);
  metro_render(a->engine, static_cast<float*>(out), int32_t(frames));
}

extern "C" {

MetroAudio* metro_audio_open(MetroEngine* e, int32_t sampleRate) {
  if (!e) return nullptr;
  MetroAudio* a = new MetroAudio();
  a->engine = e;
  ma_device_config cfg = ma_device_config_init(ma_device_type_playback);
  cfg.playback.format = ma_format_f32;
  cfg.playback.channels = 2;
  cfg.sampleRate = ma_uint32(sampleRate);
  cfg.dataCallback = onData;
  cfg.pUserData = a;
  cfg.performanceProfile = ma_performance_profile_low_latency;
  if (ma_device_init(nullptr, &cfg, &a->device) != MA_SUCCESS) {
    delete a;
    return nullptr;
  }
  if (ma_device_start(&a->device) != MA_SUCCESS) {
    ma_device_uninit(&a->device);
    delete a;
    return nullptr;
  }
  return a;
}

void metro_audio_close(MetroAudio* a) {
  if (!a) return;
  ma_device_uninit(&a->device);  // stops the callback before returning
  delete a;
}

int32_t metro_audio_latency_ms(MetroAudio* a) {
  if (!a) return 0;
  ma_uint32 periods = a->device.playback.internalPeriods;
  ma_uint32 frames = a->device.playback.internalPeriodSizeInFrames * periods;
  return int32_t(1000.0 * frames / double(a->device.playback.internalSampleRate));
}

}  // extern "C"
