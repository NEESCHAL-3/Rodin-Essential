import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:rodin_essential_ui/widgets/hub_controls.dart';
import 'package:rodin_essential_ui/widgets/service_status_badge.dart';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/page_motion.dart';
import 'package:rodin_essential_ui/hub_headline.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/surface_lines.dart';
import 'package:rodin_essential_ui/app/rodin_screen.dart';
import 'package:rodin_essential_ui/backend/telemetry_labels.dart';
import 'package:rodin_essential_ui/interaction/interaction_settings.dart';
import 'package:rodin_essential_ui/interaction/press_scale.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/control_cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class HubsScreen extends StatelessWidget {
  const HubsScreen({this.backend, required this.onOpen, super.key});

  final HardwareTelemetry? backend;

  final ValueChanged<RodinScreen> onOpen;

  @override
  Widget build(BuildContext context) {
    final backend = this.backend ?? RodinBackend.instance;
    return BackendSnapshotBuilder(
      source: backend,
      builder: (RodinBackendSnapshot snapshot) {
        final String battery = snapshot.batteryCapacity >= 0
            ? '${snapshot.batteryCapacity}%'
            : '—';
        final int onlineCores = rodinOnlineCoreCount(snapshot);
        final String cores = snapshot.ready ? '$onlineCores / 8' : '—';
        final int liveGpuFreq = backend.extendedValue(46) >= 0
            ? backend.extendedValue(46)
            : 0;
        final int rawMinFreq = backend.extendedValue(47) >= 0
            ? backend.extendedValue(47)
            : 260;
        final int rawMaxFreq = backend.extendedValue(48) >= 0
            ? backend.extendedValue(48)
            : 1300;
        final int rawUncap = backend.extendedValue(52);
        final int activePerf = snapshot.performanceProfile >= 0
            ? snapshot.performanceProfile
            : 0;
        final bool isBeast =
            (rawUncap == 1 && rawMinFreq == 1300 && rawMaxFreq == 1300) ||
            activePerf == 3;
        final String gpuLabel = liveGpuFreq >= 260
            ? '$liveGpuFreq MHz'
            : (isBeast ? '1300 MHz' : '$rawMaxFreq MHz');
        final String displayMode = switch (snapshot.displayColor) {
          0 => 'Original PRO',
          1 => 'Vivid',
          2 => 'Saturated',
          _ => 'OEM Control',
        };
        final String touchMode = rodinTouchLabel(snapshot.touchState);
        final int zramDiskMb = backend.extendedValue(39) > 0
            ? backend.extendedValue(39)
            : 8192;
        final String memory = '${(zramDiskMb / 1024).toStringAsFixed(1)} GB';
        final String cpuSummary = snapshot.ready
            ? '$cores · Core topology and clock ranges'
            : 'Core topology and clock ranges';
        final String chargingSummary = battery == '—'
            ? 'Charging controls and power statistics'
            : '$battery · Charging controls and power stats';

        return RodinScrollPage(
          children: <Widget>[
            const RodinHeader(
              title: 'Control Hubs',
              subtitle: 'Performance, display and system controls',
            ),
            const SizedBox(height: 11),
            _HubReveal(
              child: _HubProfileHero(
                profile: rodinPerformanceLabel(activePerf),
                snapshot: snapshot,
                battery: battery,
                cores: cores,
                gpu: gpuLabel,
                gpuAccent: const Color(0xFFFF5252),
                onBattery: () => onOpen(RodinScreen.charging),
                onCpu: () => onOpen(RodinScreen.cpuControl),
                onGpu: () => onOpen(RodinScreen.maliGpu),
              ),
            ),
            const SizedBox(height: 12),
            _HubReveal(
              duration: 420,
              child: _HubCategoryCard(
                title: 'Performance',
                subtitle: 'Compute, graphics and system policy',
                icon: Icons.speed_rounded,
                accent: const Color(0xFF67C2FF),
                child: Column(
                  children: <Widget>[
                    HubControlRow(
                      title: 'CPU Core & Frequency',
                      subtitle: cpuSummary,
                      icon: Icons.memory_rounded,
                      accent: const Color(0xFF67C2FF),
                      onTap: () => onOpen(RodinScreen.cpuControl),
                    ),
                    const HubControlDivider(),
                    HubControlRow(
                      emphasized: true,
                      title: 'Mali GPU & GED',
                      subtitle: 'Clocks, boost and power policy',
                      value: gpuLabel,
                      icon: Icons.sports_esports_rounded,
                      accent: const Color(0xFFFF5252),
                      onTap: () => onOpen(RodinScreen.maliGpu),
                    ),
                    const HubControlDivider(),
                    HubControlRow(
                      title: 'Advanced Configuration',
                      subtitle: 'Governors, scheduler & device tuning',
                      icon: Icons.tune_rounded,
                      accent: const Color(0xFFFFB84D),
                      onTap: () => onOpen(RodinScreen.advancedConfiguration),
                    ),
                    const HubControlDivider(),
                    HubControlRow(
                      title: 'Memory DVFS & UFS',
                      subtitle: 'DRAM & storage ranges and exact locks',
                      icon: Icons.storage_rounded,
                      accent: const Color(0xFFB087FF),
                      onTap: () => onOpen(RodinScreen.subsystemClocks),
                    ),
                    const HubControlDivider(),
                    HubControlRow(
                      title: 'Per-App Controls',
                      subtitle:
                          'Set individual touch, refresh rate, CPU and GPU controls for each app.',
                      wrapSubtitle: true,
                      icon: Icons.apps_rounded,
                      accent: const Color(0xFFB087FF),
                      onTap: () => onOpen(RodinScreen.perAppControls),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            _HubReveal(
              duration: 500,
              child: _HubCategoryCard(
                title: 'Display & Input',
                subtitle: 'Touch response, color and canvas',
                icon: Icons.touch_app_rounded,
                accent: const Color(0xFFB087FF),
                child: Column(
                  children: <Widget>[
                    HubControlRow(
                      title: 'Touch Response',
                      subtitle: '$touchMode · Sampling and instant boost',
                      icon: Icons.swipe_rounded,
                      accent: const Color(0xFF41C98A),
                      onTap: () => onOpen(RodinScreen.touchBoost),
                    ),
                    const HubControlDivider(),
                    HubControlRow(
                      title: 'Display Studio',
                      subtitle: '$displayMode · Color and HDR tuning',
                      icon: Icons.palette_rounded,
                      accent: const Color(0xFFB087FF),
                      onTap: () => onOpen(RodinScreen.displayStudio),
                    ),
                    const HubControlDivider(),
                    HubControlRow(
                      title: 'System Colors',
                      subtitle: 'Material You palettes for Android & apps',
                      icon: Icons.color_lens_rounded,
                      accent: const Color(0xFFB087FF),
                      onTap: () => onOpen(RodinScreen.systemColors),
                    ),
                    const HubControlDivider(),
                    HubControlRow(
                      title: 'Resolution',
                      subtitle: '1.5K · Canvas, density and refresh rate',
                      icon: Icons.grid_view_rounded,
                      accent: const Color(0xFFFFBE63),
                      onTap: () => onOpen(RodinScreen.resolution),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            _HubReveal(
              duration: 580,
              child: _HubCategoryCard(
                title: 'Power & Memory',
                subtitle: 'Charging and memory management',
                icon: Icons.battery_saver_rounded,
                accent: const Color(0xFF41C98A),
                child: Column(
                  children: <Widget>[
                    HubControlRow(
                      title: 'Charging',
                      subtitle: chargingSummary,
                      icon: Icons.battery_charging_full_rounded,
                      accent: const Color(0xFF41C98A),
                      onTap: () => onOpen(RodinScreen.charging),
                    ),
                    const HubControlDivider(),
                    HubControlRow(
                      title: 'ZRAM & Swap Manager',
                      subtitle: '$memory · Compression and swap policy',
                      icon: Icons.storage_rounded,
                      accent: const Color(0xFF67C2FF),
                      onTap: () => onOpen(RodinScreen.zramSwap),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            _HubReveal(
              duration: 610,
              child: SurfaceCard(
                padding: const EdgeInsets.all(11),
                child: HubControlRow(
                  title: 'Game Monitor',
                  subtitle: 'In-game FPS and device load',
                  icon: Icons.sports_esports_rounded,
                  accent: const Color(0xFF74E6C6),
                  onTap: () => onOpen(RodinScreen.gameMonitor),
                ),
              ),
            ),
            const SizedBox(height: 12),
            _HubReveal(
              duration: 640,
              child: SurfaceCard(
                padding: const EdgeInsets.all(11),
                child: HubControlRow(
                  title: 'Audio Hub',
                  subtitle: 'Bluetooth codecs and audio preferences',
                  icon: Icons.headphones_rounded,
                  accent: const Color(0xFF67C2FF),
                  onTap: () => onOpen(RodinScreen.audioHub),
                ),
              ),
            ),
            const SizedBox(height: 12),
            _HubReveal(
              duration: 700,
              child: SurfaceCard(
                padding: const EdgeInsets.all(11),
                child: HubControlRow(
                  title: 'Diagnostics',
                  subtitle: 'Sensors and hardware health',
                  value: snapshot.serviceStatusLabel,
                  icon: Icons.monitor_heart_rounded,
                  accent: const Color(0xFF74E6C6),
                  onTap: () => onOpen(RodinScreen.diagnostics),
                ),
              ),
            ),
            const SizedBox(height: 12),
          ],
        );
      },
    );
  }
}

class _HubReveal extends StatelessWidget {
  const _HubReveal({required this.child, this.duration = 340});

  final Widget child;
  final int duration;

  @override
  Widget build(BuildContext context) {
    final moving =
        RodinMotionViewportScope.inFlightOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(begin: moving ? 1 : 0, end: 1),
      // A sliding page is already being revealed by the finger. Never keep
      // its content transparent behind a muted first-visit arrival ticker.
      duration: moving
          ? Duration.zero
          : RodinInteractionSettings.motionDuration(duration),
      curve: RodinInteractionSettings.transitionCurve,
      child: child,
      builder: (BuildContext context, double value, Widget? child) {
        return Opacity(
          opacity: value,
          child: Transform.translate(
            offset: Offset(0, (1 - value) * 10),
            child: child,
          ),
        );
      },
    );
  }
}

class _HubProfileHero extends StatelessWidget {
  const _HubProfileHero({
    required this.profile,
    required this.snapshot,
    required this.battery,
    required this.cores,
    required this.gpu,
    required this.gpuAccent,
    required this.onBattery,
    required this.onCpu,
    required this.onGpu,
  });
  final String profile;
  final RodinBackendSnapshot snapshot;
  final String battery;
  final String cores;
  final String gpu;
  final Color gpuAccent;
  final VoidCallback onBattery;
  final VoidCallback onCpu;
  final VoidCallback onGpu;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return SurfaceCard(
      accent: colors.primary,
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'HARDWARE CONTROLS',
                  style: TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1,
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 120),
                child: HomeLiveBadge(snapshot: snapshot),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const HubHeadline(),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _HubMetric(
                  label: 'BATTERY',
                  value: battery,
                  icon: Icons.battery_5_bar_rounded,
                  accent: const Color(0xFF41C98A),
                  onTap: onBattery,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _HubMetric(
                  label: 'CPU',
                  value: cores,
                  icon: Icons.memory_rounded,
                  accent: const Color(0xFF67C2FF),
                  onTap: onCpu,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _HubMetric(
                  label: 'GPU',
                  value: gpu,
                  icon: Icons.sports_esports_rounded,
                  accent: gpuAccent,
                  onTap: onGpu,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HubMetric extends StatelessWidget {
  const _HubMetric({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  final String label;
  final String value;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return PressScale(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 8),
        decoration: BoxDecoration(
          color: colors.surface.withValues(alpha: 0.50),
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: RodinSurfaceLines.inset(colors),
            width: 0.85,
          ),
        ),
        child: Row(
          children: <Widget>[
            Icon(icon, size: 15, color: accent),
            const SizedBox(width: 6),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    label,
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 8,
                      height: 1,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.42,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      height: 1,
                      fontWeight: FontWeight.w800,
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

class _HubCategoryCard extends StatelessWidget {
  const _HubCategoryCard({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.child,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return SurfaceCard(
      padding: const EdgeInsets.all(11),
      accent: accent,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 1, 2, 10),
            child: Row(
              children: <Widget>[
                Container(
                  width: 31,
                  height: 31,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.11),
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Icon(icon, size: 17, color: accent),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        title,
                        style: const TextStyle(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.22,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 10.5,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          child,
        ],
      ),
    );
  }
}
