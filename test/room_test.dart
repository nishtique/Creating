import 'package:flutter_test/flutter_test.dart';
import 'package:floor_plan/models/room.dart';
import 'package:floor_plan/models/units.dart';

void main() {
  test('rectangle area, perimeter and closure', () {
    final r = Room.rectangle('Bed', 4, 3);
    expect(r.isClosed, isTrue);
    expect(r.floorArea, closeTo(12, 1e-9));
    expect(r.perimeter, closeTo(14, 1e-9));
  });

  test('L-shaped room area', () {
    // 5 x 4 with a 2 x 2 notch taken out of one corner = 16 m².
    final r = Room(
      name: 'L',
      walls: [
        Wall(length: 5),
        Wall(length: 2),
        Wall(length: 2, turn: -90),
        Wall(length: 2, turn: 90),
        Wall(length: 3),
        Wall(length: 4),
      ],
    );
    expect(r.isClosed, isTrue);
    expect(r.floorArea, closeTo(16, 1e-9));
  });

  test('open room reports gap and still estimates area', () {
    final r = Room(name: 'x', walls: [Wall(length: 4), Wall(length: 3), Wall(length: 3.8)]);
    expect(r.isClosed, isFalse);
    expect(r.closureGap, closeTo(3, 0.05));
    expect(r.warnings.any((w) => w.contains('do not close')), isTrue);
    expect(r.floorArea, greaterThan(0));
  });

  test('net wall area subtracts doors and windows', () {
    final r = Room.rectangle('Bed', 4, 3)..ceilingHeight = 2.5;
    r.walls[0].openings.add(Opening(type: OpeningType.door, offset: 0.5, width: 0.8, height: 2));
    r.walls[1].openings.add(Opening(type: OpeningType.window, offset: 1, width: 1, height: 1));
    expect(r.netWallArea, closeTo(14 * 2.5 - 1.6 - 1.0, 1e-9));
    expect(r.count(OpeningType.door), 1);
    expect(r.count(OpeningType.window), 1);
  });

  test('opening outside its wall is flagged', () {
    final r = Room.rectangle('Bed', 4, 3);
    r.walls[1].openings.add(Opening(type: OpeningType.window, offset: 2.5, width: 1, height: 1));
    expect(r.warnings.single, contains('Window on wall 2'));
  });

  test('json round trip keeps adjustable door settings', () {
    final r = Room.rectangle('Bed', 4, 3);
    r.walls[2].openings.add(
      Opening(
        type: OpeningType.door,
        offset: 1,
        width: 0.9,
        height: 2.1,
        hingeAtStart: false,
        swingIn: false,
      ),
    );
    final back = Room.fromJson(r.toJson());
    final o = back.walls[2].openings.single;
    expect(back.floorArea, closeTo(12, 1e-9));
    expect(o.hingeAtStart, isFalse);
    expect(o.swingIn, isFalse);
    expect(o.width, 0.9);
  });

  test('unit formatting', () {
    expect(Units.metric.length(3.456), '3.46 m');
    expect(Units.imperial.length(3.048), "10' 0\"");
    expect(Units.imperial.area(10), '107.6 ft²');
  });
}
