import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/page_motion.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/app/nested_back_controller.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/interaction/interaction_settings.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/control_cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class DisplayStudioScreen extends StatefulWidget {
  const DisplayStudioScreen({this.backend, required this.onBack, super.key});

  final DisplayBackend? backend;

  final VoidCallback onBack;

  @override
  State<DisplayStudioScreen> createState() => _DisplayStudioScreenState();
}

class _DisplayStudioScreenState extends State<DisplayStudioScreen> {
  late final DisplayBackend _backend = widget.backend ?? RodinBackend.instance;

  bool _showColourModes = false;
  bool _colourTransitionForward = true;

  @override
  void initState() {
    super.initState();

    RodinNestedBackController.attach(
      this,
      _consumeNestedBack,
      canPreview: () => _showColourModes,
    );

    _backend.refresh();
  }

  @override
  void dispose() {
    RodinNestedBackController.detach(this);
    super.dispose();
  }

  bool _consumeNestedBack() {
    if (!_showColourModes) {
      return false;
    }

    _closeColourModes();
    return true;
  }

  void _openColourModes() {
    if (_showColourModes) {
      return;
    }

    setState(() {
      _colourTransitionForward = true;
      _showColourModes = true;
    });
  }

  void _closeColourModes() {
    if (!_showColourModes) {
      return;
    }

    RodinHaptics.back();

    setState(() {
      _colourTransitionForward = false;
      _showColourModes = false;
    });
  }

  Widget _buildColourModes(
    BuildContext context,
    RodinBackendSnapshot snapshot,
    DisplayBackend backend,
    int gamut,
    List<int> expert,
    bool expertEnabled,
  ) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    final Color accent = colors.primary;
    final bool expertCalibrationEnabled =
        expertEnabled && snapshot.displayColor == 0;

