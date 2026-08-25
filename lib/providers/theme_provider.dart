import 'package:flutter/material.dart';

import '../database/database_helper.dart';

/// Holds the user's light / dark / system theme choice and persists it in the
/// local `system` table, so the app starts in the chosen theme.
class ThemeProvider extends ChangeNotifier {
  final DatabaseHelper db;

  ThemeProvider({required this.db});

  ThemeMode _mode = ThemeMode.system;

  ThemeMode get mode => _mode;

  /// Reads the stored choice. Unknown or missing values fall back to
  /// following the system setting.
  Future<void> initialize() async {
    final stored = await db.getSystemString(SystemKeys.themeMode);
    _mode = _decode(stored);
    notifyListeners();
  }

  Future<void> setMode(ThemeMode mode) async {
    if (mode == _mode) return;
    _mode = mode;
    notifyListeners();
    await db.upsertSystem(SystemKeys.themeMode, _encode(mode));
  }

  static ThemeMode _decode(String? value) => switch (value) {
        'light' => ThemeMode.light,
        'dark' => ThemeMode.dark,
        _ => ThemeMode.system,
      };

  static String _encode(ThemeMode mode) => switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };
}
