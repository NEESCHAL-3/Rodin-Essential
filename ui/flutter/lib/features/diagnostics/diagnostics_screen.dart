import 'package:rodin_essential_ui/backend/feature_backends.dart';
import 'package:rodin_essential_ui/widgets/diagnostic_row.dart';
import 'package:flutter/material.dart';
import 'package:rodin_essential_ui/backend/rodin_backend.dart';
import 'package:rodin_essential_ui/widgets/cards.dart';
import 'package:rodin_essential_ui/widgets/control_cards.dart';
import 'package:rodin_essential_ui/widgets/scroll_page.dart';

class DiagnosticsScreen extends StatefulWidget {
  const DiagnosticsScreen({this.backend, required this.onBack, super.key});

  final HardwareTelemetry? backend;

  final VoidCallback onBack;

  @override
  State<DiagnosticsScreen> createState() => _DiagnosticsScreenState();
}

class _DiagnosticsScreenState extends State<DiagnosticsScreen> {
  late final HardwareTelemetry _backend =
      widget.backend ?? RodinBackend.instance;

  @override
  void initState() {
    super.initState();
    _backend.refresh();
  }

  @override
  Widget build(BuildContext context) {
    const Color accent = Color(0xFF74E6C6);

    return BackendSnapshotBuilder(
      source: _backend,
      builder: (RodinBackendSnapshot snapshot) {
        final HardwareTelemetry backend = _backend;
        final int phase = backend.extendedValue(0);
        final int perfSupported = backend.extendedValue(11);
        final int perfVerified = backend.extendedValue(12);
        final int perfOk = backend.extendedValue(13);
        final int persistence = backend.extendedValue(26);
        final int displayAck = backend.extendedValue(28);
        final int touchAck = backend.extendedValue(29);

        final List<int> drifts = <int>[
          backend.extendedValue(14),
          backend.extendedValue(15),
          backend.extendedValue(16),
          backend.extendedValue(17),
          backend.extendedValue(18),
        ];

        final List<int> knownDrifts = drifts
            .where((int value) => value >= 0)
            .toList();

        final bool noKnownDrift =
            knownDrifts.isEmpty || knownDrifts.every((int value) => value == 0);

        return RodinScrollPage(
          children: <Widget>[
            DetailHeader(title: 'Diagnostics', onBack: widget.onBack),
            const SizedBox(height: 4),
            Text(
              'Real-time hardware status and system health checks',
              style: TextStyle(
                fontSize: 13.5,
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 10),
            HeroCard(
              icon: Icons.monitor_heart_rounded,
              accent: accent,
              title: snapshot.ready && !snapshot.serviceEnabled
                  ? 'Rodin Essential Disabled'
                  : snapshot.ready
                  ? 'System Health Normal'
                  : snapshot.connection == RodinConnectionState.connecting
                  ? 'Connecting to System Service'
                  : 'System Service Unavailable',
              subtitle: snapshot.ready && !snapshot.serviceEnabled
                  ? 'Hardware control is paused; enable Rodin Essential in Settings'
                  : phase == 16
                  ? 'All hardware controllers and telemetry streams active'
                  : 'Waiting for system background service',
            ),
            const SizedBox(height: 9),
            SurfaceCard(
              child: Column(
                children: <Widget>[
                  DiagnosticRow(
                    label: 'Hardware Controller',
                    good: snapshot.controlsAvailable && phase == 16,
                    detail: snapshot.ready && !snapshot.serviceEnabled
                        ? 'Disabled'
                        : snapshot.ready
                        ? 'Online & Ready'
                        : snapshot.serviceStatusLabel,
                  ),
                  const Divider(height: 14),
                  DiagnosticRow(
                    label: 'Touch Controller',
                    good: snapshot.touchHal == 1,
                    detail: snapshot.touchHal == 1 ? 'Active' : 'Unavailable',
                  ),
                  const Divider(height: 14),
                  DiagnosticRow(
                    label: 'Display Engine',
                    good: snapshot.displayHal == 1,
                    detail: snapshot.displayHal == 1 ? 'Active' : 'Unavailable',
                  ),
                  const Divider(height: 14),
                  DiagnosticRow(
                    label: 'Saved Preferences',
                    good: persistence == 1,
                    detail: persistence == 1 ? 'Loaded' : 'Not loaded',
                  ),
                  const Divider(height: 14),
                  DiagnosticRow(
                    label: 'System Optimizations',
                    good:
                        perfOk == 1 &&
                        perfSupported > 0 &&
                        perfSupported == perfVerified,
                    detail: perfSupported >= 0
                        ? '$perfVerified / $perfSupported active'
                        : 'Checking...',
                  ),
                  const Divider(height: 14),
                  DiagnosticRow(
                    label: 'Hardware Sync Check',
                    good: noKnownDrift,
                    detail: noKnownDrift ? 'In sync' : 'Adjusting...',
                  ),
                  const Divider(height: 14),
                  DiagnosticRow(
                    label: 'Display Bridge',
                    good: displayAck == 1,
                    detail: displayAck == 1
                        ? 'Ready'
                        : displayAck == 0
                        ? 'Failed'
                        : 'Active',
                  ),
                  const Divider(height: 14),
                  DiagnosticRow(
                    label: 'Touch Bridge',
                    good: touchAck == 1,
                    detail: touchAck == 1
                        ? 'Ready'
                        : touchAck == 0
                        ? 'Failed'
                        : 'Active',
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
