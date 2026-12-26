import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/backend/bypass_telemetry.dart';
import 'package:rodin_essential_ui/bypass_threshold_selector.dart';
import 'package:rodin_essential_ui/surface_lines.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/interaction/press_scale.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class ChargingScreen extends StatefulWidget {
  const ChargingScreen({
    this.backend,
    required this.onBack,
    this.focusRequest = 0,
    super.key,
  });

  final ChargingBackend? backend;
  final int focusRequest;

  final VoidCallback onBack;

  @override
  State<ChargingScreen> createState() => _ChargingScreenState();
}

class _ChargingScreenState extends State<ChargingScreen> {
  late final ChargingBackend _backend = widget.backend ?? RodinBackend.instance;

  final GlobalKey _bypassKey = GlobalKey();

  void _focusBypass() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final target = _bypassKey.currentContext;
      if (mounted && target != null) {
        Scrollable.ensureVisible(
          target,
          alignment: 0.16,
          duration: Duration.zero,
        );
      }
    });
  }

  @override
  void didUpdateWidget(covariant ChargingScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.focusRequest != oldWidget.focusRequest) _focusBypass();
  }

  @override
  void initState() {
    super.initState();
    _backend.refresh();
    if (widget.focusRequest > 0) _focusBypass();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<RodinBackendSnapshot>(
      stream: _backend.snapshots,
      initialData: _backend.latest,
      builder:
          (
            BuildContext context,
            AsyncSnapshot<RodinBackendSnapshot> asyncSnapshot,
          ) {
            final RodinBackendSnapshot snapshot =
                asyncSnapshot.data ?? _backend.latest;

            return RodinScrollPage(
              children: <Widget>[
                DetailHeader(title: 'Charging Control', onBack: widget.onBack),
                const SizedBox(height: 3),
                Text(
                  'Rodin-native power ceilings with verified live telemetry',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),
                _ChargingBatteryCard(snapshot: snapshot, backend: _backend),
                const SizedBox(height: 9),
                KeyedSubtree(
                  key: _bypassKey,
                  child: _BypassChargingCard(
                    snapshot: snapshot,
                    backend: _backend,
                  ),
                ),
                const SizedBox(height: 9),
                _ChargingModeCard(snapshot: snapshot, backend: _backend),
              ],
            );
          },
    );
  }
}

class _BypassChargingCard extends StatefulWidget {
  const _BypassChargingCard({required this.snapshot, required this.backend});

  final ChargingBackend backend;

  final RodinBackendSnapshot snapshot;

  @override
  State<_BypassChargingCard> createState() => _BypassChargingCardState();
}

class _BypassChargingCardState extends State<_BypassChargingCard> {
  ChargingBackend get _backend => widget.backend;

  static const Color accent = Color(0xFF9B7CFF);
  bool? _pending;
  int? _thresholdPending;
  int? _thresholdPreview;

  bool get _directPowerConfirmed => isBypassDirectPowerConfirmed(
    ready: snapshot.ready,
    enabled: _backend.bypassChargingEnabled,
    kernelActive: _backend.bypassHardwareActive,
    usbOnline: snapshot.usbOnline,
    batteryCurrentA: snapshot.batteryCurrentA,
  );

  RodinBackendSnapshot get snapshot => widget.snapshot;

