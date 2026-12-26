import 'dart:io';
import 'dart:convert';
import 'dart:async';
import 'package:flutter/material.dart';

enum RodinThemePreference { system, light, dark }

class RodinThemeController {
  const RodinThemeController._();

  static final ValueNotifier<ThemeMode> mode = ValueNotifier<ThemeMode>(
    ThemeMode.system,
  );

  static ThemeMode themeMode(RodinThemePreference preference) {
    return switch (preference) {
      RodinThemePreference.system => ThemeMode.system,
      RodinThemePreference.light => ThemeMode.light,
      RodinThemePreference.dark => ThemeMode.dark,
    };
  }

  static RodinThemePreference preferenceFromName(String? name) {
    return RodinThemePreference.values.firstWhere(
      (RodinThemePreference value) => value.name == name,
      orElse: () => RodinThemePreference.system,
    );
  }

  static void setPreference(RodinThemePreference preference) {
    mode.value = themeMode(preference);
  }

  static Future<void> bootstrap() async {
    try {
      final File file = File(
        '${Directory.systemTemp.parent.path}'
        '/files/rodin-appearance.json',
      );

      if (!await file.exists()) {
        return;
      }

      final Object? raw = jsonDecode(await file.readAsString());

      if (raw is! Map<String, dynamic>) {
        return;
      }

      setPreference(preferenceFromName(raw['themeMode']?.toString()));
    } catch (_) {
      mode.value = ThemeMode.system;
    }
  }
}
