import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:rodin_essential_ui/features/cpu/cpu_frequency_card.dart';
import 'package:rodin_essential_ui/widgets/diagnostic_row.dart';
import 'package:rodin_essential_ui/widgets/service_status_badge.dart';
import 'dart:async';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/bottom_feedback.dart';
import 'package:rodin_essential_ui/interaction/haptics.dart';
import 'package:rodin_essential_ui/interaction/interaction_settings.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/control_cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class CpuControlScreen extends StatefulWidget {
  const CpuControlScreen({this.backend, required this.onBack, super.key});

  final CpuBackend? backend;
  final VoidCallback onBack;

  @override
  State<CpuControlScreen> createState() => _CpuControlScreenState();
}

class _CpuControlScreenState extends State<CpuControlScreen> {
  late final CpuBackend _backend = widget.backend ?? RodinBackend.instance;

  Timer? _toastTimer;
  bool _toastVisible = false;
  String _toastTag = '';
  String _toastMessage = '';
  IconData _toastIcon = Icons.info_outline;
  Color _toastAccent = const Color(0xFF67C2FF);

  @override
  void initState() {
    super.initState();
    _backend.refresh();
  }

  @override
  void dispose() {
    _toastTimer?.cancel();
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
    _toastTimer = Timer(const Duration(milliseconds: 2400), () {
      if (mounted) {
        setState(() => _toastVisible = false);
      }
    });
  }

  String _freq(int value) {
    if (value <= 0) return '—';
    if (value >= 1000000) return '${(value / 1000000).toStringAsFixed(2)} GHz';
    return '${(value / 1000).toStringAsFixed(0)} MHz';
  }

  String _mask(int value) {
    if (value < 0) return 'Unknown';
    return '0x${(value & 0xFF).toRadixString(16).padLeft(2, '0').toUpperCase()}';
  }

