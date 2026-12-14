import 'dart:math' as math;
import 'dart:ui' show Offset;

/// Kinds of openings that can be placed in a wall.
enum OpeningType { door, window, opening, slidingDoor, garageDoor }

extension OpeningTypeLabel on OpeningType {
  String get label => switch (this) {
    OpeningType.door => 'Door',
    OpeningType.window => 'Window',
    OpeningType.opening => 'Opening',
    OpeningType.slidingDoor => 'Sliding door',
    OpeningType.garageDoor => 'Garage door',
  };

  bool get isDoor =>
      this == OpeningType.door || this == OpeningType.slidingDoor || this == OpeningType.garageDoor;

  /// Sensible starting sizes in metres.
  double get defaultWidth => switch (this) {
    OpeningType.door => 0.82,
    OpeningType.window => 1.2,
    OpeningType.opening => 0.9,
    OpeningType.slidingDoor => 2.4,
    OpeningType.garageDoor => 4.8,
  };

  double get defaultHeight => switch (this) {
    OpeningType.door => 2.04,
    OpeningType.window => 1.2,
    OpeningType.opening => 2.04,
    OpeningType.slidingDoor => 2.1,
    OpeningType.garageDoor => 2.1,
  };

  double get defaultSill => switch (this) {
    OpeningType.window => 0.9,
    _ => 0.0,
  };
}

/// A door, window or plain opening sitting in a wall.
///
/// All distances are in metres. [offset] is measured along the wall from the
/// wall's start corner to the near edge of the opening.
class Opening {
  Opening({
    required this.type,
    required this.offset,
    required this.width,
    required this.height,
    this.sillHeight = 0,
    this.hingeAtStart = true,
    this.swingIn = true,
  });

  OpeningType type;
  double offset;
  double width;
  double height;
  double sillHeight;

  /// Door only: hinge on the side nearest the wall's start corner.
  bool hingeAtStart;

  /// Door only: swings into the room (false = swings out).
  bool swingIn;

  double get area => width * height;

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'offset': offset,
    'width': width,
    'height': height,
    'sill': sillHeight,
    'hingeAtStart': hingeAtStart,
    'swingIn': swingIn,
  };

  factory Opening.fromJson(Map<String, dynamic> j) => Opening(
    type: OpeningType.values.byName(j['type'] as String),
    offset: (j['offset'] as num).toDouble(),
    width: (j['width'] as num).toDouble(),
    height: (j['height'] as num).toDouble(),
    sillHeight: (j['sill'] as num? ?? 0).toDouble(),
    hingeAtStart: j['hingeAtStart'] as bool? ?? true,
    swingIn: j['swingIn'] as bool? ?? true,
  );
}

/// One straight wall of a room, traced in order around the room.
///
/// [turn] is the angle in degrees the next wall turns at this wall's end.
/// Positive is a right (clockwise) turn, so a rectangular room traced
/// clockwise is four walls each with `turn = 90`.
class Wall {
  Wall({required this.length, this.turn = 90, List<Opening>? openings}) : openings = openings ?? [];

  double length;
  double turn;
  final List<Opening> openings;

  Map<String, dynamic> toJson() => {
    'length': length,
    'turn': turn,
    'openings': openings.map((o) => o.toJson()).toList(),
  };

  factory Wall.fromJson(Map<String, dynamic> j) => Wall(
    length: (j['length'] as num).toDouble(),
    turn: (j['turn'] as num? ?? 90).toDouble(),
    openings: [
      for (final o in (j['openings'] as List? ?? const []))
        Opening.fromJson(Map<String, dynamic>.from(o as Map)),
    ],
  );
}

/// A room traced as a chain of walls.
class Room {
  Room({required this.name, this.ceilingHeight = 2.4, List<Wall>? walls}) : walls = walls ?? [];

  String name;
  double ceilingHeight;
  final List<Wall> walls;

