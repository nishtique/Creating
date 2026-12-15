import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../models/fixture.dart';
import '../models/room.dart';

/// Optional LiDAR room scan using Apple RoomPlan (iPad Pro / iPhone Pro).
///
/// The native side returns top-down wall segments and openings; [roomFromScan]
/// turns them into the same wall-by-wall model the laser workflow uses, so a
/// scanned room can be checked and corrected with the DISTO afterwards.
class LidarScanner {
  static const _channel = MethodChannel('floor_plan/lidar');

  Future<bool> isSupported() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.iOS) return false;
    try {
      return await _channel.invokeMethod<bool>('isSupported') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// True when the device can scan several rooms in one go (iOS 17+).
  Future<bool> supportsWholeHouse() async {
    if (!await isSupported()) return false;
    try {
      return await _channel.invokeMethod<bool>('supportsWholeHouse') ?? false;
    } on PlatformException {
      return false;
    }
  }

  /// Opens the scanner. With [wholeHouse] the person walks room to room,
  /// tapping Next room between rooms, and every room comes back already
  /// placed on the house plan. Returns an empty list if they cancel.
  Future<List<Room>> scan({bool wholeHouse = false, int firstNumber = 1}) async {
    final raw = await _channel.invokeMethod<Map<Object?, Object?>>('scan', {
      'wholeHouse': wholeHouse,
    });
    if (raw == null) return const [];
    return roomsFromScan(_deepCast(raw) as Map<String, dynamic>, firstNumber: firstNumber);
  }

  static Object? _deepCast(Object? v) {
    if (v is Map) return {for (final e in v.entries) e.key.toString(): _deepCast(e.value)};
    if (v is List) return v.map(_deepCast).toList();
    return v;
  }
}

class _Seg {
  _Seg(this.a, this.b);
  Offset a, b;
  Offset get dir {
    final d = b - a;
    return d.distance == 0 ? const Offset(1, 0) : d / d.distance;
  }
}

/// Builds a [Room] from scan data: walls as (x1,z1)-(x2,z2) segments in
/// metres seen from above, openings as centre points with sizes.
/// Turns a whole scan (`{"rooms": [...]}`) into rooms, named from what
/// RoomPlan recognised (bedroom, bathroom, kitchen...) and placed where they
/// were scanned so the house plan comes out assembled.
List<Room> roomsFromScan(Map<String, dynamic> data, {int firstNumber = 1}) {
  final list = data['rooms'] is List ? data['rooms'] as List : [data];
  var beds = 0;
  final rooms = <Room>[];
  for (var i = 0; i < list.length; i++) {
    final r = Map<String, dynamic>.from(list[i] as Map);
    final labels = [for (final l in (r['labels'] as List? ?? const [])) l.toString()];
    var name = scannedRoomName(labels);
    if (name == 'Bed') name = 'Bed ${++beds}';
    name ??= 'Room ${firstNumber + i}';
    rooms.add(roomFromScan(name, r));
  }
  return rooms;
}

/// Room name from RoomPlan section labels, e.g. ["kitchen", "livingRoom"]
/// gives "Kitchen/Living". Returns "Bed" for bedrooms so they can be numbered.
String? scannedRoomName(List<String> labels) {
  final names = <String>[];
  for (final l in labels) {
    final n = switch (l) {
      'bedroom' => 'Bed',
      'bathroom' => 'Bathroom',
      'kitchen' => 'Kitchen',
      'livingRoom' => 'Living',
      'diningRoom' => 'Dining',
      _ => null,
    };
    if (n != null && !names.contains(n)) names.add(n);
  }
  if (names.isEmpty) return null;
  if (names.contains('Bed')) return 'Bed';
  return names.join('/');
}

/// Fixture type for a RoomPlan object category, or null to leave it out.
FixtureType? fixtureFor(String category, RoomType room) => switch (category) {
  'bathtub' => FixtureType.bath,
  'toilet' => FixtureType.toilet,
  'sink' => room == RoomType.wet ? FixtureType.basin : FixtureType.sink,
  'stove' || 'oven' => FixtureType.cooktop,
  'refrigerator' => FixtureType.fridge,
  'washerDryer' => FixtureType.trough,
  _ => null,
};

