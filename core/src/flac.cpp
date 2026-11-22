// Minimal lossless FLAC encoder (https://xiph.org/flac/format.html).
//
// Fixed blocks of 4096 samples; per channel it picks the cheapest of CONSTANT
// (great for the silence between clicks), FIXED predictors of order 0-4 with
// partitioned Rice coding, or VERBATIM. Stereo whose channels are identical is
// stored as left + side, where side is all zeros. The STREAMINFO MD5 is left as
// zeros, which the format defines as "unknown".
#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <vector>

#include "engine.hpp"

namespace metro {
namespace {

class BitWriter {
 public:
  void put(uint64_t value, int bits) {  // MSB first
    for (int i = bits - 1; i >= 0; --i) {
      cur_ = uint8_t((cur_ << 1) | ((value >> i) & 1));
      if (++n_ == 8) flush();
    }
  }
  void putSigned(int64_t v, int bits) { put(uint64_t(v) & ((bits >= 64) ? ~0ull : ((1ull << bits) - 1)), bits); }
  void unary(uint32_t q) {  // q zeros then a one
    for (uint32_t i = 0; i < q; ++i) put(0, 1);
    put(1, 1);
  }
  void alignByte() { while (n_ != 0) put(0, 1); }
  std::vector<uint8_t>& bytes() { return out_; }

