/// The grooves and fills that ship with the app. They are generic idioms written for this
/// app (not transcriptions of any recording); the built-ins never change, and editing one
/// saves a copy of your own.
library;

import 'drum.dart';
import 'groove.dart';

Groove _g(
  String id,
  String name,
  Map<Drum, String> rows, {
  int stepsPerBeat = 4,
  int num = 4,
  int den = 4,
  String note = '',
}) =>
    Groove.rows(
      id: id,
      name: name,
      rows: rows,
      stepsPerBeat: stepsPerBeat,
      num: num,
      den: den,
      note: note,
      builtIn: true,
    );

Groove _f(String id, String name, Map<Drum, String> rows, {String note = ''}) =>
    Groove.rows(id: id, name: name, rows: rows, isFill: true, builtIn: true, note: note);

final List<Groove> builtInGrooves = List.unmodifiable([
  _g('rock-basic', 'Rock - basic', {
    Drum.kick: 'X.......X.x.....',
    Drum.snare: '....X.......X...',
    Drum.hatClosed: 'x.o.x.o.x.o.x.o.',
  }, note: 'Kick on 1 and 3, snare on 2 and 4, eighth-note hats'),
  _g('rock-driving', 'Rock - driving eighths', {
    Drum.kick: 'X.x.x.x.X.x.x.x.',
    Drum.snare: '....X.......X...',
    Drum.hatClosed: 'x.x.x.x.x.x.x.x.',
  }, note: 'Kick on every eighth, a steady drive'),
  _g('four-floor', 'Four on the floor', {
    Drum.kick: 'X...X...X...X...',
    Drum.snare: '....x.......x...',
    Drum.hatOpen: '..x...x...x...x.',
  }),
  _g('half-time', 'Half-time', {
    Drum.kick: 'X.......X.x.....',
    Drum.snare: '........X.......',
    Drum.hatClosed: 'x.x.x.x.x.x.x.x.',
  }, note: 'Snare only on 3, heavy and slow-feeling'),
  _g('funk', 'Funk - ghost notes', {
    Drum.kick: 'X..x..x...x..x..',
    Drum.snare: '..o.X..o.o..X..o',
    Drum.hatClosed: 'xoxoxoxoxoxoxoxo',
  }),
  _g('double-kick', 'Double kick - sixteenths', {
    Drum.kick: 'XxXxXxXxXxXxXxXx',
    Drum.snare: '....X.......X...',
    Drum.ride: 'x...x...x...x...',
    Drum.crashLeft: 'X...............',
  }, note: 'Metal double bass on every sixteenth'),
  _g('gallop', 'Gallop', {
    Drum.kick: 'X.xxX.xxX.xxX.xx',
    Drum.snare: '....X.......X...',
    Drum.hatClosed: 'x.x.x.x.x.x.x.x.',
  }, note: 'The eighth plus two sixteenths feel'),
  _g('skank', 'Skank beat', {
    Drum.kick: 'X...X...X...X...',
    Drum.snare: '..x...x...x...x.',
    Drum.hatClosed: 'x.x.x.x.x.x.x.x.',
  }, note: 'Fast punk and thrash backbeat on the off-beats'),
  _g('shuffle', 'Shuffle', {
    Drum.kick: 'X.....X.....',
    Drum.snare: '...X.....X..',
    Drum.hatClosed: 'x.xx.xx.xx.x',
  }, stepsPerBeat: 3, note: 'Triplet feel: three steps to a beat'),
  _g('ballad', 'Ballad', {
    Drum.kick: 'X.....o.X.......',
    Drum.snare: '....x.......x...',
    Drum.hatClosed: 'x...x...x...x...',
  }),
  _g('six-eight', '6/8 groove', {
    Drum.kick: 'X.....o.....',
    Drum.snare: '......X.....',
    Drum.hatClosed: 'x.x.x.x.x.x.',
  }, stepsPerBeat: 2, num: 6, den: 8),
  _g('seven-eight', '7/8 groove (2+2+3)', {
    Drum.kick: 'X.......X.....',
    Drum.snare: '....X.....x...',
    Drum.hatClosed: 'x.x.x.x.x.x.x.',
  }, stepsPerBeat: 2, num: 7, den: 8),
  _g('five-four', '5/4 groove', {
    Drum.kick: 'X.........x.........',
    Drum.snare: '....X.......X.......',
    Drum.hatClosed: 'x.x.x.x.x.x.x.x.x.x.',
  }, num: 5, den: 4),
  _f('fill-snare', 'Fill - snare run', {
    Drum.kick: 'X...............',
    Drum.snare: '....X.......oxxX',
  }),
  _f('fill-toms', 'Fill - tom roll', {
    Drum.kick: 'X.......X.......',
    Drum.snare: '....X...X.......',
    Drum.tom1: '............X...',
    Drum.tom2: '.............X..',
    Drum.tom3: '..............X.',
    Drum.tom4: '...............X',
  }),
  _f('fill-double-kick', 'Fill - double kick', {
    Drum.kick: 'X.......XxXxXxXX',
    Drum.snare: '....X.......X...',
  }),
]);
