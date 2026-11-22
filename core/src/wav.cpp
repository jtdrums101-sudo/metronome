#include <algorithm>
#include <cmath>
#include <cstdio>
#include <cstring>
#include <vector>

#include "engine.hpp"

namespace metro {
namespace {
void w16(std::vector<uint8_t>& b, uint16_t v) { b.push_back(v & 255); b.push_back(v >> 8); }
void w32(std::vector<uint8_t>& b, uint32_t v) { for (int i = 0; i < 4; ++i) b.push_back((v >> (8 * i)) & 255); }
void tag(std::vector<uint8_t>& b, const char* t) { for (int i = 0; i < 4; ++i) b.push_back(uint8_t(t[i])); }
}  // namespace

bool writeWav(const std::string& path, const float* in, int64_t frames, int channels,
              int rate, int bits) {
  if (bits != 16 && bits != 24 && bits != 32) return false;
  const int bytes = bits / 8;
  const uint64_t dataBytes = uint64_t(frames) * channels * bytes;
  if (dataBytes > 0xFFFFFF00ull) return false;  // plain RIFF limit (~4 GB)

  std::vector<uint8_t> h;
  tag(h, "RIFF"); w32(h, uint32_t(36 + dataBytes)); tag(h, "WAVE");
  tag(h, "fmt "); w32(h, 16);
  w16(h, bits == 32 ? 3 : 1);  // 3 = IEEE float
  w16(h, uint16_t(channels)); w32(h, uint32_t(rate));
  w32(h, uint32_t(rate * channels * bytes)); w16(h, uint16_t(channels * bytes)); w16(h, uint16_t(bits));
  tag(h, "data"); w32(h, uint32_t(dataBytes));

  FILE* f = std::fopen(path.c_str(), "wb");
  if (!f) return false;
  bool ok = std::fwrite(h.data(), 1, h.size(), f) == h.size();

  std::vector<uint8_t> buf;
  buf.reserve(1 << 16);
  const int64_t total = frames * channels;
  for (int64_t i = 0; i < total && ok; ++i) {
    float x = std::clamp(in[i], -1.0f, 1.0f);
    if (bits == 16) {
      int v = int(std::lround(x * 32767.0f));
      buf.push_back(v & 255); buf.push_back((v >> 8) & 255);
    } else if (bits == 24) {
      int v = int(std::lround(x * 8388607.0f));
      buf.push_back(v & 255); buf.push_back((v >> 8) & 255); buf.push_back((v >> 16) & 255);
    } else {
      uint32_t u; static_assert(sizeof(u) == sizeof(float), "float size");
      std::memcpy(&u, &x, 4);
      for (int k = 0; k < 4; ++k) buf.push_back((u >> (8 * k)) & 255);
    }
    if (buf.size() >= (1 << 16) - 8) {
      ok = std::fwrite(buf.data(), 1, buf.size(), f) == buf.size();
      buf.clear();
    }
  }
  if (ok && !buf.empty()) ok = std::fwrite(buf.data(), 1, buf.size(), f) == buf.size();
  ok = (std::fclose(f) == 0) && ok;
  return ok;
}

}  // namespace metro
