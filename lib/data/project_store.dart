import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/room.dart';
import '../models/units.dart';

/// Holds every room in the job and saves them on the device.
class ProjectStore extends ChangeNotifier {
  static const _key = 'floor_plan_project_v1';

  final List<Room> rooms = [];
  Units units = Units.metric;

  /// Title printed on the finished plan, e.g. the property address.
  String address = '';

  /// Direction of north on the plan, degrees clockwise from straight up.
  double northAngle = 0;

  double get totalArea => rooms.fold(0.0, (s, r) => s + r.floorArea);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      units = Units.values.byName(j['units'] as String? ?? 'metric');
      address = j['address'] as String? ?? '';
      northAngle = (j['north'] as num? ?? 0).toDouble();
      rooms
        ..clear()
        ..addAll([
          for (final r in j['rooms'] as List) Room.fromJson(Map<String, dynamic>.from(r as Map)),
        ]);
    } catch (e) {
      debugPrint('Could not read saved project: $e');
    }
    notifyListeners();
  }

  /// Call after any change to a room so it is saved and the UI refreshes.
  Future<void> changed() async {
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _key,
      jsonEncode({
        'units': units.name,
        'address': address,
        'north': northAngle,
        'rooms': rooms.map((r) => r.toJson()).toList(),
      }),
    );
  }

  /// Adds a room, placing it to the right of the others on the house plan
  /// (unless it already has a position).
  void addRoom(Room r) {
    if (rooms.isNotEmpty && r.x == 0 && r.y == 0) {
      var maxX = double.negativeInfinity;
      var minY = double.infinity;
      for (final o in rooms) {
        for (final p in o.placedCorners) {
          if (p.dx > maxX) maxX = p.dx;
          if (p.dy < minY) minY = p.dy;
        }
      }
      if (maxX.isFinite) {
        r.x = maxX + 1;
        r.y = minY;
      }
    }
    rooms.add(r);
    changed();
  }

  /// Adds rooms that already sit in the right places relative to each other
  /// (a whole-house scan). The group is moved beside any existing rooms.
  void addRooms(List<Room> group) {
    if (group.isEmpty) return;
    if (rooms.isNotEmpty) {
      var maxX = double.negativeInfinity, minY = double.infinity;
      for (final o in rooms) {
        for (final p in o.placedCorners) {
          if (p.dx > maxX) maxX = p.dx;
          if (p.dy < minY) minY = p.dy;
        }
      }
      var gMinX = double.infinity, gMinY = double.infinity;
      for (final r in group) {
        for (final p in r.placedCorners) {
          if (p.dx < gMinX) gMinX = p.dx;
          if (p.dy < gMinY) gMinY = p.dy;
        }
      }
      if (maxX.isFinite && gMinX.isFinite) {
        for (final r in group) {
          r.x += maxX + 1 - gMinX;
          r.y += minY - gMinY;
        }
      }
    }
    rooms.addAll(group);
    changed();
  }

  void removeRoom(Room r) {
    rooms.remove(r);
    changed();
  }

  void setUnits(Units u) {
    units = u;
    changed();
  }
}
