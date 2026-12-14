import 'package:material_ui/material_ui.dart';

import 'data/project_store.dart';
import 'laser/laser_service.dart';
import 'lidar/lidar_scanner.dart';
import 'ui/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = ProjectStore();
  await store.load();
  runApp(FloorPlanApp(store: store, laser: LaserService(), lidar: LidarScanner()));
}

class FloorPlanApp extends StatelessWidget {
  const FloorPlanApp({super.key, required this.store, required this.laser, required this.lidar});

  final ProjectStore store;
  final LaserService laser;
  final LidarScanner lidar;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Floor Plan',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: const Color(0xFF1565C0), useMaterial3: true),
      darkTheme: ThemeData(
        colorSchemeSeed: const Color(0xFF1565C0),
        brightness: Brightness.dark,
        useMaterial3: true,
      ),
      home: HomeScreen(store: store, laser: laser, lidar: lidar),
    );
  }
}
