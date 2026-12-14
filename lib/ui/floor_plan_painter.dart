import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/room.dart';
import '../models/units.dart';
import 'fixture_painter.dart';

/// Maps room coordinates (metres) to screen pixels and back, and answers
/// "what did the user touch?" questions for the plan.
class PlanLayout {
  PlanLayout(this.room, Size size, {double margin = 72}) {
    final pts = room.corners;
    if (pts.length < 2) {
      scale = 60;
      origin = Offset(size.width / 2, size.height / 2);
      return;
    }
    var minX = pts.first.dx, maxX = minX, minY = pts.first.dy, maxY = minY;
    for (final p in pts) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    final w = math.max(maxX - minX, 0.5);
    final h = math.max(maxY - minY, 0.5);
    scale = math
        .min((size.width - margin * 2) / w, (size.height - margin * 2) / h)
        .clamp(5.0, 400.0);
    origin = Offset(
      (size.width - w * scale) / 2 - minX * scale,
      (size.height - h * scale) / 2 - minY * scale,
    );
  }

  final Room room;
  late final double scale;
  late final Offset origin;

  Offset toScreen(Offset m) => origin + m * scale;
  Offset toRoom(Offset px) => (px - origin) / scale;

  List<Offset> get screenCorners => room.corners.map(toScreen).toList();

  /// Polygon used to decide which side of a wall is inside.
  List<Offset> get polygon {
    final c = screenCorners;
    return c.length > 3 ? c.sublist(0, c.length - 1) : c;
  }

  Offset dir(int wall) {
    final c = screenCorners;
    final d = c[wall + 1] - c[wall];
    return d.distance == 0 ? const Offset(1, 0) : d / d.distance;
  }

  /// Unit normal of a wall pointing into the room.
  Offset inward(int wall) {
    final c = screenCorners;
    final d = dir(wall);
    final n = Offset(-d.dy, d.dx);
    final mid = (c[wall] + c[wall + 1]) / 2;
    if (room.walls.length >= 3 && pointInPolygon(mid + n * 4, polygon)) return n;
    if (room.walls.length >= 3 && pointInPolygon(mid - n * 4, polygon)) return -n;
    // Fall back to orientation for open shapes.
    return polygonArea(room.corners) >= 0 ? n : -n;
  }

  /// Distance along [wall] (metres) of the point nearest to [px].
  double along(int wall, Offset px) {
    final c = screenCorners;
    final d = dir(wall);
    final v = px - c[wall];
    return (v.dx * d.dx + v.dy * d.dy) / scale;
  }

  double _distToSegment(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 == 0) return (p - a).distance;
    final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / len2).clamp(0.0, 1.0);
    return (p - (a + ab * t)).distance;
  }

  /// Returns (wallIndex, openingIndex) of an opening near [px], if any.
  (int, int)? openingAt(Offset px, {double tolerance = 24}) {
    final c = screenCorners;
    for (var i = 0; i < room.walls.length; i++) {
      final d = dir(i);
      for (var j = 0; j < room.walls[i].openings.length; j++) {
        final o = room.walls[i].openings[j];
        final a = c[i] + d * (o.offset * scale);
        final b = c[i] + d * ((o.offset + o.width) * scale);
        if (_distToSegment(px, a, b) < tolerance) return (i, j);
      }
    }
    return null;
  }

  /// Index of the fixture under [px], if any.
  int? fixtureAt(Offset px, {double tolerance = 8}) {
    final p = toRoom(px);
    final tol = tolerance / scale;
    for (var k = room.fixtures.length - 1; k >= 0; k--) {
      final f = room.fixtures[k];
      final r = -f.rotation * math.pi / 180;
      final v = p - f.position;
      final lx = v.dx * math.cos(r) - v.dy * math.sin(r);
      final ly = v.dx * math.sin(r) + v.dy * math.cos(r);
      if (lx.abs() <= f.width / 2 + tol && ly.abs() <= f.depth / 2 + tol) return k;
    }
    return null;
  }

  int? wallAt(Offset px, {double tolerance = 24}) {
    final c = screenCorners;
    int? best;
    var bestD = tolerance;
    for (var i = 0; i < room.walls.length; i++) {
      final d = _distToSegment(px, c[i], c[i + 1]);
      if (d < bestD) {
        bestD = d;
        best = i;
      }
    }
    return best;
  }
}

