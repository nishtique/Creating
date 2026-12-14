import 'package:flutter_test/flutter_test.dart';
import 'package:floor_plan/lidar/lidar_scanner.dart';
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

  test('counter-clockwise scan is flipped to clockwise', () {
    final room = roomFromScan('Scan', {
      'walls': [w(0, 0, 0, 3), w(0, 3, 5, 3), w(5, 3, 5, 0), w(5, 0, 0, 0)],
    });
    expect(room.floorArea, closeTo(15, 1e-6));
    expect(room.walls.every((x) => x.turn == 90), isTrue);
  });
}
