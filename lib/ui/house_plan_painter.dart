import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/room.dart';
import 'fixture_painter.dart';

/// Wall thickness drawn around each room, in metres. Rooms are measured
/// inside the walls, so adjoining rooms sit this far apart and share one wall.
const double wallThickness = 0.11;

const String defaultDisclaimer =
    'Scale in metres. Indicative only. Dimensions are approximate. All information contained '
    'herein is gathered from sources we believe to be reliable. However we cannot guarantee its '
    'accuracy and interested persons should rely on their own enquiries.';

/// Maps house-plan metres to the canvas, leaving room for the footer.
class HouseLayout {
  HouseLayout(this.rooms, this.size, {this.footer = true}) {
    footerHeight = footer ? math.max(110.0, size.height * 0.17) : 0;
    final pts = [for (final r in rooms) ...r.placedCorners];
    final area = Rect.fromLTWH(
      0,
      0,
      size.width,
      size.height - footerHeight,
    ).deflate(math.max(24.0, size.shortestSide * 0.05));
    if (pts.length < 2) {
      scale = 40;
      origin = area.center;
      return;
    }
    var minX = pts.first.dx, maxX = minX, minY = pts.first.dy, maxY = minY;
    for (final p in pts) {
      minX = math.min(minX, p.dx);
      maxX = math.max(maxX, p.dx);
      minY = math.min(minY, p.dy);
      maxY = math.max(maxY, p.dy);
    }
    minX -= wallThickness;
    minY -= wallThickness;
    maxX += wallThickness;
    maxY += wallThickness;
    final w = math.max(maxX - minX, 1.0), h = math.max(maxY - minY, 1.0);
    scale = math.min(area.width / w, area.height / h).clamp(2.0, 400.0);
    origin = Offset(
      area.left + (area.width - w * scale) / 2 - minX * scale,
      area.top + (area.height - h * scale) / 2 - minY * scale,
    );
  }

  final List<Room> rooms;
  final Size size;
  final bool footer;
  late final double footerHeight;
  late final double scale;
  late final Offset origin;

  Offset toScreen(Offset m) => origin + m * scale;
  Offset toPlan(Offset px) => (px - origin) / scale;

  /// Index of the room under [px], or null.
  int? roomAt(Offset px) {
    final p = toPlan(px);
    for (var i = rooms.length - 1; i >= 0; i--) {
      final r = rooms[i];
      if (r.walls.length >= 3 && pointInPolygon(r.unplace(p), r.outline)) return i;
    }
    return null;
  }
}

/// The finished, print-style plan of the whole house.
class HousePlanPainter extends CustomPainter {
  HousePlanPainter({
    required this.rooms,
    this.title = '',
    this.northAngle = 0,
    this.selectedRoom,
    this.footer = true,
    this.textStyle = const TextStyle(),
  });