  void _applyCorePreset(String name, List<int> onlineCores, Color accent) {
    RodinHaptics.confirm();
    final CpuBackend backend = _backend;
    backend.setCpuManualMode(true);
    for (int i = 1; i <= 7; i++) {
      backend.setCpuCoreOnline(i, onlineCores.contains(i));
    }
    _showGlassToast(
      'CORE PRESET APPLIED',
      '$name (${onlineCores.length} Cores Active)',
      Icons.memory_rounded,
      accent,
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme colors = theme.colorScheme;
    final bool isDark = theme.brightness == Brightness.dark;

    return BackendSnapshotBuilder(
      source: _backend,
      builder: (RodinBackendSnapshot s) {
        final CpuBackend backend = _backend;
        final int manual = backend.extendedValue(34);
        final int writeAck = backend.extendedValue(35);
        final int savedMask = backend.extendedValue(36);
        final int coreCtlNodes = backend.extendedValue(37);
        final int frequencyWriteAck = backend.extendedValue(74);
        final bool canWrite = s.controlsAvailable && !s.busy;

        int clusterCurrentMhz(Iterable<int> cores) {
          int current = -1;
          for (final int cpu in cores) {
            if (s.cpuOnline(cpu) && s.cpuFreqKhz[cpu] > 0) {
              final int mhz = s.cpuFreqKhz[cpu] ~/ 1000;
              if (mhz > current) current = mhz;
            }
          }
          return current;
        }

        int efficiencyOnline = 0;
        for (int c = 0; c <= 3; c++) {
          if (s.cpuOnline(c)) efficiencyOnline++;
        }
        int performanceOnline = 0;
        for (int c = 4; c <= 6; c++) {
          if (s.cpuOnline(c)) performanceOnline++;
        }
        int primeOnline = s.cpuOnline(7) ? 1 : 0;
        final int totalOnline =
            efficiencyOnline + performanceOnline + primeOnline;

        return Stack(
          children: <Widget>[
            RodinScrollPage(
              children: <Widget>[
                DetailHeader(
                  title: 'CPU Core & Frequency',
                  onBack: widget.onBack,
                ),
                const SizedBox(height: 4),
                Text(
                  'Per-cluster frequency ranges, exact locks, and processor core control',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),

                // 1. HERO CARD WITH LIVE CORE STATUS
                SurfaceCard(
                  child: Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(16),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: isDark
                            ? <Color>[
                                const Color(0xFF1E293B),
                                const Color(0xFF0F172A),
                              ]
                            : <Color>[
                                const Color(0xFFEFF6FF),
                                const Color(0xFFDBEAFE),
                              ],
                      ),
                    ),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'CPU TOPOLOGY',
                                style: TextStyle(
                                  fontSize: 9,
                                  letterSpacing: 1,
                                  fontWeight: FontWeight.w700,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 120),
                              child: HomeLiveBadge(snapshot: s),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: <Widget>[
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: const Color(
                                  0xFF38BDF8,
                                ).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.memory_rounded,
                                color: Color(0xFF38BDF8),
                                size: 20,
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: <Widget>[
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      'Dimensity 8400-Ultra CPU',
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w800,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '$totalOnline / 8 cores online',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w500,
                                      color: colors.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        Row(
                          children: <Widget>[
                            _buildHeroStat(
                              label: 'EFFICIENCY (4C)',
                              val: '$efficiencyOnline / 4 Online',
                              accent: const Color(0xFF4EA8DE),
                              sub: '4× Cortex-A725',
                            ),
                            const SizedBox(width: 8),
                            _buildHeroStat(
                              label: 'PERFORMANCE (3C)',
                              val: '$performanceOnline / 3 Online',
                              accent: const Color(0xFFA066FF),
                              sub: '3× Cortex-A725',
                            ),
                            const SizedBox(width: 8),
                            _buildHeroStat(
                              label: 'PRIME (1C)',
                              val: '$primeOnline / 1 Online',
                              accent: const Color(0xFFFF8E3C),
                              sub: '1× Cortex-A725',
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                Text(
                  'CPU FREQUENCY CONTROL',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.6,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 9),
                CpuFrequencyCard(
                  backend: _backend,
                  policy: 0,
                  title: 'Efficiency Cluster',
                  subtitle: '4× Cortex-A725 · Cores 0–3 · 256KB L2',
                  accent: const Color(0xFF4EA8DE),
                  currentMhz: clusterCurrentMhz(const <int>[0, 1, 2, 3]),
                  targetMinMhz: backend.cpuTargetMinFrequency(0),
                  targetMaxMhz: backend.cpuTargetMaxFrequency(0),
                  liveMinMhz: backend.cpuLiveMinFrequency(0),
                  liveMaxMhz: backend.cpuLiveMaxFrequency(0),
                  availableMhz: backend.cpuAvailableFrequencies(0),
                  governorCode: s.cpuGovernor0,
                  writeAck: frequencyWriteAck,
                  drift: backend.cpuFrequencyDrift(0),
                  enabled: canWrite,
                  onFeedback: _showGlassToast,
                ),
                const SizedBox(height: 9),
                CpuFrequencyCard(
                  backend: _backend,
                  policy: 4,
                  title: 'Performance Cluster',
                  subtitle: '3× Cortex-A725 · Cores 4–6 · 512KB L2',
                  accent: const Color(0xFFA066FF),
                  currentMhz: clusterCurrentMhz(const <int>[4, 5, 6]),
                  targetMinMhz: backend.cpuTargetMinFrequency(4),
                  targetMaxMhz: backend.cpuTargetMaxFrequency(4),
                  liveMinMhz: backend.cpuLiveMinFrequency(4),
                  liveMaxMhz: backend.cpuLiveMaxFrequency(4),
                  availableMhz: backend.cpuAvailableFrequencies(4),
                  governorCode: s.cpuGovernor4,
                  writeAck: frequencyWriteAck,
                  drift: backend.cpuFrequencyDrift(4),
                  enabled: canWrite,
                  onFeedback: _showGlassToast,
                ),
                const SizedBox(height: 9),
                CpuFrequencyCard(
                  backend: _backend,
                  policy: 7,
                  title: 'Prime Core',
                  subtitle: '1× Cortex-A725 · Core 7 · 1MB L2',
                  accent: const Color(0xFFFF8E3C),
                  currentMhz: clusterCurrentMhz(const <int>[7]),
                  targetMinMhz: backend.cpuTargetMinFrequency(7),
                  targetMaxMhz: backend.cpuTargetMaxFrequency(7),
                  liveMinMhz: backend.cpuLiveMinFrequency(7),
                  liveMaxMhz: backend.cpuLiveMaxFrequency(7),
                  availableMhz: backend.cpuAvailableFrequencies(7),
                  governorCode: s.cpuGovernor7,
                  writeAck: frequencyWriteAck,
                  drift: backend.cpuFrequencyDrift(7),
                  enabled: canWrite,
                  onFeedback: _showGlassToast,
                ),
                const SizedBox(height: 10),
                const SurfaceCard(
                  child: InfoBlock(
                    title: 'How to use CPU frequency control',
                    text:
                        'Choose Dynamic Range to set the minimum and maximum, or Exact Lock to make both limits the same. Drag to a supported clock and tap Apply. Live Limits always shows the range currently enforced by the kernel. Each card shows the current governor live; governor selection remains in Advanced Configuration. OEM Reset clears the saved target and returns that cluster to ROM-managed limits.',
                  ),
                ),
                const SizedBox(height: 12),

                // 2. MANUAL MASTER SWITCH
                SwitchCard(
                  icon: Icons.tune_rounded,
                  accent: const Color(0xFF67C2FF),
                  title: 'Manual core control',
                  subtitle: manual == 1
                      ? 'Manual hotplug active · cores stay at toggled states'
                      : 'Enable to manually power on/off individual processor cores',
                  value: manual == 1,
                  enabled: canWrite,
                  stateKnown: manual >= 0,
                  onChanged: (bool val) {
                    RodinHaptics.toggle(val);
                    return backend.setCpuManualMode(val);
                  },
                ),
                const SizedBox(height: 12),

                // 3. QUICK CORE PRESETS
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      'QUICK CORE CONFIGURATIONS',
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
                          child: _buildQuickCoreButton(
                            isDark: isDark,
                            colors: colors,
                            title: 'All Cores On',
                            subtitle: '8/8 Cores Online',
                            icon: Icons.flash_on_rounded,
                            accent: const Color(0xFF00E676),
                            onTap: () => _applyCorePreset(
                              'All 8 Cores Online',
                              <int>[0, 1, 2, 3, 4, 5, 6, 7],
                              const Color(0xFF00E676),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildQuickCoreButton(
                            isDark: isDark,
                            colors: colors,
                            title: 'Balanced',
                            subtitle: '7/8 · Prime Core Off',
                            icon: Icons.balance_rounded,
                            accent: const Color(0xFF4EA8DE),
                            onTap: () => _applyCorePreset(
                              'Balanced 7-Core Mode',
                              <int>[0, 1, 2, 3, 4, 5, 6],
                              const Color(0xFF4EA8DE),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _buildQuickCoreButton(
                            isDark: isDark,
                            colors: colors,
                            title: 'Power Saver',
                            subtitle: 'Efficiency Cores 0–3',
                            icon: Icons.eco_rounded,
                            accent: const Color(0xFF35C997),
                            onTap: () => _applyCorePreset(
                              'Eco 4-Core Mode',
                              <int>[0, 1, 2, 3],
                              const Color(0xFF35C997),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // 4. EFFICIENCY CLUSTER (CORES 0-3)
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 10,
                            height: 10,
                            decoration: const BoxDecoration(
                              color: Color(0xFF4EA8DE),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Efficiency Cluster',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: colors.onSurface,
                                  ),
                                ),
                                Text(
                                  '4× Cortex-A725 · Cores 0–3 · $efficiencyOnline/4 Online',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1),
                      const SizedBox(height: 6),
                      for (int cpu = 0; cpu <= 3; cpu++) ...<Widget>[
                        _CpuStatusRow(
                          cpu: cpu,
                          online: s.cpuOnline(cpu),
                          frequency: s.cpuOnline(cpu)
                              ? _freq(s.cpuFreqKhz[cpu])
                              : 'Off',
                          accent: const Color(0xFF4EA8DE),
                          clusterTag: cpu == 0 ? 'MASTER' : 'EFFICIENCY',
                          toggleEnabled: cpu != 0 && manual == 1 && canWrite,
                          onChanged: cpu == 0
                              ? null
                              : (bool online) {
                                  RodinHaptics.toggle(online);
                                  backend.setCpuCoreOnline(cpu, online);
                                },
                        ),
                        if (cpu != 3) const Divider(height: 10),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 5. PERFORMANCE CLUSTER (CORES 4-6)
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 10,
                            height: 10,
                            decoration: const BoxDecoration(
                              color: Color(0xFFA066FF),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Performance Cluster',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: colors.onSurface,
                                  ),
                                ),
                                Text(
                                  '3× Cortex-A725 · Cores 4–6 · $performanceOnline/3 Online',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1),
                      const SizedBox(height: 6),
                      for (int cpu = 4; cpu <= 6; cpu++) ...<Widget>[
                        _CpuStatusRow(
                          cpu: cpu,
                          online: s.cpuOnline(cpu),
                          frequency: s.cpuOnline(cpu)
                              ? _freq(s.cpuFreqKhz[cpu])
                              : 'Off',
                          accent: const Color(0xFFA066FF),
                          clusterTag: 'PERFORMANCE',
                          toggleEnabled: manual == 1 && canWrite,
                          onChanged: (bool online) {
                            RodinHaptics.toggle(online);
                            backend.setCpuCoreOnline(cpu, online);
                          },
                        ),
                        if (cpu != 6) const Divider(height: 10),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 6. PRIME SUPERCORE (CORE 7)
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            width: 10,
                            height: 10,
                            decoration: const BoxDecoration(
                              color: Color(0xFFFF8E3C),
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Text(
                                  'Prime Core',
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w800,
                                    color: colors.onSurface,
                                  ),
                                ),
                                Text(
                                  '1× Cortex-A725 · Core 7 · $primeOnline/1 Online',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      const Divider(height: 1),
                      const SizedBox(height: 6),
                      _CpuStatusRow(
                        cpu: 7,
                        online: s.cpuOnline(7),
                        frequency: s.cpuOnline(7)
                            ? _freq(s.cpuFreqKhz[7])
                            : 'Off',
                        accent: const Color(0xFFFF8E3C),
                        clusterTag: 'PRIME',
                        toggleEnabled: manual == 1 && canWrite,
                        onChanged: (bool online) {
                          RodinHaptics.toggle(online);
                          backend.setCpuCoreOnline(7, online);
                        },
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // 7. DIAGNOSTICS & SAFETY
                SurfaceCard(
                  child: Column(
                    children: <Widget>[
                      DiagnosticRow(
                        label: 'Control Mode',
                        good: manual == 1,
                        detail: manual == 1
                            ? 'Manual hotplug control'
                            : 'Automatic balance',
                      ),
                      const Divider(height: 14),
                      DiagnosticRow(
                        label: 'Frequency Target',
                        good: frequencyWriteAck != 0,
                        detail: frequencyWriteAck == 1
                            ? 'Last request verified'
                            : frequencyWriteAck == 0
                            ? 'Last request failed'
                            : 'No request yet',
                      ),
                      const Divider(height: 14),
                      DiagnosticRow(
                        label: 'Core State',
                        good: writeAck == 1,
                        detail: writeAck == 1
                            ? 'Applied'
                            : writeAck == 0
                            ? 'Failed'
                            : 'Checking...',
                      ),
                      const Divider(height: 14),
                      DiagnosticRow(
                        label: 'Active Core Mask',
                        good: savedMask >= 0,
                        detail: _mask(savedMask),
                      ),
                      const Divider(height: 14),
                      DiagnosticRow(
                        label: 'Processor Clusters',
                        good: coreCtlNodes >= 0,
                        detail: coreCtlNodes >= 0
                            ? '$coreCtlNodes clusters active'
                            : 'Unknown',
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                const SurfaceCard(
                  child: InfoBlock(
                    title: 'Processor Core Safety',
                    text:
                        'Primary core (CPU0) remains permanently active to ensure kernel and essential background services run smoothly. Core states persist across device reboots.',
                  ),
                ),
                const SizedBox(height: 80),
              ],
            ),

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

  Widget _buildHeroStat({
    required String label,
    required String val,
    required Color accent,
    required String sub,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: accent.withValues(alpha: 0.2)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: accent,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: accent,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              val,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w900),
            ),
            const SizedBox(height: 1),
            Text(
              sub,
              style: TextStyle(
                fontSize: 8.5,
                fontWeight: FontWeight.w600,
                color: accent.withValues(alpha: 0.9),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildQuickCoreButton({
    required bool isDark,
    required ColorScheme colors,
    required String title,
    required String subtitle,
    required IconData icon,
    required Color accent,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
          decoration: BoxDecoration(
            color: accent.withValues(alpha: isDark ? 0.12 : 0.08),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: accent.withValues(alpha: 0.3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Icon(icon, size: 18, color: accent),
              const SizedBox(height: 6),
              Text(
                title,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  color: colors.onSurface,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: FontWeight.w500,
                  color: colors.onSurfaceVariant,
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CpuStatusRow extends StatelessWidget {
  const _CpuStatusRow({
    required this.cpu,
    required this.online,
    required this.frequency,
    required this.toggleEnabled,
    required this.onChanged,
    this.accent = const Color(0xFF67C2FF),
    this.clusterTag,
  });

  final int cpu;
  final bool online;
  final String frequency;
  final bool toggleEnabled;
  final ValueChanged<bool>? onChanged;
  final Color accent;
  final String? clusterTag;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          Container(
            width: 36,
            height: 36,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: accent.withValues(alpha: online ? 0.14 : 0.06),
              borderRadius: BorderRadius.circular(11),
              border: Border.all(
                color: accent.withValues(alpha: online ? 0.28 : 0.12),
              ),
            ),
            child: Text(
              '$cpu',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w900,
                color: online ? accent : Colors.grey,
              ),
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 6,
                  runSpacing: 4,
                  children: <Widget>[
                    Text(
                      'CPU$cpu',
                      style: const TextStyle(
                        fontSize: 13.8,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (clusterTag != null) ...<Widget>[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 5,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          clusterTag!,
                          style: TextStyle(
                            fontSize: 8.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.4,
                            color: accent,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  cpu == 0 ? '$frequency · pinned master' : frequency,
                  style: TextStyle(
                    fontSize: 11.2,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          StatusPill(
            label: online ? 'ONLINE' : 'OFFLINE',
            accent: online ? const Color(0xFF41C98A) : const Color(0xFFFF7A7A),
          ),
          const SizedBox(width: 4),
          Switch.adaptive(
            value: online,
            onChanged: toggleEnabled
                ? RodinHaptics.toggleCallback(onChanged)
                : null,
            activeThumbColor: accent,
            activeTrackColor: accent.withValues(alpha: 0.35),
          ),
        ],
      ),
    );
  }
}
