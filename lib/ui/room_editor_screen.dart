import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../data/project_store.dart';
import '../laser/laser_service.dart';
import '../models/room.dart';
import '../models/units.dart';
import 'floor_plan_painter.dart';
import 'laser_button.dart';
import 'measure_field.dart';
import 'opening_sheet.dart';

/// Measure one room: walls on the side, live plan with every dimension.
class RoomEditorScreen extends StatefulWidget {
  const RoomEditorScreen({super.key, required this.room, required this.store, required this.laser});

  final Room room;
  final ProjectStore store;
  final LaserService laser;

  @override
  State<RoomEditorScreen> createState() => _RoomEditorScreenState();
}

class _RoomEditorScreenState extends State<RoomEditorScreen> {
  final _target = LaserTarget();
  StreamSubscription<double>? _readings;
  int? _selectedWall;
  (int, int)? _selectedOpening;
  (int, int)? _dragging;
  double _dragGrab = 0;

  /// Bumped to rebuild wall fields with fresh keys when the list changes shape.
  int _generation = 0;

  Room get room => widget.room;
  Units get units => widget.store.units;

  @override
  void initState() {
    super.initState();
    _readings = widget.laser.readings.listen((m) {
      if (!_target.deliver(m) && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Laser: ${units.length(m)}. Tap a field to put it somewhere.')),
        );
      }
    });
    if (room.walls.isEmpty) room.walls.add(Wall(length: 0));
  }

  @override
  void dispose() {
    _readings?.cancel();
    _target.dispose();
    super.dispose();
  }

  void _changed() {
    setState(() {});
    widget.store.changed();
  }

  void _addWall() {
    setState(() {
      room.walls.add(Wall(length: 0));
      _selectedWall = room.walls.length - 1;
      _generation++;
    });
    widget.store.changed();
  }

  void _removeWall(int i) {
    setState(() {
      room.walls.removeAt(i);
      _selectedWall = null;
      _selectedOpening = null;
      _generation++;
    });
    widget.store.changed();
  }

  /// After a laser reading fills wall [i], move on to the next wall,
  /// adding one if the room isn't closed yet.
  void _advanceFrom(int i) {
    if (i == room.walls.length - 1 && !room.isClosed) {
      _addWall();
    }
    final next = (i + 1 < room.walls.length) ? i + 1 : i;
    setState(() => _selectedWall = next);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && next != i) _lengthKey(next).currentState?.makeTarget();
    });
  }

  final Map<String, GlobalKey<MeasureFieldState>> _lengthKeys = {};
  GlobalKey<MeasureFieldState> _lengthKey(int i) =>
      _lengthKeys.putIfAbsent('$i-$_generation', GlobalKey<MeasureFieldState>.new);

  bool get _canMakeRectangle =>
      room.walls.length >= 2 &&
      room.walls[0].length > 0 &&
      room.walls[1].length > 0 &&
      room.walls.skip(2).every((w) => w.length == 0 && w.openings.isEmpty);

  /// For a two-wall start, fill in the opposite sides of a rectangle.
  void _completeRectangle() {
    final a = room.walls[0], b = room.walls[1];
    setState(() {
      a.turn = 90;
      b.turn = 90;
      room.walls
        ..removeRange(2, room.walls.length)
        ..addAll([Wall(length: a.length), Wall(length: b.length)]);
      _generation++;
    });
    widget.store.changed();
  }

  Future<void> _editOpening(int wall, int index) async {
    setState(() {
      _selectedOpening = (wall, index);
      _selectedWall = wall;
    });
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      barrierColor: Colors.black12,
      builder: (_) => LaserTargetScope(
        target: _target,
        child: OpeningSheet(
          opening: room.walls[wall].openings[index],
          wall: room.walls[wall],
          wallNumber: wall + 1,
          units: units,
          onChanged: _changed,
          onDelete: () {
            room.walls[wall].openings.removeAt(index);
            _selectedOpening = null;
            _changed();
          },
        ),
      ),
    );
    if (mounted) setState(() => _selectedOpening = null);
  }

  void _addOpening(int wall, OpeningType type) {
    final w = room.walls[wall];
    final width = type.defaultWidth.clamp(0.1, w.length > 0 ? w.length : type.defaultWidth);
    final o = Opening(
      type: type,
      offset: ((w.length - width) / 2).clamp(0.0, double.infinity),
      width: width,
      height: type.defaultHeight,
      sillHeight: type.defaultSill,
    );
    w.openings.add(o);
    _changed();
    _editOpening(wall, w.openings.length - 1);
  }

  // ---- Plan gestures: tap to select, drag doors/windows along their wall.

  PlanLayout? _layout;

  void _onTap(Offset p) {
    final l = _layout;
    if (l == null) return;
    final hit = l.openingAt(p);
    if (hit != null) {
      _editOpening(hit.$1, hit.$2);
      return;
    }
    setState(() => _selectedWall = l.wallAt(p));
  }

  void _onPanStart(Offset p) {
    final hit = _layout?.openingAt(p);
    if (hit == null) return;
    final o = room.walls[hit.$1].openings[hit.$2];
    _dragging = hit;
    _dragGrab = _layout!.along(hit.$1, p) - o.offset;
    setState(() {
      _selectedOpening = hit;
      _selectedWall = hit.$1;
    });
  }

  void _onPanUpdate(Offset p) {
    final d = _dragging;
    final l = _layout;
    if (d == null || l == null) return;
    final w = room.walls[d.$1];
    final o = w.openings[d.$2];
    // Snap to 1 cm.
    final raw = l.along(d.$1, p) - _dragGrab;
    o.offset = (raw * 100).round().clamp(0, ((w.length - o.width) * 100).floor()) / 100;
    setState(() {});
  }

  void _onPanEnd() {
    if (_dragging != null) widget.store.changed();
    setState(() {
      _dragging = null;
      _selectedOpening = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final plan = _plan(context);
    final panel = _panel(context);
    return LaserTargetScope(
      target: _target,
      child: Scaffold(
        appBar: AppBar(
          title: Text(room.name),
          actions: [
            LaserButton(laser: widget.laser, units: units),
            IconButton(
              tooltip: 'Rename',
              icon: const Icon(Icons.edit_outlined),
              onPressed: _rename,
            ),
          ],
        ),
        body: wide
            ? Row(
                children: [
                  Expanded(flex: 3, child: plan),
                  const VerticalDivider(width: 1),
                  SizedBox(width: 420, child: panel),
                ],
              )
            : Column(
                children: [
                  Expanded(flex: 5, child: plan),
                  const Divider(height: 1),
                  Expanded(flex: 6, child: panel),
                ],
              ),
      ),
    );
  }

  Widget _plan(BuildContext context) {
    return LayoutBuilder(
      builder: (context, c) {
        final size = Size(c.maxWidth, c.maxHeight);
        _layout = PlanLayout(room, size);
        return ClipRect(
          child: GestureDetector(
            onTapUp: (d) => _onTap(d.localPosition),
            onPanStart: (d) => _onPanStart(d.localPosition),
            onPanUpdate: (d) => _onPanUpdate(d.localPosition),
            onPanEnd: (_) => _onPanEnd(),
            child: CustomPaint(
              size: size,
              painter: FloorPlanPainter(
                room: room,
                units: units,
                selectedWall: _selectedWall,
                selectedOpening: _selectedOpening,
                colors: Theme.of(context).colorScheme,
                textStyle: Theme.of(context).textTheme.bodyMedium ?? const TextStyle(),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _panel(BuildContext context) {
    final t = Theme.of(context).textTheme;
    final warnings = room.warnings;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        _Summary(room: room, units: units),
        for (final w in warnings)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(
              children: [
                Icon(Icons.warning_amber, color: Theme.of(context).colorScheme.error, size: 18),
                const SizedBox(width: 6),
                Expanded(child: Text(w, style: t.bodySmall)),
              ],
            ),
          ),
        const SizedBox(height: 12),
        MeasureField(
          key: ValueKey('ceiling-$_generation'),
          label: 'Ceiling height',
          metres: room.ceilingHeight,
          units: units,
          onChanged: (v) {
            room.ceilingHeight = v;
            _changed();
          },
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text('Walls', style: t.titleMedium),
            const Spacer(),
            if (_canMakeRectangle)
              TextButton(onPressed: _completeRectangle, child: const Text('Make rectangle')),
          ],
        ),
        Text(
          'Go clockwise round the room. Tap a wall length, then press measure on your '
          'laser; it moves to the next wall on its own.',
          style: t.bodySmall,
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < room.walls.length; i++) _wallCard(context, i),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: _addWall,
          icon: const Icon(Icons.add),
          label: const Text('Add wall'),
        ),
      ],
    );
  }

  Widget _wallCard(BuildContext context, int i) {
    final w = room.walls[i];
    final selected = _selectedWall == i;
    return Card(
      key: ValueKey('wall-$i-$_generation'),
      color: selected ? Theme.of(context).colorScheme.secondaryContainer : null,
      margin: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 12,
                  child: Text('${i + 1}', style: const TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: MeasureField(
                    key: _lengthKey(i),
                    label: 'Length',
                    metres: w.length,
                    units: units,
                    dense: true,
                    autofocusTarget: i == 0 && w.length == 0 && room.walls.length == 1,
                    onChanged: (v) {
                      w.length = v;
                      _changed();
                    },
                    onLaser: () => _advanceFrom(i),
                  ),
                ),
                const SizedBox(width: 8),
                _TurnPicker(
                  value: w.turn,
                  onChanged: (v) {
                    w.turn = v;
                    _changed();
                  },
                ),
                PopupMenuButton<String>(
                  onSelected: (v) {
                    if (v == 'delete') _removeWall(i);
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'delete', child: Text('Delete wall')),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (var j = 0; j < w.openings.length; j++)
                  InputChip(
                    avatar: Icon(_icon(w.openings[j].type), size: 18),
                    label: Text(
                      '${w.openings[j].type.label} ${units.length(w.openings[j].width)}'
                      ' × ${units.length(w.openings[j].height)}',
                    ),
                    onPressed: () => _editOpening(i, j),
                  ),
                for (final type in OpeningType.values)
                  ActionChip(
                    avatar: const Icon(Icons.add, size: 16),
                    label: Text(type.label),
                    onPressed: w.length > 0 ? () => _addOpening(i, type) : null,
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  IconData _icon(OpeningType t) => switch (t) {
    OpeningType.door => Icons.door_front_door_outlined,
    OpeningType.window => Icons.window_outlined,
    OpeningType.opening => Icons.crop_portrait,
    OpeningType.slidingDoor => Icons.sensor_door_outlined,
    OpeningType.garageDoor => Icons.garage_outlined,
  };

  Future<void> _rename() async {
    final c = TextEditingController(text: room.name);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Room name'),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, c.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      room.name = name;
      _changed();
    }
  }
}

class _Summary extends StatelessWidget {
  const _Summary({required this.room, required this.units});
  final Room room;
  final Units units;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    Widget stat(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.labelSmall),
        Text(value, style: t.titleMedium),
      ],
    );
    return Wrap(
      spacing: 24,
      runSpacing: 12,
      children: [
        stat('Floor area', units.area(room.floorArea)),
        stat('Perimeter', units.length(room.perimeter)),
        stat('Wall area (net)', units.area(room.netWallArea)),
        stat('Doors / windows', '${room.doorCount} / ${room.count(OpeningType.window)}'),
      ],
    );
  }
}

/// Corner angle picker: common turns plus a custom value.
class _TurnPicker extends StatelessWidget {
  const _TurnPicker({required this.value, required this.onChanged});
  final double value;
  final ValueChanged<double> onChanged;

  static const presets = <double>[90, -90, 45, -45, 135, -135, 0];

  String _label(double v) {
    if (v == 0) return 'Straight';
    final dir = v > 0 ? 'Right' : 'Left';
    return '$dir ${v.abs().toStringAsFixed(v.abs() % 1 == 0 ? 0 : 1)}°';
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<double>(
      tooltip: 'Corner turn at the end of this wall',
      onSelected: (v) async {
        if (v.isNaN) {
          final c = TextEditingController(text: value.toStringAsFixed(1));
          final r = await showDialog<double>(
            context: context,
            builder: (ctx) => AlertDialog(
              title: const Text('Turn angle'),
              content: TextField(
                controller: c,
                keyboardType: const TextInputType.numberWithOptions(decimal: true, signed: true),
                decoration: const InputDecoration(
                  helperText: 'Degrees. Positive turns right, negative turns left.',
                ),
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.pop(ctx, double.tryParse(c.text)),
                  child: const Text('OK'),
                ),
              ],
            ),
          );
          if (r != null) onChanged(r);
        } else {
          onChanged(v);
        }
      },
      itemBuilder: (_) => [
        for (final p in presets) PopupMenuItem(value: p, child: Text(_label(p))),
        const PopupMenuItem(value: double.nan, child: Text('Custom…')),
      ],
      child: Chip(
        avatar: Icon(value >= 0 ? Icons.turn_right : Icons.turn_left, size: 18),
        label: Text(_label(value)),
      ),
    );
  }
}
