import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/surface_lines.dart';
import 'package:rodin_essential_ui/appearance/appearance.dart';
import 'package:rodin_essential_ui/backend/telemetry_labels.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/control_cards.dart';

class LiveDashboardHero extends StatelessWidget {
  const LiveDashboardHero({this.source, super.key});

  final SnapshotSource? source;

  String _displayMode(RodinBackendSnapshot snapshot) {
    return switch (snapshot.displayColor) {
      0 => 'Original PRO',
      1 => 'Vivid',
      2 => 'Saturated',
      _ => snapshot.ready ? 'OEM Control' : '—',
    };
  }

  @override
  Widget build(BuildContext context) {
    return BackendSnapshotBuilder(
      source: source ?? RodinBackend.instance,
      builder: (RodinBackendSnapshot snapshot) {
        final ColorScheme colors = Theme.of(context).colorScheme;
        final bool ready = snapshot.controlsAvailable;
        final int onlineCores = rodinOnlineCoreCount(snapshot);
        final int activePerf = snapshot.performanceProfile >= 0
            ? snapshot.performanceProfile
            : 0;
        final String profile = rodinPerformanceLabel(activePerf);
        const String source = 'Active performance profile';
        final String battery = snapshot.batteryCapacity >= 0
            ? '${snapshot.batteryCapacity}%'
            : '—';
        final String temp = snapshot.batteryTempC == null
            ? '—'
            : '${snapshot.batteryTempC!.toStringAsFixed(1)}°C';
        final String touch = rodinTouchLabel(snapshot.touchState);
        final RodinAppearanceConfig appearance = RodinAppearanceScope.of(
          context,
        );

        final Color profileAccent = switch (activePerf) {
          2 => const Color(0xFF35C997), // Battery Saver
          1 => const Color(0xFFFFB84D), // Gaming Dynamic
          3 => const Color(0xFFFF5252), // Extreme Beast
          _ => const Color(0xFF4EA8DE), // Stock Balanced
        };

        return Stack(
          children: <Widget>[
            if (appearance.heroGlow)
              Positioned.fill(
                child: Container(
                  margin: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(
                      appearance.cardRadius + 4,
                    ),
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                        color: profileAccent.withValues(alpha: 0.14),
                        blurRadius: 28,
                        spreadRadius: -2,
                      ),
                    ],
                  ),
                ),
              ),
            SurfaceCard(
              padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Row(
                    children: <Widget>[
                      Text(
                        'DEVICE PULSE',
                        style: TextStyle(
                          fontSize: 10.2,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 1.25,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 3.5,
                        ),
                        decoration: BoxDecoration(
                          color:
                              (ready
                                      ? const Color(0xFF41C98A)
                                      : colors.onSurfaceVariant)
                                  .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(
                            color:
                                (ready
                                        ? const Color(0xFF41C98A)
                                        : colors.onSurfaceVariant)
                                    .withValues(alpha: 0.28),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: ready
                                    ? const Color(0xFF41C98A)
                                    : colors.onSurfaceVariant,
                                shape: BoxShape.circle,
                                boxShadow: ready
                                    ? <BoxShadow>[
                                        BoxShadow(
                                          color: const Color(
                                            0xFF41C98A,
                                          ).withValues(alpha: 0.7),
                                          blurRadius: 6,
                                        ),
                                      ]
                                    : null,
                              ),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              snapshot.serviceStatusBadgeLabel,
                              style: TextStyle(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.6,
                                color: ready
                                    ? const Color(0xFF41C98A)
                                    : colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    profile,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 30,
                      height: 0.98,
                      fontWeight: FontWeight.w900,
                      letterSpacing: -0.8,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: <Widget>[
                      Icon(Icons.tune_rounded, size: 15, color: profileAccent),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          source,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11.4,
                            fontWeight: FontWeight.w600,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // Dynamic CPU Core Visualizer Bar
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    decoration: BoxDecoration(
                      color: colors.surfaceContainer.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: colors.outline.withValues(alpha: 0.20),
                      ),
                    ),
                    child: Row(
                      children: <Widget>[
                        Text(
                          'CORES',
                          style: TextStyle(
                            fontSize: 9,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const Spacer(),
                        if (appearance.coreVisualizerStyle == 1) ...<Widget>[
                          for (int cpu = 0; cpu < 8; cpu++)
                            Container(
                              width: 9,
                              height: 9,
                              margin: const EdgeInsets.symmetric(
                                horizontal: 2.5,
                              ),
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: snapshot.cpuOnline(cpu)
                                    ? (cpu == 7
                                          ? const Color(0xFFFF8E3C)
                                          : (cpu >= 4
                                                ? const Color(0xFFA066FF)
                                                : const Color(0xFF4EA8DE)))
                                    : const Color(0xFF222222),
                                boxShadow: snapshot.cpuOnline(cpu)
                                    ? <BoxShadow>[
                                        BoxShadow(
                                          color:
                                              (cpu == 7
                                                      ? const Color(0xFFFF8E3C)
                                                      : (cpu >= 4
                                                            ? const Color(
                                                                0xFFA066FF,
                                                              )
                                                            : const Color(
                                                                0xFF4EA8DE,
                                                              )))
                                                  .withValues(alpha: 0.65),
                                          blurRadius: 5,
                                        ),
                                      ]
                                    : null,
                              ),
                            ),
                        ] else if (appearance.coreVisualizerStyle ==
                            2) ...<Widget>[
                          ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: <Widget>[
                                for (int cpu = 0; cpu < 8; cpu++)
                                  Container(
                                    width: 13,
                                    height: 10,
                                    margin: const EdgeInsets.symmetric(
                                      horizontal: 0.5,
                                    ),
                                    color: snapshot.cpuOnline(cpu)
                                        ? (cpu == 7
                                              ? const Color(0xFFFF8E3C)
                                              : (cpu >= 4
                                                    ? const Color(0xFFA066FF)
                                                    : const Color(0xFF4EA8DE)))
                                        : const Color(0xFF222222),
                                  ),
                              ],
                            ),
                          ),
                        ] else ...<Widget>[
                          for (int cpu = 0; cpu < 8; cpu++)
                            Container(
                              width: 8,
                              height: 14,
                              margin: const EdgeInsets.symmetric(
                                horizontal: 2.5,
                              ),
                              decoration: BoxDecoration(
                                color: snapshot.cpuOnline(cpu)
                                    ? (cpu == 7
                                          ? const Color(0xFFFF8E3C)
                                          : (cpu >= 4
                                                ? const Color(0xFFA066FF)
                                                : const Color(0xFF4EA8DE)))
                                    : const Color(0xFF222222),
                                borderRadius: BorderRadius.circular(3),
                                boxShadow: snapshot.cpuOnline(cpu)
                                    ? <BoxShadow>[
                                        BoxShadow(
                                          color:
                                              (cpu == 7
                                                      ? const Color(0xFFFF8E3C)
                                                      : (cpu >= 4
                                                            ? const Color(
                                                                0xFFA066FF,
                                                              )
                                                            : const Color(
                                                                0xFF4EA8DE,
                                                              )))
                                                  .withValues(alpha: 0.45),
                                          blurRadius: 4,
                                        ),
                                      ]
                                    : null,
                              ),
                            ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 11),
                  Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: <Widget>[
                      _PulseChip(
                        icon: Icons.memory_rounded,
                        label: ready ? '$onlineCores / 8 online' : 'CPU —',
                        accent: const Color(0xFF67C2FF),
                      ),
                      _PulseChip(
                        icon: Icons.palette_rounded,
                        label: _displayMode(snapshot),
                        accent: const Color(0xFFB087FF),
                      ),
                      _PulseChip(
                        icon: Icons.touch_app_rounded,
                        label: 'Touch $touch',
                        accent: const Color(0xFF41C98A),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Container(
                    height: 1,
                    color: colors.outline.withValues(alpha: 0.15),
                  ),
                  const SizedBox(height: 11),
                  Row(
                    children: <Widget>[
                      const Icon(
                        Icons.battery_std_rounded,
                        size: 15,
                        color: Color(0xFF41C98A),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        battery,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '•',
                        style: TextStyle(
                          fontSize: 10,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Icon(
                        Icons.thermostat_rounded,
                        size: 15,
                        color: Color(0xFF59BCFF),
                      ),
                      const SizedBox(width: 4),
                      Text(
                        temp,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        snapshot.serviceStatusLabel,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: profileAccent,
                        ),
                      ),
                    ],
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

class _PulseChip extends StatelessWidget {
  const _PulseChip({
    required this.icon,
    required this.label,
    required this.accent,
  });

  final IconData icon;
  final String label;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final ColorScheme colors = Theme.of(context).colorScheme;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
      decoration: BoxDecoration(
        color: colors.surfaceContainer.withValues(alpha: 0.34),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: RodinSurfaceLines.inset(colors)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 14, color: accent),
          const SizedBox(width: 5),
          Text(
            label,
            style: const TextStyle(fontSize: 10.5, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}
