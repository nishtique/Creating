import 'package:flutter_test/flutter_test.dart';
import 'package:floor_plan/lidar/lidar_scanner.dart';
import 'package:floor_plan/models/fixture.dart';
import 'package:floor_plan/models/room.dart';

Map<String, double> w(double x1, double z1, double x2, double z2) => {
  'x1': x1,
  'z1': z1,
  'x2': x2,
  'z2': z2,
  'height': 2.4,
};

void main() {
  test('scrambled, slightly overlapping scan walls become a clean rectangle', () {
    final room = roomFromScan('Scan', {
      'ceiling': 2.4,
      'walls': [
        w(0, 0, 4.02, 0), // top, overshoots the corner a little
        w(0, 3, 4, 3), // bottom, pointing the "wrong" way for the loop
        w(4, -0.01, 4, 3), // right
        w(0, 3, 0, 0), // left
      ],
      'openings': [
        {'type': 'door', 'x': 1.0, 'z': 3.0, 'width': 0.8, 'height': 2.0, 'sill': 0.0},
        {'type': 'window', 'x': 4.0, 'z': 1.5, 'width': 1.2, 'height': 1.0, 'sill': 0.9},
      ],
    });
    expect(room.walls, hasLength(4));
    expect(room.isClosed, isTrue);
    expect(room.floorArea, closeTo(12, 0.05));
    for (final wall in room.walls) {
      expect(wall.turn, 90);
    }
    expect(room.count(OpeningType.door), 1);
    expect(room.count(OpeningType.window), 1);
    final window = room.walls
        .expand((w) => w.openings)
        .firstWhere((o) => o.type == OpeningType.window);
    expect(window.offset, closeTo(0.9, 0.02));
    expect(window.sillHeight, 0.9);
    expect(room.warnings, isEmpty);
  });

  test('whole-house scan keeps rooms where they were scanned', () {
    final kitchen = box(0, 0, 6, 4, labels: ['kitchen', 'livingRoom'])
      ..['objects'] = [
        {'category': 'stove', 'x': 3.0, 'z': 3.7, 'width': 0.9, 'depth': 0.6, 'yaw': 0.0},
        {'category': 'oven', 'x': 3.0, 'z': 3.7, 'width': 0.6, 'depth': 0.6, 'yaw': 0.0},
        {'category': 'refrigerator', 'x': 0.4, 'z': 2.0, 'width': 0.9, 'depth': 0.7, 'yaw': 90.0},
        {'category': 'chair', 'x': 2.0, 'z': 2.0, 'width': 0.5, 'depth': 0.5, 'yaw': 0.0},
      ];
    final bath = box(6.1, 0, 8.1, 2.5, labels: ['bathroom'])
      ..['objects'] = [
        {'category': 'toilet', 'x': 7.0, 'z': 2.2, 'width': 0.4, 'depth': 0.65, 'yaw': 180.0},
        {'category': 'sink', 'x': 6.5, 'z': 0.3, 'width': 0.6, 'depth': 0.45, 'yaw': 0.0},
      ];
    final bed1 = box(0, 4.1, 3, 7.1, labels: ['bedroom']);
    final bed2 = box(3.1, 4.1, 6.5, 7.1, labels: ['bedroom']);
    final hall = box(6.6, 2.6, 8.1, 7.1);

    final rooms = roomsFromScan({
      'rooms': [kitchen, bath, bed1, bed2, hall],
    }, firstNumber: 3);
    expect(rooms.map((r) => r.name), ['Kitchen/Living', 'Bathroom', 'Bed 1', 'Bed 2', 'Room 7']);
    expect(rooms.map((r) => r.type), [
      RoomType.living,
      RoomType.wet,
      RoomType.bedroom,
      RoomType.bedroom,
      RoomType.living,
    ]);

    // Each room's corners land back where they were scanned.
    bool hasCorner(Room r, Offset p) => r.placedCorners.any((c) => (c - p).distance < 0.01);
    expect(hasCorner(rooms[0], const Offset(6, 4)), isTrue);
    expect(hasCorner(rooms[1], const Offset(6.1, 0)), isTrue);
    expect(hasCorner(rooms[3], const Offset(6.5, 7.1)), isTrue);

    // Fixtures: one cooktop (oven merged), fridge, no chair; basin in the bathroom.
    expect(rooms[0].fixtures.map((f) => f.type), [FixtureType.cooktop, FixtureType.fridge]);
    expect(rooms[1].fixtures.map((f) => f.type), [FixtureType.toilet, FixtureType.basin]);
    final toilet = rooms[1].fixtures.first;
    final world = rooms[1].place(toilet.position);
    expect(world.dx, closeTo(7.0, 1e-6));
    expect(world.dy, closeTo(2.2, 1e-6));
  });

  test('section labels become room names', () {
    expect(scannedRoomName(['bathroom']), 'Bathroom');
    expect(scannedRoomName(['kitchen', 'diningRoom']), 'Kitchen/Dining');
    expect(scannedRoomName(['unidentified']), isNull);
  });

  test('counter-clockwise scan is flipped to clockwise', () {
    final room = roomFromScan('Scan', {
      'walls': [w(0, 0, 0, 3), w(0, 3, 5, 3), w(5, 3, 5, 0), w(5, 0, 0, 0)],
    });
    expect(room.floorArea, closeTo(15, 1e-6));
    expect(room.walls.every((x) => x.turn == 90), isTrue);
  });
}

Map<String, dynamic> box(double x0, double z0, double x1, double z1, {List<String>? labels}) => {
  'labels': labels ?? <String>[],
  'walls': [w(x0, z0, x1, z0), w(x1, z0, x1, z1), w(x1, z1, x0, z1), w(x0, z1, x0, z0)],
};
