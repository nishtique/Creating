import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:floor_plan/data/project_store.dart';
import 'package:floor_plan/export/plan_export.dart';
import 'package:floor_plan/laser/laser_service.dart';
import 'package:floor_plan/lidar/lidar_scanner.dart';
import 'package:floor_plan/models/fixture.dart';
import 'package:floor_plan/models/room.dart';
import 'package:floor_plan/models/snap.dart';
import 'package:floor_plan/ui/home_screen.dart';
import 'package:floor_plan/ui/house_plan_painter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('room type is guessed from the name', () {
    expect(Room(name: 'Bed 2').type, RoomType.bedroom);
    expect(Room(name: 'Master Bed').type, RoomType.bedroom);
    expect(Room(name: 'Ensuite').type, RoomType.wet);
    expect(Room(name: "L'dry").type, RoomType.wet);
    expect(Room(name: 'W.I.R').type, RoomType.storage);
    expect(Room(name: 'Garage').type, RoomType.garage);
    expect(Room(name: 'Deck').type, RoomType.outdoor);
    expect(Room(name: 'Kitchen/Living').type, RoomType.living);
  });

  test('size label follows rotation on the house plan', () {
    final r = Room.rectangle('Bed', 3.2, 4.0);
    expect(r.boundingSize.width, closeTo(3.2, 1e-9));
    r.rotation = 90;
    expect(r.boundingSize.width, closeTo(4.0, 1e-9));
    expect(r.boundingSize.height, closeTo(3.2, 1e-9));
    // place/unplace round trip
    r
      ..x = 2
      ..y = 5;
    final p = r.place(const Offset(1, 2));
    final back = r.unplace(p);
    expect(back.dx, closeTo(1, 1e-9));
    expect(back.dy, closeTo(2, 1e-9));
  });

  test('rooms snap back to back with one wall between them', () {
    final a = Room.rectangle('Living', 5, 4);
    final b = Room.rectangle('Bed', 3, 3)
      ..x =
          5.25 // 25 cm to the right of the living room's wall
      ..y = 0.1;
    final s = snapOffset(b, [a, b], wallGap: wallThickness);
    expect(b.x + s.dx, closeTo(5 + wallThickness, 1e-9));
    expect(b.y + s.dy, closeTo(0, 1e-9)); // tops line up
  });

  test('far away rooms do not snap', () {
    final a = Room.rectangle('Living', 5, 4);
    final b = Room.rectangle('Bed', 3, 3)..x = 9;
    expect(snapOffset(b, [a, b], wallGap: wallThickness), Offset.zero);
  });

  test('fixtures and placement survive saving', () {
    final r = Room.rectangle('Bath', 2, 2.4)
      ..x = 3
      ..rotation = 90
      ..type = RoomType.wet;
    r.fixtures.add(Fixture(type: FixtureType.bath, position: const Offset(1, 0.4), rotation: 180));
    final back = Room.fromJson(r.toJson());
    expect(back.x, 3);
    expect(back.rotation, 90);
    expect(back.type, RoomType.wet);
    expect(back.fixtures.single.type, FixtureType.bath);
    expect(back.fixtures.single.width, 1.7);
    expect(back.fixtures.single.rotation, 180);
  });

  testWidgets('finished plan renders to a print-size PNG', (tester) async {
    final rooms = [
      Room.rectangle('Kitchen/Living', 8.6, 5.5)
        ..walls[0].openings.add(
          Opening(type: OpeningType.slidingDoor, offset: 4, width: 2.4, height: 2.1),
        ),
      Room.rectangle('Bed 2', 3.2, 3.2)..x = 8.6 + wallThickness,
      Room.rectangle('Garage', 6.1, 5.5)
        ..y = 5.5 + wallThickness
        ..fixtures.add(Fixture(type: FixtureType.car, position: const Offset(3, 1.5))),
    ];
    final Uint8List? png = await tester.runAsync(
      () => renderPlanPng(rooms, title: '1 Test St', northAngle: 0, size: const Size(800, 566)),
    );
    expect(png, isNotNull);
    expect(png!.sublist(1, 4), [0x50, 0x4E, 0x47]); // "PNG"

    final Uint8List? jpg = await tester.runAsync(
      () => renderPlanJpeg(rooms, title: '1 Test St', northAngle: 0, size: const Size(800, 566)),
    );
    expect(jpg!.sublist(0, 3), [0xFF, 0xD8, 0xFF]); // JPEG marker
  });

  test('export file names come from the address', () {
    expect(
      fileBaseName('15A Clubpoint Drive, Chirnside Park'),
      '15A-Clubpoint-Drive-Chirnside-Park',
    );
    expect(fileBaseName(''), 'floor-plan');
  });

  testWidgets('house screen shows rooms and their sizes', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1366, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final store = ProjectStore()
      ..address = '1 Test St'
      ..addRoom(Room.rectangle('Bed 2', 3.2, 3.3));
    await tester.pumpWidget(
      MaterialApp(
        home: HomeScreen(store: store, laser: LaserService(), lidar: LidarScanner()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('1 Test St'), findsOneWidget);
    expect(find.text('Bed 2'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
  });
}