    return RodinScrollPage(
      children: <Widget>[
        DetailHeader(title: 'Colour modes', onBack: _closeColourModes),
        const SizedBox(height: 4),
        Text(
          'Adjust color temperature, color gamut, and RGB channels',
          style: TextStyle(fontSize: 13.5, color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 10),

        ChoiceCard(
          title: 'Display colour',
          subtitle: 'ROM-managed by default · Optional colour override',
          icon: Icons.color_lens_rounded,
          accent: accent,
          selectedCode: snapshot.displayColor,
          options: const <ChoiceOption>[
            ChoiceOption(-1, 'OEM Control'),
            ChoiceOption(0, 'Original PRO'),
            ChoiceOption(1, 'Vivid'),
            ChoiceOption(2, 'Saturated'),
          ],
          enabled: expertEnabled,
          onSelected: backend.setDisplayColor,
        ),
        const SizedBox(height: 9),

        ChoiceCard(
          title: 'Colour temperature',
          subtitle: 'ROM-managed by default · Optional temperature override',
          icon: Icons.thermostat_rounded,
          accent: const Color(0xFFFFB84D),
          selectedCode: snapshot.displayTemp,
          options: const <ChoiceOption>[
            ChoiceOption(-1, 'OEM Control'),
            ChoiceOption(1, 'Warm'),
            ChoiceOption(2, 'Normal'),
            ChoiceOption(3, 'Cold'),
          ],
          enabled: expertEnabled,
          onSelected: backend.setDisplayTemperature,
        ),
        const SizedBox(height: 9),
        const SurfaceCard(
          child: InfoBlock(
            title: 'ROM ownership',
            text:
                'OEM Control stops Rodin Essential from applying this setting at boot or wake. Saved overrides restore automatically. Returning to OEM does not guess your ROM’s colour profile: the current appearance can remain until your ROM reapplies its display settings.',
          ),
        ),
        const SizedBox(height: 9),

        ChoiceCard(
          title: 'Expert gamut',
          subtitle: snapshot.displayColor == 0
              ? 'Original, Display P3 or sRGB'
              : 'Select Original PRO to customize color space',
          icon: Icons.tonality_rounded,
          accent: const Color(0xFF56D8C7),
          selectedCode: gamut,
          options: const <ChoiceOption>[
            ChoiceOption(1, 'Original'),
            ChoiceOption(2, 'Display P3'),
            ChoiceOption(3, 'sRGB'),
          ],
          enabled: expertCalibrationEnabled,
          onSelected: backend.setExpertGamut,
        ),
        const SizedBox(height: 9),

        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  const Text(
                    'Live colour swatch',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  const Spacer(),
                  Builder(
                    builder: (BuildContext context) {
                      final int r = expert[0] >= 0
                          ? expert[0].clamp(0, 255)
                          : 255;
                      final int g = expert[1] >= 0
                          ? expert[1].clamp(0, 255)
                          : 255;
                      final int b = expert[2] >= 0
                          ? expert[2].clamp(0, 255)
                          : 255;
                      return Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: Color.fromRGBO(r, g, b, 0.18),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color: Color.fromRGBO(r, g, b, 0.6),
                          ),
                        ),
                        child: Text(
                          expert[0] >= 0
                              ? 'RGB($r, $g, $b)'
                              : 'DEFAULT (255, 255, 255)',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            fontFamily: 'monospace',
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Builder(
                builder: (BuildContext context) {
                  final int r = expert[0] >= 0 ? expert[0].clamp(0, 255) : 255;
                  final int g = expert[1] >= 0 ? expert[1].clamp(0, 255) : 255;
                  final int b = expert[2] >= 0 ? expert[2].clamp(0, 255) : 255;
                  return AnimatedContainer(
                    duration: const Duration(milliseconds: 100),
                    height: 46,
                    decoration: BoxDecoration(
                      color: Color.fromRGBO(r, g, b, 1.0),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.25),
                        width: 1.5,
                      ),
                      boxShadow: <BoxShadow>[
                        BoxShadow(
                          color: Color.fromRGBO(r, g, b, 0.4),
                          blurRadius: 16,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),

        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'RGB channels',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 2),
              Text(
                'Live expert channel calibration',
                style: TextStyle(
                  fontSize: 11.2,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),

              _ExpertSliderRow(
                title: 'R',
                value: expert[0],
                min: 0,
                max: 255,
                defaultValue: 255,
                activeColor: const Color(0xFFFF3B30),
                enabled: expertCalibrationEnabled,
                onChanged: (int value) => backend.setExpertChannel(1, value),
              ),
              const Divider(height: 8),

              _ExpertSliderRow(
                title: 'G',
                value: expert[1],
                min: 0,
                max: 255,
                defaultValue: 255,
                activeColor: const Color(0xFF34C759),
                enabled: expertCalibrationEnabled,
                onChanged: (int value) => backend.setExpertChannel(2, value),
              ),
              const Divider(height: 8),

              _ExpertSliderRow(
                title: 'B',
                value: expert[2],
                min: 0,
                max: 255,
                defaultValue: 255,
                activeColor: const Color(0xFF007AFF),
                enabled: expertCalibrationEnabled,
                onChanged: (int value) => backend.setExpertChannel(3, value),
              ),
            ],
          ),
        ),
        const SizedBox(height: 9),

        SurfaceCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                'HSV & tone',
                style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 2),
              Text(
                'Live colour and tone shaping',
                style: TextStyle(
                  fontSize: 11.2,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),

              _ExpertSliderRow(
                title: 'Hue',
                value: expert[3],
                min: 0,
                max: 255,
                defaultValue: 0,
                activeColor: const Color(0xFFFF9F0A),
                enabled: expertCalibrationEnabled,
                onChanged: (int value) => backend.setExpertChannel(4, value),
              ),
              const Divider(height: 8),

              _ExpertSliderRow(
                title: 'Saturation',
                value: expert[4],
                min: -40,
                max: 50,
                defaultValue: 0,
                activeColor: const Color(0xFFBF5AF2),
                enabled: expertCalibrationEnabled,
                onChanged: (int value) => backend.setExpertChannel(5, value),
              ),
              const Divider(height: 8),

              _ExpertSliderRow(
                title: 'Value',
                value: expert[5],
                min: -240,
                max: 255,
                defaultValue: 0,
                activeColor: const Color(0xFF64D2FF),
                enabled: expertCalibrationEnabled,
                onChanged: (int value) => backend.setExpertChannel(6, value),
              ),
              const Divider(height: 8),

              _ExpertSliderRow(
                title: 'Contrast',
                value: expert[6],
                min: 0,
                max: 100,
                defaultValue: 50,
                activeColor: const Color(0xFFFFD60A),
                enabled: expertCalibrationEnabled,
                onChanged: (int value) => backend.setExpertChannel(7, value),
              ),
              const Divider(height: 8),

              _ExpertSliderRow(
                title: 'Gamma',
                value: expert[7],
                min: 254,
                max: 270,
                defaultValue: 262,
                activeColor: const Color(0xFF30D158),
                enabled: expertCalibrationEnabled,
                onChanged: (int value) => backend.setExpertChannel(8, value),
              ),
              const SizedBox(height: 5),

              SizedBox(
                width: double.infinity,
                child: FilledButton.tonalIcon(
                  onPressed: expertCalibrationEnabled
                      ? () {
                          if (backend.resetExpertDisplay()) {
                            RodinHaptics.confirm();
                          } else {
                            RodinHaptics.reject();
                          }
                        }
                      : null,
                  icon: const Icon(Icons.restart_alt_rounded),
                  label: const Text('Restore expert defaults'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildDisplayStudioRoot(
    BuildContext context,
    RodinBackendSnapshot snapshot,
    DisplayBackend backend,
    bool expertEnabled,
  ) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    final Color accent = colors.primary;

    return RodinScrollPage(
      children: <Widget>[
        DetailHeader(title: 'Display Studio', onBack: widget.onBack),
        const SizedBox(height: 4),
        Text(
          'Screen color calibration, HDR, and visual enhancements',
          style: TextStyle(fontSize: 13.5, color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 10),

        HeroCard(
          icon: Icons.palette_rounded,
          accent: accent,
          title: 'Display Engine',
          subtitle: snapshot.displayHal == 1
              ? snapshot.displayColor == -1 && snapshot.displayTemp == -1
                    ? 'OEM Control · Colour modes managed by your ROM'
                    : 'Saved colour overrides · Hardware engine ready'
              : 'Display calibration unavailable',
        ),
        const SizedBox(height: 12),

        const SectionLabel('Display controls'),
        const SizedBox(height: 8),

        FeatureCard(
          icon: Icons.color_lens_rounded,
          accent: accent,
          title: 'Colour modes',
          subtitle: 'Display color, temperature, gamut, RGB, and tone balance',
          onTap: _openColourModes,
        ),

        const SizedBox(height: 12),
        const SectionLabel('Display features'),
        const SizedBox(height: 8),

        SwitchCard(
          icon: Icons.wb_sunny_rounded,
          accent: const Color(0xFFFFB84D),
          title: 'Sunlight mode',
          subtitle: 'Improves screen readability under bright outdoor light',
          value: snapshot.sunlight == 1,
          enabled: expertEnabled,
          stateKnown: snapshot.sunlight >= 0,
          unknownLabel: 'OEM',
          onChanged: backend.setSunlight,
        ),
        const SizedBox(height: 9),

        SwitchCard(
          icon: Icons.brightness_6_rounded,
          accent: const Color(0xFF67C2FF),
          title: 'Silky brightness',
          subtitle: 'Smooth brightness dimming curve for low-light comfort',
          value: snapshot.silky == 1,
          enabled: expertEnabled,
          stateKnown: snapshot.silky >= 0,
          unknownLabel: 'OEM',
          onChanged: backend.setSilky,
        ),
        const SizedBox(height: 9),

        SwitchCard(
          icon: Icons.movie_filter_rounded,
          accent: const Color(0xFFB087FF),
          title: 'Video enhancement',
          subtitle: 'Enhance contrast and detail in movies and video playback',
          value: snapshot.video == 1,
          enabled: expertEnabled,
          stateKnown: snapshot.video >= 0,
          unknownLabel: 'OEM',
          onChanged: backend.setVideoEnhancement,
        ),
        const SizedBox(height: 9),

        SwitchCard(
          icon: Icons.hdr_on_rounded,
          accent: const Color(0xFF74E6C6),
          title: 'Dolby Vision / HDR',
          subtitle: 'Expand dynamic range and depth in HDR content',
          value: snapshot.dolby == 1,
          enabled: expertEnabled,
          stateKnown: snapshot.dolby >= 0,
          unknownLabel: 'OEM',
          onChanged: backend.setDolbyVision,
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return BackendSnapshotBuilder(
      source: _backend,
      builder: (RodinBackendSnapshot snapshot) {
        final DisplayBackend backend = _backend;

        final int gamut = backend.extendedValue(2);

        final List<int> expert = List<int>.generate(
          8,
          (int index) => backend.extendedValue(3 + index),
          growable: false,
        );

        final bool expertEnabled =
            snapshot.controlsAvailable &&
            snapshot.displayHal == 1 &&
            !snapshot.busy;

        final Widget currentPage = _showColourModes
            ? _buildColourModes(
                context,
                snapshot,
                backend,
                gamut,
                expert,
                expertEnabled,
              )
            : _buildDisplayStudioRoot(
                context,
                snapshot,
                backend,
                expertEnabled,
              );

        return AnimatedSwitcher(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : RodinInteractionSettings.motionDuration(320),
          reverseDuration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : RodinInteractionSettings.motionDuration(220),
          layoutBuilder: (Widget? currentChild, List<Widget> previousChildren) {
            return rodinDetailLayout(
              currentChild,
              previousChildren,
              forward: _colourTransitionForward,
            );
          },
          transitionBuilder: (Widget child, Animation<double> animation) {
            return RodinDetailTransition(
              animation: animation,
              previewThrough: true,
              forward: _colourTransitionForward,
              active:
                  child.key ==
                  ValueKey<String>(
                    _showColourModes
                        ? 'display-studio-colour-modes'
                        : 'display-studio-root',
                  ),
              child: child,
            );
          },
          child: KeyedSubtree(
            key: ValueKey<String>(
              _showColourModes
                  ? 'display-studio-colour-modes'
                  : 'display-studio-root',
            ),
            child: RodinPredictivePlane(
              nested: true,
              destination: _showColourModes
                  ? _buildDisplayStudioRoot(
                      context,
                      snapshot,
                      backend,
                      expertEnabled,
                    )
                  : null,
              child: currentPage,
            ),
          ),
        );
      },
    );
  }
}

class _ExpertSliderRow extends StatefulWidget {
  const _ExpertSliderRow({
    required this.title,
    required this.value,
    required this.min,
    required this.max,
    required this.defaultValue,
    required this.enabled,
    required this.onChanged,
    this.activeColor,
  });

  final String title;
  final int value;
  final int min;
  final int max;
  final int defaultValue;
  final bool enabled;
  final bool Function(int) onChanged;
  final Color? activeColor;

  @override
  State<_ExpertSliderRow> createState() => _ExpertSliderRowState();
}

class _ExpertSliderRowState extends State<_ExpertSliderRow> {
  late double _preview;
  bool _dragging = false;

  int _lastSent = 0;
  int _lastAccepted = 0;
  int? _lastHapticBucket;

  DateTime _lastSendAt = DateTime.fromMillisecondsSinceEpoch(0);

  int _hapticBucket(int value) {
    final int span = widget.max - widget.min;

    // About 18 meaningful tactile steps across any channel range.
    // This keeps the slider tactile without buzzing on every pixel.
    final int stride = span <= 18 ? 1 : (span / 18).ceil();

    return (value - widget.min) ~/ stride;
  }

  int _safeValue() {
    if (widget.value >= widget.min && widget.value <= widget.max) {
      return widget.value;
    }

    return widget.defaultValue;
  }

  @override
  void initState() {
    super.initState();
    final int value = _safeValue();
    _preview = value.toDouble();
    _lastSent = value;
    _lastAccepted = value;
  }

  @override
  void didUpdateWidget(covariant _ExpertSliderRow oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (!_dragging &&
        (oldWidget.value != widget.value ||
            oldWidget.min != widget.min ||
            oldWidget.max != widget.max)) {
      final int value = _safeValue();
      _preview = value.toDouble();
      _lastSent = value;
      _lastAccepted = value;
    }
  }

  void _tryLiveApply(int value, {bool force = false}) {
    if (value == _lastSent) {
      return;
    }

    final DateTime now = DateTime.now();

    if (!force && now.difference(_lastSendAt).inMilliseconds < 80) {
      return;
    }

    _lastSendAt = now;
    _lastSent = value;

    final bool accepted = widget.onChanged(value);

    if (accepted) {
      _lastAccepted = value;
    }
  }

  void _start(double value) {
    final int rounded = value.round();

    setState(() {
      _dragging = true;
      _preview = value;
    });

    _lastSent = rounded;
    _lastAccepted = rounded;
    _lastHapticBucket = _hapticBucket(rounded);
    _lastSendAt = DateTime.now();

    RodinHaptics.segment();
  }

  void _drag(double value) {
    setState(() {
      // Local visual/value update happens on every Flutter slider event.
      // The thumb and numeric label therefore follow the finger directly.
      _preview = value;
    });

    final int rounded = value.round().clamp(widget.min, widget.max);

    final int bucket = _hapticBucket(rounded);

    if (_lastHapticBucket != bucket) {
      _lastHapticBucket = bucket;
      RodinHaptics.frequentSegment();
    }

    // Real DisplayFeature HAL updates continue while dragging,
    // but are rate-limited so Binder work cannot make the thumb sticky.
    _tryLiveApply(rounded);
  }

  void _finish(double value) {
    final int rounded = value.round().clamp(widget.min, widget.max);

    _tryLiveApply(rounded, force: true);

    setState(() {
      _dragging = false;
      _preview = rounded.toDouble();
    });

    _lastHapticBucket = null;

    if (_lastAccepted == rounded) {
      RodinHaptics.confirm();
    } else {
      RodinHaptics.reject();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color trackColor = widget.activeColor ?? colors.primary;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  widget.title,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: trackColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  '${_preview.round()}',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w900,
                    color: trackColor,
                    fontFamily: 'monospace',
                  ),
                ),
              ),
            ],
          ),
          RepaintBoundary(
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                activeTrackColor: trackColor,
                thumbColor: trackColor,
                inactiveTrackColor: trackColor.withValues(alpha: 0.18),
                overlayColor: trackColor.withValues(alpha: 0.14),
                trackHeight: 3.5,
                thumbShape: const RoundSliderThumbShape(
                  enabledThumbRadius: 6.5,
                ),
              ),
              child: Slider(
                value: _preview.clamp(
                  widget.min.toDouble(),
                  widget.max.toDouble(),
                ),
                min: widget.min.toDouble(),
                max: widget.max.toDouble(),
                onChangeStart: widget.enabled ? _start : null,
                onChanged: widget.enabled ? _drag : null,
                onChangeEnd: widget.enabled ? _finish : null,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
