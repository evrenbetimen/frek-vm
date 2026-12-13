/// Connection settings persisted between launches.
library;

import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'pair.dart';

class SettingsStore {
  static const String key = 'peervps.connection';

  final Future<SharedPreferences> Function() _prefs;

  SettingsStore({Future<SharedPreferences> Function()? prefs})
      : _prefs = prefs ?? SharedPreferences.getInstance;

  Future<ConnectionSettings?> load() async {
    final prefs = await _prefs();
    final raw = prefs.getString(key);
    if (raw == null || raw.isEmpty) return null;
    try {
      final json = jsonDecode(raw);
      if (json is Map<String, dynamic>) return ConnectionSettings.fromJson(json);
    } on FormatException {
      // A corrupt entry is treated as no connection; the user pairs again.
    }
    return null;
  }

  Future<void> save(ConnectionSettings settings) async {
    final prefs = await _prefs();
    await prefs.setString(key, ConnectionSettings.encodeJson(settings));
  }

  Future<void> clear() async {
    final prefs = await _prefs();
    await prefs.remove(key);
  }
}