  @override
  void didUpdateWidget(covariant _BypassChargingCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pending != null &&
        (_backend.bypassChargingEnabled == _pending ||
            snapshot.chargingWriteState == -1)) {
      _pending = null;
    }
    if (_thresholdPending != null &&
        (_backend.bypassThreshold == _thresholdPending ||
            snapshot.chargingWriteState == -1)) {
      _thresholdPending = null;
    }
  }

  String _stateLabel(bool enabled) {
    if (!snapshot.ready) return 'BACKEND UNAVAILABLE';
    if (!snapshot.serviceEnabled) return 'DISABLED';
    if (_pending != null) return 'APPLYING';
    if (!_backend.bypassChargingSupported) return 'NOT SUPPORTED';
    if (!enabled) return 'OFF';
    return switch (_backend.bypassPhase) {
      1 => 'CHARGING TO THRESHOLD',
      2 => 'ARMED',
      4 when _directPowerConfirmed => 'DIRECT POWER',
      5 => 'CONTROL UNAVAILABLE',
      6 => 'BATTERY ASSIST',
      7 => 'CHARGING DETECTED',
      _ => 'POWER SETTLING',
    };
  }

  String _description(bool enabled) {
    if (!snapshot.ready) {
      return 'Connect to the device backend to check kernel bypass support.';
    }
    if (!snapshot.serviceEnabled) {
      return 'Rodin Essential is disabled. Enable it in Settings to use bypass charging.';
    }
    if (_pending != null) return 'Applying the kernel bypass setting…';
    if (!_backend.bypassChargingSupported) {
      return 'A compatible kernel power-path bypass node is required. '
          'input_suspend is not used: stopping charger input alone does not '
          'provide direct system power.';
    }
    if (!enabled) {
      return 'Uses the supported kernel charge-pause power path. Select a '
          'battery threshold, or Immediately to pause charging as soon as enabled. '
          'Works independently of this page and the app.';
    }
    if (snapshot.usbOnline == 0) {
      return 'Bypass is armed. Connect a charger to activate direct system power.';
    }
    final int threshold = _backend.bypassThreshold;
    if (_backend.bypassPhase == 1) {
      return 'OEM charging continues below $threshold%. At $threshold%, Rodin Essential '
          'requests bypass automatically. Charging resumes only if the level '
          'falls two percentage points below the threshold.';
    }
    if (_backend.bypassPhase == 5) {
      return 'The saved choice is still enabled, but kernel control or battery '
          'telemetry is unavailable. Bypass is not confirmed.';
    }
    if (_backend.bypassPhase == 6) {
      return 'Charge pause is requested, but the battery is supplying part of '
          'the load. Check your adapter and cable; direct power is not confirmed.';
    }
    if (_backend.bypassPhase == 7) {
      return 'Battery current shows charging despite the bypass request. '
          'Rodin Essential is not reporting this as working bypass.';
    }
    if (!_directPowerConfirmed) {
      return 'The kernel charge-pause request is active. Power negotiation and '
          'battery-current measurement are settling; opening this page does '
          'not restart them.';
    }
    return 'Kernel bypass is enabled. External power is connected and battery '
        'current has stayed near zero, consistent with direct system power.';
  }

  void _setEnabled(bool enabled) {
    if (_pending != null ||
        _thresholdPending != null ||
        snapshot.chargingWriteState == 1 ||
        !_backend.bypassChargingSupported) {
      return;
    }
    setState(() => _pending = enabled);
    RodinHaptics.toggle(enabled);
    if (!_backend.setBypassCharging(enabled)) {
      setState(() => _pending = null);
      RodinHaptics.reject();
      _backend.refresh();
    }
  }

  void _setThreshold(int threshold) {
    setState(() => _thresholdPreview = null);
    if (_thresholdPending != null || !snapshot.controlsAvailable) return;
    if (threshold == _backend.bypassThreshold) return;
    RodinHaptics.segment();
    setState(() => _thresholdPending = threshold);
    if (!_backend.setBypassThreshold(threshold)) {
      setState(() => _thresholdPending = null);
      RodinHaptics.reject();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool supported = _backend.bypassChargingSupported;
    final bool enabled = _pending ?? _backend.bypassChargingEnabled;
    final bool applying = _pending != null || snapshot.chargingWriteState == 1;
    final String state = _stateLabel(enabled);

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
      accent: supported ? accent : colors.onSurfaceVariant,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[
                      accent.withValues(alpha: enabled ? 0.30 : 0.14),
                      accent.withValues(alpha: enabled ? 0.09 : 0.035),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: accent.withValues(alpha: enabled ? 0.42 : 0.18),
                  ),
                ),
                child: Center(
                  child: TweenAnimationBuilder<double>(
                    tween: Tween<double>(begin: 0, end: enabled ? 1 : 0),
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 420),
                    curve: Curves.easeOutCubic,
                    builder:
                        (BuildContext context, double flow, Widget? child) {
                          return CustomPaint(
                            size: const Size(32, 32),
                            painter: _BypassPowerPathPainter(
                              color: supported
                                  ? accent
                                  : colors.onSurfaceVariant,
                              flow: flow,
                            ),
                          );
                        },
                  ),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Text(
                      'Bypass Charging',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: (enabled ? accent : colors.onSurfaceVariant)
                            .withValues(alpha: 0.11),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(
                        state,
                        style: TextStyle(
                          fontSize: 8.6,
                          fontWeight: FontWeight.w900,
                          letterSpacing: 0.55,
                          color: enabled ? accent : colors.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Switch.adaptive(
                value: enabled,
                onChanged: supported && snapshot.controlsAvailable
                    ? _setEnabled
                    : null,
                activeThumbColor: accent,
                activeTrackColor: accent.withValues(alpha: 0.34),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Row(
            children: <Widget>[
              const Expanded(
                child: Text(
                  'Start bypass at',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
              Text(
                (_thresholdPreview ??
                            _thresholdPending ??
                            _backend.bypassThreshold) <=
                        0
                    ? 'Immediately'
                    : '${_thresholdPreview ?? _thresholdPending ?? _backend.bypassThreshold}%',
                style: const TextStyle(
                  color: accent,
                  fontWeight: FontWeight.w800,
                  fontSize: 12,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          RodinBypassThresholdSelector(
            value: _thresholdPending ?? _backend.bypassThreshold,
            enabled:
                supported &&
                snapshot.controlsAvailable &&
                !applying &&
                _thresholdPending == null,
            onChanged: _setThreshold,
            onPreview: (threshold) {
              RodinHaptics.frequentSegment();
              setState(() => _thresholdPreview = threshold);
            },
            accent: accent,
          ),
          const SizedBox(height: 11),
          AnimatedContainer(
            duration: const Duration(milliseconds: 200),
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            decoration: BoxDecoration(
              color: (supported ? accent : colors.onSurfaceVariant).withValues(
                alpha: 0.065,
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: (supported ? accent : colors.onSurfaceVariant)
                    .withValues(alpha: 0.16),
              ),
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight:
                    MediaQuery.textScalerOf(context).scale(10.7) * 1.35 * 5,
              ),
              child: Text(
                _description(enabled),
                style: TextStyle(
                  fontSize: 10.7,
                  height: 1.35,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _BypassPowerPathPainter extends CustomPainter {
  const _BypassPowerPathPainter({required this.color, required this.flow});

  final Color color;
  final double flow;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 32, size.height / 32);
    final Paint stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    // Adapter feeds the system rail; the lower battery branch is isolated.
    canvas.drawLine(const Offset(4, 7), const Offset(4, 10), stroke);
    canvas.drawLine(const Offset(8, 7), const Offset(8, 10), stroke);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(2, 10, 8, 7),
        const Radius.circular(2),
      ),
      stroke,
    );
    canvas.drawPath(
      Path()
        ..moveTo(6, 17)
        ..lineTo(6, 20)
        ..quadraticBezierTo(6, 22, 8, 22)
        ..lineTo(14, 22)
        ..quadraticBezierTo(16, 22, 16, 20)
        ..lineTo(16, 13)
        ..lineTo(21, 13),
      stroke,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(21, 8, 9, 10),
        const Radius.circular(2),
      ),
      stroke,
    );
    for (final double x in <double>[24, 27]) {
      canvas.drawLine(Offset(x, 5.5), Offset(x, 8), stroke);
      canvas.drawLine(Offset(x, 18), Offset(x, 20.5), stroke);
    }
    canvas.drawRect(const Rect.fromLTWH(24, 11, 3, 4), Paint()..color = color);
    final Paint battery = Paint()
      ..color = color.withValues(alpha: 0.55 - flow * 0.25)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(20, 25, 10, 5),
        const Radius.circular(1),
      ),
      battery,
    );
    canvas.drawLine(
      const Offset(18.5, 26.5),
      const Offset(18.5, 28.5),
      battery,
    );
    canvas.drawLine(const Offset(17, 23.5), const Offset(20, 23.5), battery);
    if (flow > 0) {
      canvas.drawCircle(Offset(16 + 3 * flow, 13), 2, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(_BypassPowerPathPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.flow != flow;
}

class _ChargingBatteryCard extends StatelessWidget {
  const _ChargingBatteryCard({required this.snapshot, required this.backend});

  final ChargingBackend backend;

  final RodinBackendSnapshot snapshot;

  static const Color accent = Color(0xFF35C997);

  String _capacity() =>
      snapshot.batteryCapacity >= 0 ? '${snapshot.batteryCapacity}%' : '—';

  String _temperature() {
    final double? value = snapshot.batteryTempC;
    return value == null ? '—' : '${value.toStringAsFixed(1)}°C';
  }

  String _current() {
    final double? value = snapshot.batteryCurrentA;
    return value == null ? '—' : '${value.abs().toStringAsFixed(2)} A';
  }

  String _wattage() {
    final int milliwatts = backend.chargingLiveMilliwatts;
    if (snapshot.batteryStatus != 1 || milliwatts < 0) return '—';
    return '${(milliwatts / 1000).toStringAsFixed(1)} W';
  }

  String _adapter() {
    final int selected = snapshot.chargingMode;
    if (selected > 0) return '$selected W';
    final int watts = backend.chargingAdapterWatts;
    return watts > 0 ? '$watts W' : 'Detecting';
  }

  String _adapterLabel() =>
      snapshot.chargingMode > 0 ? 'Selected Max' : 'Adapter Max';

  String _status() {
    if (snapshot.controlsAvailable &&
        backend.bypassChargingEnabled &&
        backend.bypassPhase == 4) {
      return 'Direct power · Battery charging paused';
    }
    if (backend.bypassChargingEnabled) {
      switch (backend.bypassPhase) {
        case 1:
          return 'Charging to ${backend.bypassThreshold}%';
        case 3:
          return 'Charge pause requested · Power settling';
        case 5:
          return 'Bypass control unavailable';
        case 6:
          return 'Battery supplementing adapter power';
        case 7:
          return 'Charging detected · Bypass not confirmed';
      }
    }
    switch (snapshot.batteryStatus) {
      case 1:
        return 'Charging';
      case 2:
        return 'Discharging';
      case 3:
        return 'Not charging';
      case 4:
        return 'Full';
      case 0:
        return 'Unknown';
      default:
        return 'Unavailable';
    }
  }

  String _health() {
    switch (snapshot.batteryHealth) {
      case 1:
        return 'Good health';
      case 2:
        return 'Overheat';
      case 3:
        return 'Dead';
      case 4:
        return 'Over voltage';
      case 5:
        return 'Cold';
      case 0:
        return 'Unknown';
      default:
        return 'Unavailable';
    }
  }

  Color _tempColor() {
    final double? t = snapshot.batteryTempC;
    if (t == null) return const Color(0xFF67C2FF);
    if (t >= 44.0) return const Color(0xFFFF453A);
    if (t >= 38.0) return const Color(0xFFFFB84D);
    return const Color(0xFF41C98A);
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final bool bypassEnabled = backend.bypassChargingEnabled;
    final int bypassPhase = backend.bypassPhase;
    final bool isBypass =
        snapshot.ready &&
        snapshot.serviceEnabled &&
        bypassEnabled &&
        bypassPhase == 4;
    final bool isCharging =
        snapshot.batteryStatus == 1 &&
        !isBypass &&
        !(bypassEnabled && <int>{3, 6}.contains(bypassPhase));

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 14),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color:
                      (isCharging
                              ? const Color(0xFF35C997)
                              : const Color(0xFF4EA8DE))
                          .withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color:
                        (isCharging
                                ? const Color(0xFF35C997)
                                : const Color(0xFF4EA8DE))
                            .withValues(alpha: 0.28),
                  ),
                ),
                child: Icon(
                  isCharging ? Icons.bolt_rounded : Icons.battery_5_bar_rounded,
                  color: isCharging
                      ? const Color(0xFF35C997)
                      : const Color(0xFF4EA8DE),
                  size: 26,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Wrap(
                      spacing: 8,
                      runSpacing: 5,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: <Widget>[
                        Text(
                          _capacity(),
                          style: const TextStyle(
                            fontSize: 26,
                            height: 1.0,
                            fontWeight: FontWeight.w900,
                            letterSpacing: -0.5,
                          ),
                        ),
                        if (isCharging || isBypass) ...<Widget>[
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF35C997,
                              ).withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: const Color(
                                  0xFF35C997,
                                ).withValues(alpha: 0.35),
                              ),
                            ),
                            child: Text(
                              isBypass ? 'BYPASS' : 'CHARGING',
                              style: const TextStyle(
                                fontSize: 8.8,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.6,
                                color: Color(0xFF35C997),
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${_status()} · ${_health()}',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              _ChargingStatePill(
                label: snapshot.serviceStatusBadgeLabel,
                accent: snapshot.controlsAvailable
                    ? accent
                    : colors.onSurfaceVariant,
              ),
            ],
          ),
          const SizedBox(height: 14),
          Divider(height: 1, color: RodinSurfaceLines.divider(colors)),
          const SizedBox(height: 12),
          Row(
            children: <Widget>[
              Expanded(
                child: _ChargingMetric(
                  label: 'Temperature',
                  value: _temperature(),
                  icon: Icons.thermostat_rounded,
                  accentColor: _tempColor(),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ChargingMetric(
                  label: 'Battery Input',
                  value: _wattage(),
                  icon: Icons.bolt_rounded,
                  accentColor: const Color(0xFFFFB84D),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: _ChargingMetric(
                  label: _adapterLabel(),
                  value: _adapter(),
                  icon: Icons.power_rounded,
                  accentColor: const Color(0xFF67C2FF),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _ChargingMetric(
                  label: 'Current',
                  value: _current(),
                  icon: Icons.speed_rounded,
                  accentColor: const Color(0xFFB087FF),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ChargingMetric extends StatelessWidget {
  const _ChargingMetric({
    required this.label,
    required this.value,
    required this.icon,
    this.accentColor,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color color = accentColor ?? colors.primary;

    return Container(
      constraints: const BoxConstraints(minHeight: 68),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: RodinSurfaceLines.inset(colors)),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, size: 17, color: color),
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

Color _chargingProfileAccent(int watts) => switch (watts) {
  0 => const Color(0xFF67C2FF),
  25 => const Color(0xFF35C997),
  33 => const Color(0xFF35C997),
  65 => const Color(0xFF35C997),
  85 => const Color(0xFF35C997),
  90 => const Color(0xFFFFA340),
  _ => const Color(0xFF35C997),
};

IconData _chargingProfileIcon(int watts) => switch (watts) {
  0 => Icons.auto_awesome_rounded,
  25 => Icons.eco_rounded,
  33 => Icons.battery_charging_full_rounded,
  65 => Icons.bolt_rounded,
  85 => Icons.flash_on_rounded,
  90 => Icons.offline_bolt_rounded,
  _ => Icons.bolt_rounded,
};

String _chargingProfileName(int watts) => switch (watts) {
  0 => 'OEM Adaptive',
  25 => 'Cool Daily',
  33 => 'Balanced Fast',
  65 => 'Fast Daily',
  85 => 'Near Maximum',
  90 => 'HyperCharge',
  _ => 'Charge Output',
};

String _chargingProfileDescription(int watts) => switch (watts) {
  0 => 'ROM-managed charging, taper and battery care',
  25 => 'Lower-heat everyday charging',
  33 => 'Balanced speed and temperature',
  65 => 'Fast daily charging with headroom',
  85 => 'Near-maximum charging',
  90 => 'Full software charging ceiling',
  _ => 'Select a charging profile',
};

class _ChargingModeCard extends StatefulWidget {
  const _ChargingModeCard({required this.snapshot, required this.backend});

  final ChargingBackend backend;

  final RodinBackendSnapshot snapshot;

  @override
  State<_ChargingModeCard> createState() => _ChargingModeCardState();
}

class _ChargingModeCardState extends State<_ChargingModeCard> {
  ChargingBackend get _backend => widget.backend;

  static const Color accent = Color(0xFF35C997);
  int? _pendingProfile;

  RodinBackendSnapshot get snapshot => widget.snapshot;

  @override
  void didUpdateWidget(covariant _ChargingModeCard oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pendingProfile != null &&
        (snapshot.chargingMode == _pendingProfile ||
            snapshot.chargingWriteState == -1)) {
      _pendingProfile = null;
    }
  }

  String _detail(int selected) {
    if (!snapshot.ready) return 'Charging backend unavailable';
    if (!_backend.chargingControlSupported) {
      return 'Rodin Essential FCC control is unavailable on this kernel';
    }
    if (_backend.bypassChargingEnabled) {
      return 'Disable Bypass Charging to use charging profiles';
    }
    if (snapshot.chargingWriteState == 1) {
      return 'Applying and verifying the selected ceiling…';
    }
    if (snapshot.chargingWriteState == -1) {
      return 'The requested ceiling could not be verified';
    }
    return selected == 0
        ? 'ROM and battery controller manage charging'
        : 'Rodin Essential fast-charge path · $selected W maximum';
  }

  void _select(int profile) {
    final bool allowed =
        snapshot.controlsAvailable &&
        _backend.chargingControlSupported &&
        !_backend.bypassChargingEnabled &&
        snapshot.chargingWriteState != 1;
    if (!allowed || profile == (_pendingProfile ?? snapshot.chargingMode)) {
      return;
    }
    RodinHaptics.segment();
    setState(() => _pendingProfile = profile);
    if (!_backend.setChargingProfile(profile)) {
      setState(() => _pendingProfile = null);
      RodinHaptics.reject();
      _backend.refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final int selected = _pendingProfile ?? snapshot.chargingMode;
    final Color profileAccent = _chargingProfileAccent(selected);
    final IconData profileIcon = _chargingProfileIcon(selected);
    final bool enabled =
        snapshot.controlsAvailable &&
        _backend.chargingControlSupported &&
        !_backend.bypassChargingEnabled &&
        snapshot.chargingWriteState != 1;

    return SurfaceCard(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 15),
      accent: profileAccent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: <Color>[
                      profileAccent.withValues(alpha: 0.22),
                      profileAccent.withValues(alpha: 0.07),
                    ],
                  ),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: profileAccent.withValues(alpha: 0.28),
                  ),
                ),
                child: Center(
                  child: Icon(profileIcon, size: 24, color: profileAccent),
                ),
              ),
              const SizedBox(width: 11),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      selected == 0
                          ? 'OEM Adaptive'
                          : selected == 90
                          ? '90 W HyperCharge'
                          : '$selected W Charge Limit',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _detail(selected),
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (snapshot.chargingWriteState == 1)
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: profileAccent,
                  ),
                ),
            ],
          ),
          const SizedBox(height: 13),
          if (_backend.bypassChargingEnabled) ...<Widget>[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFF9B7CFF).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: const Color(0xFF9B7CFF).withValues(alpha: 0.20),
                ),
              ),
              child: Row(
                children: <Widget>[
                  const Icon(
                    Icons.lock_rounded,
                    size: 16,
                    color: Color(0xFF9B7CFF),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Charging profiles are unavailable while Bypass Charging is enabled. Disable it to change or use a charging profile.',
                      style: TextStyle(
                        fontSize: 10.5,
                        height: 1.3,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 11),
          ],
          AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: enabled ? 1 : 0.46,
            child: _ChargingAdaptiveTile(
              selected: selected == 0,
              enabled: enabled,
              onTap: () => _select(0),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: <Widget>[
              Text(
                'FIXED POWER PROFILES',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.55,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              Text(
                '5 LEVELS',
                style: TextStyle(
                  fontSize: 9,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.45,
                  color: colors.onSurfaceVariant.withValues(alpha: 0.72),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: enabled ? 1 : 0.46,
            child: _ChargingPowerSpectrum(
              selected: selected,
              enabled: enabled,
              onSelect: _select,
            ),
          ),
          const SizedBox(height: 10),
          AnimatedOpacity(
            duration: const Duration(milliseconds: 180),
            opacity: enabled ? 1 : 0.46,
            child: _ChargingProfileDetail(
              watts: selected,
              applying: snapshot.chargingWriteState == 1,
            ),
          ),
          const SizedBox(height: 11),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 10),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.07),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: 0.18)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Padding(
                  padding: EdgeInsets.only(top: 1),
                  child: Icon(
                    Icons.info_outline_rounded,
                    size: 15,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'The selected value is a maximum. Live power follows adapter capability, battery level, temperature and charger-IC protection.',
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.35,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChargingAdaptiveTile extends StatelessWidget {
  const _ChargingAdaptiveTile({
    required this.selected,
    required this.enabled,
    required this.onTap,
  });

  final bool selected;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    const Color accent = Color(0xFF67C2FF);
    final ColorScheme colors = Theme.of(context).colorScheme;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 190),
      curve: Curves.easeOutCubic,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            accent.withValues(alpha: selected ? 0.18 : 0.085),
            colors.surfaceContainer.withValues(alpha: 0.46),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: selected
              ? accent.withValues(alpha: 0.68)
              : colors.outline.withValues(alpha: 0.22),
          width: selected ? 1.3 : 0.9,
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
            child: Row(
              children: <Widget>[
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: <Color>[
                        accent.withValues(alpha: 0.28),
                        accent.withValues(alpha: 0.09),
                      ],
                    ),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: accent.withValues(alpha: 0.30)),
                  ),
                  child: const Icon(
                    Icons.auto_awesome_rounded,
                    color: accent,
                    size: 22,
                  ),
                ),
                const SizedBox(width: 11),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Text(
                            'OEM Adaptive',
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w800,
                              color: selected ? accent : colors.onSurface,
                            ),
                          ),
                          const SizedBox(width: 7),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: accent.withValues(alpha: 0.11),
                              borderRadius: BorderRadius.circular(7),
                            ),
                            child: const Text(
                              'AUTO',
                              style: TextStyle(
                                fontSize: 8,
                                fontWeight: FontWeight.w900,
                                letterSpacing: 0.45,
                                color: accent,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        _chargingProfileDescription(0),
                        style: TextStyle(
                          fontSize: 10.2,
                          height: 1.2,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  width: 21,
                  height: 21,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: selected ? accent : Colors.transparent,
                    border: Border.all(
                      color: selected
                          ? accent
                          : colors.outline.withValues(alpha: 0.55),
                      width: 1.5,
                    ),
                  ),
                  child: selected
                      ? const Icon(
                          Icons.check_rounded,
                          size: 14,
                          color: Colors.white,
                        )
                      : null,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ChargingPowerSpectrum extends StatelessWidget {
  const _ChargingPowerSpectrum({
    required this.selected,
    required this.enabled,
    required this.onSelect,
  });

  final int selected;
  final bool enabled;
  final ValueChanged<int> onSelect;

  static const List<int> _profiles = <int>[25, 33, 65, 85, 90];

  Widget _profileTile(
    BuildContext context, {
    required int watts,
    required bool active,
  }) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color accent = _chargingProfileAccent(watts);

    return PressScale(
      onTap: enabled ? () => onSelect(watts) : null,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 190),
        curve: Curves.easeOutCubic,
        height: 76,
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 9),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: <Color>[
              active
                  ? accent.withValues(alpha: 0.18)
                  : colors.surface.withValues(alpha: 0.70),
              active
                  ? accent.withValues(alpha: 0.07)
                  : colors.surfaceContainer.withValues(alpha: 0.34),
            ],
          ),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: active
                ? accent.withValues(alpha: 0.72)
                : colors.outline.withValues(alpha: 0.20),
            width: active ? 1.25 : 0.8,
          ),
          boxShadow: active
              ? <BoxShadow>[
                  BoxShadow(
                    color: accent.withValues(alpha: 0.16),
                    blurRadius: 14,
                    spreadRadius: -5,
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                Icon(
                  _chargingProfileIcon(watts),
                  size: 17,
                  color: active
                      ? accent
                      : colors.onSurfaceVariant.withValues(alpha: 0.78),
                ),
                const SizedBox(width: 5),
                Text(
                  '$watts W',
                  style: TextStyle(
                    fontSize: 13.2,
                    height: 1,
                    fontWeight: FontWeight.w900,
                    color: active ? accent : colors.onSurface,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              _chargingProfileName(watts),
              textAlign: TextAlign.center,
              maxLines: 2,
              style: TextStyle(
                fontSize: 9.4,
                height: 1.08,
                fontWeight: active ? FontWeight.w800 : FontWeight.w600,
                color: active ? accent : colors.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.all(7),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.38),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: RodinSurfaceLines.inset(colors)),
      ),
      child: Column(
        children: <Widget>[
          Row(
            children: <Widget>[
              for (final int watts in _profiles.take(3)) ...<Widget>[
                Expanded(
                  child: _profileTile(
                    context,
                    watts: watts,
                    active: selected == watts,
                  ),
                ),
                if (watts != _profiles[2]) const SizedBox(width: 6),
              ],
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              for (final int watts in _profiles.skip(3)) ...<Widget>[
                Expanded(
                  child: _profileTile(
                    context,
                    watts: watts,
                    active: selected == watts,
                  ),
                ),
                if (watts != _profiles.last) const SizedBox(width: 6),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _ChargingProfileDetail extends StatelessWidget {
  const _ChargingProfileDetail({required this.watts, required this.applying});

  final int watts;
  final bool applying;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color accent = _chargingProfileAccent(watts);

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[
            accent.withValues(alpha: 0.15),
            colors.surfaceContainer.withValues(alpha: 0.40),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: accent.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: <Widget>[
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              applying ? Icons.sync_rounded : _chargingProfileIcon(watts),
              size: 20,
              color: accent,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  applying ? 'Applying…' : _chargingProfileName(watts),
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                    color: colors.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _chargingProfileDescription(watts),
                  style: TextStyle(
                    fontSize: 10.2,
                    height: 1.2,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
            decoration: BoxDecoration(
              color: accent.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: accent.withValues(alpha: 0.22)),
            ),
            child: Text(
              watts == 0 ? 'AUTO' : '$watts W MAX',
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w900,
                letterSpacing: 0.35,
                color: accent,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ChargingStatePill extends StatelessWidget {
  const _ChargingStatePill({required this.label, required this.accent});

  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: accent.withValues(alpha: 0.18)),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: accent,
          fontSize: 9.5,
          fontWeight: FontWeight.w800,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}
