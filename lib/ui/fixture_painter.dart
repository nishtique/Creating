import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../models/fixture.dart';

/// Draws one fixture. The canvas must already be transformed so that one
/// unit is one metre and the origin is the room's origin; [px] is the size
/// of one screen pixel in metres (for hairline strokes).
void paintFixture(Canvas canvas, Fixture f, double px, {bool selected = false}) {
  canvas.save();
  canvas.translate(f.position.dx, f.position.dy);
  canvas.rotate(f.rotation * math.pi / 180);
  final w = f.width, d = f.depth;
  final box = Rect.fromCenter(center: Offset.zero, width: w, height: d);
  final line = Paint()
    ..color = selected ? const Color(0xFF1565C0) : Colors.black
    ..style = PaintingStyle.stroke
    ..strokeWidth = (selected ? 2.0 : 1.2) * px;
  final white = Paint()..color = Colors.white;

  void rect(Rect r, {double radius = 0, Paint? fill}) {
    final rr = RRect.fromRectAndRadius(r, Radius.circular(radius));
    canvas.drawRRect(rr, fill ?? white);
    canvas.drawRRect(rr, line);
  }

  void text(String s, double size, {double angle = 0}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: Colors.black, fontSize: size),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    canvas.save();
    canvas.rotate(angle);
    tp.paint(canvas, Offset(-tp.width / 2, -tp.height / 2));
    canvas.restore();
  }

  switch (f.type) {
    case FixtureType.bath:
      rect(box, radius: 0.04);
      rect(box.deflate(math.min(w, d) * 0.1), radius: d * 0.35);
      canvas.drawCircle(Offset(w * 0.32, 0), 0.025, line);
    case FixtureType.shower:
      rect(box);
      final inner = box.deflate(0.05);
      canvas.drawRect(inner, line);
      final drain = Offset(0, d * 0.15);
      for (final c in [inner.topLeft, inner.topRight, inner.bottomLeft, inner.bottomRight]) {
        canvas.drawLine(drain, c, line);
      }
      canvas.drawCircle(drain, 0.02, line);
    case FixtureType.toilet:
      final tank = Rect.fromLTWH(-w / 2, -d / 2, w, d * 0.28);
      rect(tank, radius: 0.02);
      final bowl = Rect.fromLTWH(-w * 0.42, -d / 2 + d * 0.3, w * 0.84, d * 0.68);
      canvas.drawOval(bowl, white);
      canvas.drawOval(bowl, line);
    case FixtureType.basin:
      rect(box, radius: 0.02);
      final bowl = box.deflate(math.min(w, d) * 0.18);
      canvas.drawOval(bowl, line);
      canvas.drawCircle(Offset(0, -d * 0.3), 0.015, line);
    case FixtureType.sink:
      rect(box);
      final inset = d * 0.15;
      final half = (w - inset * 3) / 2;
      rect(Rect.fromLTWH(-w / 2 + inset, -d / 2 + inset, half, d - inset * 2), radius: 0.03);
      rect(Rect.fromLTWH(inset / 2, -d / 2 + inset, half, d - inset * 2), radius: 0.03);
    case FixtureType.cooktop:
      rect(box);
      final burners = Rect.fromCenter(center: Offset.zero, width: w * 0.6, height: d * 0.7);
      rect(burners);
      for (var i = 0; i < 3; i++) {
        for (var j = 0; j < 2; j++) {
          final cx = burners.left + burners.width * (i + 0.5) / 3;
          final cy = burners.top + burners.height * (j + 0.5) / 2;
          canvas.drawCircle(Offset(cx, cy), math.min(burners.width / 7, burners.height / 5), line);
        }
      }
    case FixtureType.bench:
    case FixtureType.island:
      rect(box);
    case FixtureType.fridge:
      rect(box);
      text('F', d * 0.5);
    case FixtureType.trough:
      rect(box);
      rect(box.deflate(math.min(w, d) * 0.15), radius: 0.03);
      canvas.drawCircle(Offset.zero, 0.02, line);
    case FixtureType.ac:
      rect(box);
      text('AC', d * 0.6);
    case FixtureType.car:
      _car(canvas, w, d, line);
  }
  canvas.restore();
}

/// A simple top-down car, nose pointing +x.
void _car(Canvas canvas, double w, double d, Paint line) {
  final body = RRect.fromRectAndCorners(
    Rect.fromCenter(center: Offset.zero, width: w, height: d * 0.9),
    topLeft: Radius.elliptical(w * 0.12, d * 0.3),
    bottomLeft: Radius.elliptical(w * 0.12, d * 0.3),
    topRight: Radius.elliptical(w * 0.2, d * 0.45),
    bottomRight: Radius.elliptical(w * 0.2, d * 0.45),
  );
  // Wheels and mirrors peeking out.
  final dark = Paint()..color = const Color(0xFF8B0000);
  for (final x in [-w * 0.3, w * 0.28]) {
    for (final y in [-d * 0.47, d * 0.47]) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromCenter(center: Offset(x, y), width: w * 0.14, height: d * 0.08),
          Radius.circular(d * 0.03),
        ),
        dark,
      );
    }
  }
  canvas.drawRRect(body, Paint()..color = const Color(0xFFE41B13));
  canvas.drawRRect(body, line);
  final glass = Paint()..color = const Color(0xFFE6E0F5);
  // Cabin: rear window, roof, windscreen.
  final cabin = RRect.fromRectAndRadius(
    Rect.fromLTWH(-w * 0.32, -d * 0.33, w * 0.5, d * 0.66),
    Radius.circular(d * 0.12),
  );
  canvas.drawRRect(cabin, glass);
  canvas.drawRRect(cabin, line);
  canvas.drawRRect(
    RRect.fromRectAndRadius(
      Rect.fromLTWH(-w * 0.22, -d * 0.26, w * 0.32, d * 0.52),
      Radius.circular(d * 0.08),
    ),
    Paint()..color = const Color(0xFFE41B13),
  );
  canvas.drawLine(Offset(-w * 0.43, -d * 0.12), Offset(-w * 0.43, d * 0.12), line);
}