  final List<Room> rooms;
  final String title;
  final double northAngle;
  final int? selectedRoom;
  final bool footer;
  final TextStyle textStyle;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.white);
    final l = HouseLayout(rooms, size, footer: footer);
    final px = 1 / l.scale;

    canvas.save();
    canvas.translate(l.origin.dx, l.origin.dy);
    canvas.scale(l.scale);

    final walled = rooms.where((r) => r.walls.length >= 3 && r.type.hasWalls).toList();
    final outdoor = rooms.where((r) => r.walls.length >= 3 && !r.type.hasWalls).toList();

    // 1. Outdoor areas, then room floors.
    for (final r in [...outdoor, ...walled]) {
      final path = Path()..addPolygon(r.outline.map(r.place).toList(), true);
      canvas.drawPath(path, Paint()..color = r.type.fill);
      if (!r.type.hasWalls) {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = px
            ..color = Colors.black,
        );
      }
    }

    // 2. Walls: a band just outside each room's measured outline.
    final black = Paint()..color = Colors.black;
    final shapes = <Room, _RoomShape>{for (final r in walled) r: _RoomShape(r)};
    for (final s in shapes.values) {
      canvas.drawPath(s.band, black);
    }
    // Outside walls are drawn twice as thick, like a real plan.
    for (final s in shapes.values) {
      for (var i = 0; i < s.inner.length; i++) {
        _exteriorRuns(canvas, s, i, walled, black);
      }
    }

    // 3. Doors and windows cut through the walls.
    for (final s in shapes.values) {
      for (var i = 0; i < s.room.walls.length && i < s.inner.length; i++) {
        for (final o in s.room.walls[i].openings) {
          _opening(canvas, s, i, o, walled, px);
        }
      }
    }

    // 4. Fixtures.
    for (final r in rooms) {
      canvas.save();
      canvas.translate(r.x, r.y);
      canvas.rotate(r.rotation * math.pi / 180);
      for (final f in r.fixtures) {
        paintFixture(canvas, f, px);
      }
      canvas.restore();
    }

    // 5. Selection outline.
    if (selectedRoom != null && selectedRoom! < rooms.length) {
      final r = rooms[selectedRoom!];
      if (r.walls.length >= 2) {
        canvas.drawPath(
          Path()..addPolygon(r.outline.map(r.place).toList(), true),
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3 * px
            ..color = const Color(0xFF1565C0),
        );
      }
    }
    canvas.restore();

    // 6. Room names and sizes (screen space so text stays crisp).
    final nameSize = (l.scale * 0.3).clamp(8.0, 30.0);
    for (final r in rooms) {
      if (r.walls.length < 3) continue;
      final at = l.toScreen(r.place(r.centre));
      final bs = r.boundingSize;
      final lines = r.name.toUpperCase().replaceAll('/', '/\n').split('\n');
      if (r.type.showsSize) {
        lines.add('${bs.width.toStringAsFixed(1)} x ${bs.height.toStringAsFixed(1)}m');
      }
      final small = r.type == RoomType.storage;
      _textBlock(canvas, lines, at, small ? nameSize * 0.75 : nameSize);
    }

    if (footer) _footer(canvas, size, l);
  }

  void _opening(Canvas canvas, _RoomShape s, int i, Opening o, List<Room> walled, double px) {
    final r = s.room;
    final a = s.inner[i], b = s.inner[(i + 1) % s.inner.length];
    final len = (b - a).distance;
    if (len == 0) return;
    final d = (b - a) / len;
    final out = s.outward(i);
    final start = o.offset.clamp(0.0, len);
    final end = (o.offset + o.width).clamp(0.0, len);
    if (end <= start) return;
    final p1 = a + d * start, p2 = a + d * end;

    // Does another room sit on the far side of this wall?
    final probe = (p1 + p2) / 2 + out * (wallThickness * 2.5);
    final shared = _insideOther(probe, r, walled);
    // Shared walls: cut through the neighbour's band too. Outside walls are
    // drawn double thickness.
    final depth = wallThickness * 2 + 0.01;
    final cut = Path()
      ..addPolygon([p1 - out * 0.005, p2 - out * 0.005, p2 + out * depth, p1 + out * depth], true);
    final thin = Paint()
      ..color = Colors.black
      ..style = PaintingStyle.stroke
      ..strokeWidth = px;

    switch (o.type) {
      case OpeningType.window:
        canvas.drawPath(cut, Paint()..color = Colors.white);
        final wt = shared ? wallThickness : wallThickness * 2;
        for (final k in [0.0, wt * 0.5, wt]) {
          canvas.drawLine(p1 + out * k, p2 + out * k, thin);
        }
        canvas.drawLine(p1, p1 + out * wt, thin);
        canvas.drawLine(p2, p2 + out * wt, thin);
      case OpeningType.door:
        canvas.drawPath(cut, Paint()..color = r.type.fill);
        final hinge = o.hingeAtStart ? p1 : p2;
        final free = o.hingeAtStart ? p2 : p1;
        final side = o.swingIn ? -out : out;
        final base = o.swingIn ? Offset.zero : out * depth;
        final h = hinge + base, f = free + base;
        final leaf = h + side * o.width;
        final swing = Path()
          ..moveTo(h.dx, h.dy)
          ..lineTo(f.dx, f.dy)
          ..arcToPoint(leaf, radius: Radius.circular(o.width), clockwise: _clockwise(h, f, leaf))
          ..close();
        canvas.drawPath(swing, Paint()..color = r.type.fill.withValues(alpha: 0.6));
        canvas.drawLine(h, leaf, thin..strokeWidth = 1.5 * px);
        canvas.drawPath(
          Path()
            ..moveTo(f.dx, f.dy)
            ..arcToPoint(leaf, radius: Radius.circular(o.width), clockwise: _clockwise(h, f, leaf)),
          thin..strokeWidth = px,
        );
      case OpeningType.slidingDoor:
        canvas.drawPath(cut, Paint()..color = Colors.white);
        final m = (p1 + p2) / 2;
        final overlap = d * (o.width * 0.05);
        final wt = shared ? wallThickness : wallThickness * 2;
        final t1 = out * (wt * 0.35), t2 = out * (wt * 0.65);
        canvas.drawLine(p1 + t1, m + overlap + t1, thin);
        canvas.drawLine(m - overlap + t2, p2 + t2, thin);
        canvas.drawLine(p1, p1 + out * wt, thin);
        canvas.drawLine(p2, p2 + out * wt, thin);
        // Arrow showing which way the panel slides, just inside the room.
        final arrowY = -out * 0.12;
        final from = m + d * (o.width * 0.25) + arrowY;
        final to = m - d * (o.width * 0.25) + arrowY;
        _arrow(canvas, from, to, px);
      case OpeningType.garageDoor:
        canvas.drawPath(cut, Paint()..color = Colors.white);
        final panel = Path()
          ..addPolygon([p1 - out * 0.06, p2 - out * 0.06, p2 + out * 0.04, p1 + out * 0.04], true);
        canvas.drawPath(panel, Paint()..color = const Color(0xFFEDEDED));
        canvas.drawPath(panel, thin);
      case OpeningType.opening:
        canvas.drawPath(cut, Paint()..color = r.type.fill);
    }
  }

  /// True if [p] (plan metres) is inside some room other than [r].
  bool _insideOther(Offset p, Room r, List<Room> walled) =>
      walled.any((o) => o != r && pointInPolygon(o.unplace(p), o.outline));

  void _exteriorRuns(Canvas canvas, _RoomShape s, int i, List<Room> walled, Paint paint) {
    final a = s.inner[i], b = s.inner[(i + 1) % s.inner.length];
    final len = (b - a).distance;
    if (len == 0) return;
    final d = (b - a) / len;
    final out = s.outward(i);
    const step = 0.05;
    double? runStart;
    void flush(double end) {
      if (runStart == null) return;
      // Extend into the corners so neighbouring runs meet squarely.
      // Only where the corner itself is outside, or stubs poke into rooms.
      bool cornerOutside(Offset corner, Offset along) => !_insideOther(
        corner + along * (wallThickness * 1.5) + out * (wallThickness * 1.5),
        s.room,
        walled,
      );
      final s0 = runStart! <= 0 && cornerOutside(a, -d) ? -wallThickness * 2 : runStart!;
      final e0 = end >= len && cornerOutside(b, d) ? len + wallThickness * 2 : end;
      canvas.drawPath(
        Path()..addPolygon([
          a + d * s0 + out * wallThickness * 0.95,
          a + d * e0 + out * wallThickness * 0.95,
          a + d * e0 + out * wallThickness * 2,
          a + d * s0 + out * wallThickness * 2,
        ], true),
        paint,
      );
      runStart = null;
    }

    for (var t = 0.0; t <= len + 1e-9; t += step) {
      final probe = a + d * t + out * (wallThickness * 2.5);
      final exterior = !_insideOther(probe, s.room, walled);
      if (exterior) {
        runStart ??= t;
      } else {
        flush(t);
      }
    }
    flush(len);
  }

  bool _clockwise(Offset centre, Offset from, Offset to) {
    final a = from - centre, b = to - centre;
    return a.dx * b.dy - a.dy * b.dx > 0;
  }

  void _arrow(Canvas canvas, Offset from, Offset to, double px) {
    final p = Paint()
      ..color = Colors.black
      ..strokeWidth = px;
    canvas.drawLine(from, to, p);
    final d = (to - from) / (to - from).distance;
    final n = Offset(-d.dy, d.dx);
    final head = Path()
      ..moveTo(to.dx, to.dy)
      ..lineTo((to - d * 0.12 + n * 0.04).dx, (to - d * 0.12 + n * 0.04).dy)
      ..lineTo((to - d * 0.12 - n * 0.04).dx, (to - d * 0.12 - n * 0.04).dy)
      ..close();
    canvas.drawPath(head, Paint()..color = Colors.black);
  }

  TextPainter _tp(String s, double size, {FontWeight? weight}) => TextPainter(
    text: TextSpan(
      text: s,
      style: textStyle.copyWith(
        color: Colors.black,
        fontSize: size,
        fontWeight: weight,
        height: 1.15,
      ),
    ),
    textAlign: TextAlign.center,
    textDirection: TextDirection.ltr,
  )..layout();

  void _textBlock(Canvas canvas, List<String> lines, Offset centre, double size) {
    final tps = [for (final s in lines) _tp(s, size)];
    final total = tps.fold(0.0, (h, t) => h + t.height);
    var y = centre.dy - total / 2;
    for (final t in tps) {
      t.paint(canvas, Offset(centre.dx - t.width / 2, y));
      y += t.height;
    }
  }

  void _footer(Canvas canvas, Size size, HouseLayout l) {
    final top = size.height - l.footerHeight;
    final left = size.width * 0.06;
    final right = size.width * 0.94;
    final unit = l.footerHeight / 110;
    final line = Paint()
      ..color = Colors.black
      ..strokeWidth = 1;

    // Scale bar: 0 to 5 m.
    final barY = top + 22 * unit;
    final metre = l.scale;
    canvas.drawLine(Offset(left, barY), Offset(left + metre * 5, barY), line);
    for (var m = 0; m <= 5; m++) {
      final x = left + metre * m;
      canvas.drawLine(Offset(x, barY), Offset(x, barY - 6 * unit), line);
      final t = _tp('$m', 9 * unit);
      t.paint(canvas, Offset(x - t.width / 2, barY - 6 * unit - t.height));
    }

    // Disclaimer.
    final disc = TextPainter(
      text: TextSpan(
        text: defaultDisclaimer,
        style: textStyle.copyWith(color: Colors.black, fontSize: 8 * unit),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: (right - left) * 0.62);
    disc.paint(canvas, Offset(left, barY + 6 * unit));

    // Rule and title.
    final ruleY = top + 68 * unit;
    canvas.drawLine(Offset(left, ruleY), Offset(right, ruleY), line..strokeWidth = 1.5);
    if (title.isNotEmpty) {
      final t = TextPainter(
        text: TextSpan(
          text: title,
          style: textStyle.copyWith(color: Colors.black, fontSize: 22 * unit),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: right - left);
      t.paint(canvas, Offset(left, ruleY + 6 * unit));
    }

    // North arrow in a box.
    final boxSize = 58 * unit;
    final box = Rect.fromLTWH(right - boxSize, ruleY - boxSize - 4 * unit, boxSize, boxSize);
    canvas.drawRect(
      box,
      Paint()
        ..style = PaintingStyle.stroke
        ..color = Colors.black,
    );
    final c = box.center;
    final rad = boxSize * 0.38;
    canvas.drawCircle(
      c,
      rad,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 * unit,
    );
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(northAngle * math.pi / 180);
    final roof = Path()
      ..moveTo(-rad * 0.8, rad * 0.05)
      ..lineTo(0, -rad * 0.75)
      ..lineTo(rad * 0.8, rad * 0.05)
      ..lineTo(rad * 0.62, rad * 0.05)
      ..lineTo(0, -rad * 0.52)
      ..lineTo(-rad * 0.62, rad * 0.05)
      ..close();
    canvas.drawPath(roof, Paint()..color = Colors.black);
    final n = _tp('N', rad * 0.85, weight: FontWeight.bold);
    n.paint(canvas, Offset(-n.width / 2, rad * 0.05));
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant HousePlanPainter old) => true;
}

/// A room's inner outline and the wall band around it, in plan metres.
class _RoomShape {
  _RoomShape(this.room) {
    inner = room.outline.map(room.place).toList();
    final n = inner.length;
    final sign = polygonArea(inner) >= 0 ? 1.0 : -1.0;
    _out = [
      for (var i = 0; i < n; i++)
        () {
          final d = inner[(i + 1) % n] - inner[i];
          final len = d.distance == 0 ? 1.0 : d.distance;
          // For a clockwise room (y down) this normal points out of the room.
          return Offset(d.dy, -d.dx) / len * sign;
        }(),
    ];
    final outer = <Offset>[];
    for (var i = 0; i < n; i++) {
      final prev = (i - 1 + n) % n;
      final a1 = inner[prev] + _out[prev] * wallThickness;
      final a2 = inner[i] + _out[prev] * wallThickness;
      final b1 = inner[i] + _out[i] * wallThickness;
      final b2 = inner[(i + 1) % n] + _out[i] * wallThickness;
      outer.add(_intersect(a1, a2, b1, b2) ?? b1);
    }
    band = Path()
      ..fillType = PathFillType.evenOdd
      ..addPolygon(outer, true)
      ..addPolygon(inner, true);
  }

  final Room room;
  late final List<Offset> inner;
  late final List<Offset> _out;
  late final Path band;

  Offset outward(int wall) => _out[wall];

  static Offset? _intersect(Offset p1, Offset p2, Offset q1, Offset q2) {
    final r = p2 - p1, s = q2 - q1;
    final denom = r.dx * s.dy - r.dy * s.dx;
    if (denom.abs() < 1e-9) return null;
    final t = ((q1 - p1).dx * s.dy - (q1 - p1).dy * s.dx) / denom;
    final p = p1 + r * t;
    // Very sharp corners would spike; fall back to a simple offset.
    if ((p - p2).distance > wallThickness * 4) return null;
    return p;
  }
}
