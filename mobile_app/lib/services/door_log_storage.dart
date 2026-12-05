import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/door_log_entry.dart';

class DoorLogStorage {
  static const _storageKey = 'smarthome_door_log_v1';
  static const _maxEntries = 200;

  Future<List<DoorLogEntry>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return [];

    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(DoorLogEntry.fromJson)
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> save(List<DoorLogEntry> entries) async {
    final prefs = await SharedPreferences.getInstance();
    final trimmed = entries.take(_maxEntries).map((e) => e.toJson()).toList();
    await prefs.setString(_storageKey, jsonEncode(trimmed));
  }

  Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_storageKey);
  }
}
