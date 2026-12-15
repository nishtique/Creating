import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:floor_plan/data/project_store.dart';
import 'package:floor_plan/laser/laser_service.dart';
import 'package:floor_plan/models/room.dart';
import 'package:floor_plan/ui/room_editor_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('laser readings fill walls one after another', (tester) async {
    SharedPreferences.setMockInitialValues({});
    tester.view.physicalSize = const Size(1366, 1024); // iPad landscape
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final store = ProjectStore();
    final laser = LaserService();
    final room = Room(name: 'Lounge');
    store.addRoom(room);

    await tester.pumpWidget(
      MaterialApp(
        home: RoomEditorScreen(room: room, store: store, laser: laser),
      ),
    );
    await tester.pumpAndSettle();

    // First wall's length is the target on a new room.
    laser.simulate(4.0);
    await tester.pumpAndSettle();
    laser.simulate(3.0);
    await tester.pumpAndSettle();
    expect(room.walls[0].length, 4.0);
    expect(room.walls[1].length, 3.0);

    await tester.tap(find.text('Make rectangle'));
    await tester.pumpAndSettle();
    expect(room.walls, hasLength(4));
    expect(room.floorArea, closeTo(12, 1e-9));
    expect(find.text('12.00 m²'), findsWidgets);

    // Add a window to wall 1; its sheet opens with width as the laser target.
    await tester.tap(find.widgetWithText(ActionChip, 'Window').first);
    await tester.pumpAndSettle();
    laser.simulate(1.5);
    await tester.pumpAndSettle();
    final o = room.walls[0].openings.single;
    expect(o.type, OpeningType.window);
    expect(o.width, 1.5);
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Window 1.50 m × 1.20 m'), findsOneWidget);
  });
}
