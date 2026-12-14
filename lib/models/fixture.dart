import 'dart:ui' show Offset;

/// Things drawn inside rooms on the finished plan.
enum FixtureType {
  bath,
  shower,
  toilet,
  basin,
  sink,
  cooktop,
  bench,
  island,
  fridge,
  trough,
  ac,
  car,
}

extension FixtureTypeInfo on FixtureType {
  String get label => switch (this) {
    FixtureType.bath => 'Bath',
    FixtureType.shower => 'Shower',
    FixtureType.toilet => 'Toilet',
    FixtureType.basin => 'Basin',
    FixtureType.sink => 'Kitchen sink',
    FixtureType.cooktop => 'Cooktop',
    FixtureType.bench => 'Bench',
    FixtureType.island => 'Island bench',
    FixtureType.fridge => 'Fridge',
    FixtureType.trough => 'Laundry trough',
    FixtureType.ac => 'Air conditioner',
    FixtureType.car => 'Car',
  };

  /// Default (width, depth) in metres.
  (double, double) get defaultSize => switch (this) {
    FixtureType.bath => (1.7, 0.75),
    FixtureType.shower => (0.9, 0.9),
    FixtureType.toilet => (0.4, 0.65),
    FixtureType.basin => (0.6, 0.45),
    FixtureType.sink => (0.9, 0.5),
    FixtureType.cooktop => (0.9, 0.6),
    FixtureType.bench => (2.0, 0.6),
    FixtureType.island => (2.4, 0.9),
    FixtureType.fridge => (0.9, 0.7),
    FixtureType.trough => (0.6, 0.5),
    FixtureType.ac => (0.8, 0.25),
    FixtureType.car => (4.6, 1.9),
  };
}

/// A fixture placed inside a room, in the room's own coordinates (metres).
/// [rotation] is in degrees clockwise; the fixture's "back" (e.g. a toilet
/// cistern) faces -y before rotation.
class Fixture {
  Fixture({
    required this.type,
    required this.position,
    double? width,
    double? depth,
    this.rotation = 0,
  }) : width = width ?? type.defaultSize.$1,
       depth = depth ?? type.defaultSize.$2;

  FixtureType type;
  Offset position;
  double width;
  double depth;
  double rotation;

  Map<String, dynamic> toJson() => {
    'type': type.name,
    'x': position.dx,
    'y': position.dy,
    'w': width,
    'd': depth,
    'r': rotation,
  };

  factory Fixture.fromJson(Map<String, dynamic> j) => Fixture(
    type: FixtureType.values.byName(j['type'] as String),
    position: Offset((j['x'] as num).toDouble(), (j['y'] as num).toDouble()),
    width: (j['w'] as num).toDouble(),
    depth: (j['d'] as num).toDouble(),
    rotation: (j['r'] as num? ?? 0).toDouble(),
  );
}
