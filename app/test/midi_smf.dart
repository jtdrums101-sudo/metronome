// A small Standard MIDI File reader used by the tests to read back what we wrote.
import 'dart:convert';
import 'dart:typed_data';

class MidiEvent {
  MidiEvent(this.tick, this.status, this.data);
  final int tick;
  final int status; // 0xFF for meta, else the channel message status byte
  final List<int> data; // meta: [type, ...payload]; channel: the data bytes

  bool get isMeta => status == 0xFF;
  int get metaType => data[0];
  List<int> get payload => data.sublist(1);
  String get text => utf8.decode(payload);
  bool get isNoteOn => (status & 0xF0) == 0x90 && data[1] > 0;
  bool get isNoteOff => (status & 0xF0) == 0x80 || ((status & 0xF0) == 0x90 && data[1] == 0);
  int get note => data[0];
  int get velocity => data[1];
  int get channel => status & 0x0F;
  int get tempoMicros => (payload[0] << 16) | (payload[1] << 8) | payload[2];
}

class Smf {
  Smf(this.format, this.division, this.tracks);
  final int format;
  final int division;
  final List<List<MidiEvent>> tracks;

  List<MidiEvent> meta(int track, int type) =>
      tracks[track].where((e) => e.isMeta && e.metaType == type).toList();

  /// Seconds at [endTick] following the tempo map of track 0.
  double secondsAt(int endTick) {
    final tempos = meta(0, 0x51);
    var micros = 500000;
    var tick = 0;
    var seconds = 0.0;
    for (final t in tempos) {
      if (t.tick > endTick) break;
      seconds += (t.tick - tick) * micros / division / 1e6;
      tick = t.tick;
      micros = t.tempoMicros;
    }
    return seconds + (endTick - tick) * micros / division / 1e6;
  }

  int get endTick => tracks.map((t) => t.last.tick).reduce((a, b) => a > b ? a : b);
}

Smf parseSmf(Uint8List b) {
  final bd = ByteData.sublistView(b);
  String tag(int o) => String.fromCharCodes(b.sublist(o, o + 4));
  if (tag(0) != 'MThd' || bd.getUint32(4) != 6) throw const FormatException('not a MIDI file');
  final format = bd.getUint16(8), ntrks = bd.getUint16(10), division = bd.getUint16(12);
  var pos = 14;
  final tracks = <List<MidiEvent>>[];
  for (var t = 0; t < ntrks; t++) {
    if (tag(pos) != 'MTrk') throw const FormatException('missing track');
    final len = bd.getUint32(pos + 4);
    var p = pos + 8;
    final end = p + len;
    var tick = 0;
    final events = <MidiEvent>[];
    int vlq() {
      var v = 0;
      while (true) {
        final c = b[p++];
        v = (v << 7) | (c & 0x7F);
        if (c & 0x80 == 0) return v;
      }
    }

    while (p < end) {
      tick += vlq();
      final status = b[p++];
      if (status == 0xFF) {
        final type = b[p++];
        final n = vlq();
        events.add(MidiEvent(tick, 0xFF, [type, ...b.sublist(p, p + n)]));
        p += n;
      } else {
        final n = ((status & 0xF0) == 0xC0 || (status & 0xF0) == 0xD0) ? 1 : 2;
        events.add(MidiEvent(tick, status, b.sublist(p, p + n)));
        p += n;
      }
    }
    if (p != end) throw const FormatException('track length mismatch');
    tracks.add(events);
    pos = end;
  }
  return Smf(format, division, tracks);
}
