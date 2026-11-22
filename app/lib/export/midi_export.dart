import 'dart:convert';
import 'dart:typed_data';

import '../songs/song.dart';

/// General MIDI percussion notes used for the click (channel 10).
const midiAccentNote = 76; // Hi Wood Block
const midiBeatNote = 77; // Low Wood Block
const midiSubNote = 75; // Claves
const midiCountInNote = 56; // Cowbell
const midiPpq = 480;

class _Ev {
  _Ev(this.tick, this.order, this.bytes);
  final int tick;
  final int order; // at the same tick: meta first, note-offs before note-ons
  final List<int> bytes;
}

void _vlq(List<int> out, int v) {
  final parts = <int>[v & 0x7F];
  v >>= 7;
  while (v > 0) {
    parts.add((v & 0x7F) | 0x80);
    v >>= 7;
  }
  out.addAll(parts.reversed);
}

List<int> _meta(int type, List<int> data) {
  final out = <int>[0xFF, type];
  _vlq(out, data.length);
  return out..addAll(data);
}

Uint8List _track(List<_Ev> events, int endTick) {
  events.sort((a, b) => a.tick != b.tick ? a.tick.compareTo(b.tick) : a.order.compareTo(b.order));
  final body = <int>[];
  var last = 0;
  for (final e in events) {
    _vlq(body, e.tick - last);
    body.addAll(e.bytes);
    last = e.tick;
  }
  _vlq(body, endTick > last ? endTick - last : 0);
  body.addAll([0xFF, 0x2F, 0x00]);
  final out = BytesBuilder()
    ..add(ascii.encode('MTrk'))
    ..add((ByteData(4)..setUint32(0, body.length)).buffer.asUint8List())
    ..add(body);
  return out.toBytes();
}

/// Builds a Standard MIDI File (format 1) for [song]:
///  * track 1: song name, a tempo change on every beat that needs one, a time
///    signature per section and a marker per section (its name, else its voice cue);
///  * track 2: the click on channel 10 - count-ins, accents, group accents, subdivisions.
/// Beat timing follows the audio engine exactly (including gradual tempo changes).
Uint8List buildMidiClickTrack(Song song) {
  final conductor = <_Ev>[];
  final clicks = <_Ev>[];
  conductor.add(_Ev(0, 0, _meta(0x03, utf8.encode(song.name.isEmpty ? 'Click' : song.name))));

  var tick = 0;
  var lastTempo = -1;
  var lastSig = '';
  for (var si = 0; si < song.sections.length; si++) {
    final s = song.sections[si];
    final marker = s.name.isNotEmpty ? s.name : (s.cue?.label ?? 'Section ${si + 1}');
    conductor.add(_Ev(tick, 1, _meta(0x06, utf8.encode(marker))));

    final denPow = switch (s.den) { 1 => 0, 2 => 1, 4 => 2, 8 => 3, _ => 4 };
    final sig = '${s.num}/${s.den}';
    if (sig != lastSig) {
      lastSig = sig;
      conductor.add(_Ev(tick, 0, _meta(0x58, [s.num, denPow, 96 ~/ s.den, 8])));
    }

    final beatTicks = midiPpq * 4 ~/ s.den;
    final totalMain = s.bars * s.num;

    void beat({
      required bool countIn,
      required int index, // beat number inside its phase
      required int beatInBar,
      required double bpm,
    }) {
      final micros = (60000000.0 * s.den / (4 * bpm)).round();
      if (micros != lastTempo) {
        lastTempo = micros;
        conductor.add(_Ev(tick, 0, _meta(0x51, [(micros >> 16) & 0xFF, (micros >> 8) & 0xFF, micros & 0xFF])));
      }
      final subs = countIn ? 1 : s.subdiv;
      for (var k = 0; k < subs; k++) {
        final at = tick + (k * beatTicks / subs).round();
        final spacing = (beatTicks / subs).round();
        final len = (spacing * 0.5).round().clamp(1, 60);
        int note, vel;
        if (k > 0) {
          note = midiSubNote;
          vel = 70;
        } else if (countIn) {
          note = midiCountInNote;
          vel = beatInBar == 0 ? 127 : 95;
        } else if (beatInBar == 0) {
          note = midiAccentNote;
          vel = 127;
        } else if (_isGroupStart(s, beatInBar)) {
          note = midiAccentNote;
          vel = 100;
        } else {
          note = midiBeatNote;
          vel = 100;
        }
        clicks.add(_Ev(at, 3, [0x99, note, vel]));
        clicks.add(_Ev(at + len, 2, [0x89, note, 0]));
      }
      tick += beatTicks;
    }

    for (var i = 0; i < s.countInBars * s.num; i++) {
      beat(countIn: true, index: i, beatInBar: i % s.num, bpm: s.bpmStart);
    }
    for (var i = 0; i < totalMain; i++) {
      final bpm = s.isRamp ? s.bpmStart + (s.bpmEnd - s.bpmStart) * (i / totalMain) : s.bpmStart;
      beat(countIn: false, index: i, beatInBar: i % s.num, bpm: bpm);
    }
  }

  final header = BytesBuilder()
    ..add(ascii.encode('MThd'))
    ..add([0, 0, 0, 6, 0, 1, 0, 2, midiPpq >> 8, midiPpq & 0xFF]);
  final out = BytesBuilder()
    ..add(header.toBytes())
    ..add(_track(conductor, tick))
    ..add(_track(clicks, tick));
  return out.toBytes();
}

bool _isGroupStart(SongSection s, int beat) {
  if (s.groups.length < 2) return false;
  var acc = 0;
  for (final g in s.groups) {
    if (acc == beat) return true;
    acc += g;
  }
  return false;
}
