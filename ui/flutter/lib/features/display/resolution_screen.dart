import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:rodin_essential_ui/widgets/diagnostic_row.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/bottom_feedback.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/interaction/press_scale.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/control_cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class ResolutionScreen extends StatefulWidget {
  const ResolutionScreen({this.backend, required this.onBack, super.key});

  final ResolutionBackend? backend;

  final VoidCallback onBack;

  @override
  State<ResolutionScreen> createState() => _ResolutionScreenState();
}

class _ResolutionScreenState extends State<ResolutionScreen> {
  late final ResolutionBackend _backend =
      widget.backend ?? RodinBackend.instance;

  int _customWidth = 1080;
  int _customHeight = 2400;
  int _customDensity = 460;
  bool _lockAspectRatio = true;
  bool _applying = false;
  bool _customDefaultsLoaded = false;

  int _densityForWidth(int nativeDensity, int width) =>
      ((nativeDensity * width + 610) ~/ 1220);

  @override
  void initState() {
    super.initState();
    _backend.refresh();
  }

  void _applyResolution(int width, int height, int density, String label) {
    final ResolutionBackend backend = _backend;
    backend.haptic(2);
    setState(() => _applying = true);

    final bool isNative =
        (width <= 0 || height <= 0) || (width == 1220 && height == 2712);

    if (isNative) {
      backend.resetDisplayResolution();
    } else {
      backend.setDisplayResolution(width, height, density);
    }

    Future<void>.delayed(const Duration(milliseconds: 350), () {
      backend.refresh();
      if (mounted) {
        setState(() => _applying = false);
        ScaffoldMessenger.of(context).hideCurrentSnackBar();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 2),
            backgroundColor: Colors.transparent,
            elevation: 0,
            padding: EdgeInsets.zero,
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            content: RodinFeedbackCard(
              tag: 'RESOLUTION',
              icon: Icons.check_circle_rounded,
              accent: const Color(0xFFFFBE63),
              message: isNative
                  ? 'Reset to Rodin Essential native panel'
                  : 'Applied $label ($width × $height @ ${density}DPI)',
            ),
          ),
        );
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    const Color accent = Color(0xFFFFBE63);
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool dark = Theme.of(context).brightness == Brightness.dark;

    return BackendSnapshotBuilder(
      source: _backend,
      builder: (RodinBackendSnapshot snapshot) {
        final ResolutionBackend backend = _backend;
        final int activeWidth = backend.extendedValue(22);
        final int activeHeight = backend.extendedValue(23);
        final int hzX10 = backend.extendedValue(24);
        final int selectedHzX10 = backend.extendedValue(25);
        final int detectedNativeDensity = backend.extendedValue(78);
        final int nativeDensity = detectedNativeDensity > 0
            ? detectedNativeDensity
            : 520;
        final int detectedActiveDensity = backend.extendedValue(38);
        final int activeDensity = detectedActiveDensity > 0
            ? detectedActiveDensity
            : nativeDensity;

        final bool isNative =
            activeWidth <= 0 || (activeWidth == 1220 && activeHeight == 2712);
        final bool isFhd = activeWidth == 1080 && activeHeight == 2400;
        final bool isHd = activeWidth == 720 && activeHeight == 1600;
        final bool isQhd = activeWidth == 1440 && activeHeight == 3200;

        if (!_customDefaultsLoaded && detectedNativeDensity > 0) {
          _customDefaultsLoaded = true;
          if (!isNative && activeWidth > 0 && activeHeight > 0) {
            _customWidth = activeWidth;
            _customHeight = activeHeight;
            _customDensity = activeDensity;
          } else {
            _customDensity = _densityForWidth(nativeDensity, _customWidth);
          }
        }

        String hz(int value) {
          if (value <= 0) return '—';
          final double rate = value / 10.0;
          return value % 10 == 0
              ? '${rate.toStringAsFixed(0)} Hz'
              : '${rate.toStringAsFixed(1)} Hz';
        }

        final String refreshValue =
            hzX10 > 0 && selectedHzX10 > 0 && hzX10 != selectedHzX10
            ? '${hz(hzX10).replaceAll(' Hz', '')} / ${hz(selectedHzX10)}'
            : hz(hzX10 > 0 ? hzX10 : selectedHzX10);
        final int densityMax = nativeDensity * 2 > 800
            ? nativeDensity * 2
            : 800;

        final List<_ResolutionPreset> presets = <_ResolutionPreset>[
          _ResolutionPreset(
            title: 'Native 1.5K Pro',
            badge: '1.5K NATIVE',
            resolutionText: '1220 × 2712',
            width: 1220,
            height: 2712,
            density: nativeDensity,
            aspectRatio: '20:9',
            description:
                'Rodin physical hardware panel resolution. Maximum sharpness and true 1:1 pixel rendering with zero scaling.',
            accentColor: const Color(0xFF59BCFF),
            icon: Icons.auto_awesome_rounded,
            isActive: isNative,
          ),
          _ResolutionPreset(
            title: 'Full HD+ (High Performance)',
            badge: 'FHD+ 1080p',
            resolutionText: '1080 × 2400',
            width: 1080,
            height: 2400,
            density: _densityForWidth(nativeDensity, 1080),
            aspectRatio: '20:9',
            description:
                'Reduces GPU rasterization load by ~22%. Boosts sustained 120 FPS frame stability in heavy 3D games.',
            accentColor: const Color(0xFF38E598),
            icon: Icons.sports_esports_rounded,
            isActive: isFhd,
          ),
          _ResolutionPreset(
            title: 'HD+ (Ultra Battery Saver)',
            badge: 'HD+ 720p',
            resolutionText: '720 × 1600',
            width: 720,
            height: 1600,
            density: _densityForWidth(nativeDensity, 720),
            aspectRatio: '20:9',
            description:
                'Lowest GPU workload and power consumption. Drastically extends battery life in emergency situations.',
            accentColor: const Color(0xFFFFA048),
            icon: Icons.battery_charging_full_rounded,
            isActive: isHd,
          ),
          _ResolutionPreset(
            title: 'Quad HD+ (High Density Canvas)',
            badge: 'QHD+ 1440p',
            resolutionText: '1440 × 3200',
            width: 1440,
            height: 3200,
            density: _densityForWidth(nativeDensity, 1440),
            aspectRatio: '20:9',
            description:
                'Downscaled 2K virtual canvas for maximum screen real estate and ultra-compact multitasking view.',
            accentColor: const Color(0xFFB087FF),
            icon: Icons.fullscreen_rounded,
            isActive: isQhd,
          ),
        ];

        return RodinScrollPage(
          children: <Widget>[
            DetailHeader(title: 'Resolution', onBack: widget.onBack),
            const SizedBox(height: 4),
            Text(
              'ROM-aware resolution and logical-density scaling for Rodin (1220×2712 1.5K AMOLED)',
              style: TextStyle(fontSize: 13.5, color: colors.onSurfaceVariant),
            ),
            const SizedBox(height: 12),

            // Live Hero Card
            SurfaceCard(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: dark ? 0.14 : 0.09),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: accent.withValues(alpha: dark ? 0.28 : 0.18),
                          ),
                        ),
                        child: const Icon(
                          Icons.grid_view_rounded,
                          size: 22,
                          color: accent,
                        ),
                      ),
                      const SizedBox(width: 13),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                activeWidth > 0 && activeHeight > 0
                                    ? '$activeWidth × $activeHeight'
                                    : '1220 × 2712',
                                style: const TextStyle(
                                  fontSize: 21,
                                  fontWeight: FontWeight.w900,
                                  letterSpacing: -0.5,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isNative
                                  ? 'Rodin 1.5K AMOLED Native (1:1 Map)'
                                  : isFhd
                                  ? 'FHD+ High Performance Mode'
                                  : isHd
                                  ? 'HD+ Battery Saver Mode'
                                  : isQhd
                                  ? 'QHD+ Canvas Mode'
                                  : 'Custom Resolution Override',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: (isNative ? const Color(0xFF59BCFF) : accent)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: (isNative ? const Color(0xFF59BCFF) : accent)
                                .withValues(alpha: 0.35),
                          ),
                        ),
                        child: Text(
                          isNative ? '1.5K NATIVE' : 'SCALED',
                          style: TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w900,
                            letterSpacing: 0.7,
                            color: isNative ? const Color(0xFF59BCFF) : accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: <Widget>[
                      _ResolutionMetricPill(
                        icon: Icons.aspect_ratio_rounded,
                        label: 'Aspect',
                        value: '20:9',
                      ),
                      const SizedBox(width: 8),
                      _ResolutionMetricPill(
                        icon: Icons.speed_rounded,
                        label:
                            hzX10 > 0 &&
                                selectedHzX10 > 0 &&
                                hzX10 != selectedHzX10
                            ? 'Live / Selected'
                            : 'Refresh',
                        value: refreshValue,
                      ),
                      const SizedBox(width: 8),
                      _ResolutionMetricPill(
                        icon: Icons.grain_rounded,
                        label: 'Density',
                        value: '$activeDensity DPI',
                      ),
                    ],
                  ),
                  if (!isNative) ...<Widget>[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: const Color(0xFF59BCFF),
                          side: BorderSide(
                            color: const Color(
                              0xFF59BCFF,
                            ).withValues(alpha: 0.4),
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                          ),
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        icon: const Icon(Icons.refresh_rounded, size: 17),
                        label: const Text(
                          'Reset to 1.5K Native (1220 × 2712)',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 13,
                          ),
                        ),
                        onPressed: _applying
                            ? null
                            : () => _applyResolution(
                                1220,
                                2712,
                                nativeDensity,
                                '1.5K Native',
                              ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),

            // Section Header
            Wrap(
              spacing: 12,
              runSpacing: 6,
              children: <Widget>[
                const Text(
                  'RODIN PRESET MAPPINGS',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 1.1,
                  ),
                ),
                Text(
                  '1220×2712 Physical Panel',
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),

            // Presets Cards
            for (final _ResolutionPreset preset in presets) ...<Widget>[
              _PresetCard(
                preset: preset,
                applying: _applying,
                onTap: () => _applyResolution(
                  preset.width,
                  preset.height,
                  preset.density,
                  preset.title,
                ),
              ),
              const SizedBox(height: 9),
            ],

            const SizedBox(height: 8),

            // Custom Resolution Tuner
            SurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      IconTile(
                        icon: Icons.tune_rounded,
                        accent: accent,
                        size: 40,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Text(
                              'Custom Resolution Tuner',
                              style: TextStyle(
                                fontSize: 15.5,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Uses this ROM\'s native density as the scaling baseline',
                              style: TextStyle(
                                fontSize: 11.5,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),

                  // Aspect Ratio Lock Toggle
                  Row(
                    children: <Widget>[
                      Icon(
                        _lockAspectRatio
                            ? Icons.lock_rounded
                            : Icons.lock_open_rounded,
                        size: 17,
                        color: _lockAspectRatio
                            ? accent
                            : colors.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Lock 20:9 Aspect Ratio (Prevents distortion)',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Switch(
                        value: _lockAspectRatio,
                        activeThumbColor: accent,
                        activeTrackColor: accent.withValues(alpha: 0.35),
                        onChanged: (bool value) {
                          setState(() => _lockAspectRatio = value);
                        },
                      ),
                    ],
                  ),
                  const Divider(height: 18),

                  // Width Slider
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 4,
                    children: <Widget>[
                      const Text(
                        'Horizontal Width',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '$_customWidth px',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _customWidth.toDouble(),
                    min: 720,
                    max: 1440,
                    divisions: 72,
                    activeColor: accent,
                    onChangeStart: (_) => RodinHaptics.segment(),
                    onChanged: (double val) {
                      final int w = val.round();
                      setState(() {
                        _customWidth = w;
                        if (_lockAspectRatio) {
                          _customHeight = (w * 2712 ~/ 1220);
                          _customDensity = _densityForWidth(nativeDensity, w);
                        }
                      });
                      RodinHaptics.frequentSegment();
                    },
                    onChangeEnd: (_) => RodinHaptics.confirm(),
                  ),

                  // Height Slider
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 4,
                    children: <Widget>[
                      const Text(
                        'Vertical Height',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '$_customHeight px',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _customHeight.toDouble().clamp(1600, 3200),
                    min: 1600,
                    max: 3200,
                    divisions: 160,
                    activeColor: accent,
                    onChangeStart: _lockAspectRatio
                        ? null
                        : (_) => RodinHaptics.segment(),
                    onChanged: _lockAspectRatio
                        ? null
                        : (double val) {
                            setState(() => _customHeight = val.round());
                            RodinHaptics.frequentSegment();
                          },
                    onChangeEnd: _lockAspectRatio
                        ? null
                        : (_) => RodinHaptics.confirm(),
                  ),

                  // Density Slider
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 12,
                    runSpacing: 4,
                    children: <Widget>[
                      const Text(
                        'Pixel Density (DPI)',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '$_customDensity DPI',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w900,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                  Slider(
                    value: _customDensity
                        .toDouble()
                        .clamp(160.0, densityMax.toDouble())
                        .toDouble(),
                    min: 160,
                    max: densityMax.toDouble(),
                    divisions: (densityMax - 160) ~/ 5,
                    activeColor: accent,
                    onChangeStart: (_) => RodinHaptics.segment(),
                    onChanged: (double val) {
                      setState(() => _customDensity = val.round());
                      RodinHaptics.frequentSegment();
                    },
                    onChangeEnd: (_) => RodinHaptics.confirm(),
                  ),

                  const SizedBox(height: 6),
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accent,
                        foregroundColor: Colors.black,
                        padding: const EdgeInsets.symmetric(vertical: 13),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(13),
                        ),
                      ),
                      icon: const Icon(Icons.check_rounded, size: 18),
                      label: Text(
                        _applying
                            ? 'Applying...'
                            : 'Apply Custom $_customWidth × $_customHeight (${_customDensity}DPI)',
                        style: const TextStyle(
                          fontWeight: FontWeight.w900,
                          fontSize: 13.5,
                        ),
                      ),
                      onPressed: _applying
                          ? null
                          : () => _applyResolution(
                              _customWidth,
                              _customHeight,
                              _customDensity,
                              'Custom',
                            ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Hardware Telemetry
            SurfaceCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  const Text(
                    'Rodin Display Architecture',
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 10),
                  DiagnosticRow(
                    label: 'Physical Panel Size',
                    good: true,
                    detail: '1220 × 2712 (1.5K AMOLED)',
                  ),
                  const Divider(height: 14),
                  DiagnosticRow(
                    label: 'ROM Native Logical Density',
                    good: true,
                    detail: '$nativeDensity DPI (detected automatically)',
                  ),
                  const Divider(height: 14),
                  DiagnosticRow(
                    label: 'Refresh Rate',
                    good: true,
                    detail:
                        hzX10 > 0 && selectedHzX10 > 0 && hzX10 != selectedHzX10
                        ? '${hz(hzX10)} live · ${hz(selectedHzX10)} selected'
                        : '${hz(hzX10 > 0 ? hzX10 : selectedHzX10)} system managed',
                  ),
                  const Divider(height: 14),
                  DiagnosticRow(
                    label: 'Panel Aspect Ratio',
                    good: true,
                    detail: '20:9 (Native Precision)',
                  ),
                  const Divider(height: 14),
                  DiagnosticRow(
                    label: 'Active Canvas Mode',
                    good: true,
                    detail: isNative
                        ? '1:1 Native Physical'
                        : '$activeWidth × $activeHeight Scaled',
                  ),
                ],
              ),
            ),
          ],
        );
      },
    );
  }
}

