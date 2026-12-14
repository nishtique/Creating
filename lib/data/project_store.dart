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

  double get totalArea => rooms.fold(0.0, (s, r) => s + r.floorArea);

  Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      units = Units.values.byName(j['units'] as String? ?? 'metric');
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
      jsonEncode({'units': units.name, 'rooms': rooms.map((r) => r.toJson()).toList()}),
    );
  }

  void addRoom(Room r) {
    rooms.add(r);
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
