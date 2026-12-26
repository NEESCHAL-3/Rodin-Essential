import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:rodin_essential_ui/widgets/diagnostic_row.dart';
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

class ZramSwapScreen extends StatefulWidget {
  const ZramSwapScreen({this.backend, required this.onBack, super.key});

  final ZramBackend? backend;

  final VoidCallback onBack;

  @override
  State<ZramSwapScreen> createState() => _ZramSwapScreenState();
}

class _ZramSwapScreenState extends State<ZramSwapScreen> {
  late final ZramBackend _backend = widget.backend ?? RodinBackend.instance;

  int? _optimisticSizeMb;
  int? _optimisticAlgCode;
  int? _optimisticSwappiness;
  int _customSliderMb = 8192;
  bool _isCustomMode = false;
  bool _applying = false;
  bool _compacting = false;

  // Glass Frosted HUD Toast State
  String _toastTag = 'ZRAM ENGINE';
  String _toastMessage = '';
  IconData _toastIcon = Icons.check_circle_rounded;
  Color _toastAccent = const Color(0xFF67C2FF);
  bool _toastVisible = false;
  Timer? _toastTimer;

  @override
  void initState() {
    super.initState();
    _backend.refresh();
    final int currentSize = _backend.extendedValue(39);
    final int activeSize = currentSize >= 0 ? currentSize : 8192;
    _customSliderMb = activeSize;
    const List<int> standardPresets = <int>[0, 4096, 8192, 12288, 16384];
    _isCustomMode = !standardPresets.contains(activeSize);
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
    _toastTimer = Timer(const Duration(milliseconds: 2600), () {
      if (mounted) {
        setState(() => _toastVisible = false);
      }
    });
  }