/// Draws a room: walls, doors, windows, openings and every measurement.
class FloorPlanPainter extends CustomPainter {
  FloorPlanPainter({
    required this.room,
    required this.units,
    this.selectedWall,
    this.selectedOpening,
    this.selectedFixture,
    required this.colors,
    this.textStyle = const TextStyle(),
  });

  final Room room;
  final Units units;
  final int? selectedWall;
  final (int, int)? selectedOpening;
  final int? selectedFixture;
  final ColorScheme colors;

  /// Base style (font family) for labels, usually from the theme.
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    final layout = PlanLayout(room, size);
    final c = layout.screenCorners;
    if (room.walls.isEmpty) {
      _text(
        canvas,
        'Add or measure your first wall',
        size.center(Offset.zero),
        color: colors.onSurfaceVariant,
        size: 16,
      );
      return;
    }

    // Floor fill.
    if (room.walls.length >= 3) {
      final path = Path()..addPolygon(layout.polygon, true);
      canvas.drawPath(path, Paint()..color = colors.primaryContainer.withValues(alpha: 0.35));
      _text(
        canvas,
        units.area(room.floorArea),
        _centroid(layout.polygon),
        color: colors.onPrimaryContainer,
        size: 18,
        bold: true,
      );
    }

    // Gap if the walls don't meet.
    if (room.walls.length >= 3 && !room.isClosed) {
      _dashed(
        canvas,
        c.last,
        c.first,
        Paint()
          ..color = colors.error
          ..strokeWidth = 2,
      );
    }

    final wallPaint = Paint()
      ..color = colors.onSurface
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.square;
    final selPaint = Paint()
      ..color = colors.primary
      ..strokeWidth = 8
      ..strokeCap = StrokeCap.square;

    for (var i = 0; i < room.walls.length; i++) {
      final wall = room.walls[i];
      final a = c[i], b = c[i + 1];
      final d = layout.dir(i);
      final n = layout.inward(i);
      final paint = i == selectedWall ? selPaint : wallPaint;

      // Wall drawn as segments between openings.
      final cuts = [...wall.openings]..sort((x, y) => x.offset.compareTo(y.offset));
      var from = 0.0;
      for (final o in cuts) {
        final s = o.offset.clamp(0.0, wall.length);
        if (s > from) {
          canvas.drawLine(a + d * (from * layout.scale), a + d * (s * layout.scale), paint);
        }
        from = math.max(from, (o.offset + o.width).clamp(0.0, wall.length));
      }
      if (from < wall.length) canvas.drawLine(a + d * (from * layout.scale), b, paint);

      // Openings.
      for (var j = 0; j < wall.openings.length; j++) {
        final o = wall.openings[j];
        final selected = selectedOpening == (i, j);
        _opening(canvas, layout, o, a, d, n, selected);
      }

      // Wall length label, outside the room.
      final mid = (a + b) / 2;
      _label(
        canvas,
        units.length(wall.length),
        mid - n * 22,
        d,
        color: i == selectedWall ? colors.primary : colors.onSurface,
        bold: true,
      );

      // Wall number, small, inside.
      _text(canvas, '${i + 1}', a + (b - a) * 0.12 + n * 14, color: colors.outline, size: 11);
    }

    // Fixtures, drawn in metres.
    canvas.save();
    canvas.translate(layout.origin.dx, layout.origin.dy);
    canvas.scale(layout.scale);
    for (var k = 0; k < room.fixtures.length; k++) {
      paintFixture(canvas, room.fixtures[k], 1 / layout.scale, selected: k == selectedFixture);
    }
    canvas.restore();

