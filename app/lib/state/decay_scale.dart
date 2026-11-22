/// Maps the decay slider (0..1) to milliseconds.
///
/// Recorded sounds can only be shortened, so the far right of the slider is
/// "Natural" (the recording untouched, stored as 0 ms) and everything left of
/// it progressively damps the sound. The value is the time the sound takes to
/// fade by 20 dB: 10 ms is a dry tick, ~115 ms is close to a woodblock's own ring.
library;

import 'dart:math' as math;

const decayMinMs = 10.0;
const _span = 15.0; // slider 0 -> 10 ms, slider 0.95 -> ~115 ms
const _naturalAt = 0.95;

/// 0 ms means natural.
double sliderToDecayMs(double v) {
  if (v >= 1.0) return 0;
  return decayMinMs * math.pow(_span, v * _naturalAt).toDouble();
}

double decayMsToSlider(double ms) {
  if (ms <= 0) return 1.0;
  final v = math.log(ms / decayMinMs) / math.log(_span) / _naturalAt;
  return v.clamp(0.0, 0.98);
}

String decayLabel(double ms) => ms <= 0 ? 'Natural' : '${ms.round()} ms';
