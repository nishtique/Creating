import 'dart:ui' show Offset;

import 'room.dart';

/// How close (metres) a wall has to come before it snaps.
const double snapDistance = 0.3;

class _Edge {
  _Edge(this.pos, this.from, this.to);
  final double pos; // x for vertical edges, y for horizontal
  final double from, to; // extent along the other axis
}

(List<_Edge>, List<_Edge>) _edges(Room r) {
  final c = r.placedCorners;
  final v = <_Edge>[], h = <_Edge>[];
  for (var i = 0; i + 1 < c.length; i++) {
    final a = c[i], b = c[i + 1];
    if ((a.dx - b.dx).abs() < 0.01) {
      v.add(_Edge((a.dx + b.dx) / 2, a.dy < b.dy ? a.dy : b.dy, a.dy < b.dy ? b.dy : a.dy));
    } else if ((a.dy - b.dy).abs() < 0.01) {
      h.add(_Edge((a.dy + b.dy) / 2, a.dx < b.dx ? a.dx : b.dx, a.dx < b.dx ? b.dx : a.dx));
    }
  }
  return (v, h);
}

/// Nudge needed so [moving] lines up with the rooms around it: either
/// back to back with one wall between them ([wallGap] apart), or with walls
/// in line. Returns Offset.zero when nothing is close enough.
Offset snapOffset(Room moving, Iterable<Room> others, {required double wallGap}) {
  final (mv, mh) = _edges(moving);
  double? bestDx, bestDy;

  bool overlaps(_Edge a, _Edge b, double slack) => a.from < b.to + slack && b.from < a.to + slack;

  // Facing walls (they overlap along their length) sit one wall apart.
  // Walls that are side by side line up instead.
  List<double> targets(_Edge a, _Edge b, double gap) =>
      overlaps(a, b, -0.05) ? [b.pos - gap, b.pos + gap] : [b.pos];

  for (final o in others) {
    if (identical(o, moving)) continue;
    final (ov, oh) = _edges(o);
    for (final a in mv) {
      for (final b in ov) {
        if (!overlaps(a, b, 1.0)) continue;
        for (final target in targets(a, b, wallGap)) {
          final dx = target - a.pos;
          if (dx.abs() < snapDistance && (bestDx == null || dx.abs() < bestDx.abs())) bestDx = dx;
        }
      }
    }
    for (final a in mh) {
      for (final b in oh) {
        if (!overlaps(a, b, 1.0)) continue;
        for (final target in targets(a, b, wallGap)) {
          final dy = target - a.pos;
          if (dy.abs() < snapDistance && (bestDy == null || dy.abs() < bestDy.abs())) bestDy = dy;
        }
      }
    }
  }
  return Offset(bestDx ?? 0, bestDy ?? 0);
}
