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

// ---- microphone / line input for the tuner

struct MetroCapture {
  ma_device device;
  MetroTuner* tuner;
};

static void onCapture(ma_device* d, void*, const void* in, ma_uint32 frames) {
  MetroCapture* c = static_cast<MetroCapture*>(d->pUserData);
  metro_tuner_feed(c->tuner, static_cast<const float*>(in), int32_t(frames));
}

extern "C" {

MetroCapture* metro_capture_open(MetroTuner* t) {
  if (!t) return nullptr;
  MetroCapture* c = new MetroCapture();
  c->tuner = t;
  ma_device_config cfg = ma_device_config_init(ma_device_type_capture);
  cfg.capture.format = ma_format_f32;
  cfg.capture.channels = 1;  // mono: miniaudio mixes down a stereo interface for us
  cfg.sampleRate = ma_uint32(metro_tuner_sample_rate(t));
  cfg.dataCallback = onCapture;
  cfg.pUserData = c;
  cfg.performanceProfile = ma_performance_profile_low_latency;
  // Android: no automatic gain, noise suppression or echo cancelling - they would bend the pitch
  cfg.aaudio.inputPreset = ma_aaudio_input_preset_unprocessed;
  if (ma_device_init(nullptr, &cfg, &c->device) != MA_SUCCESS) {
    delete c;
    return nullptr;
  }
  if (ma_device_start(&c->device) != MA_SUCCESS) {
    ma_device_uninit(&c->device);
    delete c;
    return nullptr;
  }
  return c;
}

void metro_capture_close(MetroCapture* c) {
  if (!c) return;
  ma_device_uninit(&c->device);  // stops the callback before returning
  delete c;
}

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