class _ResolutionPreset {
  const _ResolutionPreset({
    required this.title,
    required this.badge,
    required this.resolutionText,
    required this.width,
    required this.height,
    required this.density,
    required this.aspectRatio,
    required this.description,
    required this.accentColor,
    required this.icon,
    required this.isActive,
  });

  final String title;
  final String badge;
  final String resolutionText;
  final int width;
  final int height;
  final int density;
  final String aspectRatio;
  final String description;
  final Color accentColor;
  final IconData icon;
  final bool isActive;
}

class _PresetCard extends StatelessWidget {
  const _PresetCard({
    required this.preset,
    required this.applying,
    required this.onTap,
  });

  final _ResolutionPreset preset;
  final bool applying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return PressScale(
      onTap: applying || preset.isActive ? null : onTap,
      child: SurfaceCard(
        padding: const EdgeInsets.all(15),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: preset.accentColor.withValues(
                      alpha: dark ? 0.14 : 0.09,
                    ),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: preset.accentColor.withValues(
                        alpha: dark ? 0.28 : 0.18,
                      ),
                    ),
                  ),
                  child: Icon(preset.icon, size: 19, color: preset.accentColor),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          preset.title,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${preset.resolutionText} · ${preset.density} DPI · ${preset.aspectRatio}',
                          style: TextStyle(
                            fontSize: 11.2,
                            fontWeight: FontWeight.w700,
                            color: preset.accentColor,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: preset.isActive
                        ? preset.accentColor.withValues(alpha: 0.18)
                        : colors.surfaceContainerHighest.withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: preset.isActive
                          ? preset.accentColor.withValues(alpha: 0.45)
                          : colors.outline.withValues(alpha: 0.2),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: <Widget>[
                      if (preset.isActive) ...<Widget>[
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: preset.accentColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 5),
                      ],
                      Text(
                        preset.isActive ? 'ACTIVE' : preset.badge,
                        style: TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.6,
                          color: preset.isActive
                              ? preset.accentColor
                              : colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
              preset.description,
              style: TextStyle(
                fontSize: 11.8,
                height: 1.35,
                color: colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResolutionMetricPill extends StatelessWidget {
  const _ResolutionMetricPill({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool dark = Theme.of(context).brightness == Brightness.dark;

    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(
            alpha: dark ? 0.35 : 0.6,
          ),
          borderRadius: BorderRadius.circular(11),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 13, color: colors.onSurfaceVariant),
            const SizedBox(width: 5),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      value,
                      style: const TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
