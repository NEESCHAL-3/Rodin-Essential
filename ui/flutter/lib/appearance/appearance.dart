import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/app/rodin_theme.dart';

enum RodinBackgroundStyle { system, midnight, aurora, custom }

class RodinAppearanceConfig {
  const RodinAppearanceConfig({
    required this.themePreference,
    required this.backgroundStyle,
    required this.backgroundBlur,
    required this.customPath,
    this.accentIndex = 0,
    this.cardRadius = 22.0,
    this.cardStyle = 0,
    this.heroGlow = true,
    this.coreVisualizerStyle = 0,
  });

  const RodinAppearanceConfig.defaults()
    : themePreference = RodinThemePreference.system,
      backgroundStyle = RodinBackgroundStyle.system,
      backgroundBlur = 0,
      customPath = '',
      accentIndex = 0,
      cardRadius = 22.0,
      cardStyle = 0,
      heroGlow = true,
      coreVisualizerStyle = 0;

  final RodinThemePreference themePreference;
  final RodinBackgroundStyle backgroundStyle;
  final double backgroundBlur;
  final String customPath;
  final int accentIndex;
  final double cardRadius;
  final int cardStyle;
  final bool heroGlow;
  final int coreVisualizerStyle;

  static const List<Color> accents = <Color>[
    Color(0xFF59BCFF), // Electric Azure (Default)
    Color(0xFF00E5FF), // Neon Cyan
    Color(0xFF38E598), // Emerald Mint
    Color(0xFFB087FF), // Cyber Violet
    Color(0xFFFFA048), // Hyper Amber
    Color(0xFFFF5376), // Crimson Rose
    Color(0xFFD0D7DE), // Titanium Slate
  ];

  static const List<String> accentNames = <String>[
    'Azure',
    'Cyan',
    'Mint',
    'Violet',
    'Amber',
    'Rose',
    'Titanium',
  ];

  Color get activeAccent => accents[accentIndex.clamp(0, accents.length - 1)];

  RodinAppearanceConfig copyWith({
    RodinThemePreference? themePreference,
    RodinBackgroundStyle? backgroundStyle,
    double? backgroundBlur,
    String? customPath,
    int? accentIndex,
    double? cardRadius,
    int? cardStyle,
    bool? heroGlow,
    int? coreVisualizerStyle,
  }) {
    return RodinAppearanceConfig(
      themePreference: themePreference ?? this.themePreference,
      backgroundStyle: backgroundStyle ?? this.backgroundStyle,
      backgroundBlur: backgroundBlur ?? this.backgroundBlur,
      customPath: customPath ?? this.customPath,
      accentIndex: accentIndex ?? this.accentIndex,
      cardRadius: cardRadius ?? this.cardRadius,
      cardStyle: cardStyle ?? this.cardStyle,
      heroGlow: heroGlow ?? this.heroGlow,
      coreVisualizerStyle: coreVisualizerStyle ?? this.coreVisualizerStyle,
    );
  }

  Map<String, Object> toJson() {
    return <String, Object>{
      'themeMode': themePreference.name,
      'backgroundStyle': backgroundStyle.name,
      'backgroundBlur': backgroundBlur,
      'customPath': customPath,
      'accentIndex': accentIndex,
      'cardRadius': cardRadius,
      'cardStyle': cardStyle,
      'heroGlow': heroGlow,
      'coreVisualizerStyle': coreVisualizerStyle,
    };
  }

  static RodinAppearanceConfig fromJson(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      return const RodinAppearanceConfig.defaults();
    }

    final RodinThemePreference themePreference =
        RodinThemeController.preferenceFromName(raw['themeMode']?.toString());

    final String styleName = raw['backgroundStyle']?.toString() ?? 'system';

    final RodinBackgroundStyle style = RodinBackgroundStyle.values.firstWhere(
      (RodinBackgroundStyle value) => value.name == styleName,
      orElse: () => RodinBackgroundStyle.system,
    );

    final num? blurRaw = raw['backgroundBlur'] as num?;
    final double blur = (blurRaw?.toDouble() ?? 0).clamp(0.0, 28.0).toDouble();

    final int accentIndex = (raw['accentIndex'] as num?)?.toInt() ?? 0;
    final double cardRadius = (raw['cardRadius'] as num?)?.toDouble() ?? 22.0;
    final int cardStyle = (raw['cardStyle'] as num?)?.toInt() ?? 0;
    final bool heroGlow = raw['heroGlow'] as bool? ?? true;
    final int coreVisualizerStyle =
        (raw['coreVisualizerStyle'] as num?)?.toInt() ?? 0;

    return RodinAppearanceConfig(
      themePreference: themePreference,
      backgroundStyle: style,
      backgroundBlur: blur,
      customPath: raw['customPath']?.toString() ?? '',
      accentIndex: accentIndex,
      cardRadius: cardRadius,
      cardStyle: cardStyle,
      heroGlow: heroGlow,
      coreVisualizerStyle: coreVisualizerStyle,
    );
  }
}

class RodinAppearanceScope extends InheritedWidget {
  const RodinAppearanceScope({
    required this.config,
    required super.child,
    super.key,
  });

  final RodinAppearanceConfig config;

  static RodinAppearanceConfig of(BuildContext context) {
    final RodinAppearanceScope? scope = context
        .dependOnInheritedWidgetOfExactType<RodinAppearanceScope>();
    return scope?.config ?? const RodinAppearanceConfig.defaults();
  }

  @override
  bool updateShouldNotify(RodinAppearanceScope oldWidget) {
    return config != oldWidget.config;
  }
}