    // Corners.
    for (final p in c.take(room.walls.length)) {
      canvas.drawCircle(p, 4, Paint()..color = colors.primary);
    }
  }

  void _opening(
    Canvas canvas,
    PlanLayout l,
    Opening o,
    Offset wallStart,
    Offset d,
    Offset n,
    bool selected,
  ) {
    final s = l.scale;
    final p1 = wallStart + d * (o.offset * s);
    final p2 = wallStart + d * ((o.offset + o.width) * s);
    final accent = selected ? colors.primary : colors.tertiary;
    final thin = Paint()
      ..color = accent
      ..strokeWidth = selected ? 3 : 2
      ..style = PaintingStyle.stroke;

    switch (o.type) {
      case OpeningType.window:
        // Window: frame lines across the wall thickness plus a glass line.
        for (final k in [-4.0, 0.0, 4.0]) {
          canvas.drawLine(p1 + n * k, p2 + n * k, thin);
        }
        canvas.drawLine(p1 - n * 5, p1 + n * 5, thin);
        canvas.drawLine(p2 - n * 5, p2 + n * 5, thin);
      case OpeningType.door:
        final hinge = o.hingeAtStart ? p1 : p2;
        final free = o.hingeAtStart ? p2 : p1;
        final side = o.swingIn ? n : -n;
        final leafEnd = hinge + side * (o.width * s);
        canvas.drawLine(hinge, leafEnd, thin..strokeWidth = selected ? 4 : 3);
        final start = math.atan2((free - hinge).dy, (free - hinge).dx);
        final end = math.atan2((leafEnd - hinge).dy, (leafEnd - hinge).dx);
        var sweep = end - start;
        while (sweep > math.pi) {
          sweep -= 2 * math.pi;
        }
        while (sweep < -math.pi) {
          sweep += 2 * math.pi;
        }
        canvas.drawArc(
          Rect.fromCircle(center: hinge, radius: o.width * s),
          start,
          sweep,
          false,
          Paint()
            ..color = accent.withValues(alpha: 0.7)
            ..strokeWidth = 1.2
            ..style = PaintingStyle.stroke,
        );
      case OpeningType.slidingDoor:
        // Two overlapping panels, one each side of the wall centre line.
        final m = (p1 + p2) / 2;
        canvas.drawLine(p1 + n * 3, m + (p2 - p1) * 0.08 + n * 3, thin);
        canvas.drawLine(m - (p2 - p1) * 0.08 - n * 3, p2 - n * 3, thin);
      case OpeningType.garageDoor:
        _dashed(canvas, p1 + n * 3, p2 + n * 3, thin);
        _dashed(canvas, p1 - n * 3, p2 - n * 3, thin);
      case OpeningType.opening:
        canvas.drawLine(p1 - n * 6, p1 + n * 6, thin);
        canvas.drawLine(p2 - n * 6, p2 + n * 6, thin);
        _dashed(
          canvas,
          p1,
          p2,
          Paint()
            ..color = accent
            ..strokeWidth = 1,
        );
    }

    // Width and height label inside the room.
    final mid = (p1 + p2) / 2;
    final double inset = o.type == OpeningType.door && o.swingIn ? o.width * s * 0.5 + 14 : 16;
    _label(
      canvas,
      '${o.type.label} ${units.length(o.width)} × ${units.length(o.height)}',
      mid + n * inset,
      d,
      color: accent,
      size: 11,
    );
  }

  Offset _centroid(List<Offset> pts) {
    var x = 0.0, y = 0.0;
    for (final p in pts) {
      x += p.dx;
      y += p.dy;
    }
    return Offset(x / pts.length, y / pts.length);
  }

  void _dashed(Canvas canvas, Offset a, Offset b, Paint p) {
    final len = (b - a).distance;
    if (len == 0) return;
    final d = (b - a) / len;
    for (var t = 0.0; t < len; t += 10) {
      canvas.drawLine(a + d * t, a + d * math.min(t + 5, len), p);
    }
  }

  /// Text rotated to run along [d], flipped so it is never upside down.
  void _label(
    Canvas canvas,
    String text,
    Offset at,
    Offset d, {
    required Color color,
    double size = 13,
    bool bold = false,
  }) {
    var angle = math.atan2(d.dy, d.dx);
    if (angle > math.pi / 2 || angle < -math.pi / 2) angle += math.pi;
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.rotate(angle);
    _text(canvas, text, Offset.zero, color: color, size: size, bold: bold, background: true);
    canvas.restore();
  }

  void _text(
    Canvas canvas,
    String text,
    Offset center, {
    required Color color,
    double size = 13,
    bool bold = false,
    bool background = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: textStyle.copyWith(
          color: color,
          fontSize: size,
          fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    final topLeft = center - Offset(tp.width / 2, tp.height / 2);
    if (background) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          (topLeft & Size(tp.width, tp.height)).inflate(2),
          const Radius.circular(3),
        ),
        Paint()..color = colors.surface.withValues(alpha: 0.85),
      );
    }
    tp.paint(canvas, topLeft);
  }

  @override
  bool shouldRepaint(covariant FloorPlanPainter old) => true;
}