Room roomFromScan(String name, Map<String, dynamic> data) {
  double d(Object? v) => (v as num).toDouble();
  final segs = [
    for (final w in (data['walls'] as List? ?? const []))
      _Seg(Offset(d(w['x1']), d(w['z1'])), Offset(d(w['x2']), d(w['z2']))),
  ];
  final room = Room(name: name);
  final ceiling = data['ceiling'];
  if (ceiling is num && ceiling > 0) room.ceilingHeight = ceiling.toDouble();
  if (segs.isEmpty) return room;

  // 1. Chain the walls end to end, flipping any that point the wrong way.
  final ordered = <_Seg>[segs.removeAt(0)];
  while (segs.isNotEmpty) {
    final end = ordered.last.b;
    var best = 0;
    var bestDist = double.infinity;
    var flip = false;
    for (var i = 0; i < segs.length; i++) {
      final da = (segs[i].a - end).distance;
      final db = (segs[i].b - end).distance;
      if (da < bestDist) {
        bestDist = da;
        best = i;
        flip = false;
      }
      if (db < bestDist) {
        bestDist = db;
        best = i;
        flip = true;
      }
    }
    final s = segs.removeAt(best);
    ordered.add(flip ? _Seg(s.b, s.a) : s);
  }

  // 2. Make the loop run clockwise on screen (x right, z down).
  final rough = [for (final s in ordered) s.a];
  if (ordered.length >= 3 && polygonArea(rough) < 0) {
    final flipped = [for (final s in ordered.reversed) _Seg(s.b, s.a)];
    ordered
      ..clear()
      ..addAll(flipped);
  }

  // 3. Corners are where neighbouring wall lines meet; scans rarely join
  //    exactly, so intersecting the lines tidies the corners.
  final n = ordered.length;
  final closed = n >= 3 && (ordered.last.b - ordered.first.a).distance < 0.5;
  Offset corner(int i) {
    // Corner at the start of wall i.
    final cur = ordered[i];
    if (i == 0 && !closed) return cur.a;
    final prev = ordered[(i - 1 + n) % n];
    return _intersect(prev, cur) ?? (prev.b + cur.a) / 2;
  }

  final corners = [for (var i = 0; i < n; i++) corner(i)];
  corners.add(closed ? corners.first : ordered.last.b);

  final dirs = [for (var i = 0; i < n; i++) corners[i + 1] - corners[i]];
  for (var i = 0; i < n; i++) {
    var turn = 90.0;
    if (i + 1 < n || closed) {
      final a = dirs[i], b = dirs[(i + 1) % n];
      turn = math.atan2(a.dx * b.dy - a.dy * b.dx, a.dx * b.dx + a.dy * b.dy) * 180 / math.pi;
    }
    room.walls.add(Wall(length: _round(dirs[i].distance), turn: _roundAngle(turn)));
  }

  // Where the room sits on the house plan: its first corner and the
  // direction of its first wall, so rooms from one scan line up.
  room.x = _round(corners.first.dx);
  room.y = _round(corners.first.dy);
  room.rotation = math.atan2(dirs.first.dy, dirs.first.dx) * 180 / math.pi;
  Offset toLocal(Offset world) => room.unplace(world);

  // 4. Put each door/window on the wall it sits in.
  for (final o in (data['openings'] as List? ?? const [])) {
    final p = Offset(d(o['x']), d(o['z']));
    final width = d(o['width']);
    var bestWall = 0;
    var bestDist = double.infinity;
    var bestAlong = 0.0;
    for (var i = 0; i < n; i++) {
      final a = corners[i], b = corners[i + 1];
      final ab = b - a;
      final len = ab.distance;
      if (len == 0) continue;
      final u = ab / len;
      final t = ((p - a).dx * u.dx + (p - a).dy * u.dy).clamp(0.0, len);
      final dist = (p - (a + u * t)).distance;
      if (dist < bestDist) {
        bestDist = dist;
        bestWall = i;
        bestAlong = t;
      }
    }
    final wall = room.walls[bestWall];
    final offset = (bestAlong - width / 2).clamp(0.0, math.max(0.0, wall.length - width));
    wall.openings.add(
      Opening(
        type: OpeningType.values.byName(o['type'] as String),
        offset: _round(offset.toDouble()),
        width: _round(width),
        height: _round(d(o['height'])),
        sillHeight: _round(d(o['sill'] ?? 0)),
      ),
    );
  }
  // 5. Fixtures RoomPlan recognised (bath, toilet, sink, stove, fridge...).
  final placedOnce = <FixtureType>{};
  for (final o in (data['objects'] as List? ?? const [])) {
    final type = fixtureFor(o['category'] as String, room.type);
    if (type == null) continue;
    // An oven under a stove would draw a second cooktop.
    if (type == FixtureType.cooktop && !placedOnce.add(type)) continue;
    room.fixtures.add(
      Fixture(
        type: type,
        position: toLocal(Offset(d(o['x']), d(o['z']))),
        width: _round(d(o['width'])),
        depth: _round(d(o['depth'])),
        rotation: ((d(o['yaw']) - room.rotation) % 360 + 360) % 360,
      ),
    );
  }
  return room;
}

Offset? _intersect(_Seg p, _Seg q) {
  final r = p.b - p.a;
  final s = q.b - q.a;
  final denom = r.dx * s.dy - r.dy * s.dx;
  if (denom.abs() < 1e-6 * r.distance * s.distance) return null; // parallel
  final qp = q.a - p.a;
  final t = (qp.dx * s.dy - qp.dy * s.dx) / denom;
  return p.a + r * t;
}

double _round(double m) => (m * 1000).round() / 1000; // to the millimetre

/// Snap near-square corners to exactly 90° so plans stay tidy.
double _roundAngle(double a) {
  for (final snap in [0.0, 90.0, -90.0, 180.0, -180.0]) {
    if ((a - snap).abs() < 3) return snap;
  }
  return (a * 10).round() / 10;
}
