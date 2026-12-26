import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:rodin_essential_ui/features/settings/gallery_browser.dart';
import 'package:rodin_essential_ui/features/settings/service_settings_card.dart';
import 'dart:io';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/app/rodin_theme.dart';
import 'package:rodin_essential_ui/appearance/appearance.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/interaction/interaction_settings.dart';
import 'package:rodin_essential_ui/interaction/press_scale.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    this.backend,
    required this.config,
    required this.onThemePreferenceChanged,
    required this.onBackgroundStyleChanged,
    required this.onCustomBackgroundSelected,
    required this.onBlurChanged,
    required this.onBlurChangeEnd,
    required this.onHorizontalControlActive,
    required this.onResetAppearance,
    required this.onAccentChanged,
    required this.onCardRadiusChanged,
    required this.onCardStyleChanged,
    required this.onHeroGlowChanged,
    required this.onCoreVisualizerStyleChanged,
    super.key,
  });

  final PhotoPermissionBackend? backend;

  final RodinAppearanceConfig config;
  final ValueChanged<RodinThemePreference> onThemePreferenceChanged;
  final ValueChanged<RodinBackgroundStyle> onBackgroundStyleChanged;
  final ValueChanged<String> onCustomBackgroundSelected;
  final ValueChanged<double> onBlurChanged;
  final ValueChanged<double> onBlurChangeEnd;
  final ValueChanged<bool> onHorizontalControlActive;
  final VoidCallback onResetAppearance;
  final ValueChanged<int> onAccentChanged;
  final ValueChanged<double> onCardRadiusChanged;
  final ValueChanged<int> onCardStyleChanged;
  final ValueChanged<bool> onHeroGlowChanged;
  final ValueChanged<int> onCoreVisualizerStyleChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final PhotoPermissionBackend _backend =
      widget.backend ?? RodinBackend.instance;

  bool _choosingPhoto = false;
  String? _photoMessage;

  Future<int> _ensurePhotoPermission() async {
    final PhotoPermissionBackend backend = _backend;

    int state = backend.photoPermissionState();

    if (state > 0) {
      return state;
    }

    if (!backend.requestPhotoPermission()) {
      return 0;
    }

    for (int i = 0; i < 100; i += 1) {
      await Future<void>.delayed(const Duration(milliseconds: 200));

      if (!mounted) {
        return 0;
      }

      state = backend.photoPermissionState();

      if (state > 0) {
        return state;
      }
    }

    return 0;
  }

  String _privateBackgroundPath(String selected) {
    final String lower = selected.toLowerCase();

    String extension = '.jpg';

    if (lower.endsWith('.png')) {
      extension = '.png';
    } else if (lower.endsWith('.webp')) {
      extension = '.webp';
    }

    final int nonce = DateTime.now().microsecondsSinceEpoch;

    return '${Directory.systemTemp.parent.path}'
        '/files/rodin-custom-background-'
        '$nonce$extension';
  }

  Future<void> _choosePhoto() async {
    if (_choosingPhoto) {
      return;
    }

    setState(() {
      _choosingPhoto = true;
      _photoMessage = null;
    });

    final int permissionState = await _ensurePhotoPermission();

    if (!mounted) {
      return;
    }

    if (permissionState <= 0) {
      setState(() {
        _choosingPhoto = false;
        _photoMessage =
            'Photo access was not granted. '
            'Rodin Essential keeps working '
            'normally without it.';
      });

      return;
    }

    final String? selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: false,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.38),
      builder: (BuildContext context) {
        return FractionallySizedBox(
          heightFactor: 0.91,
          child: RodinGalleryBrowser(permissionState: permissionState),
        );
      },
    );

    if (!mounted) {
      return;
    }

    if (selected == null) {
      setState(() {
        _choosingPhoto = false;
      });

      return;
    }

    try {
      final String destination = _privateBackgroundPath(selected);

      final File target = File(destination);

      await target.parent.create(recursive: true);

      await File(selected).copy(target.path);

      // Decode the new unique FileImage first so the shell swaps to an
      // already-ready provider. No restart and no stale same-path cache.
      await precacheImage(FileImage(target), context);

      if (!mounted) {
        return;
      }

      widget.onCustomBackgroundSelected(target.path);

      setState(() {
        _choosingPhoto = false;
        _photoMessage = 'Custom background applied';
      });
    } catch (_) {
      if (!mounted) {
        return;
      }

      setState(() {
        _choosingPhoto = false;
        _photoMessage =
            'That image could not be '
            'applied.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final RodinAppearanceConfig config = widget.config;

    return RodinScrollPage(
      children: <Widget>[
        const RodinHeader(
          title: 'Settings',
          subtitle: 'Service controls, theme, and customization',
          large: false,
        ),
        const SizedBox(height: 10),

        // 1. LIVE PREVIEW CARD
        ServiceSettingsCard(onResetAppearance: widget.onResetAppearance),
        const SizedBox(height: 20),
        const SectionLabel('Live preview'),
        const SizedBox(height: 8),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: config.activeAccent,
                      shape: BoxShape.circle,
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: config.activeAccent.withValues(alpha: 0.8),
                          blurRadius: 8,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 7),
                  Text(
                    'ACTIVE STYLE PREVIEW',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.1,
                      color: config.activeAccent,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: config.activeAccent.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: config.activeAccent.withValues(alpha: 0.28),
                      ),
                    ),
                    child: Text(
                      '${config.cardRadius.toInt()}px radius',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: config.activeAccent,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Row(
                children: <Widget>[
                  IconTile(
                    icon: Icons.palette_rounded,
                    accent: config.activeAccent,
                    size: 44,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'Rodin Essential Custom Surface',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${RodinAppearanceConfig.accentNames[config.accentIndex]} accent · ${switch (config.cardStyle) {
                            1 => 'Frosted Glass',
                            2 => 'Neon Ambient Edge',
                            3 => 'Minimal Slate',
                            _ => 'AMOLED Deep',
                          }}',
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
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2. ACCENT COLOR STUDIO
        const SectionLabel('Accent color'),
        const SizedBox(height: 8),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Signature color palette',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Changes primary highlights, toggles, badges, and card accents.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 9,
                runSpacing: 9,
                children: <Widget>[
                  for (
                    int i = 0;
                    i < RodinAppearanceConfig.accents.length;
                    i++
                  ) ...<Widget>[
                    PressScale(
                      onTap: () {
                        widget.onAccentChanged(i);
                        RodinHaptics.tap();
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: config.accentIndex == i
                              ? RodinAppearanceConfig.accents[i].withValues(
                                  alpha: 0.16,
                                )
                              : colors.surfaceContainer.withValues(alpha: 0.8),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: config.accentIndex == i
                                ? RodinAppearanceConfig.accents[i]
                                : colors.outline.withValues(alpha: 0.22),
                            width: config.accentIndex == i ? 1.5 : 1.0,
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 12,
                              height: 12,
                              decoration: BoxDecoration(
                                color: RodinAppearanceConfig.accents[i],
                                shape: BoxShape.circle,
                                boxShadow: config.accentIndex == i
                                    ? <BoxShadow>[
                                        BoxShadow(
                                          color: RodinAppearanceConfig
                                              .accents[i]
                                              .withValues(alpha: 0.6),
                                          blurRadius: 6,
                                        ),
                                      ]
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 6),
                            Text(
                              RodinAppearanceConfig.accentNames[i],
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: config.accentIndex == i
                                    ? FontWeight.w800
                                    : FontWeight.w600,
                                color: config.accentIndex == i
                                    ? colors.onSurface
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 3. CARD & SURFACE ELEMENTS
        const SectionLabel('Card & surface elements'),
        const SizedBox(height: 8),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Corner curvature',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Adjust how rounded UI cards, tiles, and panels appear.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: <Widget>[
                  _RodinAppearanceChoice(
                    label: 'Sharp (10px)',
                    icon: Icons.square_outlined,
                    selected: (config.cardRadius - 10.0).abs() < 1.0,
                    onTap: () {
                      widget.onCardRadiusChanged(10.0);
                      RodinHaptics.tap();
                    },
                  ),
                  _RodinAppearanceChoice(
                    label: 'Classic (16px)',
                    icon: Icons.rounded_corner_rounded,
                    selected: (config.cardRadius - 16.0).abs() < 1.0,
                    onTap: () {
                      widget.onCardRadiusChanged(16.0);
                      RodinHaptics.tap();
                    },
                  ),
                  _RodinAppearanceChoice(
                    label: 'Squircle (22px)',
                    icon: Icons.crop_square_rounded,
                    selected: (config.cardRadius - 22.0).abs() < 1.0,
                    onTap: () {
                      widget.onCardRadiusChanged(22.0);
                      RodinHaptics.tap();
                    },
                  ),
                  _RodinAppearanceChoice(
                    label: 'Pill (28px)',
                    icon: Icons.circle_outlined,
                    selected: (config.cardRadius - 28.0).abs() < 1.0,
                    onTap: () {
                      widget.onCardRadiusChanged(28.0);
                      RodinHaptics.tap();
                    },
                  ),
                ],
              ),
              const Divider(height: 22),
              const Text(
                'Surface visual style',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Select the material finish for cards across all screens.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: <Widget>[
                  _RodinAppearanceChoice(
                    label: 'AMOLED Deep',
                    icon: Icons.dark_mode_outlined,
                    selected: config.cardStyle == 0,
                    onTap: () {
                      widget.onCardStyleChanged(0);
                      RodinHaptics.tap();
                    },
                  ),
                  _RodinAppearanceChoice(
                    label: 'Frosted Glass',
                    icon: Icons.blur_on_rounded,
                    selected: config.cardStyle == 1,
                    onTap: () {
                      widget.onCardStyleChanged(1);
                      RodinHaptics.tap();
                    },
                  ),
                  _RodinAppearanceChoice(
                    label: 'Neon Edge',
                    icon: Icons.auto_awesome_outlined,
                    selected: config.cardStyle == 2,
                    onTap: () {
                      widget.onCardStyleChanged(2);
                      RodinHaptics.tap();
                    },
                  ),
                  _RodinAppearanceChoice(
                    label: 'Minimal Slate',
                    icon: Icons.layers_outlined,
                    selected: config.cardStyle == 3,
                    onTap: () {
                      widget.onCardStyleChanged(3);
                      RodinHaptics.tap();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 4. VISUAL ELEMENTS & DASHBOARD
        const SectionLabel('Visual elements'),
        const SizedBox(height: 8),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text(
                          'Device pulse ambient halo',
                          style: TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Display a glowing ambient halo behind the Home dashboard.',
                          style: TextStyle(
                            fontSize: 11.2,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Switch.adaptive(
                    value: config.heroGlow,
                    onChanged: (bool enabled) {
                      widget.onHeroGlowChanged(enabled);
                      RodinHaptics.tap();
                    },
                  ),
                ],
              ),
              const Divider(height: 20),
              const Text(
                'CPU core visualizer style',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Choose how processor cores are displayed on the Home hero.',
                style: TextStyle(
                  fontSize: 11.2,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: <Widget>[
                  _RodinAppearanceChoice(
                    label: 'Capsules',
                    icon: Icons.view_column_rounded,
                    selected: config.coreVisualizerStyle == 0,
                    onTap: () {
                      widget.onCoreVisualizerStyleChanged(0);
                      RodinHaptics.tap();
                    },
                  ),
                  _RodinAppearanceChoice(
                    label: 'Neon Dots',
                    icon: Icons.radio_button_checked_rounded,
                    selected: config.coreVisualizerStyle == 1,
                    onTap: () {
                      widget.onCoreVisualizerStyleChanged(1);
                      RodinHaptics.tap();
                    },
                  ),
                  _RodinAppearanceChoice(
                    label: 'Energy Bar',
                    icon: Icons.horizontal_distribute_rounded,
                    selected: config.coreVisualizerStyle == 2,
                    onTap: () {
                      widget.onCoreVisualizerStyleChanged(2);
                      RodinHaptics.tap();
                    },
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 5. THEME MODE
        const SectionLabel('Theme'),
        const SizedBox(height: 9),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'App theme',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Use Android automatically or force Rodin Essential to Light or pure AMOLED Black.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: <Widget>[
                  _RodinAppearanceChoice(
                    label: 'System',
                    icon: Icons.brightness_auto_rounded,
                    selected:
                        config.themePreference == RodinThemePreference.system,
                    onTap: () => widget.onThemePreferenceChanged(
                      RodinThemePreference.system,
                    ),
                  ),
                  _RodinAppearanceChoice(
                    label: 'Light',
                    icon: Icons.light_mode_rounded,
                    selected:
                        config.themePreference == RodinThemePreference.light,
                    onTap: () => widget.onThemePreferenceChanged(
                      RodinThemePreference.light,
                    ),
                  ),
                  _RodinAppearanceChoice(
                    label: 'AMOLED',
                    icon: Icons.dark_mode_rounded,
                    selected:
                        config.themePreference == RodinThemePreference.dark,
                    onTap: () => widget.onThemePreferenceChanged(
                      RodinThemePreference.dark,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 13),

        // 6. INTERACTION & MOTION
        const SectionLabel('Interaction'),
        const SizedBox(height: 9),
        ValueListenableBuilder<int>(
          valueListenable: RodinInteractionSettings.revision,
          builder: (BuildContext context, int revision, Widget? child) {
            final ColorScheme colors = Theme.of(context).colorScheme;

            return SurfaceCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Container(
                        width: 38,
                        height: 38,
                        decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(13),
                        ),
                        child: Icon(
                          Icons.motion_photos_on_rounded,
                          color: colors.primary,
                          size: 21,
                        ),
                      ),
                      const SizedBox(width: 11),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Text(
                              'Motion feel',
                              style: TextStyle(
                                fontSize: 14.5,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              RodinInteractionSettings.motionLabel,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                color: colors.primary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                        decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: 0.10),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '${RodinInteractionSettings.motionSpeed.toStringAsFixed(2)}×',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                            color: colors.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 9),
                  Text(
                    'One control now tunes navigation pace, easing, press depth, fades, and page movement across the whole app.',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.35,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 11),
                  Container(
                    height: 42,
                    padding: const EdgeInsets.symmetric(horizontal: 7),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainerHighest.withValues(
                        alpha: 0.45,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: colors.outline.withValues(alpha: 0.28),
                      ),
                    ),
                    child: AnimatedAlign(
                      duration: RodinInteractionSettings.motionDuration(300),
                      curve: RodinInteractionSettings.transitionCurve,
                      alignment: Alignment(
                        -1.0 + RodinInteractionSettings.motionProgress * 2.0,
                        0,
                      ),
                      child: Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          color: colors.primary,
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: <BoxShadow>[
                            BoxShadow(
                              color: colors.primary.withValues(alpha: 0.28),
                              blurRadius: 12,
                              spreadRadius: -2,
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.arrow_forward_rounded,
                          size: 17,
                          color: colors.onPrimary,
                        ),
                      ),
                    ),
                  ),
                  Slider(
                    min: 0.75,
                    max: 1.35,
                    divisions: 24,
                    value: RodinInteractionSettings.motionSpeed,
                    onChangeStart: (_) {
                      widget.onHorizontalControlActive(true);
                      RodinHaptics.segment();
                    },
                    onChanged: (double value) {
                      setState(() {
                        RodinInteractionSettings.previewMotionSpeed(value);
                      });
                      RodinHaptics.frequentSegment();
                    },
                    onChangeEnd: (double value) {
                      RodinInteractionSettings.commitMotionSpeed(value);
                      widget.onHorizontalControlActive(false);
                      RodinHaptics.confirm();
                    },
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: <Widget>[
                        Text(
                          'Relaxed',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          'Balanced',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          'Direct',
                          style: TextStyle(
                            fontSize: 10.5,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () {
                        setState(() {
                          RodinInteractionSettings.resetMotion();
                        });
                        RodinHaptics.confirm();
                      },
                      icon: const Icon(Icons.restart_alt_rounded, size: 17),
                      label: const Text('Reset to balanced'),
                    ),
                  ),
                  const SizedBox(height: 2),
                  const Divider(height: 18),
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            const Text(
                              'Haptic feedback',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Android semantic feedback for taps, toggles, choices and sliders.',
                              style: TextStyle(
                                fontSize: 11.2,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Switch.adaptive(
                        value: RodinInteractionSettings.hapticsEnabled,
                        onChanged: (bool enabled) {
                          if (!enabled) {
                            RodinHaptics.toggle(false);
                          }

                          RodinInteractionSettings.setHaptics(enabled);

                          if (enabled) {
                            RodinHaptics.confirm();
                          }
                        },
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 13),

        // 7. APP BACKGROUND
        const SectionLabel('App background'),
        const SizedBox(height: 9),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'Background style',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              Text(
                'Midnight and Aurora now stay behind the controls instead of competing with them.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 7,
                runSpacing: 7,
                children: <Widget>[
                  _RodinAppearanceChoice(
                    label: 'System',
                    icon: Icons.phone_android_rounded,
                    selected:
                        config.backgroundStyle == RodinBackgroundStyle.system,
                    onTap: () => widget.onBackgroundStyleChanged(
                      RodinBackgroundStyle.system,
                    ),
                  ),
                  _RodinAppearanceChoice(
                    label: 'Midnight',
                    icon: Icons.nights_stay_rounded,
                    selected:
                        config.backgroundStyle == RodinBackgroundStyle.midnight,
                    onTap: () => widget.onBackgroundStyleChanged(
                      RodinBackgroundStyle.midnight,
                    ),
                  ),
                  _RodinAppearanceChoice(
                    label: 'Aurora',
                    icon: Icons.auto_awesome_rounded,
                    selected:
                        config.backgroundStyle == RodinBackgroundStyle.aurora,
                    onTap: () => widget.onBackgroundStyleChanged(
                      RodinBackgroundStyle.aurora,
                    ),
                  ),
                  _RodinAppearanceChoice(
                    label: _choosingPhoto ? 'Opening…' : 'Gallery',
                    icon: Icons.photo_library_rounded,
                    selected:
                        config.backgroundStyle == RodinBackgroundStyle.custom,
                    onTap: _choosePhoto,
                  ),
                ],
              ),
              if (_photoMessage != null) ...<Widget>[
                const SizedBox(height: 9),
                Text(
                  _photoMessage!,
                  style: TextStyle(
                    fontSize: 11,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 9),
        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Expanded(
                    child: Text(
                      'Background blur',
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    config.backgroundBlur < 0.5
                        ? 'Off'
                        : config.backgroundBlur.toStringAsFixed(0),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: colors.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                'Blur affects only the wallpaper. Cards, text and controls remain sharp.',
                style: TextStyle(
                  fontSize: 11.5,
                  color: colors.onSurfaceVariant,
                ),
              ),
              Slider(
                min: 0,
                max: 28,
                divisions: 28,
                value: config.backgroundBlur.clamp(0.0, 28.0).toDouble(),
                onChangeStart: (_) {
                  widget.onHorizontalControlActive(true);
                  RodinHaptics.segment();
                },
                onChanged: (double value) {
                  widget.onBlurChanged(value);
                  RodinHaptics.frequentSegment();
                },
                onChangeEnd: (double value) {
                  widget.onBlurChangeEnd(value);
                  widget.onHorizontalControlActive(false);
                  RodinHaptics.confirm();
                },
              ),
            ],
          ),
        ),
        if (config.customPath.isNotEmpty) ...<Widget>[
          const SizedBox(height: 9),
          SurfaceCard(
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.check_circle_rounded,
                  size: 20,
                  color: colors.secondary,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'The selected image is copied into Rodin Essential private storage so it remains usable after photo permission changes.',
                    style: TextStyle(
                      fontSize: 11.5,
                      height: 1.32,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 9),
        PressScale(
          onTap: widget.onResetAppearance,
          child: SurfaceCard(
            child: Row(
              children: <Widget>[
                Icon(
                  Icons.restart_alt_rounded,
                  color: colors.secondary,
                  size: 22,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Reset all appearance settings',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _RodinAppearanceChoice extends StatelessWidget {
  const _RodinAppearanceChoice({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool dark = theme.brightness == Brightness.dark;

    return PressScale(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
        decoration: BoxDecoration(
          color: selected
              ? colors.primary.withValues(alpha: dark ? 0.17 : 0.12)
              : colors.surfaceContainer.withValues(alpha: dark ? 0.92 : 0.94),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: selected
                ? colors.primary.withValues(alpha: 0.32)
                : colors.outline.withValues(alpha: dark ? 0.62 : 0.72),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              icon,
              size: 17,
              color: selected ? colors.primary : colors.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
