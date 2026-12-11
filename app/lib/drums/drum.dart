/// The drums of the kit, in the order of METRO_DRUM_* in core/include/metronome.h.
library;

enum Drum {
  kick('Kick', 'kick'),
  snare('Snare', 'snare'),
  snareAlt('Snare (alt)', 'snare-alt'),
  hatClosed('Hi-hat', 'hihat-closed'),
  hatOpen('Open hat', 'hihat-open'),
  tom1('Tom 1', 'tom-1'),
  tom2('Tom 2', 'tom-2'),
  tom3('Tom 3', 'tom-3'),
  tom4('Floor tom', 'tom-4'),
  crashLeft('Crash', 'crash-left'),
  crashRight('Crash 2', 'crash-right'),
  ride('Ride', 'ride'),
  rideBell('Ride bell', 'ride-bell'),
  china('China', 'china');

  const Drum(this.label, this.kitId);
  final String label;

  /// The drum's id in assets/drums/kit.json.
  final String kitId;

  /// Drums shown in the grid by default (the others can be added).
  bool get common => index <= hatOpen.index || this == crashLeft || this == ride;
}

/// How hard a step is hit. 0 = no hit; the numbers are what the engine takes.
const hitOff = 0, hitSoft = 1, hitNormal = 2, hitLoud = 3;

/// Hit strengths in each drum's three recorded layers.
const drumLayers = 3;
