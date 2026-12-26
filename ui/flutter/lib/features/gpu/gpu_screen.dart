import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/bottom_feedback.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/interaction/interaction_settings.dart';
import 'package:rodin_essential_ui/interaction/press_scale.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/control_cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class MaliGpuScreen extends StatefulWidget {
  const MaliGpuScreen({this.backend, required this.onBack, super.key});

  final GpuBackend? backend;

  final VoidCallback onBack;

  @override
  State<MaliGpuScreen> createState() => _MaliGpuScreenState();
}

class _MaliGpuScreenState extends State<MaliGpuScreen> {
  late final GpuBackend _backend = widget.backend ?? RodinBackend.instance;

  int? _optimisticProfile;
  bool? _optimisticUncap;
  int? _optimisticMinFreq;
  int? _optimisticMaxFreq;
  int? _optimisticGov;
  bool? _optimisticGedBoost;
  int? _optimisticPowerPolicy;
  Timer? _interactionTimer;

  // Glass Frosted HUD Toast State
  String _toastTag = 'MALI GPU';
  String _toastMessage = '';
  IconData _toastIcon = Icons.sports_esports_rounded;
  Color _toastAccent = const Color(0xFFFF5252);
  bool _toastVisible = false;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    _backend.refresh();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
    _interactionTimer?.cancel();
    super.dispose();
  }

  void _showGlassToast(
    String tag,
    String message,
    IconData icon,
    Color accent,
  ) {
    _toastTimer?.cancel();
    setState(() {
      _toastTag = tag;
      _toastMessage = message;
      _toastIcon = icon;
      _toastAccent = accent;
      _toastVisible = true;
    });
    _toastTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) {
        setState(() => _toastVisible = false);
      }
    });
  }

  void _applyPreset(
    int profileCode,
    int min,
    int max,
    int gov,
    bool ged,
    int powerPolicy,
    String name,
    IconData icon,
    Color accent,
  ) {
    RodinHaptics.confirm();
    final bool willUncap = profileCode == 3;

    setState(() {
      _optimisticProfile = profileCode;
      _optimisticMinFreq = min;
      _optimisticMaxFreq = max;
      _optimisticGov = gov;
      _optimisticGedBoost = ged;
      _optimisticPowerPolicy = powerPolicy;
      _optimisticUncap = willUncap;
    });

    _showGlassToast(
      'GPU PRESET',
      'Applied $name ($min–$max MHz)',
      icon,
      accent,
    );

    _backend.setPerformanceProfile(profileCode);

    _interactionTimer?.cancel();
    _interactionTimer = Timer(const Duration(milliseconds: 600), () {
      _backend.refresh();
      if (mounted) {
        setState(() {
          _optimisticProfile = null;
          _optimisticUncap = null;
          _optimisticMinFreq = null;
          _optimisticMaxFreq = null;
          _optimisticGov = null;
          _optimisticGedBoost = null;
          _optimisticPowerPolicy = null;
        });
      }
    });
  }

  void _applyPowerPolicy(int policyCode) {
    RodinHaptics.confirm();
    setState(() => _optimisticPowerPolicy = policyCode);

    final String name = policyCode == 1
        ? 'Always-On (Zero Latency)'
        : 'Coarse Demand (Dynamic)';
    _showGlassToast(
      'MALI POWER POLICY',
      'Set Policy to $name',
      policyCode == 1 ? Icons.bolt_rounded : Icons.eco_rounded,
      policyCode == 1 ? const Color(0xFFFF5252) : const Color(0xFF67C2FF),
    );

    _backend.setGpuPowerPolicy(policyCode);
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      _backend.refresh();
      if (mounted) {
        setState(() => _optimisticPowerPolicy = null);
      }
    });
  }

  void _applyGovernor(int govCode) {
    RodinHaptics.confirm();
    setState(() => _optimisticGov = govCode);

    const List<String> names = <String>[
      'Simple On-Demand',
      'Performance',
      'Powersave',
      'Userspace',
      'OEM Stock',
    ];
    final String name = govCode >= 0 && govCode < names.length
        ? names[govCode]
        : 'Simple On-Demand';

    _showGlassToast(
      'DEVFREQ GOVERNOR',
      'Switched Governor to $name',
      Icons.tune_rounded,
      const Color(0xFF67C2FF),
    );

    _backend.setGpuDevfreqGovernor(govCode);
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      _backend.refresh();
      if (mounted) {
        setState(() => _optimisticGov = null);
      }
    });
  }

  void _resetDefault() {
    RodinHaptics.confirm();
    setState(() {
      _optimisticProfile = 0;
      _optimisticUncap = false;
      _optimisticMinFreq = 260;
      _optimisticMaxFreq = 1300;
      _optimisticGov = 4;
      _optimisticGedBoost = false;
      _optimisticPowerPolicy = 0;
    });

    _showGlassToast(
      'GPU RESET',
      'Restored MediaTek Stock Balanced Settings',
      Icons.restore_rounded,
      const Color(0xFF67C2FF),
    );

    _backend.setPerformanceProfile(0);
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      _backend.refresh();
      if (mounted) {
        setState(() {
          _optimisticProfile = null;
          _optimisticUncap = null;
          _optimisticMinFreq = null;
          _optimisticMaxFreq = null;
          _optimisticGov = null;
          _optimisticGedBoost = null;
          _optimisticPowerPolicy = null;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return BackendSnapshotBuilder(
      source: _backend,
      builder: (RodinBackendSnapshot snapshot) {
        final GpuBackend backend = _backend;

        // Telemetry Slots
        final int liveLoad = backend.extendedValue(45) >= 0
            ? backend.extendedValue(45)
            : 0;
        final int liveCurFreq = backend.extendedValue(46) >= 0
            ? backend.extendedValue(46)
            : 0;
        final int rawMinFreq = backend.extendedValue(47) >= 0
            ? backend.extendedValue(47)
            : 260;
        final int rawMaxFreq = backend.extendedValue(48) >= 0
            ? backend.extendedValue(48)
            : 1300;
        final int rawGovCode = backend.extendedValue(49) >= 0
            ? backend.extendedValue(49)
            : 0;
        final int rawGedBoost = backend.extendedValue(50) >= 0
            ? backend.extendedValue(50)
            : 0;
        final int thermalState = backend.extendedValue(51);
        final int rawUncap = backend.extendedValue(52);
        final int rawPowerPolicy = backend.extendedValue(59) >= 0
            ? backend.extendedValue(59)
            : 0;
        final bool profileVerified =
            _optimisticProfile == null && backend.extendedValue(13) == 1;

        final int activeMinFreq = _optimisticMinFreq ?? rawMinFreq;
        final int activeMaxFreq = _optimisticMaxFreq ?? rawMaxFreq;
        final int activeGov = _optimisticGov ?? rawGovCode;
        final bool activeGedBoost = _optimisticGedBoost ?? (rawGedBoost == 1);
        final int activePowerPolicy = _optimisticPowerPolicy ?? rawPowerPolicy;
        final bool isUncapped = _optimisticUncap ?? (rawUncap == 1);
        final int activePerf =
            _optimisticProfile ??
            (snapshot.performanceProfile >= 0
                ? snapshot.performanceProfile
                : 0);
        final int requestedMaxFreq = switch (activePerf) {
          3 => 1300,
          1 => 1300,
          2 => 598,
          _ => rawMaxFreq,
        };
        final bool hasHardwareReadback = _optimisticProfile == null;
        final bool isThrottledByOs =
            hasHardwareReadback &&
            ((activePerf == 3 &&
                    ((liveCurFreq > 0 && liveCurFreq < 1300) ||
                        rawMaxFreq < requestedMaxFreq)) ||
                ((activePerf == 1 || activePerf == 2) &&
                    rawMaxFreq < requestedMaxFreq));
        final bool isBeast =
            activePerf == 3 ||
            isUncapped ||
            (activeMinFreq == 1300 && activeMaxFreq == 1300);
        final bool isGaming = !isBeast && activePerf == 1;
        final bool isBattery = !isBeast && activePerf == 2;
        final Color mainColor = isBeast
            ? const Color(0xFFFF5252)
            : (isGaming
                  ? const Color(0xFFFFB84D)
                  : (isBattery
                        ? const Color(0xFF35C997)
                        : const Color(0xFF4EA8DE)));
        final IconData modeIcon = isBeast
            ? Icons.bolt_rounded
            : (isGaming
                  ? Icons.sports_esports_rounded
                  : (isBattery
                        ? Icons.energy_savings_leaf_rounded
                        : Icons.balance_rounded));
        final String modeSummary = isBeast
            ? (liveCurFreq > 0
                  ? 'Live: $liveCurFreq MHz · Fixed at 1.30 GHz'
                  : 'Applying fixed 1.30 GHz lock')
            : (isGaming
                  ? (liveCurFreq > 0
                        ? 'Live: $liveCurFreq MHz · Scaling freely to 1.30 GHz'
                        : 'Full-range scaling · 260–1300 MHz')
                  : (isBattery
                        ? (liveCurFreq > 0
                              ? 'Live: $liveCurFreq MHz · Efficiency cap at 598 MHz'
                              : 'Efficiency range · 260–598 MHz')
                        : (liveCurFreq > 0
                              ? 'Live: $liveCurFreq MHz · OEM-managed behavior'
                              : 'Vendor-managed clocks and power policy')));

        return Stack(
          children: <Widget>[
            RodinScrollPage(
              children: <Widget>[
                DetailHeader(
                  title: 'Mali GPU & GED',
                  onBack: widget.onBack,
                  trailing: PressScale(
                    onTap: _resetDefault,
                    child: Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.05),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.restore_rounded, size: 20),
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  'Live Mali telemetry, GPU modes, GED boost, and frequency policy',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 10),

                // Top Glass Hero Banner
                HeroCard(
                  icon: modeIcon,
                  accent: mainColor,
                  title: 'Mali-G720 Graphics',
                  subtitle: modeSummary,
                ),
                const SizedBox(height: 12),

                // 1. HERO GPU DASHBOARD
                _buildHeroDashboard(
                  isDark: isDark,
                  colors: colors,
                  activeProfile: activePerf,
                  liveLoad: liveLoad,
                  liveCurFreq: liveCurFreq,
                  minFreq: activeMinFreq,
                  maxFreq: activeMaxFreq,
                  isUncapped: isUncapped,
                  isThrottledByOs: isThrottledByOs,
                  profileVerified: profileVerified,
                  oemManaged:
                      snapshot.performanceProfile < 0 &&
                      _optimisticProfile == null,
                ),
                const SizedBox(height: 12),

                // 2. QUICK GPU PRESETS (4 TILES)
                _buildPresetsGrid(
                  isDark: isDark,
                  colors: colors,
                  activeProfile: activePerf,
                  minFreq: activeMinFreq,
                  maxFreq: activeMaxFreq,
                  isUncapped: isUncapped,
                  onSelect: _applyPreset,
                ),
                const SizedBox(height: 12),

                // 3. MEDIATEK GED & GOVERNOR ENGINE
                _buildGedAndGovernorCard(
                  isDark: isDark,
                  colors: colors,
                  gedBoost: activeGedBoost,
                  gedProfileEnabled: isBeast || isGaming,
                  govCode: activeGov,
                  powerPolicyCode: activePowerPolicy,
                  onSelectGov: _applyGovernor,
                  onSelectPowerPolicy: _applyPowerPolicy,
                ),
                const SizedBox(height: 12),

                // 4. HARDWARE ARCHITECTURE & TELEMETRY
                _buildHardwareDetailsCard(
                  isDark: isDark,
                  colors: colors,
                  thermalState: thermalState,
                ),
              ],
            ),

            // FROSTED GLASS HUD TOAST (BOTTOM POSITIONED)
            RodinFeedbackOverlay(
              tag: _toastTag,
              message: _toastMessage,
              icon: _toastIcon,
              accent: _toastAccent,
              visible: _toastVisible,
              duration: RodinInteractionSettings.motionDuration(260),
            ),
          ],
        );
      },
    );
  }

  // 1. HERO GPU DASHBOARD WIDGET
  Widget _buildHeroDashboard({
    required bool isDark,
    required ColorScheme colors,
    required int activeProfile,
    required int liveLoad,
    required int liveCurFreq,
    required int minFreq,
    required int maxFreq,
    required bool isUncapped,
    required bool isThrottledByOs,
    required bool profileVerified,
    required bool oemManaged,
  }) {
    final bool isBeast =
        activeProfile == 3 ||
        isUncapped ||
        (minFreq == 1300 && maxFreq == 1300);
    final bool isGaming = !isBeast && activeProfile == 1;
    final bool isBattery = !isBeast && activeProfile == 2;

    final Color mainColor = isBeast
        ? const Color(0xFFFF5252)
        : (isGaming
              ? const Color(0xFFFFB84D)
              : (isBattery
                    ? const Color(0xFF35C997)
                    : const Color(0xFF4EA8DE)));

    final String activeDisplayClock = liveCurFreq > 0 ? '$liveCurFreq' : '—';

    final String clockSubtext = isBeast
        ? (isThrottledByOs
              ? 'External clock limit detected · 1300 MHz remains the target'
              : (profileVerified && liveCurFreq == 1300
                    ? 'Fixed 1.30 GHz target verified from live hardware telemetry'
                    : 'Fixed 1.30 GHz target requested · waiting for live verification'))
        : (isGaming
              ? (liveCurFreq > 0
                    ? 'Dynamic Gaming Load ($liveCurFreq MHz · 1.30 GHz Ceiling)'
                    : 'Standby Dynamic (260 – 1300 MHz · GED Boost Active)')
              : (isBattery
                    ? (liveCurFreq > 0
                          ? 'Live $liveCurFreq MHz · $minFreq–$maxFreq MHz Battery Range'
                          : 'Waiting for battery-profile GPU telemetry')
                    : (liveCurFreq > 0
                          ? 'Active OEM OPP ($liveCurFreq MHz)'
                          : 'Waiting for OEM GPU telemetry')));

    final String badgeTitle = isBeast
        ? '1.30 GHz FIXED TARGET'
        : (isGaming
              ? 'GAMING DYNAMIC BOOST'
              : (isBattery ? 'BATTERY SAVER CLAMP' : 'DYNAMIC BALANCED'));

    return SurfaceCard(
      accent: mainColor,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // Header Status Badge
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: mainColor.withValues(alpha: 0.16),
                  border: Border.all(
                    color: mainColor.withValues(alpha: 0.35),
                    width: 1.2,
                  ),
                ),
                child: Icon(
                  isBeast ? Icons.bolt_rounded : Icons.sports_esports_rounded,
                  size: 22,
                  color: mainColor,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      badgeTitle,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                        color: mainColor,
                      ),
                    ),
                    Text(
                      'Dimensity 8400-Ultra · Mali-G720 7-Core',
                      style: TextStyle(
                        fontSize: 11.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              if (maxFreq >= 1300)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFF5252).withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: const Color(0xFFFF5252).withValues(alpha: 0.3),
                    ),
                  ),
                  child: const Text(
                    '1.30 GHz Target',
                    style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w800,
                      color: Color(0xFFFF5252),
                    ),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 16),

          // Big Clock Speed Readout
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: <Widget>[
              Text(
                activeDisplayClock,
                style: TextStyle(
                  fontSize: 42,
                  fontWeight: FontWeight.w900,
                  letterSpacing: -1.0,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                'MHz',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: mainColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            clockSubtext,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.onSurfaceVariant,
            ),
          ),

          const SizedBox(height: 16),

          // Live GPU Load Bar
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: <Widget>[
                  Text(
                    'LIVE HARDWARE UTILIZATION',
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.6,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    '$liveLoad%',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w800,
                      color: liveLoad > 80
                          ? const Color(0xFFFF5252)
                          : (liveLoad > 40
                                ? const Color(0xFFFFB84D)
                                : const Color(0xFF41C98A)),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: (liveLoad.clamp(0, 100)) / 100.0,
                  minHeight: 8,
                  backgroundColor: isDark
                      ? Colors.white.withValues(alpha: 0.08)
                      : Colors.black.withValues(alpha: 0.06),
                  valueColor: AlwaysStoppedAnimation<Color>(
                    liveLoad > 80
                        ? const Color(0xFFFF5252)
                        : (liveLoad > 40
                              ? const Color(0xFFFFB84D)
                              : const Color(0xFF41C98A)),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 16),

          // Telemetry Pills 2x2 Grid
          Row(
            children: <Widget>[
              Expanded(
                child: _buildTelemetryPill(
                  isDark: isDark,
                  colors: colors,
                  label: 'PROFILE WRITE',
                  value: oemManaged
                      ? 'OEM Managed'
                      : isThrottledByOs
                      ? 'Clock Below Target'
                      : (profileVerified ? 'Verified' : 'Applying'),
                  accent: oemManaged
                      ? colors.onSurfaceVariant
                      : isThrottledByOs || !profileVerified
                      ? const Color(0xFFFFB84D)
                      : const Color(0xFF41C98A),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildTelemetryPill(
                  isDark: isDark,
                  colors: colors,
                  label: 'ACTIVE RANGE',
                  value: '$minFreq – $maxFreq MHz',
                  accent: mainColor,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildTelemetryPill({
    required bool isDark,
    required ColorScheme colors,
    required String label,
    required String value,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF171C28) : const Color(0xFFEEF2F9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.06)
              : Colors.black.withValues(alpha: 0.04),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontSize: 9,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: accent,
            ),
          ),
        ],
      ),
    );
  }

  // 2. QUICK GPU PRESETS (4 TILES)
  Widget _buildPresetsGrid({
    required bool isDark,
    required ColorScheme colors,
    required int activeProfile,
    required int minFreq,
    required int maxFreq,
    required bool isUncapped,
    required Function(
      int profile,
      int min,
      int max,
      int gov,
      bool ged,
      int powerPolicy,
      String name,
      IconData icon,
      Color accent,
    )
    onSelect,
  }) {
    final bool isBeast =
        activeProfile == 3 ||
        (activeProfile < 0 && isUncapped && minFreq == 1300 && maxFreq == 1300);
    final bool isGaming = activeProfile == 1;
    final bool isBattery = activeProfile == 2;
    final bool isStock = !isBeast && !isGaming && !isBattery;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          'GPU PERFORMANCE MODES',
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 0.6,
            color: colors.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: _buildPresetCard(
                isDark: isDark,
                colors: colors,
                title: 'Extreme Beast',
                range: '1300 MHz fixed · No downclock',
                icon: Icons.bolt_rounded,
                accent: const Color(0xFFFF5252),
                isActive: isBeast,
                onTap: () => onSelect(
                  3,
                  1300,
                  1300,
                  1,
                  true,
                  1,
                  'Extreme Beast · Fixed 1.30 GHz',
                  Icons.bolt_rounded,
                  const Color(0xFFFF5252),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildPresetCard(
                isDark: isDark,
                colors: colors,
                title: 'Gaming Dynamic',
                range: '260–1300 MHz · Full-range scaling',
                icon: Icons.sports_esports_rounded,
                accent: const Color(0xFFFFB84D),
                isActive: isGaming,
                onTap: () => onSelect(
                  1,
                  260,
                  1300,
                  0,
                  true,
                  1,
                  'Gaming Dynamic · Full Range',
                  Icons.sports_esports_rounded,
                  const Color(0xFFFFB84D),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: <Widget>[
            Expanded(
              child: _buildPresetCard(
                isDark: isDark,
                colors: colors,
                title: 'Stock Balanced',
                range: 'OEM range · Vendor managed',
                icon: Icons.balance_rounded,
                accent: const Color(0xFF67C2FF),
                isActive: isStock,
                onTap: () => onSelect(
                  0,
                  260,
                  1300,
                  4,
                  false,
                  0,
                  'Stock Balanced · OEM Control',
                  Icons.balance_rounded,
                  const Color(0xFF67C2FF),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _buildPresetCard(
                isDark: isDark,
                colors: colors,
                title: 'Battery Saver',
                range: '260–598 MHz · Efficiency cap',
                icon: Icons.energy_savings_leaf_rounded,
                accent: const Color(0xFF41C98A),
                isActive: isBattery,
                onTap: () => onSelect(
                  2,
                  260,
                  598,
                  2,
                  false,
                  0,
                  'Battery Saver · 598 MHz Cap',
                  Icons.energy_savings_leaf_rounded,
                  const Color(0xFF41C98A),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildPresetCard({
    required bool isDark,
    required ColorScheme colors,
    required String title,
    required String range,
    required IconData icon,
    required Color accent,
    required bool isActive,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          constraints: const BoxConstraints(minHeight: 108),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF141822) : Colors.white,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: isActive
                  ? accent
                  : (isDark
                        ? Colors.white.withValues(alpha: 0.08)
                        : Colors.black.withValues(alpha: 0.06)),
              width: isActive ? 1.5 : 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(icon, size: 18, color: accent),
                  const Spacer(),
                  if (isActive)
                    Icon(Icons.check_circle_rounded, size: 16, color: accent)
                  else
                    Icon(
                      Icons.radio_button_unchecked_rounded,
                      size: 16,
                      color: colors.onSurfaceVariant,
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                range,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  height: 1.25,
                  color: colors.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 5. MEDIATEK GED & GOVERNOR ENGINE
  Widget _buildGedAndGovernorCard({
    required bool isDark,
    required ColorScheme colors,
    required bool gedBoost,
    required bool gedProfileEnabled,
    required int govCode,
    required int powerPolicyCode,
    required ValueChanged<int> onSelectGov,
    required ValueChanged<int> onSelectPowerPolicy,
  }) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          // Profile-controlled GED Instant Boost status
          Row(
            children: <Widget>[
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: const Color(0xFFFF5252).withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.flash_on_rounded,
                  size: 18,
                  color: Color(0xFFFF5252),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'MediaTek GED Instant Boost',
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                    Text(
                      gedProfileEnabled
                          ? (gedBoost
                                ? 'Active for this performance mode'
                                : 'Starting boost for this performance mode')
                          : 'Off in Stock Balanced and Battery Saver',
                      style: TextStyle(
                        fontSize: 11,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 11,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: gedBoost
                      ? const Color(0xFFFF5252).withValues(alpha: 0.16)
                      : colors.onSurfaceVariant.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: gedBoost
                        ? const Color(0xFFFF5252).withValues(alpha: 0.55)
                        : colors.onSurfaceVariant.withValues(alpha: 0.20),
                  ),
                ),
                child: Text(
                  gedBoost ? 'ON' : 'OFF',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w900,
                    letterSpacing: 0.5,
                    color: gedBoost
                        ? const Color(0xFFFF5252)
                        : colors.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),

          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1),
          ),

          // Mali Hardware Power Policy (Always On vs Coarse Demand)
          Row(
            children: <Widget>[
              Text(
                'MALI POWER POLICY (CSF DRIVER)',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                  color: colors.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              Text(
                powerPolicyCode == 1 ? 'Zero Latency' : 'Dynamic Sleep',
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                  color: powerPolicyCode == 1
                      ? const Color(0xFFFF5252)
                      : const Color(0xFF41C98A),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Controls GPU shader core power domain gating and idle sleep states',
            style: TextStyle(fontSize: 10.5, color: colors.onSurfaceVariant),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: _buildPolicySegment(
                  isDark: isDark,
                  colors: colors,
                  label: 'Coarse Demand',
                  subtitle: 'Dynamic Sleep Gating',
                  icon: Icons.eco_rounded,
                  code: 0,
                  isSelected: powerPolicyCode == 0,
                  selectedAccent: const Color(0xFF67C2FF),
                  onSelect: onSelectPowerPolicy,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _buildPolicySegment(
                  isDark: isDark,
                  colors: colors,
                  label: 'Always On',
                  subtitle: '0 Latency · No Sleep',
                  icon: Icons.bolt_rounded,
                  code: 1,
                  isSelected: powerPolicyCode == 1,
                  selectedAccent: const Color(0xFFFF5252),
                  onSelect: onSelectPowerPolicy,
                ),
              ),
            ],
          ),

          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1),
          ),

          // Devfreq Governor Selector
          Text(
            'DEVFREQ GOVERNOR',
            style: TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.6,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double halfWidth = (constraints.maxWidth - 8) / 2;
              return Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  SizedBox(
                    width: halfWidth,
                    child: _buildGovSegment(
                      isDark: isDark,
                      colors: colors,
                      label: 'On-Demand',
                      subtitle: 'Load-responsive scaling',
                      icon: Icons.speed_rounded,
                      selectedAccent: const Color(0xFFFFB84D),
                      code: 0,
                      isSelected: govCode == 0,
                      onSelect: onSelectGov,
                    ),
                  ),
                  SizedBox(
                    width: halfWidth,
                    child: _buildGovSegment(
                      isDark: isDark,
                      colors: colors,
                      label: 'Performance',
                      subtitle: 'Maximum-clock priority',
                      icon: Icons.bolt_rounded,
                      selectedAccent: const Color(0xFFFF5252),
                      code: 1,
                      isSelected: govCode == 1,
                      onSelect: onSelectGov,
                    ),
                  ),
                  SizedBox(
                    width: halfWidth,
                    child: _buildGovSegment(
                      isDark: isDark,
                      colors: colors,
                      label: 'Powersave',
                      subtitle: 'Lowest-clock priority',
                      icon: Icons.eco_rounded,
                      selectedAccent: const Color(0xFF41C98A),
                      code: 2,
                      isSelected: govCode == 2,
                      onSelect: onSelectGov,
                    ),
                  ),
                  SizedBox(
                    width: halfWidth,
                    child: _buildGovSegment(
                      isDark: isDark,
                      colors: colors,
                      label: 'Userspace',
                      subtitle: 'Manual frequency control',
                      icon: Icons.tune_rounded,
                      selectedAccent: const Color(0xFFA78BFA),
                      code: 3,
                      isSelected: govCode == 3,
                      onSelect: onSelectGov,
                    ),
                  ),
                  SizedBox(
                    width: constraints.maxWidth,
                    child: _buildGovSegment(
                      isDark: isDark,
                      colors: colors,
                      label: 'OEM Stock',
                      subtitle: 'Vendor default governor behavior',
                      icon: Icons.memory_rounded,
                      selectedAccent: const Color(0xFF67C2FF),
                      code: 4,
                      isSelected: govCode == 4,
                      onSelect: onSelectGov,
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildPolicySegment({
    required bool isDark,
    required ColorScheme colors,
    required String label,
    required String subtitle,
    required IconData icon,
    required int code,
    required bool isSelected,
    required Color selectedAccent,
    required ValueChanged<int> onSelect,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onSelect(code),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? selectedAccent.withValues(alpha: 0.12)
                : (isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.black.withValues(alpha: 0.03)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected ? selectedAccent : Colors.transparent,
              width: 1.2,
            ),
          ),
          child: Row(
            children: <Widget>[
              Icon(
                icon,
                size: 16,
                color: isSelected ? selectedAccent : colors.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: isSelected
                            ? FontWeight.w800
                            : FontWeight.w600,
                        color: isSelected ? selectedAccent : colors.onSurface,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: TextStyle(
                        fontSize: 9.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGovSegment({
    required bool isDark,
    required ColorScheme colors,
    required String label,
    required String subtitle,
    required IconData icon,
    required Color selectedAccent,
    required int code,
    required bool isSelected,
    required ValueChanged<int> onSelect,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: () => onSelect(code),
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 64),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          decoration: BoxDecoration(
            color: isSelected
                ? selectedAccent.withValues(alpha: 0.14)
                : (isDark
                      ? Colors.white.withValues(alpha: 0.04)
                      : Colors.black.withValues(alpha: 0.03)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isSelected
                  ? selectedAccent
                  : (isDark
                        ? Colors.white.withValues(alpha: 0.05)
                        : Colors.black.withValues(alpha: 0.04)),
              width: isSelected ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: <Widget>[
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: selectedAccent.withValues(
                    alpha: isSelected ? 0.18 : 0.08,
                  ),
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(
                  icon,
                  size: 17,
                  color: isSelected ? selectedAccent : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: isSelected
                            ? FontWeight.w800
                            : FontWeight.w700,
                        color: isSelected ? selectedAccent : colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 9,
                        height: 1.15,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // 6. HARDWARE ARCHITECTURE & TELEMETRY
  Widget _buildHardwareDetailsCard({
    required bool isDark,
    required ColorScheme colors,
    required int thermalState,
  }) {
    return SurfaceCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(
                Icons.developer_board_rounded,
                size: 18,
                color: colors.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'MediaTek Mali Architecture',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: colors.onSurface,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _buildDetailRow(
            colors,
            'GPU Architecture',
            'Mali-G720 7-Core r0p1 (0x0C080700)',
          ),
          _buildDetailRow(
            colors,
            'Active Core Mask',
            '0x150055 (All 7 execution clusters active)',
          ),
          _buildDetailRow(
            colors,
            'Thermal Cooling Node',
            '/sys/class/thermal/cooling_device3',
          ),
          _buildDetailRow(
            colors,
            'Thermal Controller State',
            thermalState < 0
                ? 'Unavailable'
                : (thermalState == 0
                      ? '0 (Rodin Essential unrestricted override)'
                      : '$thermalState (vendor managed)'),
          ),
          _buildDetailRow(
            colors,
            'GED Boost Subsystem',
            '/sys/module/ged/parameters/',
          ),
          _buildDetailRow(
            colors,
            'Hardware Frequencies',
            '41 Clock Steps (260 MHz → 1.30 GHz)',
          ),
        ],
      ),
    );
  }

  Widget _buildDetailRow(ColorScheme colors, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
          ),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
