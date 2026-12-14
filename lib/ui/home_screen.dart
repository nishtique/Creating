import 'package:material_ui/material_ui.dart';

import '../data/project_store.dart';
import '../laser/laser_service.dart';
import '../lidar/lidar_scanner.dart';
import '../models/room.dart';
import '../models/units.dart';
import 'floor_plan_painter.dart';
import 'laser_button.dart';
import 'room_editor_screen.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.store, required this.laser, required this.lidar});
  final ProjectStore store;
  final LaserService laser;
  final LidarScanner lidar;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  bool _lidarSupported = false;

  @override
  void initState() {
    super.initState();
    widget.lidar.isSupported().then((v) {
      if (mounted) setState(() => _lidarSupported = v);
    });
  }

  ProjectStore get store => widget.store;

  void _open(Room r) => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => RoomEditorScreen(room: r, store: store, laser: widget.laser),
    ),
  );

  Future<void> _newRoom() async {
    final r = Room(name: 'Room ${store.rooms.length + 1}');
    store.addRoom(r);
    _open(r);
  }

  Future<void> _scanRoom() async {
    try {
      final r = await widget.lidar.scan(name: 'Scan ${store.rooms.length + 1}');
      if (r == null || !mounted) return;
      store.addRoom(r);
      _open(r);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Scan failed: $e')));
    }
  }

  Future<void> _delete(Room r) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Delete ${r.name}?'),
        content: const Text('This removes the room and all its measurements.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) store.removeRoom(r);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final u = store.units;
        return Scaffold(
          appBar: AppBar(
            title: const Text('Floor Plan'),
            actions: [
              LaserButton(laser: widget.laser, units: u),
              PopupMenuButton<Units>(
                tooltip: 'Units',
                icon: const Icon(Icons.square_foot),
                initialValue: u,
                onSelected: store.setUnits,
                itemBuilder: (_) => const [
                  PopupMenuItem(value: Units.metric, child: Text('Metres')),
                  PopupMenuItem(value: Units.imperial, child: Text('Feet and inches')),
                ],
              ),
            ],
          ),
          floatingActionButton: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (_lidarSupported) ...[
                FloatingActionButton.extended(
                  heroTag: 'scan',
                  onPressed: _scanRoom,
                  icon: const Icon(Icons.view_in_ar),
                  label: const Text('LiDAR scan'),
                ),
                const SizedBox(height: 12),
              ],
              FloatingActionButton.extended(
                heroTag: 'new',
                onPressed: _newRoom,
                icon: const Icon(Icons.add),
                label: const Text('New room'),
              ),
            ],
          ),
          body: store.rooms.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(32),
                    child: Text(
                      _lidarSupported
                          ? 'Add a room and measure it with your laser, or scan it with LiDAR.'
                          : 'Add a room, connect your laser, and measure each wall.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 160),
                  children: [
                    Text(
                      'Total floor area  ${u.area(store.totalArea)}',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 16,
                      runSpacing: 16,
                      children: [for (final r in store.rooms) _roomCard(r, u)],
                    ),
                  ],
                ),
        );
      },
    );
  }

  Widget _roomCard(Room r, Units u) {
    return SizedBox(
      width: 320,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _open(r),
          onLongPress: () => _delete(r),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                height: 200,
                child: CustomPaint(
                  painter: FloorPlanPainter(
                    room: r,
                    units: u,
                    colors: Theme.of(context).colorScheme,
                    textStyle: Theme.of(context).textTheme.bodyMedium ?? const TextStyle(),
                  ),
                ),
              ),
              ListTile(
                title: Text(r.name),
                subtitle: Text(
                  '${u.area(r.floorArea)} · ${r.walls.length} walls · '
                  '${r.doorCount} doors · ${r.count(OpeningType.window)} windows',
                ),
                trailing: IconButton(
                  tooltip: 'Delete room',
                  icon: const Icon(Icons.delete_outline),
                  onPressed: () => _delete(r),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