  /// Corner positions in metres, starting at the origin with the first wall
  /// running along +x. Screen convention: y grows downward, so a positive
  /// (right) turn rotates clockwise on screen. Contains `walls.length + 1`
  /// points; the last is where the final wall ends.
  List<Offset> get corners {
    final pts = <Offset>[Offset.zero];
    var heading = 0.0;
    var p = Offset.zero;
    for (final w in walls) {
      p = p + Offset(math.cos(heading), math.sin(heading)) * w.length;
      pts.add(p);
      heading += w.turn * math.pi / 180;
    }
    return pts;
  }

  /// Distance between the end of the last wall and the start of the first.
  /// Zero for a perfectly closed room.
  double get closureGap {
    if (walls.isEmpty) return 0;
    return corners.last.distance;
  }

  /// True when the walls form a closed loop (within 2 cm).
  bool get isClosed => walls.length >= 3 && closureGap < 0.02;

  /// Floor area in square metres (shoelace formula). If the loop isn't quite
  /// closed the polygon is closed with a straight line back to the start.
  double get floorArea {
    if (walls.length < 2) return 0;
    final pts = corners.sublist(0, walls.length);
    if (!isClosed) pts.add(corners.last);
    return polygonArea(pts).abs();
  }

  double get perimeter => walls.fold(0.0, (s, w) => s + w.length);

  double get openingsArea =>
      walls.fold(0.0, (s, w) => s + w.openings.fold(0.0, (t, o) => t + o.area));

  /// Wall surface (e.g. for paint or plasterboard) with openings removed.
  double get netWallArea => math.max(0, perimeter * ceilingHeight - openingsArea);

  int get doorCount => walls.fold(0, (s, w) => s + w.openings.where((o) => o.type.isDoor).length);

  int count(OpeningType t) =>
      walls.fold(0, (s, w) => s + w.openings.where((o) => o.type == t).length);

  /// Rough check that each opening fits within its wall.
  List<String> get warnings {
    final out = <String>[];
    for (var i = 0; i < walls.length; i++) {
      for (final o in walls[i].openings) {
        if (o.offset < 0 || o.offset + o.width > walls[i].length + 1e-6) {
          out.add('${o.type.label} on wall ${i + 1} does not fit inside the wall.');
        }
      }
    }
    if (walls.length >= 3 && !isClosed) {
      out.add('Walls do not close: ${(closureGap * 100).toStringAsFixed(0)} cm gap.');
    }
    return out;
  }

  /// Fills in a rectangle from two measurements.
  factory Room.rectangle(String name, double length, double width) => Room(
    name: name,
    walls: [
      Wall(length: length),
      Wall(length: width),
      Wall(length: length),
      Wall(length: width),
    ],
  );

  Map<String, dynamic> toJson() => {
    'name': name,
    'ceiling': ceilingHeight,
    'walls': walls.map((w) => w.toJson()).toList(),
  };

  factory Room.fromJson(Map<String, dynamic> j) => Room(
    name: j['name'] as String,
    ceilingHeight: (j['ceiling'] as num? ?? 2.4).toDouble(),
    walls: [
      for (final w in (j['walls'] as List? ?? const []))
        Wall.fromJson(Map<String, dynamic>.from(w as Map)),
    ],
  );
}

/// Signed polygon area; positive when the points run clockwise on screen
/// (y down).
double polygonArea(List<Offset> pts) {
  var a = 0.0;
  for (var i = 0; i < pts.length; i++) {
    final p = pts[i];
    final q = pts[(i + 1) % pts.length];
    a += p.dx * q.dy - q.dx * p.dy;
  }
  return a / 2;
}

/// Standard ray-casting point-in-polygon test.
bool pointInPolygon(Offset p, List<Offset> poly) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final a = poly[i];
    final b = poly[j];
    if ((a.dy > p.dy) != (b.dy > p.dy) &&
        p.dx < (b.dx - a.dx) * (p.dy - a.dy) / (b.dy - a.dy) + a.dx) {
      inside = !inside;
    }
  }
  return inside;
}
