import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/page_motion.dart';
import 'package:rodin_essential_ui/slider_style.dart';
import 'package:rodin_essential_ui/surface_lines.dart';
import 'package:rodin_essential_ui/app/rodin_shell.dart';
import 'package:rodin_essential_ui/app/rodin_theme.dart';

class RodinEssentialApp extends StatelessWidget {
  const RodinEssentialApp({super.key});

  static const Color _darkBackground = Color(0xFF000000);
  static const Color _darkSurface = Color(0xFF000000);
  static const Color _darkSurfaceVariant = Color(0xFF080808);
  static const Color _darkPrimary = Color(0xFF59BCFF);
  static const Color _darkSecondary = Color(0xFF4CDEB6);
  static const Color _darkTertiary = Color(0xFFFFB95E);
  static const Color _darkOnSurface = Color(0xFFF4F7FB);
  static const Color _darkOnSurfaceVariant = Color(0xFFAEB8C5);
  static const Color _darkOutline = Color(0xFF1C1C1C);

  static const Color _lightBackground = Color(0xFFF4F7FB);
  static const Color _lightSurface = Color(0xFFFCFDFF);
  static const Color _lightSurfaceVariant = Color(0xFFEEF3F8);
  static const Color _lightPrimary = Color(0xFF087AC7);
  static const Color _lightSecondary = Color(0xFF078F79);
  static const Color _lightTertiary = Color(0xFFB8730A);
  static const Color _lightOnSurface = Color(0xFF111925);
  static const Color _lightOnSurfaceVariant = Color(0xFF566477);
  static const Color _lightOutline = Color(0xFFD2DCE7);

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: RodinThemeController.mode,
      builder: (BuildContext context, ThemeMode themeMode, Widget? child) {
        return MaterialApp(
          title: 'Rodin Essential',
          debugShowCheckedModeBanner: false,
          scrollBehavior: const RodinScrollBehavior(),
          themeMode: themeMode,
          theme: _theme(
            brightness: Brightness.light,
            background: _lightBackground,
            surface: _lightSurface,
            surfaceVariant: _lightSurfaceVariant,
            primary: _lightPrimary,
            secondary: _lightSecondary,
            tertiary: _lightTertiary,
            onSurface: _lightOnSurface,
            onSurfaceVariant: _lightOnSurfaceVariant,
            outline: _lightOutline,
          ),
          darkTheme: _theme(
            brightness: Brightness.dark,
            background: _darkBackground,
            surface: _darkSurface,
            surfaceVariant: _darkSurfaceVariant,
            primary: _darkPrimary,
            secondary: _darkSecondary,
            tertiary: _darkTertiary,
            onSurface: _darkOnSurface,
            onSurfaceVariant: _darkOnSurfaceVariant,
            outline: _darkOutline,
          ),
          home: const RodinShell(),
        );
      },
    );
  }

  ThemeData _theme({
    required Brightness brightness,
    required Color background,
    required Color surface,
    required Color surfaceVariant,
    required Color primary,
    required Color secondary,
    required Color tertiary,
    required Color onSurface,
    required Color onSurfaceVariant,
    required Color outline,
  }) {
    final ColorScheme scheme = ColorScheme.fromSeed(
      seedColor: primary,
      brightness: brightness,
      surface: surface,
      primary: primary,
      secondary: secondary,
      tertiary: tertiary,
      onSurface: onSurface,
      outline: outline,
    );

    final TextTheme textTheme = brightness == Brightness.dark
        ? Typography.material2021().white
        : Typography.material2021().black;

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      scaffoldBackgroundColor: background,
      colorScheme: scheme.copyWith(
        surface: surface,
        surfaceContainer: surfaceVariant,
        surfaceContainerLow: surfaceVariant,
        surfaceContainerHighest: surfaceVariant,
        onSurface: onSurface,
        onSurfaceVariant: onSurfaceVariant,
        outline: outline,
      ),
      textTheme: textTheme.apply(bodyColor: onSurface, displayColor: onSurface),
      sliderTheme: rodinSliderTheme(accent: primary, outline: outline),
      dividerTheme: DividerThemeData(
        color: RodinSurfaceLines.divider(scheme),
        thickness: 0.8,
      ),
    );
  }
}
