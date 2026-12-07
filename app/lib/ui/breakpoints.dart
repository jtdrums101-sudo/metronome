import 'dart:math' as math;

import 'package:flutter/widgets.dart';

/// Below this width the phone layouts are used.
const phoneBreakpoint = 700.0;

/// At least this wide, content sits side by side (tempo + settings, song list + editor)
/// and navigation moves to a side rail.
const twoColumnBreakpoint = 900.0;

/// At least this wide, a song's selected section is edited in a pane beside the section list.
const splitEditorBreakpoint = 1300.0;

/// A scrolling list whose content stays at most [maxWidth] wide and centred, while the
/// list itself spans the whole width. (Centring a list inside a narrower box makes only
/// that middle strip respond to scrolling, which is awkward in landscape.) [build]
/// receives [padding] widened by the side margins and must use it for the list.
Widget centeredColumn(
  double maxWidth,
  EdgeInsets padding,
  Widget Function(EdgeInsets padding) build,
) =>
    LayoutBuilder(builder: (context, box) {
      final gutter = math.max(0.0, (box.maxWidth - maxWidth) / 2);
      // a screen without its own bottom bar must also stay clear of the system navigation bar
      final bottom = MediaQuery.paddingOf(context).bottom;
      return build(padding + EdgeInsets.fromLTRB(gutter, 0, gutter, bottom));
    });