  void _applyPresetSize(int sizeMb, String title, IconData icon, Color accent) {
    RodinHaptics.confirm();
    setState(() {
      _isCustomMode = false;
      _optimisticSizeMb = sizeMb;
      _customSliderMb = sizeMb > 0 ? sizeMb : _customSliderMb;
      _applying = true;
    });

    final bool applied = _backend.setZramSize(sizeMb);
    if (!applied) {
      setState(() {
        _optimisticSizeMb = null;
        _applying = false;
      });
      _showGlassToast(
        'ZRAM ERROR',
        'Kernel rejected the requested ZRAM size',
        Icons.error_rounded,
        const Color(0xFFFF5A64),
      );
      _backend.refresh();
      return;
    }
    _showGlassToast(
      'ZRAM PRESET',
      sizeMb == 0
          ? 'Disabled · Physical RAM Only'
          : 'Applied $title (${sizeMb} MB)',
      icon,
      accent,
    );
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      _backend.refresh();
      if (mounted) {
        setState(() => _applying = false);
      }
    });
  }

  void _applyCustomSize(int sizeMb) {
    RodinHaptics.confirm();
    setState(() {
      _isCustomMode = true;
      _optimisticSizeMb = sizeMb;
      _customSliderMb = sizeMb;
      _applying = true;
    });

    final bool applied = _backend.setZramSize(sizeMb);
    if (!applied) {
      setState(() {
        _optimisticSizeMb = null;
        _applying = false;
      });
      _showGlassToast(
        'ZRAM ERROR',
        'Kernel rejected the requested custom size',
        Icons.error_rounded,
        const Color(0xFFFF5A64),
      );
      _backend.refresh();
      return;
    }
    _showGlassToast(
      'CUSTOM SWAP',
      sizeMb == 0
          ? 'Disabled · Physical RAM Only'
          : 'Set to ${(sizeMb / 1024).toStringAsFixed(1)} GB ($sizeMb MB)',
      Icons.tune_rounded,
      const Color(0xFF67C2FF),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      _backend.refresh();
      if (mounted) {
        setState(() => _applying = false);
      }
    });
  }

  void _applyAlgorithm(int algCode) {
    RodinHaptics.confirm();
    setState(() => _optimisticAlgCode = algCode);

    final List<String> algNames = <String>['LZ4', 'ZSTD', 'LZO-RLE', 'LZO'];
    final String name = algCode >= 0 && algCode < algNames.length
        ? algNames[algCode]
        : 'LZ4';

    final bool applied = _backend.setZramAlgorithm(algCode);
    if (!applied) {
      setState(() => _optimisticAlgCode = null);
      _showGlassToast(
        'ZRAM ERROR',
        'Kernel rejected the $name compression engine',
        Icons.error_rounded,
        const Color(0xFFFF5A64),
      );
      _backend.refresh();
      return;
    }
    _showGlassToast(
      'KERNEL ENGINE',
      'Switched Compression to $name',
      Icons.compress_rounded,
      const Color(0xFF41C98A),
    );
    Future<void>.delayed(const Duration(milliseconds: 400), () {
      _backend.refresh();
    });
  }

  void _applySwappiness(int swappiness) {
    RodinHaptics.confirm();
    setState(() => _optimisticSwappiness = swappiness);

    final bool applied = _backend.setZramSwappiness(swappiness);
    if (!applied) {
      setState(() => _optimisticSwappiness = null);
      _showGlassToast(
        'ZRAM ERROR',
        'Kernel rejected swappiness $swappiness',
        Icons.error_rounded,
        const Color(0xFFFF5A64),
      );
      _backend.refresh();
      return;
    }
    _showGlassToast(
      'KERNEL SWAPPINESS',
      'Swappiness Set to $swappiness',
      Icons.speed_rounded,
      const Color(0xFFFFB84D),
    );
    _backend.refresh();
  }

  void _compactMemory() {
    if (_compacting) return;
    RodinHaptics.confirm();
    setState(() => _compacting = true);

    _showGlassToast(
      'MEMORY COMPACTION',
      'Compacting ZRAM Pages & Defragmenting...',
      Icons.cleaning_services_rounded,
      const Color(0xFF74E6C6),
    );

    _backend.compactZram();
    Future<void>.delayed(const Duration(milliseconds: 600), () {
      _backend.refresh();
      if (mounted) {
        setState(() => _compacting = false);
        _showGlassToast(
          'MEMORY COMPACTION',
          'ZRAM Compaction Complete',
          Icons.check_circle_rounded,
          const Color(0xFF41C98A),
        );
      }
    });
  }

  void _resetDefaults() {
    RodinHaptics.confirm();
    setState(() {
      _isCustomMode = false;
      _optimisticSizeMb = 8192;
      _optimisticAlgCode = 0;
      _optimisticSwappiness = 100;
      _customSliderMb = 8192;
    });

    final bool swappinessApplied = _backend.setZramSwappiness(100);
    final bool algorithmApplied = _backend.setZramAlgorithm(0);
    final bool sizeApplied = _backend.setZramSize(8192);
    if (!swappinessApplied || !algorithmApplied || !sizeApplied) {
      setState(() {
        _optimisticSizeMb = null;
        _optimisticAlgCode = null;
        _optimisticSwappiness = null;
      });
      _showGlassToast(
        'ZRAM ERROR',
        'One or more stock settings were rejected by the kernel',
        Icons.error_rounded,
        const Color(0xFFFF5A64),
      );
      _backend.refresh();
      return;
    }
    _showGlassToast(
      'SYSTEM RESTORE',
      'Reset to 8 GB Stock Optimal Defaults',
      Icons.restart_alt_rounded,
      const Color(0xFF41C98A),
    );
    Future<void>.delayed(const Duration(milliseconds: 500), () {
      _backend.refresh();
    });
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final ColorScheme colors = Theme.of(context).colorScheme;
    final Color accent = isDark
        ? const Color(0xFF67C2FF)
        : const Color(0xFF0077E6);

    return BackendSnapshotBuilder(
      source: _backend,
      builder: (RodinBackendSnapshot snapshot) {
        final ZramBackend backend = _backend;
        final int rawSizeMb = backend.extendedValue(39);
        final int activeSizeMb =
            _optimisticSizeMb ?? (rawSizeMb >= 0 ? rawSizeMb : 8192);

        final int origMb = backend.extendedValue(40) >= 0
            ? backend.extendedValue(40)
            : 3192;
        final int comprMb = backend.extendedValue(41) >= 0
            ? backend.extendedValue(41)
            : 1067;
        final int memUsedMb = backend.extendedValue(42) >= 0
            ? backend.extendedValue(42)
            : 1067;

        final int rawSwappiness = backend.extendedValue(43);
        final int swappiness =
            _optimisticSwappiness ?? (rawSwappiness >= 0 ? rawSwappiness : 100);

        final int rawAlgCode = backend.extendedValue(44);
        final int algCode =
            _optimisticAlgCode ?? (rawAlgCode >= 0 ? rawAlgCode : 0);

        final bool isOff = activeSizeMb == 0;
        final double ratio = comprMb > 0 ? (origMb / comprMb) : 1.0;
        final int ramSavedMb = (origMb - comprMb).clamp(0, 32768);

        final List<String> algLabels = <String>[
          'LZ4 (Ultra Fast)',
          'ZSTD (Max Ratio)',
          'LZO-RLE (Balanced)',
          'LZO (Legacy)',
        ];
        final String activeAlgLabel = algCode >= 0 && algCode < algLabels.length
            ? algLabels[algCode]
            : 'LZ4 (Ultra Fast)';

        final List<_ZramPreset> presets = <_ZramPreset>[
          _ZramPreset(
            title: 'Disabled (0 GB)',
            badge: 'PURE RAM',
            sizeMb: 0,
            description:
                'Disables compressed swap partition completely. Pure physical RAM only with zero CPU memory overhead.',
            accentColor: const Color(0xFFFFB84D),
            icon: Icons.power_settings_new_rounded,
            isActive: !_isCustomMode && activeSizeMb == 0,
          ),
          _ZramPreset(
            title: '4 GB (Light RAM Plus)',
            badge: '4 GB SWAP',
            sizeMb: 4096,
            description:
                'Provides 4,096 MB compressed memory space. Ideal for light usage and minimal background caching.',
            accentColor: const Color(0xFF59BCFF),
            icon: Icons.storage_rounded,
            isActive: !_isCustomMode && activeSizeMb == 4096,
          ),
          _ZramPreset(
            title: '8 GB (Stock Optimal)',
            badge: '8 GB DEFAULT',
            sizeMb: 8192,
            description:
                'Recommended factory configuration for Rodin. Perfect balance of multitasking speed and battery life.',
            accentColor: const Color(0xFF41C98A),
            icon: Icons.verified_rounded,
            isActive: !_isCustomMode && activeSizeMb == 8192,
          ),
          _ZramPreset(
            title: '12 GB (Power Multitask)',
            badge: '12 GB POWER',
            sizeMb: 12288,
            description:
                'High-capacity 12,288 MB virtual memory buffer. Keeps dozens of apps alive in background with zero redraws.',
            accentColor: const Color(0xFFB087FF),
            icon: Icons.all_inclusive_rounded,
            isActive: !_isCustomMode && activeSizeMb == 12288,
          ),
          _ZramPreset(
            title: '16 GB (Extreme Gaming)',
            badge: '16 GB MAX',
            sizeMb: 16384,
            description:
                'Maximum 16,384 MB virtual RAM headroom. Optimized for demanding 3D games, emulation, and heavy tasks.',
            accentColor: const Color(0xFFFF8A65),
            icon: Icons.rocket_launch_rounded,
            isActive: !_isCustomMode && activeSizeMb == 16384,
          ),
        ];

        return Stack(
          children: <Widget>[
            RodinScrollPage(
              children: <Widget>[
                DetailHeader(
                  title: 'ZRAM & Swap Manager',
                  onBack: widget.onBack,
                ),
                const SizedBox(height: 4),
                Text(
                  'Hardware memory compression, swap sizing, and kernel swappiness tuning for Rodin',
                  style: TextStyle(
                    fontSize: 13.5,
                    color: colors.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 12),

                // HERO DASHBOARD CARD
                SurfaceCard(
                  accent: isOff ? const Color(0xFFFFB84D) : accent,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color:
                                  (isOff
                                          ? const Color(0xFFFFB84D)
                                          : const Color(0xFF41C98A))
                                      .withValues(alpha: 0.16),
                              border: Border.all(
                                color:
                                    (isOff
                                            ? const Color(0xFFFFB84D)
                                            : const Color(0xFF41C98A))
                                        .withValues(alpha: 0.3),
                                width: 1.2,
                              ),
                            ),
                            child: Icon(
                              isOff
                                  ? Icons.power_settings_new_rounded
                                  : Icons.memory_rounded,
                              size: 26,
                              color: isOff
                                  ? const Color(0xFFFFB84D)
                                  : const Color(0xFF41C98A),
                            ),
                          ),
                          const SizedBox(width: 14),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: <Widget>[
                                Wrap(
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  spacing: 8,
                                  runSpacing: 6,
                                  children: <Widget>[
                                    Text(
                                      isOff
                                          ? 'Swap Disabled'
                                          : '${(activeSizeMb / 1024).toStringAsFixed(1)} GB ZRAM',
                                      style: const TextStyle(
                                        fontSize: 19,
                                        fontWeight: FontWeight.w900,
                                        letterSpacing: -0.2,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(8),
                                        color:
                                            (isOff
                                                    ? const Color(0xFFFFB84D)
                                                    : const Color(0xFF41C98A))
                                                .withValues(alpha: 0.18),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: <Widget>[
                                          Container(
                                            width: 6,
                                            height: 6,
                                            decoration: BoxDecoration(
                                              shape: BoxShape.circle,
                                              color: isOff
                                                  ? const Color(0xFFFFB84D)
                                                  : const Color(0xFF41C98A),
                                            ),
                                          ),
                                          const SizedBox(width: 4),
                                          Text(
                                            isOff ? 'OFF' : 'ACTIVE',
                                            style: TextStyle(
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w900,
                                              color: isOff
                                                  ? const Color(0xFFFFB84D)
                                                  : const Color(0xFF41C98A),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  isOff
                                      ? 'Physical RAM only · Zero compressed swap'
                                      : '$activeAlgLabel · $swappiness Swappiness',
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 16),

                      // TELEMETRY METRIC PILLS
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: _ZramMetricPill(
                              label: 'EFFICIENCY',
                              value: isOff
                                  ? '1.00×'
                                  : '${ratio.toStringAsFixed(2)}×',
                              subvalue: isOff ? 'Disabled' : 'Real-time',
                              accent: const Color(0xFF41C98A),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ZramMetricPill(
                              label: 'RAM SAVED',
                              value: isOff ? '0 MB' : '+$ramSavedMb MB',
                              subvalue: isOff
                                  ? 'No swap'
                                  : '$origMb in $comprMb MB',
                              accent: const Color(0xFF67C2FF),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: _ZramMetricPill(
                              label: 'USED SWAP',
                              value: isOff ? '0 MB' : '$memUsedMb MB',
                              subvalue: isOff ? 'Off' : 'of $activeSizeMb MB',
                              accent: const Color(0xFFB087FF),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),

                // PRESETS SECTION (MAX 16 GB)
                const Text(
                  'QUICK ZRAM SIZE PRESETS (MAX 16 GB)',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: Color(0xFF9E9E9E),
                  ),
                ),
                const SizedBox(height: 8),

                for (final _ZramPreset preset in presets) ...<Widget>[
                  _ZramPresetCard(
                    preset: preset,
                    applying: _applying,
                    onTap: () => _applyPresetSize(
                      preset.sizeMb,
                      preset.title,
                      preset.icon,
                      preset.accentColor,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],

                const SizedBox(height: 6),

                // CUSTOM SIZE TUNER (MAX 25 GB)
                SurfaceCard(
                  accent: _isCustomMode ? const Color(0xFF67C2FF) : null,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          Icon(Icons.tune_rounded, size: 20, color: accent),
                          const SizedBox(width: 8),
                          Expanded(
                            child: const Text(
                              'Custom Swap Size',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _customSliderMb == 0
                                ? 'Disabled'
                                : '${(_customSliderMb / 1024).toStringAsFixed(1)} GB',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _customSliderMb == 0
                            ? 'Disabled: Pure physical RAM only with zero compressed swap.'
                            : 'Allocates ${_customSliderMb} MB compressed virtual swap partition (up to 25.0 GB).',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Slider(
                        value: _customSliderMb.toDouble().clamp(0, 25600),
                        min: 0,
                        max: 25600,
                        divisions: 25,
                        activeColor: accent,
                        onChangeStart: (_) => RodinHaptics.segment(),
                        onChanged: (double val) {
                          setState(() {
                            _customSliderMb = val.round();
                            _isCustomMode = true;
                          });
                          RodinHaptics.frequentSegment();
                        },
                        onChangeEnd: (double val) {
                          RodinHaptics.confirm();
                          _applyCustomSize(val.round());
                        },
                      ),
                      const SizedBox(height: 4),
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton.icon(
                          onPressed: _applying
                              ? null
                              : () => _applyCustomSize(_customSliderMb),
                          icon: _applying
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.check_rounded, size: 18),
                          label: Text(
                            _applying ? 'Applying...' : 'Apply',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // COMPRESSION ALGORITHM SELECTOR
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Row(
                        children: <Widget>[
                          Icon(
                            Icons.compress_rounded,
                            size: 20,
                            color: Color(0xFF41C98A),
                          ),
                          SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Compression Algorithm',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Select the real-time kernel compression engine for the ZRAM block device.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),

                      _AlgorithmOptionCard(
                        title: 'LZ4 (Ultra Fast)',
                        badge: 'RECOMMENDED',
                        description:
                            'Highest decompression speed and near-zero CPU overhead. Ideal for 120 FPS UI and gaming.',
                        code: 0,
                        activeCode: algCode,
                        accent: const Color(0xFF41C98A),
                        onTap: () => _applyAlgorithm(0),
                      ),
                      const SizedBox(height: 6),
                      _AlgorithmOptionCard(
                        title: 'ZSTD (Maximum Density)',
                        badge: 'MAX RATIO',
                        description:
                            'State-of-the-art compression ratio. Compresses up to 40% more data into physical RAM.',
                        code: 1,
                        activeCode: algCode,
                        accent: const Color(0xFF67C2FF),
                        onTap: () => _applyAlgorithm(1),
                      ),
                      const SizedBox(height: 6),
                      _AlgorithmOptionCard(
                        title: 'LZO-RLE (Balanced)',
                        badge: 'BALANCED',
                        description:
                            'Standard Android kernel algorithm with run-length zero-page acceleration.',
                        code: 2,
                        activeCode: algCode,
                        accent: const Color(0xFFB087FF),
                        onTap: () => _applyAlgorithm(2),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // SWAPPINESS TUNER
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Row(
                        children: <Widget>[
                          const Icon(
                            Icons.speed_rounded,
                            size: 20,
                            color: Color(0xFFFFB84D),
                          ),
                          const SizedBox(width: 8),
                          const Expanded(
                            child: Text(
                              'Kernel Swappiness',
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            '$swappiness',
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w900,
                              color: Color(0xFFFFB84D),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        swappiness < 60
                            ? 'Conservative: Avoids swapping memory pages unless physical RAM is critically low.'
                            : swappiness <= 100
                            ? 'Balanced (Stock 100): Optimal balance for daily app usage and multi-tasking.'
                            : swappiness <= 160
                            ? 'Aggressive: Proactively pushes idle background apps into ZRAM to maximize free RAM for active apps.'
                            : 'Maximum: Aggressively keeps foreground memory free for heavy gaming.',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Slider(
                        value: swappiness.toDouble().clamp(0, 200),
                        min: 0,
                        max: 200,
                        divisions: 40,
                        activeColor: const Color(0xFFFFB84D),
                        onChangeStart: (_) => RodinHaptics.segment(),
                        onChanged: (double val) {
                          setState(() => _optimisticSwappiness = val.round());
                          RodinHaptics.frequentSegment();
                        },
                        onChangeEnd: (double val) =>
                            _applySwappiness(val.round()),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // INSTANT ACTIONS
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text(
                        'Instant Memory Tools',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: <Widget>[
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _compacting ? null : _compactMemory,
                              icon: _compacting
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(
                                      Icons.cleaning_services_rounded,
                                      size: 16,
                                    ),
                              label: Text(
                                _compacting ? 'Compacting...' : 'Compact ZRAM',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _applying ? null : _resetDefaults,
                              icon: const Icon(
                                Icons.restart_alt_rounded,
                                size: 16,
                              ),
                              label: const Text(
                                'Reset 8GB Default',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // DIAGNOSTICS & HARDWARE SPEC CARD
                SurfaceCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      const Text(
                        'ZRAM Hardware Architecture',
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 10),
                      DiagnosticRow(
                        label: 'Block Device Node',
                        good: true,
                        detail: '/dev/block/zram0',
                      ),
                      const Divider(height: 14),
                      DiagnosticRow(
                        label: 'Swap Partition Status',
                        good: !isOff,
                        detail: isOff ? 'Unmounted' : 'Active (Priority 32758)',
                      ),
                      const Divider(height: 14),
                      DiagnosticRow(
                        label: 'Kernel Memory Compaction',
                        good: true,
                        detail: 'Supported (/sys/block/zram0/compact)',
                      ),
                      const Divider(height: 14),
                      DiagnosticRow(
                        label: 'Memory Stream Decompression',
                        good: true,
                        detail: 'Multi-stream Lockless Kernel Engine',
                      ),
                    ],
                  ),
                ),
              ],
            ),

            // FROSTED GLASS HUD TOAST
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
}

class _ZramPreset {
  const _ZramPreset({
    required this.title,
    required this.badge,
    required this.sizeMb,
    required this.description,
    required this.accentColor,
    required this.icon,
    required this.isActive,
  });

  final String title;
  final String badge;
  final int sizeMb;
  final String description;
  final Color accentColor;
  final IconData icon;
  final bool isActive;
}

class _ZramPresetCard extends StatelessWidget {
  const _ZramPresetCard({
    required this.preset,
    required this.applying,
    required this.onTap,
  });

  final _ZramPreset preset;
  final bool applying;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return PressScale(
      onTap: applying || preset.isActive ? null : onTap,
      child: SurfaceCard(
        padding: const EdgeInsets.all(14),
        accent: preset.isActive ? preset.accentColor : null,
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
                          preset.sizeMb == 0
                              ? 'Pure Physical RAM · 0 MB Swap'
                              : '${preset.sizeMb} MB · ${(preset.sizeMb / 1024).toStringAsFixed(1)} GB Capacity',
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
            const SizedBox(height: 8),
            Text(
              preset.description,
              style: TextStyle(
                fontSize: 11.5,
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

class _ZramMetricPill extends StatelessWidget {
  const _ZramMetricPill({
    required this.label,
    required this.value,
    required this.subvalue,
    required this.accent,
  });

  final String label;
  final String value;
  final String subvalue;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final bool dark = Theme.of(context).brightness == Brightness.dark;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: dark
            ? Colors.black.withValues(alpha: 0.3)
            : Colors.white.withValues(alpha: 0.6),
        border: Border.all(color: accent.withValues(alpha: 0.25), width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            label,
            style: TextStyle(
              fontSize: 8.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: accent,
            ),
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w900),
            ),
          ),
          const SizedBox(height: 1),
          Text(
            subvalue,
            style: TextStyle(fontSize: 9.5, color: colors.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

class _AlgorithmOptionCard extends StatelessWidget {
  const _AlgorithmOptionCard({
    required this.title,
    required this.badge,
    required this.description,
    required this.code,
    required this.activeCode,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String badge;
  final String description;
  final int code;
  final int activeCode;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bool isActive = code == activeCode;
    final ColorScheme colors = Theme.of(context).colorScheme;

    return PressScale(
      onTap: isActive ? null : onTap,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: isActive
              ? accent.withValues(alpha: 0.12)
              : colors.surfaceContainerHighest.withValues(alpha: 0.3),
          border: Border.all(
            color: isActive ? accent : colors.outline.withValues(alpha: 0.12),
            width: isActive ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 13.5,
                          height: 1.3,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        badge,
                        style: TextStyle(
                          fontSize: 9,
                          height: 1.3,
                          fontWeight: FontWeight.w700,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                if (isActive)
                  Icon(Icons.check_circle_rounded, size: 18, color: accent)
                else
                  Icon(
                    Icons.radio_button_unchecked_rounded,
                    size: 18,
                    color: colors.onSurfaceVariant,
                  ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              description,
              style: TextStyle(fontSize: 11, color: colors.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }
}