 private:
  void flush() { out_.push_back(cur_); cur_ = 0; n_ = 0; }
  std::vector<uint8_t> out_;
  uint8_t cur_ = 0;
  int n_ = 0;
};

uint8_t crc8(const uint8_t* d, size_t n) {
  uint8_t c = 0;
  for (size_t i = 0; i < n; ++i) {
    c ^= d[i];
    for (int k = 0; k < 8; ++k) c = uint8_t((c & 0x80) ? (c << 1) ^ 0x07 : (c << 1));
  }
  return c;
}

uint16_t crc16(const uint8_t* d, size_t n) {
  uint16_t c = 0;
  for (size_t i = 0; i < n; ++i) {
    c ^= uint16_t(d[i]) << 8;
    for (int k = 0; k < 8; ++k) c = uint16_t((c & 0x8000) ? (c << 1) ^ 0x8005 : (c << 1));
  }
  return c;
}

// UTF-8 style coding of the frame number (up to 36 bits).
void writeUtf8Number(std::vector<uint8_t>& out, uint64_t v) {
  if (v < 0x80) { out.push_back(uint8_t(v)); return; }
  int extra = 1;
  while (extra < 6 && v >= (1ull << (5 * extra + 6))) ++extra;
  const uint8_t lead = uint8_t(0xFF << (8 - (extra + 1)));  // extra+1 leading ones
  out.push_back(uint8_t(lead | (v >> (6 * extra))));
  for (int i = extra - 1; i >= 0; --i) out.push_back(uint8_t(0x80 | ((v >> (6 * i)) & 0x3F)));
}

// ---- subframes

struct RiceChoice {
  int order = 0;
  std::vector<int> params;
  uint64_t bits = ~0ull;
};

inline uint32_t zigzag(int64_t r) { return uint32_t((r << 1) ^ (r >> 63)); }

// Best Rice partitioning of residuals; `predOrder` samples precede them in the block.
RiceChoice bestRice(const std::vector<int64_t>& res, int blockSize, int predOrder) {
  RiceChoice best;
  for (int po = 0; po <= 6; ++po) {
    if (blockSize % (1 << po) != 0) break;
    const int part = blockSize >> po;
    if (part <= predOrder) break;
    RiceChoice c;
    c.order = po;
    c.bits = 0;
    size_t pos = 0;
    bool ok = true;
    for (int p = 0; p < (1 << po) && ok; ++p) {
      const size_t n = size_t(p == 0 ? part - predOrder : part);
      uint64_t sum = 0;
      for (size_t i = 0; i < n; ++i) sum += zigzag(res[pos + i]);
      int k0 = 0;
      while (k0 < 14 && (n << (k0 + 1)) <= sum) ++k0;  // ~log2(mean)
      uint64_t bestBits = ~0ull;
      int bestK = 0;
      for (int k = std::max(0, k0 - 1); k <= std::min(14, k0 + 1); ++k) {
        uint64_t bits = n * uint64_t(k + 1);
        for (size_t i = 0; i < n; ++i) bits += zigzag(res[pos + i]) >> k;
        if (bits < bestBits) { bestBits = bits; bestK = k; }
      }
      c.params.push_back(bestK);
      c.bits += 4 + bestBits;
      pos += n;
    }
    if (c.bits < best.bits) best = c;
  }
  return best;
}

void writeSubframe(BitWriter& bw, const std::vector<int32_t>& x, int bps) {
  const int n = int(x.size());
  const bool constant = std::all_of(x.begin(), x.end(), [&](int32_t v) { return v == x[0]; });
  if (constant) {
    bw.put(0, 8);  // 0 | CONSTANT | no wasted bits
    bw.putSigned(x[0], bps);
    return;
  }
  // try fixed predictors 0..4
  uint64_t bestBits = uint64_t(n) * bps;  // verbatim
  int bestOrder = -1;
  RiceChoice bestRiceChoice;
  std::vector<int64_t> bestRes;
  for (int order = 0; order <= 4 && order < n; ++order) {
    std::vector<int64_t> res;
    res.reserve(size_t(n - order));
    for (int i = order; i < n; ++i) {
      int64_t pred = 0;
      switch (order) {
        case 0: pred = 0; break;
        case 1: pred = x[i - 1]; break;
        case 2: pred = 2LL * x[i - 1] - x[i - 2]; break;
        case 3: pred = 3LL * x[i - 1] - 3LL * x[i - 2] + x[i - 3]; break;
        case 4: pred = 4LL * x[i - 1] - 6LL * x[i - 2] + 4LL * x[i - 3] - x[i - 4]; break;
      }
      res.push_back(int64_t(x[i]) - pred);
    }
    RiceChoice rc = bestRice(res, n, order);
    if (rc.bits == ~0ull) continue;
    const uint64_t bits = 8 + uint64_t(order) * bps + 2 + 4 + rc.bits;
    if (bits < bestBits) { bestBits = bits; bestOrder = order; bestRiceChoice = rc; bestRes = std::move(res); }
  }
  if (bestOrder < 0) {  // VERBATIM
    bw.put(1 << 1, 8);  // 0 | 000001 | 0
    for (int32_t v : x) bw.putSigned(v, bps);
    return;
  }
  bw.put(uint64_t(0x08 | bestOrder) << 1, 8);  // 0 | 001ooo | 0
  for (int i = 0; i < bestOrder; ++i) bw.putSigned(x[i], bps);  // warm-up
  bw.put(0, 2);                                                 // Rice, 4-bit parameters
  bw.put(uint64_t(bestRiceChoice.order), 4);
  const int part = n >> bestRiceChoice.order;
  size_t pos = 0;
  for (int p = 0; p < (1 << bestRiceChoice.order); ++p) {
    const int k = bestRiceChoice.params[size_t(p)];
    bw.put(uint64_t(k), 4);
    const size_t cnt = size_t(p == 0 ? part - bestOrder : part);
    for (size_t i = 0; i < cnt; ++i) {
      const uint32_t u = zigzag(bestRes[pos + i]);
      bw.unary(u >> k);
      if (k) bw.put(u & ((1u << k) - 1), k);
    }
    pos += cnt;
  }
}

// Sample-rate code for the frame header. Some decoders (Apple's, for one) reject the
// "take it from STREAMINFO" code 0, so the rate is always written out explicitly.
int rateCode(int rate) {
  switch (rate) {
    case 88200: return 0b0001;
    case 176400: return 0b0010;
    case 192000: return 0b0011;
    case 8000: return 0b0100;
    case 16000: return 0b0101;
    case 22050: return 0b0110;
    case 24000: return 0b0111;
    case 32000: return 0b1000;
    case 44100: return 0b1001;
    case 48000: return 0b1010;
    case 96000: return 0b1011;
    default: return rate <= 65535 ? 0b1101 : 0b1110;  // 16-bit Hz, or 16-bit tens of Hz
  }
}

}  // namespace

bool writeFlac(const std::string& path, const float* in, int64_t frames, int channels, int rate,
               int bits) {
  if ((channels != 1 && channels != 2) || (bits != 16 && bits != 24) || frames < 0 || rate < 1 ||
      rate > 655350 || (rate > 65535 && rate % 10 != 0 && rateCode(rate) == 0b1110))
    return false;
  const float scale = bits == 16 ? 32767.0f : 8388607.0f;
  const int B = 4096;

  std::vector<uint8_t> file = {'f', 'L', 'a', 'C'};
  {
    BitWriter si;
    si.put(0x80, 8);  // last metadata block, type STREAMINFO
    si.put(34, 24);
    si.put(B, 16);    // min block size
    si.put(B, 16);    // max block size
    si.put(0, 24);    // min frame size (unknown)
    si.put(0, 24);    // max frame size (unknown)
    si.put(uint64_t(rate), 20);
    si.put(uint64_t(channels - 1), 3);
    si.put(uint64_t(bits - 1), 5);
    si.put(uint64_t(frames), 36);
    for (int i = 0; i < 16; ++i) si.put(0, 8);  // MD5: unknown
    file.insert(file.end(), si.bytes().begin(), si.bytes().end());
  }

  std::vector<int32_t> ch[2];
  for (int64_t start = 0, frameNo = 0; start < frames; start += B, ++frameNo) {
    const int n = int(std::min<int64_t>(B, frames - start));
    for (int c = 0; c < channels; ++c) {
      ch[c].resize(size_t(n));
      for (int i = 0; i < n; ++i) {
        float v = std::clamp(in[(start + i) * channels + c], -1.0f, 1.0f);
        ch[c][size_t(i)] = int32_t(std::lround(v * scale));
      }
    }
    bool leftSide = false;
    if (channels == 2) leftSide = ch[0] == ch[1];

    std::vector<uint8_t> hdr = {0xFF, 0xF8};
    const int bsCode = n == B ? 0b1100 : 0b0111;
    const int bpsCode = bits == 16 ? 0b100 : 0b110;
    const int chanCode = channels == 1 ? 0 : (leftSide ? 8 : 1);
    const int rCode = rateCode(rate);
    hdr.push_back(uint8_t((bsCode << 4) | rCode));                  // block size | sample rate
    hdr.push_back(uint8_t((chanCode << 4) | (bpsCode << 1) | 0));   // channels | sample size | reserved
    writeUtf8Number(hdr, uint64_t(frameNo));
    if (bsCode == 0b0111) {
      hdr.push_back(uint8_t((n - 1) >> 8));
      hdr.push_back(uint8_t((n - 1) & 0xFF));
    }
    if (rCode == 0b1101) {  // rate in Hz
      hdr.push_back(uint8_t(rate >> 8));
      hdr.push_back(uint8_t(rate & 0xFF));
    } else if (rCode == 0b1110) {  // rate in tens of Hz
      hdr.push_back(uint8_t((rate / 10) >> 8));
      hdr.push_back(uint8_t((rate / 10) & 0xFF));
    }
    hdr.push_back(crc8(hdr.data(), hdr.size()));

    BitWriter bw;
    for (uint8_t b : hdr) bw.put(b, 8);
    if (channels == 1) {
      writeSubframe(bw, ch[0], bits);
    } else if (leftSide) {
      std::vector<int32_t> side(size_t(n), 0);  // L - R, all zero here
      writeSubframe(bw, ch[0], bits);
      writeSubframe(bw, side, bits + 1);
    } else {
      writeSubframe(bw, ch[0], bits);
      writeSubframe(bw, ch[1], bits);
    }
    bw.alignByte();
    std::vector<uint8_t>& fb = bw.bytes();
    const uint16_t crc = crc16(fb.data(), fb.size());
    fb.push_back(uint8_t(crc >> 8));
    fb.push_back(uint8_t(crc & 0xFF));
    file.insert(file.end(), fb.begin(), fb.end());
  }

  FILE* f = std::fopen(path.c_str(), "wb");
  if (!f) return false;
  bool ok = std::fwrite(file.data(), 1, file.size(), f) == file.size();
  ok = (std::fclose(f) == 0) && ok;
  return ok;
}

}  // namespace metro
