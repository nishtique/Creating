import 'package:material_ui/material_ui.dart';

import '../data/project_store.dart';
import '../export/plan_export.dart';
import '../laser/laser_service.dart';
import '../lidar/lidar_scanner.dart';
import '../models/room.dart';
import '../models/snap.dart';
import '../models/units.dart';
import 'house_plan_painter.dart';
import 'laser_button.dart';
import 'room_editor_screen.dart';

/// The whole house: the finished plan, with rooms you can arrange.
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
  bool _exporting = false;
  int? _selected;
  HouseLayout? _layout;

  // Drag state.
  int? _dragging;
  Offset _dragStartPlan = Offset.zero;
  Offset _roomStart = Offset.zero;

  @override
  void initState() {
    super.initState();
    widget.lidar.isSupported().then((v) {
      if (mounted) setState(() => _lidarSupported = v);
    });
  }

  ProjectStore get store => widget.store;
  Room? get _room =>
      _selected != null && _selected! < store.rooms.length ? store.rooms[_selected!] : null;

  Future<void> _open(Room r) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RoomEditorScreen(room: r, store: store, laser: widget.laser),
      ),
    );
    if (mounted) setState(() {});
  }

  Future<void> _newRoom() async {
    final name = await _askName('New room', 'Room ${store.rooms.length + 1}');
    if (name == null || name.isEmpty) return;
    final r = Room(name: name);
    store.addRoom(r);
    setState(() => _selected = store.rooms.length - 1);
    _open(r);
  }

  Future<void> _scanRoom() async {
    final wholeHouseOk = await widget.lidar.supportsWholeHouse();
    if (!mounted) return;
    final whole = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.home_work_outlined),
              title: const Text('Whole house'),
              subtitle: Text(
                wholeHouseOk
                    ? 'Walk room to room. Tap Next room in each doorway, Done at the end.'
                    : 'Needs iOS 17 or later.',
              ),
              enabled: wholeHouseOk,
              onTap: () => Navigator.pop(ctx, true),
            ),
            ListTile(
              leading: const Icon(Icons.crop_square),
              title: const Text('One room'),
              onTap: () => Navigator.pop(ctx, false),
            ),
          ],
        ),
      ),
    );
    if (whole == null) return;
    try {
      final rooms = await widget.lidar.scan(wholeHouse: whole, firstNumber: store.rooms.length + 1);
      if (rooms.isEmpty || !mounted) return;
      store.addRooms(rooms);
      setState(() => _selected = null);
      if (rooms.length == 1) _open(rooms.first);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Scan failed: $e')));
    }
  }

  Future<String?> _askName(String title, String initial) {
    final c = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: const InputDecoration(
            helperText: 'e.g. Bed 2, Ensuite, Kitchen/Living, Garage',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v.trim()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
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
    if (ok == true) {
      store.removeRoom(r);
      setState(() => _selected = null);
    }
  }

  void _rotate(Room r) {
    // Turn about the room's centre so it stays where it is.
    final before = r.place(r.centre);
    r.rotation = (r.rotation + 90) % 360;
    final after = r.place(r.centre);
    r.x += before.dx - after.dx;
    r.y += before.dy - after.dy;
    store.changed();
  }

  Future<void> _details() async {
    final address = TextEditingController(text: store.address);
    var north = store.northAngle;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const Text('Plan details'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: address,
                decoration: const InputDecoration(labelText: 'Address (plan title)'),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  const Text('North'),
                  Expanded(
                    child: Slider(
                      value: north,
                      max: 355,
                      divisions: 71,
                      label: '${north.round()}°',
                      onChanged: (v) => setLocal(() => north = v),
                    ),
                  ),
                  Transform.rotate(
                    angle: north * 3.14159265 / 180,
                    child: const Icon(Icons.navigation),
                  ),
                ],
              ),
            ],
          ),
          actions: [
            FilledButton(
              onPressed: () {
                store.address = address.text.trim();
                store.northAngle = north;
                store.changed();
                Navigator.pop(ctx);
              },
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _export(String format, Rect? origin) async {
    setState(() => _exporting = true);
    final style = Theme.of(context).textTheme.bodyMedium ?? const TextStyle();
    try {
      if (format == 'jpeg') {
        await sharePlanJpeg(
          store.rooms,
          title: store.address,
          northAngle: store.northAngle,
          textStyle: style,
          origin: origin,
        );
      } else {
        await sharePlanPdf(
          store.rooms,
          title: store.address,
          northAngle: store.northAngle,
          textStyle: style,
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Export failed: $e')));
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  // ---- Plan gestures

  void _tap(Offset p) => setState(() => _selected = _layout?.roomAt(p));

  void _panStart(Offset p) {
    final i = _layout?.roomAt(p);
    if (i == null) return;
    final r = store.rooms[i];
    setState(() {
      _selected = i;
      _dragging = i;
    });
    _dragStartPlan = _layout!.toPlan(p);
    _roomStart = Offset(r.x, r.y);
  }

  void _panUpdate(Offset p) {
    final i = _dragging;
    final l = _layout;
    if (i == null || l == null) return;
    final r = store.rooms[i];
    final moved = _roomStart + (l.toPlan(p) - _dragStartPlan);
    r.x = moved.dx;
    r.y = moved.dy;
    final snap = snapOffset(r, store.rooms, wallGap: wallThickness);
    r.x += snap.dx;
    r.y += snap.dy;
    setState(() {});
  }

  void _panEnd() {
    if (_dragging != null) {
      final r = store.rooms[_dragging!];
      r.x = (r.x * 1000).round() / 1000;
      r.y = (r.y * 1000).round() / 1000;
      store.changed();
    }
    _dragging = null;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final u = store.units;
        final wide = MediaQuery.sizeOf(context).width >= 900;
        return Scaffold(
          appBar: AppBar(
            title: Text(store.address.isEmpty ? 'Floor Plan' : store.address),
            actions: [
              LaserButton(laser: widget.laser, units: u),
              IconButton(
                tooltip: 'Plan details (address, north)',
                icon: const Icon(Icons.edit_note),
                onPressed: _details,
              ),
              Builder(
                builder: (btnContext) => PopupMenuButton<String>(
                  tooltip: 'Export plan',
                  enabled: !_exporting && store.rooms.isNotEmpty,
                  icon: _exporting
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.ios_share),
                  onSelected: (f) {
                    final box = btnContext.findRenderObject() as RenderBox?;
                    final origin = box == null ? null : box.localToGlobal(Offset.zero) & box.size;
                    _export(f, origin);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(
                      value: 'pdf',
                      child: ListTile(
                        leading: Icon(Icons.picture_as_pdf_outlined),
                        title: Text('PDF'),
                      ),
                    ),
                    PopupMenuItem(
                      value: 'jpeg',
                      child: ListTile(leading: Icon(Icons.image_outlined), title: Text('JPEG')),
                    ),
                  ],
                ),
              ),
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
              : wide
              ? Row(
                  children: [
                    Expanded(child: _plan(context)),
                    const VerticalDivider(width: 1),
                    SizedBox(width: 340, child: _roomList(u)),
                  ],
                )
              : Column(
                  children: [
                    Expanded(flex: 3, child: _plan(context)),
                    const Divider(height: 1),
                    Expanded(flex: 2, child: _roomList(u)),
                  ],
                ),
        );
      },
    );
  }

  Widget _plan(BuildContext context) {
    final r = _room;
    return Stack(
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, c) {
              final size = Size(c.maxWidth, c.maxHeight);
              _layout = HouseLayout(store.rooms, size);
              return GestureDetector(
                onTapUp: (d) => _tap(d.localPosition),
                onDoubleTapDown: (d) {
                  final i = _layout?.roomAt(d.localPosition);
                  if (i != null) _open(store.rooms[i]);
                },
                onPanStart: (d) => _panStart(d.localPosition),
                onPanUpdate: (d) => _panUpdate(d.localPosition),
                onPanEnd: (_) => _panEnd(),
                child: CustomPaint(
                  size: size,
                  painter: HousePlanPainter(
                    rooms: store.rooms,
                    title: store.address,
                    northAngle: store.northAngle,
                    selectedRoom: _selected,
                    textStyle: Theme.of(context).textTheme.bodyMedium ?? const TextStyle(),
                  ),
                ),
              );
            },
          ),
        ),
        if (r != null)
          Positioned(
            left: 12,
            top: 12,
            child: Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(r.name, style: Theme.of(context).textTheme.titleSmall),
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Measure / edit',
                      icon: const Icon(Icons.straighten),
                      onPressed: () => _open(r),
                    ),
                    IconButton(
                      tooltip: 'Rotate 90°',
                      icon: const Icon(Icons.rotate_90_degrees_cw_outlined),
                      onPressed: () => _rotate(r),
                    ),
                    PopupMenuButton<RoomType>(
                      tooltip: 'Room type (colour)',
                      icon: Icon(Icons.circle, color: r.type.fill),
                      onSelected: (t) {
                        r.type = t;
                        store.changed();
                      },
                      itemBuilder: (_) => [
                        for (final t in RoomType.values)
                          PopupMenuItem(
                            value: t,
                            child: Row(
                              children: [
                                Icon(Icons.circle, color: t.fill),
                                const SizedBox(width: 8),
                                Text(t.label),
                              ],
                            ),
                          ),
                      ],
                    ),
                    IconButton(
                      tooltip: 'Delete room',
                      icon: const Icon(Icons.delete_outline),
                      onPressed: () => _delete(r),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _roomList(Units u) {
    final indoor = store.rooms.where((r) => r.type != RoomType.outdoor);
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 160),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Total floor area  ${u.area(indoor.fold(0.0, (s, r) => s + r.floorArea))}',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text(
            'Drag rooms on the plan to arrange them; they snap together with a wall between. '
            'Double-tap a room to measure it.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        for (var i = 0; i < store.rooms.length; i++)
          Card(
            color: _selected == i ? Theme.of(context).colorScheme.secondaryContainer : null,
            child: ListTile(
              leading: CircleAvatar(backgroundColor: store.rooms[i].type.fill),
              title: Text(store.rooms[i].name),
              subtitle: Text(
                '${u.area(store.rooms[i].floorArea)} · ${store.rooms[i].doorCount} doors · '
                '${store.rooms[i].count(OpeningType.window)} windows',
              ),
              onTap: () => setState(() => _selected = i),
              trailing: IconButton(
                tooltip: 'Measure / edit',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => _open(store.rooms[i]),
              ),
            ),
          ),
      ],
    );
  }
}
